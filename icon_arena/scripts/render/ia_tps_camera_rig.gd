## IATPSCameraRig — an over-the-shoulder third-person camera for the Icon Arena shooter.
##
## RTSCameraRig is overhead-only (orbits a ground focus), so the shooter needs its own rig. This one
## follows a target pawn from behind/above its shoulder: mouse-look drives a yaw (the pawn turns to
## match) and a clamped pitch; a SpringArm3D pushes the camera back in toward the target when the boom
## would clip world geometry. set_zoom_fov() narrows the FOV for aim-down-sights (0 restores the hip FOV).
##
## Add it as a Node3D child of the world (the SubViewport's 3D tree). Each frame the owner calls
## follow(target_pos) with the pawn's head position; mouse motion is fed via add_look().
class_name IATPSCameraRig
extends Node3D

## Default (hip) field of view in degrees, restored when zoom is cleared.
const HIP_FOV: float = 75.0
## Mouse-look sensitivity (radians per pixel of relative motion).
const LOOK_SENSITIVITY: float = 0.0035
## Pitch clamp (radians) so the camera can't flip over the top / under the floor.
const PITCH_MIN: float = -1.2
const PITCH_MAX: float = 1.0
## Boom length (camera distance behind the shoulder) and shoulder offsets.
const BOOM_LENGTH: float = 4.5
const SHOULDER_OFFSET: Vector3 = Vector3(0.6, 1.6, 0.0)
## How quickly the rig eases to the target position each frame (1 = instant).
const FOLLOW_LERP: float = 18.0

var _yaw: float = 0.0
var _pitch: float = -0.2

var _spring: SpringArm3D = null
var _camera: Camera3D = null
## FOV currently applied (HIP_FOV when not zoomed).
var _current_fov: float = HIP_FOV


func _ready() -> void:
	_spring = SpringArm3D.new()
	_spring.name = "SpringArm3D"
	_spring.spring_length = BOOM_LENGTH
	# Cast a small sphere so the boom pulls in when it would clip cover; the shape margin keeps the
	# camera off the surface.
	_spring.margin = 0.3
	add_child(_spring)

	_camera = Camera3D.new()
	_camera.name = "Camera3D"
	_camera.current = true
	_camera.fov = _current_fov
	# SpringArm3D pushes the camera to its local -Z * spring_length and the camera looks down its own
	# -Z. We orient the spring so -Z points BEHIND the pawn (see follow()), then yaw the camera 180°
	# about Y so it looks back FORWARD (down the pawn's facing) instead of away from it — an
	# over-the-shoulder view that still gets the spring's clip-pullback.
	_camera.rotation = Vector3(0.0, PI, 0.0)
	_spring.add_child(_camera)


## The active Camera3D (or null before _ready).
func get_camera() -> Camera3D:
	return _camera


## Current yaw (radians) — the pawn reads this to face where the camera looks.
func get_yaw() -> float:
	return _yaw


## Feed relative mouse motion (pixels) to rotate the camera: x → yaw, y → pitch (clamped).
func add_look(relative: Vector2) -> void:
	_yaw -= relative.x * LOOK_SENSITIVITY
	_pitch = clampf(_pitch - relative.y * LOOK_SENSITIVITY, PITCH_MIN, PITCH_MAX)


## Place the rig at `target_pos` (the pawn's head) and orient it to the current yaw/pitch, easing the
## position so the follow is smooth. The shoulder offset is applied in the rig's yaw frame so the
## camera sits over the pawn's shoulder rather than dead-centre.
func follow(target_pos: Vector3, delta: float) -> void:
	var basis := Basis(Vector3.UP, _yaw)
	var desired: Vector3 = target_pos + basis * SHOULDER_OFFSET
	var t: float = clampf(FOLLOW_LERP * delta, 0.0, 1.0)
	global_position = global_position.lerp(desired, t)
	# The pawn faces -Z at _yaw, so "behind the pawn" is the +Z side. Yaw the boom by _yaw + PI so the
	# spring casts (its local -Z) toward that +Z side — placing the camera behind the pawn. The camera's
	# own +PI yaw (see _ready) then makes it look forward again. Pitch tilts the boom up/down.
	rotation = Vector3.ZERO
	if _spring != null:
		_spring.rotation = Vector3(_pitch, _yaw + PI, 0.0)


## Set the aim-down-sights FOV (degrees). 0 (or negative) restores the hip FOV.
func set_zoom_fov(deg: float) -> void:
	_current_fov = deg if deg > 0.0 else HIP_FOV
	if _camera != null:
		_camera.fov = _current_fov


## True while zoomed (a non-hip FOV is applied).
func is_zoomed() -> bool:
	return not is_equal_approx(_current_fov, HIP_FOV)
