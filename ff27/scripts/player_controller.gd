## Player controller for the FF27 3D overworld.
## Third-person CharacterBody3D with WASD movement and mouse look.
extends CharacterBody3D

@export var move_speed: float = 5.0
@export var mouse_sensitivity: float = 0.003
@export var camera_distance: float = 5.0
@export var camera_height: float = 2.5

var _camera_rotation: Vector2 = Vector2.ZERO  # x = yaw, y = pitch
var _input_enabled: bool = true

@onready var camera_pivot: Node3D = $CameraPivot
@onready var camera: Camera3D = $CameraPivot/Camera3D
@onready var interaction_ray: RayCast3D = $InteractionRaycast

func _ready() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	# Snap to sloped terrain when walking downhill so the player doesn't float.
	floor_snap_length = 0.5
	floor_max_angle = deg_to_rad(50.0)  # allow walking up steeper slopes than default 45°

	camera.position = Vector3(0, camera_height, camera_distance)
	camera.look_at(global_position + Vector3.UP * 1.0)

	_setup_direction_indicator()

func _setup_direction_indicator() -> void:
	var indicator := MeshInstance3D.new()
	indicator.name = "DirectionIndicator"

	# Use a prism/cone pointing forward (-Z)
	var cone := PrismMesh.new()
	cone.size = Vector3(0.3, 0.15, 0.5)  # narrow, flat, extending forward
	indicator.mesh = cone

	# Bright colored material so it's easy to see
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0, 0.9, 0.6)  # cyan-green matching CyberGIRL theme
	mat.emission_enabled = true
	mat.emission = Color(0, 0.6, 0.4)
	mat.emission_energy_multiplier = 1.0
	indicator.material_override = mat

	# Position in front of and below the capsule
	indicator.position = Vector3(0, -0.5, -0.5)  # forward (-Z) and below center
	indicator.rotation_degrees = Vector3(90, 0, 0)  # rotate cone to point forward

	add_child(indicator)

func _unhandled_input(event: InputEvent) -> void:
	if not _input_enabled:
		return

	if event is InputEventMouseMotion:
		_camera_rotation.x -= event.relative.x * mouse_sensitivity
		_camera_rotation.y -= event.relative.y * mouse_sensitivity
		_camera_rotation.y = clampf(_camera_rotation.y, -1.2, 0.5)

		camera_pivot.rotation = Vector3(_camera_rotation.y, _camera_rotation.x, 0)

	if event.is_action_pressed("ui_cancel"):
		if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		else:
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

func _physics_process(delta: float) -> void:
	if not _input_enabled:
		return

	if not is_on_floor():
		velocity.y -= 9.8 * delta

	var input_dir := Vector2.ZERO
	if Input.is_action_pressed("ui_up") or Input.is_key_pressed(KEY_W):
		input_dir.y -= 1
	if Input.is_action_pressed("ui_down") or Input.is_key_pressed(KEY_S):
		input_dir.y += 1
	if Input.is_action_pressed("ui_left") or Input.is_key_pressed(KEY_A):
		input_dir.x -= 1
	if Input.is_action_pressed("ui_right") or Input.is_key_pressed(KEY_D):
		input_dir.x += 1

	input_dir = input_dir.normalized()

	var camera_basis := Basis(Vector3.UP, _camera_rotation.x)
	var move_dir := camera_basis * Vector3(input_dir.x, 0, input_dir.y)

	velocity.x = move_dir.x * move_speed
	velocity.z = move_dir.z * move_speed

	move_and_slide()

	if move_dir.length() > 0.1:
		var target_rotation := atan2(move_dir.x, move_dir.z)
		rotation.y = lerp_angle(rotation.y, target_rotation, 10 * delta)

func set_input_enabled(enabled: bool) -> void:
	_input_enabled = enabled
	if not enabled:
		velocity = Vector3.ZERO
