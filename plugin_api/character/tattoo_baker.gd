## TattooBaker — renders a TattooDesign STROKE LIST into a per-character tattoo RGBA texture (character
## Phase 4). The stroke list is the canonical, resolution-independent source; this is the derived bake.
##
## It stamps each ordered stroke's brush footprint along its UV path, composites per the stroke's blend mode,
## then DILATES the painted pixels past UV-island edges (seam padding) so nothing shows a gap at a seam under
## bilinear/mipmap sampling. One texture covers BOTH body_v1 and face_v1 (shared UV atlas), so a tattoo spans
## the neck seam continuously. The result rides morphs + animation for free because it lives in UV space on
## the skin (composited by skin_tattoo.gdshader).
##
## RESOLUTION-INDEPENDENT: re-bake at the resolution appropriate to the active RenderProfile — high for
## native, low for retro/preview — from the SAME stroke list. The high-level bake() is CACHED by
## (design, resolution) so a repaint or a profile switch re-bakes once, never per frame.
##
## PERFORMANCE: the raster works on the Image's raw RGBA8 byte buffer (PackedByteArray indexing), NOT
## per-pixel get_pixel/set_pixel — the latter's per-call overhead is what used to make a paint freeze the
## game. The byte raster is PURE (no scene tree, no GPU): bake_strokes()/stamp_stroke_bytes() return a
## PackedByteArray and so run on a JobSystem worker thread; bytes_to_texture() turns the result into an
## ImageTexture and MUST run on the main thread (it touches the RenderingServer). The character creator bakes
## the full-res texture in the background on stroke-commit and shows a cheap low-res preview live during a
## drag. For very large atlases a GPU bake is a future optimisation; the stroke-list contract is unchanged.
class_name TattooBaker

## Bake resolutions per render path. Native is paint-grade; retro matches the chunky low-res read.
const NATIVE_RESOLUTION: int = 2048
const RETRO_RESOLUTION: int = 256

## Seam-dilation padding in pixels (scaled with resolution) — how far ink bleeds past an island edge.
const DILATE_PAD_NATIVE: int = 8

## Cache: "<design hash>:<res>" → ImageTexture (shared, read-only). Cleared via clear_cache(). Written only
## on the main thread (bake()); the threaded path produces bytes and never touches this.
static var _cache: Dictionary = {}


## The bake resolution for a render path (retro = the low-res PSX read).
static func resolution_for_profile(retro: bool) -> int:
	return RETRO_RESOLUTION if retro else NATIVE_RESOLUTION


## Bakes `design` to an ImageTexture at `resolution`, cached by (design, resolution). Returns a fully
## transparent texture for an empty/null design (so the skin shader composites nothing). MAIN THREAD only
## (creates a texture). For the non-blocking path use bake_strokes() on a worker + bytes_to_texture() here.
static func bake(design: TattooDesign, resolution: int = NATIVE_RESOLUTION) -> ImageTexture:
	var res: int = maxi(8, resolution)
	var key: String = "%s:%d" % [_design_hash(design), res]
	var cached: ImageTexture = _cache.get(key, null)
	if cached != null:
		return cached
	var tex: ImageTexture = bytes_to_texture(bake_bytes(design, res), res)
	_cache[key] = tex
	return tex


## Drops cached bakes (call when memory matters; bakes lazily re-create).
static func clear_cache() -> void:
	_cache.clear()


# ── Pure byte bake (threadable) ─────────────────────────────────────────────────────────────────────

## Full from-scratch bake of `design` to a raw RGBA8 byte buffer (res*res*4). PURE — safe on a worker thread.
static func bake_bytes(design: TattooDesign, res: int) -> PackedByteArray:
	if design == null or design.is_empty():
		return blank_bytes(res)
	return bake_strokes(design.ordered_strokes(), res)


