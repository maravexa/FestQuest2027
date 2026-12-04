## Small arcade driving controller. Keep physical motion separate from chassis lean and cameras.
extends CharacterBody3D

var world_map: Node3D
var motorcycle: bool = false
var driver: CharacterBody3D
var _forward_speed: float = 0.0
var _motion := Vector3.ZERO
var _chassis: Node3D
var _camera: Camera3D
var _camera_arm: SpringArm3D
var _cockpit_camera: Camera3D
var _cockpit_eye: Marker3D
var _cockpit_preferred: bool = false
var _sedan_asset_loaded: bool = false
var _camera_zoom_target: float
var _headlight: SpotLight3D
var _actual_speed: float = 0.0

const DRIVE_CAMERA_FOV := 70.0
const DRIVE_CAMERA_MIN := 3.4
const DRIVE_CAMERA_MAX := 34.0
const COCKPIT_FOV := 57.0
const COCKPIT_NEAR := 0.045
# Optional normalized visual asset; not a physics dependency. +Y up, -Z forward,
# wheel contact at y≈-0.18, and a child Marker3D named CockpitEye.
const SEDAN_VISUAL_PATH := "res://ff27/assets/vehicles/rochester_sedan/rochester_sedan.tscn"
const ROAD_SNAP_LENGTH := 0.85
# This is the B-key Build Mode, not a permanent unlock or a normal-play vehicle capability.
const DEV_SPRINT_MULTIPLIER := 1.55
const DEV_FLIGHT_LIFT_SPEED := 13.0
const DEV_FLIGHT_VERTICAL_ACCEL := 32.0
const DEV_FLIGHT_GROUND_CLEARANCE := 118.0
const DEV_FLIGHT_WORLD_CEILING := 365.0
const DEV_LANDING_MAX_SPEED := 21.0

var _player_cam: Camera3D
var _build_controller: BuildModeController
var _dev_flying := false
var _dev_landing := false
var _dev_lift_armed := false
var _player_input_processing: bool
var _player_unhandled_processing: bool
var _player_layer: int
var _player_mask: int
var _suspended_input: bool = false

var top_speed: float:
	get:
		return 62.0 if motorcycle else 54.0


func _ready() -> void:
	floor_snap_length = ROAD_SNAP_LENGTH
	floor_max_angle = deg_to_rad(46.0)
	floor_constant_speed = true
	collision_layer = 1
	collision_mask = 1
	var collider := CollisionShape3D.new()
	var hull := CapsuleShape3D.new()
	hull.radius = 0.31 if motorcycle else 0.56
	hull.height = 1.90 if motorcycle else 3.85
	collider.shape = hull
	# Lay the rounded collision hull along local Z so near-flat deck joins do not
	# catch a square front face. This is a simplified arcade, not wheel-contact physics.
	collider.rotation.x = PI / 2.0
	collider.position.y = hull.radius - 0.18
	add_child(collider)
	_chassis = Node3D.new()
	add_child(_chassis)
	_make_chassis()
	_setup_drive_camera()
	_setup_headlight()
	set_process_unhandled_input(false)
	set_physics_process(false)


func _setup_drive_camera() -> void:
	_camera_arm = SpringArm3D.new()
	_camera_arm.name = "DriveCameraArm"
	_camera_arm.position = Vector3(0,1.50 if motorcycle else 1.70,0)
	_camera_arm.rotation.x = -0.22
	_camera_arm.collision_mask = PlayerCameraRig.CAMERA_COLLISION_MASK
	_camera_arm.margin = PlayerCameraRig.CAMERA_COLLISION_MARGIN
	var lens := SphereShape3D.new()
	lens.radius = 0.25
	_camera_arm.shape = lens
	_camera_zoom_target = 6.1 if motorcycle else 7.2
	_camera_arm.spring_length = _camera_zoom_target
	_camera_arm.add_excluded_object(get_rid())
	add_child(_camera_arm)
	_camera = Camera3D.new()
	_camera.name = "DriveCamera"
	_camera.far = 4600.0
	_camera.fov = DRIVE_CAMERA_FOV
	_camera_arm.add_child(_camera)
	if _cockpit_eye == null:
		return
	_cockpit_camera = Camera3D.new()
	_cockpit_camera.name = "CockpitCamera"
	_cockpit_camera.fov = COCKPIT_FOV
	_cockpit_camera.near = COCKPIT_NEAR
	_cockpit_camera.far = _camera.far
	# Use the visual marker's seat location without inheriting asset scale
	# or the chassis' exaggerated cornering lean.
	var eye := global_transform.affine_inverse()*_cockpit_eye.global_transform
	_cockpit_camera.transform = Transform3D(eye.basis.orthonormalized(),eye.origin)
	add_child(_cockpit_camera)


