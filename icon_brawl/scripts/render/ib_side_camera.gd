## IBSideCamera — the fixed side-view camera for an Icon Brawl match (2.5D platform fighter).
##
## Locked to look down -Z at the XY-plane playfield (no rotation, no orbit — a side-scroller camera). It
## auto-frames the live fighters: it keeps every fighter on screen by easing its XY position to their
## centroid and easing its Z distance so the spread between them fits the frame (zooming out as fighters
## separate, in as they close). The frame is clamped to the stage so the view never wanders off the
## blast bounds into empty space.
##
## Pure follow logic (no input). The match controller adds it to the SubViewport and calls track() each
## frame with the current fighter positions + the stage's bounds.
class_name IBSideCamera
extends Camera3D

## Z distance (camera depth) at which a tightly-clustered fight is framed; the camera never comes nearer.
const MIN_DISTANCE: float = 14.0
## Z distance cap so two fighters at opposite blast edges still fit without the camera retreating forever.
const MAX_DISTANCE: float = 34.0
## Extra world padding added around the fighters' bounding box before fitting, so nobody hugs the edge.
const FRAME_PADDING: float = 6.0
## How fast the camera eases toward its target position/distance per second (higher = snappier).
const FOLLOW_LERP: float = 5.0
## Vertical bias: bias the framed center up a little so the floor isn't dead-centre (platformers read
## better with a touch of headroom).
const VERTICAL_BIAS: float = 1.5

## The XY center the camera is currently framing (z is always 0 for the look-at target).
var _focus: Vector2 = Vector2.ZERO
var _distance: float = MIN_DISTANCE
## Cached stage blast bounds so the framed center can be clamped inside the play area.
var _bounds_min: Vector2 = Vector2(-26.0, -16.0)
var _bounds_max: Vector2 = Vector2(26.0, 20.0)


func _ready() -> void:
	projection = Camera3D.PROJECTION_PERSPECTIVE
	fov = 55.0
	# Look straight down -Z at the XY plane; never rotated again.
	rotation = Vector3.ZERO
	_apply_transform()


## Set the stage blast bounds once (so framing can be clamped inside the play area).
func set_bounds(bmin: Vector2, bmax: Vector2) -> void:
	_bounds_min = bmin
	_bounds_max = bmax


## Frame the camera on the supplied fighter XY positions this frame. `positions` is an Array of Vector2
## (each fighter's body on the XY plane). Empty → hold the current frame. Eased toward the target so the
## camera glides rather than snaps.
func track(positions: Array, delta: float) -> void:
	if positions.is_empty():
		return
	var lo := Vector2(INF, INF)
	var hi := Vector2(-INF, -INF)
	for p: Variant in positions:
		var v: Vector2 = p
		lo.x = minf(lo.x, v.x)
		lo.y = minf(lo.y, v.y)
		hi.x = maxf(hi.x, v.x)
		hi.y = maxf(hi.y, v.y)
	var center: Vector2 = (lo + hi) * 0.5
	center.y += VERTICAL_BIAS
	# Clamp the framed center inside the blast bounds so the camera never drifts into empty space.
	center.x = clampf(center.x, _bounds_min.x, _bounds_max.x)
	center.y = clampf(center.y, _bounds_min.y, _bounds_max.y)

	# Distance needed to fit the (padded) spread: take the larger of the horizontal / vertical extents,
	# divided by the perspective half-angle, so both axes stay on screen.
	var spread: float = maxf((hi.x - lo.x), (hi.y - lo.y) * (16.0 / 9.0)) + FRAME_PADDING * 2.0
	var half_fov: float = deg_to_rad(fov) * 0.5
	var needed: float = (spread * 0.5) / maxf(tan(half_fov), 0.01)
	var target_dist: float = clampf(needed, MIN_DISTANCE, MAX_DISTANCE)

	var t: float = clampf(FOLLOW_LERP * delta, 0.0, 1.0)
	_focus = _focus.lerp(center, t)
	_distance = lerpf(_distance, target_dist, t)
	_apply_transform()


func _apply_transform() -> void:
	# Camera sits on +Z looking toward -Z; XY follows the focus.
	global_position = Vector3(_focus.x, _focus.y, _distance)
	rotation = Vector3.ZERO