## Full from-scratch bake of an explicit STROKE LIST (a snapshot, e.g. design.ordered_strokes()) to a raw
## RGBA8 byte buffer. PURE — the form a JobSystem worker calls, since it reads only the passed-in snapshot
## and never the live design.
static func bake_strokes(strokes: Array, res: int) -> PackedByteArray:
	var buf: PackedByteArray = blank_bytes(res)
	if strokes.is_empty():
		return buf
	return _rasterize_into(buf, strokes, res)


## Stamps `strokes` onto a COPY of `base` (the committed low-res buffer) and dilates their footprint — the
## incremental path for the live drag preview. Leaves `base` untouched (copy-on-write). PURE.
static func stamp_stroke_bytes(base: PackedByteArray, strokes: Array, res: int) -> PackedByteArray:
	if strokes.is_empty():
		return base
	return _rasterize_into(base, strokes, res)


## A fully transparent RGBA8 byte buffer (res*res*4, all zero = transparent black).
static func blank_bytes(res: int) -> PackedByteArray:
	var buf: PackedByteArray = PackedByteArray()
	buf.resize(res * res * 4)  # resize zero-fills → transparent
	return buf


## Wraps a raw RGBA8 byte buffer in a NEW ImageTexture. MAIN THREAD only (touches the RenderingServer).
static func bytes_to_texture(bytes: PackedByteArray, res: int) -> ImageTexture:
	var img: Image = Image.create_from_data(res, res, false, Image.FORMAT_RGBA8, bytes)
	return ImageTexture.create_from_image(img)


## Updates `tex` in place from raw bytes (reusing its GPU allocation), or creates one when `tex` is null / a
## different size; returns the texture to use. MAIN THREAD only. Cheaper than a fresh ImageTexture every frame,
## which matters for the live paint preview on the integrated-GPU target.
static func bytes_into_texture(tex: ImageTexture, bytes: PackedByteArray, res: int) -> ImageTexture:
	var img: Image = Image.create_from_data(res, res, false, Image.FORMAT_RGBA8, bytes)
	if tex != null and tex.get_width() == res and tex.get_height() == res:
		tex.update(img)
		return tex
	return ImageTexture.create_from_image(img)


# ── Raster (raw bytes) ──────────────────────────────────────────────────────────────────────────────

## Stamps every stroke into `buf` (RGBA8 bytes) then dilates the painted bbox, returning the mutated buffer.
## The buffer mutation MUST live in one scope: GDScript Packed arrays are copy-on-write, so a helper that
## wrote to `buf` would mutate a private copy the caller never sees — hence the dab + dilation pixel loops are
## inlined here. The caller reassigns the return value (one copy-on-write copy total, not one per dab).
static func _rasterize_into(buf: PackedByteArray, strokes: Array, res: int) -> PackedByteArray:
	var bbox: Array = [res, res, -1, -1]  # min_x, min_y, max_x, max_y (max < min = nothing painted)
	for stroke: Dictionary in strokes:
		var uv_path: PackedVector2Array = stroke.get("uv_path", PackedVector2Array())
		if uv_path.is_empty():
			continue
		var brush: StringName = StringName(str(stroke.get("brush", TattooDesign.BRUSH_PEN)))
		var color: Color = stroke.get("color", Color.BLACK)
		var blend: int = int(stroke.get("blend_mode", TattooDesign.BlendMode.NORMAL))
		var r_px: float = maxf(1.0, float(stroke.get("size", 0.02)) * float(res))
		var spacing: float = maxf(1.0, r_px * 0.35)
		var seed: int = hash(stroke)

		# Walk the path into a list of dab centres (pixel space) so the inner pixel loop is written once.
		var centres: PackedVector2Array = PackedVector2Array()
		var seeds: PackedInt32Array = PackedInt32Array()
		if uv_path.size() == 1:
			centres.append(uv_path[0] * res)
			seeds.append(seed)
		else:
			for i: int in range(uv_path.size() - 1):
				var a: Vector2 = uv_path[i] * res
				var b: Vector2 = uv_path[i + 1] * res
				var steps: int = maxi(1, int(ceil(a.distance_to(b) / spacing)))
				for s: int in range(steps + 1):
					centres.append(a.lerp(b, float(s) / float(steps)))
					seeds.append(seed + i * 131 + s)

		for di: int in range(centres.size()):
			var c: Vector2 = centres[di]
			var dseed: int = seeds[di]
			var x0: int = maxi(0, int(floor(c.x - r_px)))
			var x1: int = mini(res - 1, int(ceil(c.x + r_px)))
			var y0: int = maxi(0, int(floor(c.y - r_px)))
			var y1: int = mini(res - 1, int(ceil(c.y + r_px)))
			for y: int in range(y0, y1 + 1):
				var row: int = y * res
				for x: int in range(x0, x1 + 1):
					var d: float = Vector2(x + 0.5, y + 0.5).distance_to(c)
					var fa: float = _footprint_alpha(brush, d, r_px, x, y, dseed)
					if fa <= 0.0:
						continue
					var o: int = (row + x) * 4
					var dst := Color(buf[o] / 255.0, buf[o + 1] / 255.0, buf[o + 2] / 255.0, buf[o + 3] / 255.0)
					var src := Color(color.r, color.g, color.b, fa * color.a)
					var outc: Color = _blend(dst, src, blend)
					buf[o] = int(round(clampf(outc.r, 0.0, 1.0) * 255.0))
					buf[o + 1] = int(round(clampf(outc.g, 0.0, 1.0) * 255.0))
					buf[o + 2] = int(round(clampf(outc.b, 0.0, 1.0) * 255.0))
					buf[o + 3] = int(round(clampf(outc.a, 0.0, 1.0) * 255.0))
					if x < bbox[0]: bbox[0] = x
					if y < bbox[1]: bbox[1] = y
					if x > bbox[2]: bbox[2] = x
					if y > bbox[3]: bbox[3] = y

	buf = _dilate_bytes(buf, res, bbox)
	return buf


