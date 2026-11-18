## IATPSCameraRig — a switchable third-/first-person camera for the Icon Arena shooter.
##
## RTSCameraRig is overhead-only (orbits a ground focus), so the shooter needs its own rig. This one
## follows a target pawn by its FEET position (the owner passes pawn.global_position): mouse-look drives
## a yaw (the pawn turns to match) and a clamped pitch, and the rig adds the eye/shoulder framing itself
## so the height is owned in one place.
##   - THIRD_PERSON: a SpringArm3D holds the camera over/behind the shoulder (an over-the-shoulder view)
##     and pulls in when the boom would clip world geometry. The pivot sits at the upper body, NOT above
##     the head, so the operative is framed in the lower-centre of the screen.
##   - FIRST_PERSON: the boom collapses to zero and the pivot moves to the eyes, nudged forward so the
##     camera clears the operative's own head. The model stays VISIBLE (the controller no longer hides
##     it), so looking down shows the player's own body.
## The two are swapped via set_view_mode(), wired to the pause-menu Perspective toggle. set_zoom_fov()
## narrows the FOV for aim-down-sights (0 restores the hip FOV).
##
## Add it as a Node3D child of the world (the SubViewport's 3D tree). Each frame the owner calls
## follow(feet_pos) with the pawn's FEET position; mouse motion is fed via add_look(). get_yaw() drives
## the pawn's facing; get_aim_point() resolves the world point under the crosshair so shots converge on
## it from the muzzle in BOTH views (the third-person parallax fix).
class_name IATPSCameraRig
extends Node3D

## Third-person (over-the-shoulder) vs first-person (camera at the eyes).
enum ViewMode { THIRD_PERSON, FIRST_PERSON }

## Default (hip) field of view in degrees, restored when zoom is cleared.
const HIP_FOV: float = 75.0
## Mouse-look sensitivity (radians per pixel of relative motion).
const LOOK_SENSITIVITY: float = 0.0035
## Pitch clamp (radians) so the camera can't flip over the top / under the floor. The downward clamp is
## generous so first-person can tilt down far enough to look at the operative's own feet.
const PITCH_MIN: float = -1.3
const PITCH_MAX: float = 1.35
## Boom length (camera distance behind the shoulder) for the third-person view.
const BOOM_LENGTH: float = 4.2
## Third-person pivot: upper-body height + a sideways shoulder offset (applied in the yaw frame). The
## pivot is deliberately BELOW head height so the boom frames the whole operative in the lower screen.
const TPS_PIVOT_HEIGHT: float = 1.45
const TPS_SHOULDER_SIDE: float = 0.55
## First-person pivot: eye height + a forward nudge so the camera sits just ahead of the face (clears
## the head mesh — and the primitive-fallback capsule — so looking forward isn't looking inside it).
const FPS_EYE_HEIGHT: float = 1.6
const FPS_EYE_FORWARD: float = 0.42
## At hip FOV, expose the posed spell hands while keeping the camera clear of the head.
const FPS_SPELL_EYE_FORWARD: float = 0.18
## How quickly the rig eases to the target position each frame (1 = instant).
const FOLLOW_LERP: float = 18.0

var spell_hands_framing := false

var _yaw: float = 0.0
## Start looking very slightly DOWN so the third-person framing centres the operative (mouse-down
## increases pitch → looks further down; see add_look()).
var _pitch: float = 0.12

var _view_mode: ViewMode = ViewMode.THIRD_PERSON
## Live boom length (zeroed in first-person; BOOM_LENGTH in third-person).
var _boom: float = BOOM_LENGTH

var _spring: SpringArm3D = null
var _camera: Camera3D = null
## FOV currently applied (HIP_FOV when not zoomed).
var _current_fov: float = HIP_FOV


func _ready() -> void:
	_spring = SpringArm3D.new()
	_spring.name = "SpringArm3D"
	_spring.spring_length = _boom
	# Cast a small sphere so the boom pulls in when it would clip cover; the shape margin keeps the
	# camera off the surface.
	_spring.margin = 0.3
	add_child(_spring)

	_camera = Camera3D.new()
	_camera.name = "Camera3D"
	_camera.current = true
	_camera.fov = _current_fov
	# A near plane close enough that the operative's own body (first-person) doesn't clip away.
	_camera.near = 0.05
	# SpringArm3D extends along local +Z, behind a camera looking down -Z.
	# Keep the camera aligned to the arm; rotating both by PI places it in front
	# of the operative even though the resulting look direction appears correct.
	_camera.rotation = Vector3.ZERO
	_spring.add_child(_camera)


## The active Camera3D (or null before _ready).
func get_camera() -> Camera3D:
	return _camera


## The camera's world position (falls back to the rig origin before _ready).
func get_camera_position() -> Vector3:
	return _camera.global_position if _camera != null else global_position