func has_cockpit_view() -> bool:
	return is_instance_valid(_cockpit_camera)


func is_cockpit_view() -> bool:
	return is_instance_valid(driver) and has_cockpit_view() and _cockpit_camera.current


func _apply_seated_camera() -> void:
	if _cockpit_preferred and is_instance_valid(_cockpit_camera):
		_cockpit_camera.make_current()
	else:
		_camera.make_current()


func _setup_headlight() -> void:
	_headlight = SpotLight3D.new()
	_headlight.name = "RoadHeadlight"
	_headlight.position = Vector3(0.0,0.82,-0.94) if motorcycle else Vector3(0.0,0.85,-2.16)
	_headlight.rotation.x = -0.10
	_headlight.light_color = Color(0.91,0.95,1.0)
	_headlight.light_energy = 6.2
	_headlight.spot_angle = 28.0 if motorcycle else 32.0
	_headlight.spot_range = 72.0
	_headlight.spot_attenuation = 0.72
	_headlight.shadow_enabled = false
	_headlight.hide()
	add_child(_headlight)


func adjust_drive_zoom(direction: int) -> void:
	if is_instance_valid(driver) and not is_cockpit_view():
		_camera_zoom_target = clampf(_camera_zoom_target + direction*PlayerCameraRig.CAMERA_ZOOM_STEP,
			DRIVE_CAMERA_MIN, DRIVE_CAMERA_MAX)


func try_enter(player: CharacterBody3D) -> bool:
	if driver != null or not is_instance_valid(player) or not player.is_input_enabled():
		return false
	if global_position.distance_to(player.global_position) > 4.0:
		return false
	driver = player
	_build_controller = player.get_parent().get_node_or_null("BuildModeController") as BuildModeController
	if _dev_mode_active():
		# Don't let the hidden on-foot body resume a prior flight after dismount.
		player.exit_fly()
	_player_cam = get_viewport().get_camera_3d()
	_player_layer = player.collision_layer
	_player_mask = player.collision_mask
	_player_input_processing = player.is_processing_input()
	_player_unhandled_processing = player.is_processing_unhandled_input()
	player.set_input_enabled(false)
	player.set_process_input(false)
	player.set_process_unhandled_input(false)
	player.collision_layer = 0
	player.collision_mask = 0
	player.hide()
	_apply_seated_camera()
	_headlight.show()
	set_process_unhandled_input(true)
	set_physics_process(true)
	return true


func try_exit() -> bool:
	if driver == null or _dev_flying or _dev_landing or absf(_forward_speed) > 2.5:
		return false
	release_driver(true)
	return true


func release_driver(reseat: bool) -> void:
	if not is_instance_valid(driver):
		driver = null
		_headlight.hide()
		reset_developer_motion()
		set_process_unhandled_input(false)
		set_physics_process(false)
		return
	var p: Vector3 = global_position + global_basis.x * 2.8
	if reseat:
		p.y = maxf(float(world_map.elevation_at(p.x,p.z)), global_position.y) + 1.5
		driver.global_position = p
	driver.collision_layer = _player_layer
	driver.collision_mask = _player_mask
	driver.show()
	driver.set_process_input(_player_input_processing)
	driver.set_process_unhandled_input(_player_unhandled_processing)
	driver.set_input_enabled(true)
	if is_instance_valid(_player_cam):
		_player_cam.make_current()
	driver = null
	_headlight.hide()
	_actual_speed = 0.0
	_camera.fov = DRIVE_CAMERA_FOV
	reset_developer_motion()
	set_process_unhandled_input(false)
	set_physics_process(false)