## Seam dilation on the raw buffer: bleeds opaque colour outward `pad` pixels past island edges so a seam
## fetch never samples transparent. Bounded to the painted bbox (+pad), one ring per iteration (writes are
## deferred per iteration so the ring grows exactly one pixel each pass). RETURNS the mutated buffer — Packed
## arrays are copy-on-write, so the caller MUST reassign (a helper that "wrote in place" would only mutate a
## private copy the caller never sees).
static func _dilate_bytes(buf: PackedByteArray, res: int, bbox: Array) -> PackedByteArray:
	if int(bbox[2]) < int(bbox[0]):
		return buf  # nothing painted
	var pad: int = maxi(1, int(round(DILATE_PAD_NATIVE * float(res) / float(NATIVE_RESOLUTION))))
	for _iter: int in range(pad):
		var x0: int = maxi(0, int(bbox[0]) - pad)
		var y0: int = maxi(0, int(bbox[1]) - pad)
		var x1: int = mini(res - 1, int(bbox[2]) + pad)
		var y1: int = mini(res - 1, int(bbox[3]) + pad)
		var writes: PackedInt32Array = PackedInt32Array()  # flat [o, r, g, b, a, …] deferred this iteration
		for y: int in range(y0, y1 + 1):
			var row: int = y * res
			for x: int in range(x0, x1 + 1):
				var o: int = (row + x) * 4
				if buf[o + 3] > 0:
					continue
				# First opaque 4-neighbour (left / right / up / down), or skip.
				var nb: int = -1
				if x > 0 and buf[(row + x - 1) * 4 + 3] > 0:
					nb = (row + x - 1) * 4
				elif x + 1 < res and buf[(row + x + 1) * 4 + 3] > 0:
					nb = (row + x + 1) * 4
				elif y > 0 and buf[((y - 1) * res + x) * 4 + 3] > 0:
					nb = ((y - 1) * res + x) * 4
				elif y + 1 < res and buf[((y + 1) * res + x) * 4 + 3] > 0:
					nb = ((y + 1) * res + x) * 4
				if nb >= 0:
					writes.append(o)
					writes.append(buf[nb])
					writes.append(buf[nb + 1])
					writes.append(buf[nb + 2])
					writes.append(buf[nb + 3])
		var wi: int = 0
		while wi < writes.size():
			var o: int = writes[wi]
			buf[o] = writes[wi + 1]
			buf[o + 1] = writes[wi + 2]
			buf[o + 2] = writes[wi + 3]
			buf[o + 3] = writes[wi + 4]
			wi += 5
	return buf


