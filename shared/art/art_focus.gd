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

## The identity framing: dead-centre, no zoom. A null ArtFocus means exactly this, so anything
## equal to it is worth storing as "no framing" rather than as data.
const IDENTITY_FOCAL_POINT: Vector2 = Vector2(0.5, 0.5)

## True when `focus` frames the same crop a null ArtFocus does (centred, unzoomed). Callers persist
## framing only when this is false, so an untouched crop never becomes save data.
static func is_identity(focus: ArtFocus) -> bool:
	return focus == null or (focus.focal_point == IDENTITY_FOCAL_POINT and is_equal_approx(focus.zoom, 1.0))


## A detached copy of `focus` — never null, defaulting to the identity crop. Framing UIs stage their
## edits in one of these so dragging a slider can't mutate the card definition (or another
## consumer's) framing behind their back.
static func copy_of(focus: ArtFocus) -> ArtFocus:
	var out: ArtFocus = ArtFocus.new()
	if focus != null:
		out.focal_point = focus.focal_point
		out.zoom = focus.zoom
	return out


## Square (or target_aspect) AtlasTexture sampling `source`, framed by `focus`.
## `focus` may be null -> centered identity crop. target_aspect = w/h (1.0 = square).
static func make_atlas(source: Texture2D, focus: ArtFocus, target_aspect: float = 1.0) -> AtlasTexture:
	var atlas := AtlasTexture.new()
	atlas.atlas = source
	if source == null:
		return atlas
	atlas.region = crop_rect(Vector2(source.get_width(), source.get_height()), focus, target_aspect)
	return atlas


## The source-pixel crop Rect2 that make_atlas samples — the largest target_aspect rectangle that
## fits `source_size`, scaled by `focus.zoom` and centered on `focus.focal_point`. Exposed on its own
## so non-atlas consumers (e.g. clipping art into a circle via draw_colored_polygon UVs) can frame
## identically to the profile picture. `focus` may be null -> centered identity crop.
static func crop_rect(source_size: Vector2, focus: ArtFocus, target_aspect: float = 1.0) -> Rect2:
	var sw := source_size.x
	var sh := source_size.y
	if sw <= 0.0 or sh <= 0.0:
		return Rect2()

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
	return Rect2(px, py, region_w, region_h)