# Safe reset for vehicle removal / explicit relocation by the map. Toggling B or
# Space during play instead takes the controlled landing path.
func reset_developer_motion() -> void:
	_dev_flying = false
	_dev_landing = false
	_dev_lift_armed = false
	floor_snap_length = ROAD_SNAP_LENGTH
	_actual_speed = 0.0
	_motion = Vector3.ZERO
	_forward_speed = 0.0
	velocity = Vector3.ZERO


func _dev_mode_active() -> bool:
	return is_instance_valid(_build_controller) and _build_controller.active


func _dev_controls_ready() -> bool:
	if not _dev_mode_active() or _suspended_input or get_viewport().gui_get_focus_owner() != null:
		return false
	# Build menus have their own input and text fields. Check the actual
	# panels, not mouse capture, which is not a reliable program state.
	var palette: CanvasLayer = _build_controller._palette_layer
	var map_list: CanvasLayer = _build_controller._maps_layer
	return not (is_instance_valid(palette) and palette.visible) \
		and not (is_instance_valid(map_list) and map_list.visible)


func _unhandled_input(event: InputEvent) -> void:
	if not is_instance_valid(driver):
		return
	if event.is_action_pressed("toggle_camera_mode") and is_instance_valid(_cockpit_camera):
		if not _suspended_input and get_viewport().gui_get_focus_owner() == null \
				and (not _dev_mode_active() or _dev_controls_ready()):
			_cockpit_preferred = not _cockpit_preferred
			_apply_seated_camera()
			get_viewport().set_input_as_handled()
		return
	if not _dev_controls_ready() or not event.is_action_pressed("build_fly_toggle"):
		return
	if _dev_flying:
		_begin_dev_landing()
	else:
		_dev_flying = true
		_dev_landing = false
		# Initiate at the current height. Held lift keys from another context
		# must be released before becoming a flight command.
		_dev_lift_armed = false
		floor_snap_length = 0.0
		velocity.y = 0.0
	get_viewport().set_input_as_handled()


func _begin_dev_landing() -> void:
	_dev_flying = false
	_dev_landing = true
	_dev_lift_armed = false
	floor_snap_length = ROAD_SNAP_LENGTH
	velocity.y = minf(0.0,velocity.y)


func _flight_vertical_velocity(dt: float, controls_ready: bool, boost: bool) -> float:
	var rise := Input.get_action_strength("fly_up")
	var fall := Input.get_action_strength("fly_down")
	if rise <= 0.01 and fall <= 0.01:
		_dev_lift_armed = true
	var lift := rise-fall if controls_ready and _dev_lift_armed else 0.0
	var pace := DEV_FLIGHT_LIFT_SPEED*(DEV_SPRINT_MULTIPLIER if boost else 1.0)
	var new_vertical := move_toward(velocity.y,lift*pace,DEV_FLIGHT_VERTICAL_ACCEL*dt)
	var where := global_position
	var terrain: float = world_map.elevation_at(where.x,where.z)
	var ceiling := minf(DEV_FLIGHT_WORLD_CEILING,terrain+DEV_FLIGHT_GROUND_CLEARANCE)
	var clearance := maxf(0.0,ceiling-where.y)
	if new_vertical > 0.0:
		# Fade out ascent at the ceiling and stop it exactly at the hard cap.
		new_vertical = minf(new_vertical,minf(sqrt(2.0*DEV_FLIGHT_VERTICAL_ACCEL*clearance),clearance/dt))
	return new_vertical


func suspend_player_controls(suspend: bool) -> void:
	_suspended_input = suspend


func speed_kmh() -> int:
	return roundi(absf(_forward_speed) * 3.6)


