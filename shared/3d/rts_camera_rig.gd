## RTSCameraRig — a self-contained isometric pan/zoom/rotate camera.
##
## Extracted from the RTS-mode logic embedded in FF27's player_controller.gd so any 3D scene
## can get an Age-of-Empires-style overhead camera without dragging in the FF27 player. Add it
## as a Node3D child of your world; it spawns its own Camera3D and orbits a ground focus point.
##
## Drive it either way:
##   * Self-driven pan/rotate via the global Input singleton (WASD + Q/E) in _process — works
##     regardless of event routing, which matters inside a nested SubViewport.
##   * The host calls zoom()/pan()/rotate_yaw()/set_focus() directly (e.g. on scroll events).
class_name RTSCameraRig
extends Node3D

const PITCH_DEG: float = -45.0
const DISTANCE_DEFAULT: float = 28.0
const DISTANCE_MIN: float = 6.0
const DISTANCE_MAX: float = 120.0
const ZOOM_FACTOR: float = 1.15
const PAN_SPEED: float = 24.0          ## world units/sec at distance DISTANCE_DEFAULT
const ROTATE_SPEED_DEG: float = 90.0   ## degrees/sec for Q/E
const EDGE_PAN_MARGIN: float = 8.0     ## px from viewport edge that triggers edge-pan

## When true the rig reads WASD/QE/edge-pan itself each frame.
@export var self_drive: bool = true
## When true the cursor near a viewport edge pans the camera.
@export var edge_pan: bool = false
## When true, holding SHIFT suspends the WASD/Q/E key reads (edge-pan still works). Lets a host bind
## SHIFT+letter HUD hotkeys (Empire Icon's bottom-bar buildings) without the camera also panning/
## rotating on the same keys. Off by default so existing consumers are unaffected.
@export var suspend_keys_on_shift: bool = false

var distance: float = DISTANCE_DEFAULT
var yaw: float = 0.0  ## radians
var focus: Vector3 = Vector3.ZERO

## Optional clamp box for the focus point on the XZ plane (half-extent from origin). <= 0 = no clamp.
var bounds_half: float = 0.0

var _camera: Camera3D = null


func _ready() -> void:
	_camera = Camera3D.new()
	_camera.name = "Camera3D"
	_camera.current = true
	add_child(_camera)
	_apply_transform()


func get_camera() -> Camera3D:
	return _camera


func set_focus(world_pos: Vector3) -> void:
	focus = world_pos
	_clamp_focus()
	_apply_transform()


## Pan the focus on the XZ plane, relative to the current yaw (screen-aligned).
func pan(local_dir: Vector2, delta: float) -> void:
	if local_dir == Vector2.ZERO:
		return
	var speed: float = PAN_SPEED * (distance / DISTANCE_DEFAULT)
	# Rotate the screen-space direction by yaw so "up" is always away from the camera.
	var fwd := Vector3(sin(yaw), 0.0, cos(yaw))
	var right := Vector3(cos(yaw), 0.0, -sin(yaw))
	focus += (right * local_dir.x - fwd * local_dir.y) * speed * delta
	_clamp_focus()
	_apply_transform()


func zoom(steps: int) -> void:
	distance = clampf(distance * pow(ZOOM_FACTOR, float(steps)), DISTANCE_MIN, DISTANCE_MAX)
	_apply_transform()


func rotate_yaw(delta_rad: float) -> void:
	yaw = wrapf(yaw + delta_rad, -PI, PI)
	_apply_transform()


func _process(delta: float) -> void:
	if not self_drive:
		return
	# Holding SHIFT (when opted in) frees WASD/Q/E for the host's HUD hotkeys: the camera ignores those
	# keys while Shift is down so a Shift+key building hotkey doesn't also pan/rotate the view.
	var keys_held: bool = not (suspend_keys_on_shift and Input.is_key_pressed(KEY_SHIFT))
	var move := Vector2.ZERO
	if keys_held:
		if Input.is_key_pressed(KEY_W):
			move.y += 1.0
		if Input.is_key_pressed(KEY_S):
			move.y -= 1.0
		if Input.is_key_pressed(KEY_D):
			move.x += 1.0
		if Input.is_key_pressed(KEY_A):
			move.x -= 1.0
	if edge_pan and _camera != null:
		var vp_size: Vector2 = _camera.get_viewport().get_visible_rect().size
		var m: Vector2 = _camera.get_viewport().get_mouse_position()
		if m.x >= 0.0 and m.x <= vp_size.x and m.y >= 0.0 and m.y <= vp_size.y:
			if m.x < EDGE_PAN_MARGIN: move.x -= 1.0
			elif m.x > vp_size.x - EDGE_PAN_MARGIN: move.x += 1.0
			if m.y < EDGE_PAN_MARGIN: move.y += 1.0
			elif m.y > vp_size.y - EDGE_PAN_MARGIN: move.y -= 1.0
	if move != Vector2.ZERO:
		pan(move.normalized(), delta)
	if keys_held and Input.is_key_pressed(KEY_Q):
		rotate_yaw(deg_to_rad(ROTATE_SPEED_DEG) * delta)
	if keys_held and Input.is_key_pressed(KEY_E):
		rotate_yaw(-deg_to_rad(ROTATE_SPEED_DEG) * delta)


func _clamp_focus() -> void:
	if bounds_half > 0.0:
		focus.x = clampf(focus.x, -bounds_half, bounds_half)
		focus.z = clampf(focus.z, -bounds_half, bounds_half)


func _apply_transform() -> void:
	if _camera == null:
		return
	var pitch := deg_to_rad(PITCH_DEG)
	var horizontal: float = distance * cos(pitch)  # cos(-45) is positive
	var vertical: float = distance * -sin(pitch)    # -sin(-45) is positive → camera above
	var offset := Vector3(sin(yaw) * horizontal, vertical, cos(yaw) * horizontal)
	_camera.position = focus + offset
	_camera.look_at(focus, Vector3.UP)
