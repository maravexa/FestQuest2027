## Player controller for the FF27 3D overworld.
## Third-person CharacterBody3D with camera-relative WASD movement,
## smooth character rotation, and hybrid camera (free orbit + auto-center).
## Architecture: CharacterBody3D never rotates — only PlayerModel rotates.
## CameraGimbal is a sibling of PlayerModel under the CharacterBody3D.
extends CharacterBody3D

# Movement
const MOVE_SPEED: float = 7.0
const GRAVITY: float = 9.8

# Character rotation
const ROTATION_SPEED: float = 10.0        # lerp factor for character turning

# Camera
const MOUSE_SENSITIVITY: float = 0.002    # radians per pixel
const CAMERA_DISTANCE: float = 8.0        # meters behind player
const CAMERA_HEIGHT: float = 2.0          # meters above player pivot
const CAMERA_PITCH_MIN: float = -70.0     # degrees (looking up limit)
const CAMERA_PITCH_MAX: float = -15.0     # degrees (not quite horizontal)
const CAMERA_AUTO_CENTER_SPEED: float = 2.0   # lerp factor for auto-centering
const MOUSE_ACTIVE_COOLDOWN: float = 0.3  # seconds before auto-center resumes
const CAMERA_START_PITCH: float = -25.0   # degrees, initial camera angle

# Physics
const FLOOR_MAX_ANGLE: float = 50.0       # degrees
const FLOOR_SNAP_LENGTH: float = 0.5

var _input_enabled: bool = true
var _mouse_cooldown: float = 0.0

@onready var player_model: Node3D = $PlayerModel
@onready var camera_gimbal: Node3D = $CameraGimbal
@onready var camera_arm: Node3D = $CameraGimbal/CameraArm
@onready var camera: Camera3D = $CameraGimbal/CameraArm/Camera3D
@onready var interaction_ray: RayCast3D = $InteractionRaycast

func _ready() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

	floor_snap_length = FLOOR_SNAP_LENGTH
	floor_max_angle = deg_to_rad(FLOOR_MAX_ANGLE)
	floor_block_on_wall = false

	# Position camera arm above pivot and camera behind arm
	camera_arm.position = Vector3(0.0, CAMERA_HEIGHT, 0.0)
	camera_arm.rotation.x = deg_to_rad(CAMERA_START_PITCH)
	camera.position = Vector3(0.0, 0.0, CAMERA_DISTANCE)
	camera.fov = 65.0

	# Start camera roughly facing west (toward The Capitol from spawn Cell 6)
	camera_gimbal.rotation.y = PI / 2.0

	_build_humanoid_mesh()

func _build_humanoid_mesh() -> void:
	var skin_mat := StandardMaterial3D.new()
	skin_mat.albedo_color = Color(0.85, 0.75, 0.55)

	var dark_mat := StandardMaterial3D.new()
	dark_mat.albedo_color = Color(0.3, 0.3, 0.3)

	# Body — centered at CharacterBody3D origin (capsule center)
	var body := MeshInstance3D.new()
	body.name = "Body"
	var body_mesh := CapsuleMesh.new()
	body_mesh.radius = 0.25
	body_mesh.height = 1.2
	body.mesh = body_mesh
	body.material_override = skin_mat
	player_model.add_child(body)

	# Head — sphere above body
	var head := MeshInstance3D.new()
	head.name = "Head"
	var head_mesh := SphereMesh.new()
	head_mesh.radius = 0.2
	head_mesh.height = 0.4
	head.mesh = head_mesh
	head.material_override = skin_mat
	head.position = Vector3(0.0, 0.8, 0.0)
	player_model.add_child(head)

	# Nose indicator — small box on front of head, points in local -Z (forward)
	var nose := MeshInstance3D.new()
	nose.name = "NoseIndicator"
	var nose_mesh := BoxMesh.new()
	nose_mesh.size = Vector3(0.08, 0.08, 0.15)
	nose.mesh = nose_mesh
	nose.material_override = dark_mat
	nose.position = Vector3(0.0, 0.8, -0.25)
	player_model.add_child(nose)

	# Shared arm mesh
	var arm_mesh := CapsuleMesh.new()
	arm_mesh.radius = 0.08
	arm_mesh.height = 0.55

	# Left arm
	var left_arm := MeshInstance3D.new()
	left_arm.name = "LeftArm"
	left_arm.mesh = arm_mesh
	left_arm.material_override = skin_mat
	left_arm.position = Vector3(-0.35, 0.1, 0.0)
	left_arm.rotation_degrees = Vector3(0.0, 0.0, 20.0)
	player_model.add_child(left_arm)

	# Right arm
	var right_arm := MeshInstance3D.new()
	right_arm.name = "RightArm"
	right_arm.mesh = arm_mesh
	right_arm.material_override = skin_mat
	right_arm.position = Vector3(0.35, 0.1, 0.0)
	right_arm.rotation_degrees = Vector3(0.0, 0.0, -20.0)
	player_model.add_child(right_arm)