func road_speed_kmh() -> int:
	return roundi(_actual_speed*3.6)

## Rendered speed is measured planar travel, not throttle or a target speed.
func road_speed_mph() -> int:
	return roundi(_actual_speed*(3600.0/1609.344))


func _physics_process(dt: float) -> void:
	if not is_instance_valid(driver):
		_headlight.hide()
		reset_developer_motion()
		set_process_unhandled_input(false)
		set_physics_process(false)
		return
	var dev_mode := _dev_mode_active()
	var dev_controls := _dev_controls_ready() if dev_mode else false
	if _dev_flying and not dev_mode:
		_begin_dev_landing()
	# Existing movement remaps apply to driving. Opposite input first brakes, then reverses.
	var throttle := 0.0
	var steer := 0.0
	var handbrake := false
	if not _suspended_input and (not dev_mode or dev_controls):
		throttle = Input.get_axis("move_backward", "move_forward")
		steer = Input.get_axis("move_left", "move_right")
		handbrake = not dev_mode and not _dev_landing and Input.is_action_pressed("jump")
	var boost := dev_controls and Input.is_action_pressed("sprint")
	var acceleration := 13.0 if motorcycle else 9.5
	var grip := 7.0 if motorcycle else 5.0
	var forward_cap := top_speed*(DEV_SPRINT_MULTIPLIER if boost else 1.0)
	var target := (forward_cap if throttle >= 0.0 else 10.0) * throttle
	var opposing := signf(target) != signf(_forward_speed) and throttle != 0.0
	var rate := 22.0 if opposing or handbrake else (acceleration if throttle != 0.0 else 2.8)
	if handbrake:
		target *= 0.46
	_forward_speed = move_toward(_forward_speed, target, rate * dt)
	var speed_ratio := clampf(absf(_forward_speed) / top_speed, 0.0, 1.0)
	var turn := (1.83 if motorcycle else 1.30) * lerpf(1.0, 0.30, speed_ratio)
	if handbrake and not motorcycle:
		turn *= 1.4
	var steering_sign := signf(_forward_speed)
	var steering_gain := minf(1.0,absf(_forward_speed)/4.0)
	if _dev_flying:
		# The floating car can pivot in place; grounded steering is unchanged.
		steering_sign = -1.0 if _forward_speed < -0.1 else 1.0
		steering_gain = maxf(0.5,steering_gain)
	rotate_y(-steer * turn * steering_sign * steering_gain * dt)
	var desired := -global_basis.z * _forward_speed
	var friction := 1.55 if handbrake else grip
	_motion = _motion.lerp(desired, 1.0-exp(-friction*dt))
	# Never enter a tile before collision is resident. Normal 3-ring loading makes this an
	# edge/late-stream guard rather than a substitute for a throughput budget.
	var horizon := maxf(dt * 2.0,0.30)
	var next_ready: bool = world_map.ready_for_motion(global_position+_motion*horizon)
	var flight_cell_ready: bool = not (_dev_flying or _dev_landing) or world_map.ready_for_motion(global_position)
	if next_ready and (_dev_flying or _dev_landing or boost):
		next_ready = flight_cell_ready and world_map.ready_for_motion(global_position+_motion*dt) \
			and world_map.ready_for_motion(global_position+_motion*horizon*0.5)
	if not next_ready:
		_motion = Vector3.ZERO
		_forward_speed = 0.0
	velocity.x = _motion.x
	velocity.z = _motion.z
	if not flight_cell_ready:
		# Arrival/streaming seams cannot turn suspended flight into a fall
		# through terrain that has not built its collider yet.
		velocity.y = 0.0
	elif _dev_flying:
		velocity.y = _flight_vertical_velocity(dt,dev_controls,boost)
	else:
		var descent_cap := DEV_LANDING_MAX_SPEED if _dev_landing else 45.0
		velocity.y = maxf(-descent_cap,velocity.y-17.0*dt)
	move_and_slide()
	if is_on_wall() and (_dev_flying or not _cross_road_join(dt)):
		_forward_speed = move_toward(_forward_speed, 0.0, 40.0*dt)
	if _dev_landing and is_on_floor():
		_dev_landing = false
	driver.global_position = global_position + Vector3.UP * 1.65
	var lean := -steer * speed_ratio * (0.68 if motorcycle else 0.10)
	_chassis.rotation.z = lerpf(_chassis.rotation.z, lean, 1.0-exp(-7.0*dt))
	var measured := get_real_velocity()
	_actual_speed = lerpf(_actual_speed,Vector2(measured.x, measured.z).length(),1.0-exp(-7.0*dt))
	var stretch := smoothstep(8.0,37.0,_actual_speed)*6.0
	_camera.fov = lerpf(_camera.fov,DRIVE_CAMERA_FOV+stretch,1.0-exp(-4.0*dt))
	_camera_arm.spring_length = lerpf(_camera_arm.spring_length,_camera_zoom_target,
		1.0-exp(-PlayerCameraRig.CAMERA_ZOOM_SMOOTH*dt))


