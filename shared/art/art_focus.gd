## ArtFocus — authored per-card crop model (focal point + zoom).
##
## Lives on CardDefinition as optional, nullable card/asset data; persists to
## .tres and to mod cards.json. It is NOT save data — SaveManager never touches it.
##
## A null ArtFocus == identity == today's centered square crop, so cards without
## authored framing render byte-identical to pre-feature output.
class_name ArtFocus
extends Resource

## Normalized 0..1 position of the subject in the SOURCE image.
@export var focal_point: Vector2 = Vector2(0.5, 0.5)
## 1.0 = largest square that fits the source; >1.0 zooms in.
@export var zoom: float = 1.0

## Square (or target_aspect) AtlasTexture sampling `source`, framed by `focus`.
## `focus` may be null -> centered identity crop. target_aspect = w/h (1.0 = square).
static func make_atlas(source: Texture2D, focus: ArtFocus, target_aspect: float = 1.0) -> AtlasTexture:
	var atlas := AtlasTexture.new()
	atlas.atlas = source
	if source == null:
		return atlas

	var sw := float(source.get_width())
	var sh := float(source.get_height())

	var fp := Vector2(0.5, 0.5)
	var z := 1.0
	if focus != null:
		fp = focus.focal_point
		z = maxf(focus.zoom, 0.01)

	var region_h: float = minf(sh, sw / target_aspect) / z
	var region_w: float = region_h * target_aspect
	region_w = minf(region_w, sw)
	region_h = minf(region_h, sh)

	var cx := fp.x * sw
	var cy := fp.y * sh
	var px := clampf(cx - region_w * 0.5, 0.0, sw - region_w)
	var py := clampf(cy - region_h * 0.5, 0.0, sh - region_h)

	atlas.region = Rect2(px, py, region_w, region_h)
	return atlas