## Stop the spring-arm from colliding with the operative's own collider, so the boom never collapses
## onto the player (which would leave the camera inside the body and show no character). Call once after
## the rig is in the tree, passing the player's CharacterBody3D.
func exclude_body(body: CollisionObject3D) -> void:
	if _spring != null and body != null:
		_spring.add_excluded_object(body.get_rid())


## Current yaw (radians) — the pawn reads this to face where the camera looks.
func get_yaw() -> float:
	return _yaw


## The world-space direction the camera looks (yaw + pitch). Shots ultimately trace toward get_aim_point
## (so they converge on the crosshair), but the dummies and the aim-point raycast use this forward.
func get_aim_direction() -> Vector3:
	if _camera != null:
		return -_camera.global_transform.basis.z
	return Vector3.FORWARD


## The world point under the crosshair: raycast from the CAMERA along its forward up to `max_dist` and
## return the first hit, or the far endpoint when the shot meets nothing. The muzzle then aims at this
## point so a third-person shot (muzzle offset from the camera) still lands where the crosshair sits,
## instead of flying parallel to the camera and missing. `exclude` skips the shooter's own body.
func get_aim_point(space: PhysicsDirectSpaceState3D, max_dist: float, exclude: Array) -> Vector3:
	var origin: Vector3 = get_camera_position()
	var dir: Vector3 = get_aim_direction()
	var endpoint: Vector3 = origin + dir * max_dist
	if space == null:
		return endpoint
	var q := PhysicsRayQueryParameters3D.create(origin, endpoint)
	q.collide_with_areas = false
	q.exclude = exclude
	var hit: Dictionary = space.intersect_ray(q)
	return hit.get("position", endpoint) if not hit.is_empty() else endpoint


## Feed relative mouse motion (pixels) to rotate the camera: x → yaw, y → pitch (clamped). The pitch
## uses +relative.y so moving the mouse UP looks UP (Godot's relative.y is positive when the mouse
## moves down); the earlier rig had this inverted.
func add_look(relative: Vector2) -> void:
	_yaw -= relative.x * LOOK_SENSITIVITY
	_pitch = clampf(_pitch + relative.y * LOOK_SENSITIVITY, PITCH_MIN, PITCH_MAX)


## Place the rig at the look pivot (derived from the pawn's FEET position `feet_pos`) and orient it to
## the current yaw/pitch, easing the position so the follow is smooth. The pivot offset is applied in the
## rig's yaw frame so the shoulder sits to the side (third-person) / the eyes sit forward (first-person).
func follow(feet_pos: Vector3, delta: float) -> void:
	var basis := Basis(Vector3.UP, _yaw)
	var desired: Vector3 = feet_pos + basis * _pivot_offset()
	var t: float = 1.0 - exp(-FOLLOW_LERP * maxf(delta,0.0))
	global_position = global_position.lerp(desired, t)
	# Positive look pitch means looking down: raise the boom behind the shoulder.
	rotation = Vector3.ZERO
	if _spring != null:
		_spring.rotation = Vector3(-_pitch, _yaw, 0.0)


## The pivot offset (in the yaw frame) for the active view: over-the-shoulder upper body in third-person,
## eyes-nudged-forward in first-person. A negative Z is "forward" (the pawn faces -Z at yaw 0).
func _pivot_offset() -> Vector3:
	if _view_mode == ViewMode.FIRST_PERSON:
		var eye_forward := FPS_SPELL_EYE_FORWARD if spell_hands_framing else FPS_EYE_FORWARD
		return Vector3(0.0, FPS_EYE_HEIGHT, -eye_forward)
	return Vector3(TPS_SHOULDER_SIDE, TPS_PIVOT_HEIGHT, 0.0)


## Switch between third- and first-person framing. In first-person the boom collapses (the pivot moves
## to the eyes via _pivot_offset); the look math (yaw/pitch) is identical, so aiming is unchanged.
func set_view_mode(mode: ViewMode) -> void:
	_view_mode = mode
	_boom = 0.0 if mode == ViewMode.FIRST_PERSON else BOOM_LENGTH
	if _spring != null:
		_spring.spring_length = _boom


func get_view_mode() -> ViewMode:
	return _view_mode


## Set the aim-down-sights FOV (degrees). 0 (or negative) restores the hip FOV.
func set_zoom_fov(deg: float) -> void:
	_current_fov = deg if deg > 0.0 else HIP_FOV
	if _camera != null:
		_camera.fov = _current_fov


## True while zoomed (a non-hip FOV is applied).
func is_zoomed() -> bool:
	return not is_equal_approx(_current_fov, HIP_FOV)


## A respawn can cross the whole coliseum; reset follow instead of sweeping through cover.
func reset_to(feet: Vector3, yaw: float) -> void:
	_yaw = yaw
	follow(feet,1.0)
	global_position = feet + Basis(Vector3.UP,_yaw) * _pivot_offset()