func _cross_road_join(dt: float) -> bool:
	# Small deck joins can meet at different estimated heights. Allow a bounded curb
	# step only against road collision, with clearance at the raised transform.
	if not is_on_floor() or _motion.length_squared() < 0.01:
		return false
	var road_contact := false
	for i in range(get_slide_collision_count()):
		var contact := get_slide_collision(i)
		var collider := contact.get_collider() as Node
		if collider != null and collider.is_in_group("rochester_road_surface") and contact.get_normal().y < 0.7:
			road_contact = true
			break
	if not road_contact:
		return false
	var lift := Vector3.UP * 0.33
	var step := _motion.limit_length(25.0) * dt
	var raised := global_transform
	raised.origin += lift
	if test_move(global_transform, lift) or test_move(raised, step):
		return false
	global_position += lift + step
	velocity.y = 0.0
	apply_floor_snap()
	return true


func _make_chassis() -> void:
	var paint := Color(0.05,0.56,0.65) if motorcycle else Color(0.55,0.18,0.34)
	var silver := Color(0.28,0.37,0.45)
	var rubber := Color(0.028,0.030,0.034)
	if motorcycle:
		_piece(_chassis, Vector3(0.38,0.35,1.40), Vector3(0,0.22,0), paint)
		_piece(_chassis, Vector3(0.34,0.16,0.60), Vector3(0,0.49,0.13), rubber)
		_piece(_chassis, Vector3(0.78,0.07,0.07), Vector3(0,0.73,-0.52), silver)
		for z: float in [-0.82,0.82]:
			_wheel(Vector3(0,-0.12,z), 0.34, 0.13, rubber)
		_piece(_chassis, Vector3(0.25,0.14,0.08), Vector3(0,0.39,-0.86), Color(0.9,0.94,1.0), true)
		_piece(_chassis, Vector3(0.20,0.09,0.09), Vector3(0,0.37,0.88), Color(1.0,0.12,0.1), true)
	else:
		if not _mount_optional_sedan_asset():
			_make_sedan_fallback(paint,rubber)


func _mount_optional_sedan_asset() -> bool:
	if not ResourceLoader.exists(SEDAN_VISUAL_PATH,"PackedScene"):
		return false
	var packed := load(SEDAN_VISUAL_PATH) as PackedScene
	if packed == null:
		return false
	var visual := packed.instantiate() as Node3D
	if visual == null:
		return false
	var anchor := visual.find_child("CockpitEye",true,false) as Marker3D
	if anchor == null:
		visual.free()
		push_warning("Rochester sedan visual is missing CockpitEye; using the drivable cockpit fallback.")
		return false
	_chassis.add_child(visual)
	_cockpit_eye = anchor
	_sedan_asset_loaded = true
	return true


