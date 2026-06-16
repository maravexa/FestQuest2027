## TDCreepPortrait — draws a creep/tower's card art framed by its authored ArtFocus.
##
## IconsTD renders creeps and towers as their card's portrait: the card art cropped to the card's
## focal point + zoom (EXACTLY like the profile picture). Creeps clip that square focal crop into a
## circle (draw_into); towers fill a square with it (draw_square_into). Both reuse ArtFocus.crop_rect
## so the creep, the tower, the palette button, and the profile picture all frame identically.
##
## Pure renderer (static draw calls); the caller owns the texture lookup, tint, and fallback.
class_name TDCreepPortrait

## Draws `tex` into `canvas` as a circle of `radius` at `center`, sampling the square focal crop that
## `focus` (nullable) defines. `tint` modulates the art (white = untinted). Returns false when there
## is nothing to draw so the caller can render a coloured fallback disc instead.
static func draw_into(canvas: CanvasItem, tex: Texture2D, focus: ArtFocus, center: Vector2, radius: float, tint: Color, segments: int = 24) -> bool:
	if canvas == null or tex == null:
		return false
	var sw: float = float(tex.get_width())
	var sh: float = float(tex.get_height())
	if sw <= 0.0 or sh <= 0.0:
		return false
	# Square focal-crop region in SOURCE pixels — the same Rect2 ArtFocus would atlas for a 1:1 thumb.
	var region: Rect2 = ArtFocus.crop_rect(Vector2(sw, sh), focus, 1.0)
	# A circular polygon whose UVs sample that square region of the source texture.
	var pts: PackedVector2Array = PackedVector2Array()
	var uvs: PackedVector2Array = PackedVector2Array()
	for i: int in range(segments):
		var ang: float = TAU * float(i) / float(segments)
		var dir: Vector2 = Vector2(cos(ang), sin(ang))
		pts.append(center + dir * radius)
		var crel: Vector2 = Vector2(0.5, 0.5) + dir * 0.5  # crop-relative 0..1
		uvs.append(Vector2(
			(region.position.x + crel.x * region.size.x) / sw,
			(region.position.y + crel.y * region.size.y) / sh))
	canvas.draw_colored_polygon(pts, tint, uvs, tex)
	return true


## Draws `tex` into `canvas` as the square focal crop filling `rect`, the same framing the profile
## picture and the palette button use (via ArtFocus.crop_rect). `tint` modulates the art
## (white = untinted). Returns false when there is nothing to draw so the caller can render a
## coloured fallback square instead. Used by the towers (creeps use the circular draw_into above).
static func draw_square_into(canvas: CanvasItem, tex: Texture2D, focus: ArtFocus, rect: Rect2, tint: Color) -> bool:
	if canvas == null or tex == null:
		return false
	var sw: float = float(tex.get_width())
	var sh: float = float(tex.get_height())
	if sw <= 0.0 or sh <= 0.0:
		return false
	var region: Rect2 = ArtFocus.crop_rect(Vector2(sw, sh), focus, 1.0)
	canvas.draw_texture_rect_region(tex, rect, region, tint)
	return true