# ── Brush + blend math (pure value functions, unchanged) ──────────────────────────────────────────────

## The brush footprint alpha at distance `d` from centre (radius `r`). Deterministic (spray uses a hash so a
## re-bake is pixel-identical).
static func _footprint_alpha(brush: StringName, d: float, r: float, x: int, y: int, seed: int) -> float:
	if d > r:
		return 0.0
	var t: float = d / r  # 0 at centre, 1 at edge
	match brush:
		TattooDesign.BRUSH_PEN:
			return clampf((1.0 - t) / 0.08, 0.0, 1.0)  # hard edge with a thin AA band
		TattooDesign.BRUSH_MARKER:
			return 1.0 - smoothstep(0.0, 1.0, t)        # soft round falloff
		TattooDesign.BRUSH_SPRAY:
			var density: float = 1.0 - t
			return 1.0 if _hash01(x, y, seed) < density * 0.6 else 0.0
		_:  # BRUSH_STAMP / unknown: solid disc
			return 1.0


## Composites `src` (with premultiplied-style alpha in src.a) over `dst` per the blend mode. Returns the new
## pixel colour. Mirrors skin compositing conventions so the bake matches what artists expect.
static func _blend(dst: Color, src: Color, blend: int) -> Color:
	var a: float = src.a
	match blend:
		TattooDesign.BlendMode.MULTIPLY:
			var rgb: Color = Color(dst.r * src.r, dst.g * src.g, dst.b * src.b).lerp(dst, 1.0 - a)
			return Color(rgb.r, rgb.g, rgb.b, maxf(dst.a, a))
		TattooDesign.BlendMode.ADD:
			return Color(minf(dst.r + src.r * a, 1.0), minf(dst.g + src.g * a, 1.0), minf(dst.b + src.b * a, 1.0), maxf(dst.a, a))
		TattooDesign.BlendMode.OVERLAY:
			var ov := Color(_overlay(dst.r, src.r), _overlay(dst.g, src.g), _overlay(dst.b, src.b)).lerp(dst, 1.0 - a)
			return Color(ov.r, ov.g, ov.b, maxf(dst.a, a))
		TattooDesign.BlendMode.ERASE:
			return Color(dst.r, dst.g, dst.b, dst.a * (1.0 - a))
		_:  # NORMAL — alpha-over
			var out_a: float = a + dst.a * (1.0 - a)
			if out_a <= 0.00001:
				return Color(0, 0, 0, 0)
			var rgb := (Color(src.r, src.g, src.b) * a + Color(dst.r, dst.g, dst.b) * dst.a * (1.0 - a)) / out_a
			return Color(rgb.r, rgb.g, rgb.b, out_a)


static func _overlay(b: float, s: float) -> float:
	return 2.0 * b * s if b < 0.5 else 1.0 - 2.0 * (1.0 - b) * (1.0 - s)


## A deterministic 0..1 hash for spray stipple (stable across re-bakes).
static func _hash01(x: int, y: int, seed: int) -> float:
	var h: int = (x * 73856093) ^ (y * 19349663) ^ (seed * 83492791)
	return float(absi(h) % 100000) / 100000.0


## A stable hash of the design's strokes (for the bake cache). Order-sensitive (paint order matters).
static func _design_hash(design: TattooDesign) -> String:
	if design == null:
		return "null"
	var parts: Array = []
	for s: Dictionary in design.ordered_strokes():
		parts.append("%s|%s|%s|%s|%s|%s" % [
			str(s.get("brush", "")), str(s.get("size", 0)), str(s.get("color", Color())),
			str(s.get("layer", 0)), str(s.get("blend_mode", 0)), str(s.get("uv_path", PackedVector2Array())),
		])
	return str(hash(parts))
