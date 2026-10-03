## DropdownBadgeFactory — procedural badge / swatch / icon textures for themed dropdowns and buttons.
## All methods are static so this can be used without instantiation (mirrors MenuStyle).
##
## The card editor's identity / attack-type dropdowns carry the same glyphs the card detail view
## shows. Those glyphs are dark ink built for a LIGHT badge, so dropped onto a dark dropdown they'd
## vanish; these helpers composite them onto the card's light-grey backing (and build matching colour
## swatches) so each line reads as a thumbnail. Pulled out of card_editor_controller so any themed
## dropdown can reuse them.
class_name DropdownBadgeFactory


## Background colour of a dropdown badge thumbnail — the same light grey the card detail view paints
## behind its name-line / attack-type glyphs.
const BADGE_THUMB_BG: Color = Color(0.82, 0.82, 0.82, 1.0)


## Composites a badge `glyph` onto a light-grey rounded panel (the card detail badge backing) so the
## dark-ink glyph reads on a dark dropdown. The raw glyphs are black ink on transparency; dropped
## straight onto the dark fill they'd be invisible, so the badge reproduces the card's light-grey
## backing. Returns a square badge texture, or null when `glyph` is null.
static func badge_thumbnail(glyph: Texture2D, bg: Color = BADGE_THUMB_BG) -> Texture2D:
	if glyph == null:
		return null
	var box: int = 64
	var img: Image = Image.create(box, box, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	# Rounded-rect light-grey background (matches the card detail badge; small radius reads as soft corners).
	var radius: float = float(box) * 0.18
	for y: int in box:
		for x: int in box:
			if in_rounded_rect(x, y, box, box, radius):
				img.set_pixel(x, y, bg)
	# Centre the glyph with padding and blend it on (its alpha keeps the dark ink, light-grey shows through).
	var g: Image = glyph.get_image()
	if g != null:
		if g.is_compressed():
			g.decompress()
		if g.get_format() != Image.FORMAT_RGBA8:
			g.convert(Image.FORMAT_RGBA8)
		var inset: int = int(round(float(box) * 0.14))
		var target: int = box - inset * 2
		g.resize(target, target, Image.INTERPOLATE_LANCZOS)
		img.blend_rect(g, Rect2i(0, 0, target, target), Vector2i(inset, inset))
	return ImageTexture.create_from_image(img)


## A rounded-square colour swatch thumbnail for a dropdown item (guild fill / rarity colour), with a
## contrasting ring so even dark colours read on the dark popup. PopupMenu can't tint per-item text,
## so the swatch is how each line carries its guild/rarity colour — on the button face AND in the list.
static func color_swatch(color: Color) -> Texture2D:
	var box: int = 64
	var img: Image = Image.create(box, box, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var radius: float = float(box) * 0.22
	var b: int = 5  # ring thickness
	var border: Color = Color(0.95, 0.95, 0.95, 0.95) if ColorUtil.luminance(color) < 0.5 else Color(0.08, 0.08, 0.08, 0.95)
	for y: int in box:
		for x: int in box:
			if not in_rounded_rect(x, y, box, box, radius):
				continue
			# Inner pixels (the same shape inset by b) get the colour; the b-px ring gets the border.
			if x >= b and y >= b and x < box - b and y < box - b \
					and in_rounded_rect(x - b, y - b, box - 2 * b, box - 2 * b, maxf(1.0, radius - float(b))):
				img.set_pixel(x, y, color)
			else:
				img.set_pixel(x, y, border)
	return ImageTexture.create_from_image(img)


## A procedural "expand to fullscreen" glyph (four corner brackets) so a fullscreen button needs no
## font dingbat (the UI font may not carry one) and no shipped asset. Light strokes on transparency.
static func fullscreen_icon() -> Texture2D:
	var s: int = 64
	var img: Image = Image.create(s, s, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var col: Color = Color(0.92, 0.92, 0.96, 1.0)
	var m: int = 12   # inset from the edge
	var arm: int = 18 # bracket arm length
	var th: int = 6   # stroke thickness
	var rects: Array[Rect2i] = [
		Rect2i(m, m, arm, th), Rect2i(m, m, th, arm),                                   # top-left
		Rect2i(s - m - arm, m, arm, th), Rect2i(s - m - th, m, th, arm),                # top-right
		Rect2i(m, s - m - th, arm, th), Rect2i(m, s - m - arm, th, arm),                # bottom-left
		Rect2i(s - m - arm, s - m - th, arm, th), Rect2i(s - m - th, s - m - arm, th, arm),  # bottom-right
	]
	for r: Rect2i in rects:
		for y: int in range(r.position.y, r.position.y + r.size.y):
			for x: int in range(r.position.x, r.position.x + r.size.x):
				if x >= 0 and y >= 0 and x < s and y < s:
					img.set_pixel(x, y, col)
	return ImageTexture.create_from_image(img)


## True when pixel (x, y) lies inside a w×h rounded rectangle with corner radius `r` — used to mask
## the badge / swatch corners.
static func in_rounded_rect(x: int, y: int, w: int, h: int, r: float) -> bool:
	var fx: float = float(x) + 0.5
	var fy: float = float(y) + 0.5
	var cx: float = clampf(fx, r, float(w) - r)
	var cy: float = clampf(fy, r, float(h) - r)
	return Vector2(fx - cx, fy - cy).length() <= r


## Square crop keeps portrait textures inside the same line-height cap as glyph badges.
static func square_thumbnail(texture: Texture2D) -> Texture2D:
	if texture == null:
		return null
	var dimensions: Vector2 = texture.get_size()
	var side: float = minf(dimensions.x, dimensions.y)
	var thumbnail := AtlasTexture.new()
	thumbnail.atlas = texture
	thumbnail.region = Rect2((dimensions - Vector2.ONE * side) * 0.5, Vector2.ONE * side)
	return thumbnail
