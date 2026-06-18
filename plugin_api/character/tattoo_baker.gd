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
## native, low for retro — from the SAME stroke list. Bakes are CACHED by (design, resolution) so a repaint
## or a profile switch re-bakes once, never per frame.
##
## CPU bake (Image ops, bounded to each footprint's bbox), so it is deterministic and runs headless (no
## SubViewport / render target needed) — which also makes it unit-testable. For very large atlases a GPU
## bake is a future optimisation; the stroke-list contract is unchanged by it.
class_name TattooBaker

## Bake resolutions per render path. Native is paint-grade; retro matches the chunky low-res read.
const NATIVE_RESOLUTION: int = 2048
const RETRO_RESOLUTION: int = 256

## Seam-dilation padding in pixels (scaled with resolution) — how far ink bleeds past an island edge.
const DILATE_PAD_NATIVE: int = 8

## Cache: "<design hash>:<res>" → ImageTexture (shared, read-only). Cleared via clear_cache().
static var _cache: Dictionary = {}


## The bake resolution for a render path (retro = the low-res PSX read).
static func resolution_for_profile(retro: bool) -> int:
	return RETRO_RESOLUTION if retro else NATIVE_RESOLUTION


## Bakes `design` to an ImageTexture at `resolution`, cached by (design, resolution). Returns a fully
## transparent texture for an empty/null design (so the skin shader composites nothing). Never per-frame —
## call on a design or profile change.
static func bake(design: TattooDesign, resolution: int = NATIVE_RESOLUTION) -> ImageTexture:
	var res: int = maxi(8, resolution)
	var key: String = "%s:%d" % [_design_hash(design), res]
	var cached: ImageTexture = _cache.get(key, null)
	if cached != null:
		return cached
	var img: Image = _bake_image(design, res)
	var tex: ImageTexture = ImageTexture.create_from_image(img)
	_cache[key] = tex
	return tex


## Drops cached bakes (call when memory matters; bakes lazily re-create).
static func clear_cache() -> void:
	_cache.clear()


# ── Bake ──────────────────────────────────────────────────────────────────────────────────────────

static func _bake_image(design: TattooDesign, res: int) -> Image:
	var img: Image = Image.create(res, res, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	if design == null or design.is_empty():
		return img
	# Track the painted bounding box so dilation only scans what was touched.
	var bbox: Array = [res, res, 0, 0]  # min_x, min_y, max_x, max_y
	for stroke: Dictionary in design.ordered_strokes():
		_stamp_stroke(img, stroke, res, bbox)
	var pad: int = maxi(1, int(round(DILATE_PAD_NATIVE * float(res) / float(NATIVE_RESOLUTION))))
	_dilate(img, pad, bbox)
	return img


## Stamps one stroke: walks its UV path, dabbing the brush footprint at a fixed spacing so a dragged stroke
## reads as a continuous line rather than discrete dots.
static func _stamp_stroke(img: Image, stroke: Dictionary, res: int, bbox: Array) -> void:
	var uv_path: PackedVector2Array = stroke.get("uv_path", PackedVector2Array())
	if uv_path.is_empty():
		return
	var brush: StringName = StringName(str(stroke.get("brush", TattooDesign.BRUSH_PEN)))
	var color: Color = stroke.get("color", Color.BLACK)
	var blend: int = int(stroke.get("blend_mode", TattooDesign.BlendMode.NORMAL))
	var r_px: float = maxf(1.0, float(stroke.get("size", 0.02)) * float(res))
	var spacing: float = maxf(1.0, r_px * 0.35)
	var seed: int = hash(stroke)

	if uv_path.size() == 1:
		_stamp_dab(img, uv_path[0] * res, r_px, color, brush, blend, res, bbox, seed)
		return
	for i: int in range(uv_path.size() - 1):
		var a: Vector2 = uv_path[i] * res
		var b: Vector2 = uv_path[i + 1] * res
		var seg: float = a.distance_to(b)
		var steps: int = maxi(1, int(ceil(seg / spacing)))
		for s: int in range(steps + 1):
			_stamp_dab(img, a.lerp(b, float(s) / float(steps)), r_px, color, brush, blend, res, bbox, seed + i * 131 + s)


## Stamps a single brush footprint (a dab) centred at pixel `c` with radius `r_px`.
static func _stamp_dab(img: Image, c: Vector2, r_px: float, color: Color, brush: StringName, blend: int, res: int, bbox: Array, seed: int) -> void:
	var x0: int = maxi(0, int(floor(c.x - r_px)))
	var x1: int = mini(res - 1, int(ceil(c.x + r_px)))
	var y0: int = maxi(0, int(floor(c.y - r_px)))
	var y1: int = mini(res - 1, int(ceil(c.y + r_px)))
	for y: int in range(y0, y1 + 1):
		for x: int in range(x0, x1 + 1):
			var d: float = Vector2(x + 0.5, y + 0.5).distance_to(c)
			var fa: float = _footprint_alpha(brush, d, r_px, x, y, seed)
			if fa <= 0.0:
				continue
			var src := Color(color.r, color.g, color.b, fa * color.a)
			img.set_pixel(x, y, _blend(img.get_pixel(x, y), src, blend))
			bbox[0] = mini(bbox[0], x)
			bbox[1] = mini(bbox[1], y)
			bbox[2] = maxi(bbox[2], x)
			bbox[3] = maxi(bbox[3], y)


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


## Seam dilation: bleeds opaque colour outward `pad` pixels past island edges so bilinear/mipmap sampling at
## a seam never fetches transparent. Bounded to the painted bbox (+pad). One ring per iteration.
static func _dilate(img: Image, pad: int, bbox: Array) -> void:
	if bbox[2] < bbox[0]:
		return  # nothing painted
	var res: int = img.get_width()
	for _iter: int in range(pad):
		var x0: int = maxi(0, bbox[0] - pad)
		var y0: int = maxi(0, bbox[1] - pad)
		var x1: int = mini(res - 1, bbox[2] + pad)
		var y1: int = mini(res - 1, bbox[3] + pad)
		var writes: Array = []  # defer writes so the ring grows one pixel per iteration
		for y: int in range(y0, y1 + 1):
			for x: int in range(x0, x1 + 1):
				if img.get_pixel(x, y).a > 0.0:
					continue
				var n: Color = _opaque_neighbour(img, x, y, res)
				if n.a > 0.0:
					writes.append([x, y, Color(n.r, n.g, n.b, n.a)])
		for w: Variant in writes:
			img.set_pixel(w[0], w[1], w[2])


## The first opaque 4-neighbour of (x,y), or transparent when none.
static func _opaque_neighbour(img: Image, x: int, y: int, res: int) -> Color:
	for o: Vector2i in [Vector2i(-1, 0), Vector2i(1, 0), Vector2i(0, -1), Vector2i(0, 1)]:
		var nx: int = x + o.x
		var ny: int = y + o.y
		if nx >= 0 and ny >= 0 and nx < res and ny < res:
			var c: Color = img.get_pixel(nx, ny)
			if c.a > 0.0:
				return c
	return Color(0, 0, 0, 0)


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