func _unhandled_input(event: InputEvent) -> void:
	if not _input_enabled:
		return

	if event is InputEventMouseMotion and event.relative.length() > 2.0:
		# Yaw: rotate gimbal left/right
		camera_gimbal.rotation.y -= event.relative.x * MOUSE_SENSITIVITY
		# Pitch: rotate arm up/down, clamped to prevent flipping or clipping terrain
		camera_arm.rotation.x -= event.relative.y * MOUSE_SENSITIVITY
		camera_arm.rotation.x = clampf(
			camera_arm.rotation.x,
			deg_to_rad(CAMERA_PITCH_MIN),
			deg_to_rad(CAMERA_PITCH_MAX)
		)
		_mouse_cooldown = MOUSE_ACTIVE_COOLDOWN

	if event.is_action_pressed("ui_cancel"):
		if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		else:
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

func _physics_process(delta: float) -> void:
	if not _input_enabled:
		return

	if _mouse_cooldown > 0.0:
		_mouse_cooldown -= delta

	# Gravity
	if not is_on_floor():
		velocity.y -= GRAVITY * delta

	# Read WASD — also check ui_* for arrow key support
	var input_dir := Vector2.ZERO
	if Input.is_action_pressed("move_forward") or Input.is_key_pressed(KEY_W) or Input.is_action_pressed("ui_up"):
		input_dir.y -= 1.0
	if Input.is_action_pressed("move_backward") or Input.is_key_pressed(KEY_S) or Input.is_action_pressed("ui_down"):
		input_dir.y += 1.0
	if Input.is_action_pressed("move_left") or Input.is_key_pressed(KEY_A) or Input.is_action_pressed("ui_left"):
		input_dir.x -= 1.0
	if Input.is_action_pressed("move_right") or Input.is_key_pressed(KEY_D) or Input.is_action_pressed("ui_right"):
		input_dir.x += 1.0
	input_dir = input_dir.normalized()

	if input_dir.length_squared() > 0.01:
		# Camera-relative horizontal directions (Y-flattened)
		var cam_forward := -camera_gimbal.global_basis.z
		cam_forward.y = 0.0
		if cam_forward.length_squared() > 0.001:
			cam_forward = cam_forward.normalized()

		var cam_right := camera_gimbal.global_basis.x
		cam_right.y = 0.0
		if cam_right.length_squared() > 0.001:
			cam_right = cam_right.normalized()

		# input_dir.y = -1 for W (forward), +1 for S (backward)
		var move_dir := cam_forward * (-input_dir.y) + cam_right * input_dir.x
		if move_dir.length_squared() > 0.001:
			move_dir = move_dir.normalized()

		velocity.x = move_dir.x * MOVE_SPEED
		velocity.z = move_dir.z * MOVE_SPEED

		# Rotate PlayerModel to face movement direction (CharacterBody3D itself never rotates)
		var target_angle := atan2(move_dir.x, move_dir.z)
		player_model.rotation.y = lerp_angle(
			player_model.rotation.y, target_angle, ROTATION_SPEED * delta
		)

		# Auto-center camera behind player when mouse is not recently active
		if _mouse_cooldown <= 0.0:
			var angle_diff = angle_difference(camera_gimbal.rotation.y, player_model.rotation.y)
			if absf(angle_diff) > deg_to_rad(5.0):
				camera_gimbal.rotation.y = lerp_angle(
					camera_gimbal.rotation.y,
					player_model.rotation.y,
					CAMERA_AUTO_CENTER_SPEED * delta
				)
	else:
		velocity.x = 0.0
		velocity.z = 0.0

	move_and_slide()

## Called by OverworldController when CyberGIRL opens or closes.
func set_input_enabled(enabled: bool) -> void:
	_input_enabled = enabled
	if not enabled:
		velocity = Vector3.ZERO