func _make_sedan_fallback(paint: Color, rubber: Color) -> void:
	# Smaller authored cabin parts replace the old solid opaque glass box.
	# The driver sees a dashboard, steering wheel and the street through an
	# open windshield. All these visuals stay independent of the same hull.
	var trim := Color(0.085,0.10,0.13)
	var cloth := Color(0.16,0.17,0.22)
	_piece(_chassis,Vector3(1.78,0.55,4.18),Vector3(0,0.24,0),paint)
	_piece(_chassis,Vector3(1.74,0.15,1.36),Vector3(0,0.55,-1.35),paint)
	_piece(_chassis,Vector3(1.57,0.105,1.15),Vector3(0,0.59,1.40),paint)
	# Keep the front roof edge over, not substantially ahead of, the eye.
	_piece(_chassis,Vector3(1.48,0.075,0.98),Vector3(0,1.28,0.46),paint)
	_piece(_chassis,Vector3(1.48,0.14,0.42),Vector3(0,0.67,-0.58),trim)
	for side: float in [-1.0,1.0]:
		_piece(_chassis,Vector3(0.10,0.20,1.68),Vector3(side*0.80,0.57,0.09),paint)
		_pillar(Vector3(side*0.76,0.63,-0.83),Vector3(side*0.70,1.25,-0.02),paint)
		_pillar(Vector3(side*0.75,0.59,1.04),Vector3(side*0.70,1.25,0.84),paint)
		_piece(_chassis,Vector3(0.42,0.37,0.15),Vector3(side*0.39,0.74,0.65),cloth)
		for z: float in [-1.30,1.33]:
			_wheel(Vector3(side*0.84,-0.10,z),0.37,0.24,rubber)
		_piece(_chassis,Vector3(0.33,0.15,0.08),Vector3(side*0.56,0.29,-2.10),Color(0.93,0.94,1.0),true)
		_piece(_chassis,Vector3(0.33,0.15,0.08),Vector3(side*0.56,0.31,2.10),Color(0.93,0.10,0.16),true)

	var steering := MeshInstance3D.new()
	var ring := TorusMesh.new()
	ring.inner_radius = 0.125
	ring.outer_radius = 0.164
	ring.rings = 20
	ring.ring_segments = 8
	steering.mesh = ring
	steering.position = Vector3(-0.38,0.78,-0.28)
	steering.rotation.x = 1.38
	steering.material_override = _make_material(rubber,false)
	_chassis.add_child(steering)
	_piece(_chassis,Vector3(0.30,0.034,0.046),steering.position,trim)
	_piece(_chassis,Vector3(0.063,0.10,0.042),steering.position,trim)
	_cockpit_eye = Marker3D.new()
	_cockpit_eye.name = "CockpitEye"
	_cockpit_eye.position = Vector3(-0.38,1.135,0.27)
	_cockpit_eye.rotation.x = -0.065
	_chassis.add_child(_cockpit_eye)


func _pillar(start: Vector3, end: Vector3, tint: Color) -> void:
	var pillar := MeshInstance3D.new()
	var box := BoxMesh.new()
	var delta := end-start
	box.size = Vector3(0.075,delta.length(),0.09)
	pillar.mesh = box
	pillar.position = (start+end)*0.5
	pillar.basis = Basis(Quaternion(Vector3.UP,delta.normalized()))
	pillar.material_override = _make_material(tint,false)
	_chassis.add_child(pillar)


func _wheel(at: Vector3, radius: float, thick: float, color: Color) -> void:
	var tire := CylinderMesh.new()
	tire.top_radius = radius
	tire.bottom_radius = radius
	tire.height = thick
	tire.radial_segments = 10
	var mi := MeshInstance3D.new()
	mi.mesh = tire
	mi.position = at
	mi.rotation.z = PI/2.0
	mi.material_override = _make_material(color, false)
	_chassis.add_child(mi)


func _piece(parent: Node3D, size: Vector3, at: Vector3, color: Color, emissive: bool = false) -> void:
	var mi := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = size
	mi.mesh = box
	mi.position = at
	mi.material_override = _make_material(color, emissive)
	parent.add_child(mi)


func _make_material(color: Color, emissive: bool) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.roughness = 0.65
	mat.emission_enabled = emissive
	mat.emission = color
	return mat
