## Small arcade driving controller. Keep physical motion separate from chassis lean and cameras.
extends CharacterBody3D

signal driver_released
signal driver_ejected(rider: CharacterBody3D, impulse_velocity: Vector3)

const Access = preload("res://ff27/scripts/rochester/rochester_vehicle_access.gd")
const Recovery = preload("res://ff27/scripts/rochester/rochester_vehicle_recovery.gd")
const BikeRider = preload("res://ff27/scripts/rochester/rochester_bike_rider.gd")
const RideSurface = preload("res://ff27/scripts/rochester/rochester_ride_surface.gd")
const HumanoidRagdoll = preload("res://ff27/scripts/rochester/rochester_humanoid_ragdoll.gd")

var world_map: Node3D
var motorcycle: bool = false
## An issued parking car keeps the same paint as its pooled exterior.
var parking_paint := Color.TRANSPARENT
var driver: CharacterBody3D
var _forward_speed: float = 0.0
var _motion := Vector3.ZERO
var _body_collision: CollisionShape3D
var _chassis: Node3D
var _camera: Camera3D
var _camera_arm: SpringArm3D
var _cockpit_camera: Camera3D
var _cockpit_eye: Marker3D
var _cockpit_rest_basis := Basis.IDENTITY
var _cockpit_preferred: bool = false
var _sedan_asset_loaded: bool = false
var _bike_wheels: Array[Node3D] = []
var _bike_wheel_spin: float = 0.0
var _bike_headlight_at := Vector3(0,0.82,-0.94)
var _bike_tail_light_at := Vector3(0,0.39,0.96)
var _bike_front_lens: StandardMaterial3D
var _bike_saddle: Marker3D
var _rider: SkeletonModifier3D
var _rider_model: Node3D
var _rider_previous_transform := Transform3D.IDENTITY
var _bike_visual_pitch := 0.0
var _bike_visual_heave := 0.0
var _crest_airborne := false
var _crest_release_remaining := 0.0
var _intake_wet := false
var _settling_unoccupied := false
var _bike_fallen_side := 0.0
var _rear_brake := 0.0
var _steering := 0.0
var _camera_zoom_target: float
var _cockpit_look := Vector2.ZERO
var _headlights: Array[SpotLight3D] = []
# Keep a primary light for legacy world-light diagnostics.
var _headlight: SpotLight3D:
	get:
		return _headlights.front() if not _headlights.is_empty() else null
var _tail_light: SpotLight3D
var _tail_lenses: Array[StandardMaterial3D] = []
var _brake_lights_active := false
var _actual_speed: float = 0.0
var _impact_recovery := 0.0
var _impact_dispatch_cooldowns: Dictionary = {}
var _pending_rider_ejection: Vector3 = Vector3.ZERO
const Autopilot = preload("res://ff27/scripts/rochester/rochester_vehicle_autopilot.gd")
var _autopilot := Autopilot.new()
var _autopilot_status_until_msec := 0
var _autopilot_indicator: Array[MeshInstance3D] = []
var _cruise_requested := false
var _cruise_limit_mph := 0
var _cruise_sample_position := Vector3.ZERO
const CRUISE_OFFSET_MPH := 5
const MPH_PER_MPS := 3600.0 / 1609.344
const CRUISE_SAMPLE_MAX_AGE_M := 14.0
const CRUISE_ROLL_OFF_MPS2 := 4.5

const DRIVE_CAMERA_FOV := 70.0
const DRIVE_CAMERA_MIN := 3.4
const DRIVE_CAMERA_MAX := 34.0
const DRIVE_REST_PITCH := -0.22
const DRIVE_LOOK_SENSITIVITY := 0.002
const DRIVE_LOOK_PITCH_MIN := -1.10
const DRIVE_LOOK_PITCH_MAX := 0.48
const COCKPIT_LOOK_YAW_LIMIT := 1.65
const COCKPIT_LOOK_PITCH_DOWN := -0.62
const COCKPIT_LOOK_PITCH_UP := 0.52
const TAIL_RUNNING_ENERGY := 0.75
const TAIL_BRAKE_ENERGY := 3.7
const BRAKE_LIGHT_SPEED_THRESHOLD := 0.40
const COCKPIT_FOV := 57.0
const COCKPIT_NEAR := 0.045
# Optional normalized visual asset; not a physics dependency. +Y up, -Z forward,
# wheel contact at y≈-0.18, and a child Marker3D named CockpitEye.
const SEDAN_VISUAL_PATH := "res://ff27/assets/vehicles/rochester_sedan/rochester_sedan.tscn"
const BIKE_VISUAL_PATH := "res://ff27/assets/vehicles/rochester_motorcycle/rochester_motorcycle.tscn"
const BIKE_TIRE_RADIUS := 0.33
# Short downward suspension travel stands in for tire compression; it
# never searches for another deck or applies to powered/ballistic flight.
const ROAD_SNAP_LENGTH := 0.14
const PEDESTRIAN_CONTACT_LAYER := 1 << 10
const VEHICLE_CONTACT_LAYER := 1 << 11
# Kept in sync with RochesterBreakawayProps: deck queries remain world-only.
const DEBRIS_CONTACT_LAYER := 1 << 12
const BOUNCE_MIN_CLOSING_SPEED := 1.35
const RIDER_EJECT_CLOSING_SPEED := 11.0
const HARD_LANDING_MIN_SPEED := 7.6
const BIKE_HARD_LANDING_EJECT_SPEED := 13.5
const IMPACT_CONTROL_RECOVERY := 0.26
# Grounded frame/peg contact scrubs speed much faster than an upright tire.
# An airborne bike is still ballistic and can rebound from hard landings.
const BIKE_FALLEN_FORWARD_DRAG := 4.8
const BIKE_FALLEN_SIDE_DRAG := 9.3
const BIKE_FALLEN_LEAN := 0.98
# Height above tire contact at which water covers each archetype's intake.
# Hysteresis avoids restarting power on every ripple. Not real vehicle specs.
const BIKE_INTAKE_M := 0.74
const SEDAN_INTAKE_M := 0.65
const BIKE_AIR_GRAVITY := 14.5 # deliberate heavier gameplay feel, not terrestrial 1g
const BIKE_LATERAL_ACCEL := 8.8 # m/s², max grounded cornering acceleration
const BIKE_WHEELBASE := 1.46
# Normal road handling in m/s². These are playtest targets for the two
# archetypes, not specifications of the visual car or motorcycle model.
const SEDAN_LOW_SPEED_ACCEL := 5.55
const BIKE_LOW_SPEED_ACCEL := 8.25
const SEDAN_SERVICE_BRAKE := 7.60
const BIKE_SERVICE_BRAKE := 9.80
const SEDAN_HANDBRAKE := 6.20
const BIKE_HANDBRAKE := 7.80 # still trails the combined service brake
const BIKE_BRAKE_BUILD_RATE := 7.0 # ~0.14s to full pressure; the sedan retains ~0.25s
const ROAD_GRAVITY := 9.80665
const DEV_LANDING_GRAVITY := 17.0
# Axle/body support lead for the physical longitudinal capsules.
const SEDAN_CREST_LEAD_M := 1.25
const BIKE_CREST_LEAD_M := 0.65
# One capsule can touch for another tick as the rear passes the crest. Keep
# the proven snap release alive long enough to observe actual separation.
const CREST_CONTACT_WINDOW_S := 0.10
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
var _access := Access.new()
var _road_recovery := Recovery.new()
var _driver_seat: Marker3D
var _doors: Array[Node3D] = [null,null]
var _exit_body_at := Vector3.INF
var _access_spring_length := 0.0
const ACCESS_STOP_MPS := 0.65
const ACCESS_DOOR_YAW := 1.10

var top_speed: float:
	get:
		return 62.0 if motorcycle else 54.0


func _ready() -> void:
	floor_snap_length = ROAD_SNAP_LENGTH
	floor_max_angle = deg_to_rad(46.0)
	floor_constant_speed = true
	collision_layer = 1 | VEHICLE_CONTACT_LAYER
	collision_mask = 1 | VEHICLE_CONTACT_LAYER | PEDESTRIAN_CONTACT_LAYER | DEBRIS_CONTACT_LAYER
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
	_body_collision=collider
	_chassis = Node3D.new()
	add_child(_chassis)
	_make_chassis()
	_setup_drive_camera()
	_setup_headlights()
	_setup_rear_light()
	if motorcycle:
		_align_parked_bike.call_deferred()
	set_process_unhandled_input(false)
	set_physics_process(false)


func _setup_drive_camera() -> void:
	_camera_arm = SpringArm3D.new()
	_camera_arm.name = "DriveCameraArm"
	_camera_arm.position = Vector3(0,1.50 if motorcycle else 1.70,0)
	_camera_arm.rotation.x = DRIVE_REST_PITCH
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
	_cockpit_rest_basis = eye.basis.orthonormalized()
	_cockpit_camera.transform = Transform3D(_cockpit_rest_basis,eye.origin)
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


func _setup_headlights() -> void:
	if motorcycle:
		_add_headlight("RoadHeadlight", _bike_headlight_at, -0.10, 0.0, 28.0, 6.2)
		return
	# Recessed sports-car lenses are lower and narrower than the fallback bumper.
	var lens := Vector3(0.46,0.39,-1.81) if _sedan_asset_loaded else Vector3(0.56,0.32,-2.16)
	_add_headlight("RoadHeadlightLeft", Vector3(-lens.x,lens.y,lens.z), -0.055, 0.026, 24.0, 5.4)
	_add_headlight("RoadHeadlightRight", lens, -0.055, -0.026, 24.0, 5.4)


func _add_headlight(lamp_name: String, at: Vector3, pitch: float, yaw: float, angle: float, energy: float) -> void:
	var light := SpotLight3D.new()
	light.name = lamp_name
	light.position = at
	light.rotation = Vector3(pitch,yaw,0.0)
	light.light_color = Color(0.91,0.95,1.0)
	light.light_energy = energy
	light.spot_angle = angle
	light.spot_range = 72.0
	light.spot_attenuation = 0.72
	light.shadow_enabled = false
	light.hide()
	_headlights.append(light)
	add_child(light)


func _setup_rear_light() -> void:
	_tail_light = SpotLight3D.new()
	_tail_light.name = "RoadTailLight"
	_tail_light.position = _bike_tail_light_at if motorcycle else Vector3(0.0,0.38,1.85)
	if not motorcycle and not _sedan_asset_loaded:
		_tail_light.position.z = 2.16
	_tail_light.rotation = Vector3(-0.16,PI,0.0)
	_tail_light.light_color = Color(1.0,0.075,0.035)
	_tail_light.spot_range = 16.0
	_tail_light.spot_angle = 36.0
	_tail_light.spot_attenuation = 0.9
	_tail_light.shadow_enabled = false
	_tail_light.hide()
	add_child(_tail_light)
	if _sedan_asset_loaded:
		# A local copy changes lens glow without mutating the imported shared material.
		for node in _chassis.find_children("*","MeshInstance3D",true,false):
			var mesh_node := node as MeshInstance3D
			for surface in mesh_node.mesh.get_surface_count():
				var material := mesh_node.mesh.surface_get_material(surface) as StandardMaterial3D
				if material != null and material.resource_name == "Tail Lamp Red":
					var lens := material.duplicate() as StandardMaterial3D
					mesh_node.set_surface_override_material(surface,lens)
					_tail_lenses.append(lens)
	_set_lights_power(false)


func _set_lights_power(on: bool) -> void:
	for light in _headlights:
		light.visible = on
	_tail_light.visible = on
	if is_instance_valid(_bike_front_lens):
		_bike_front_lens.emission_energy_multiplier = 2.2 if on else 0.08
	_set_brake_light(false,true)


func _set_brake_light(braking: bool, refresh: bool = false) -> void:
	if _brake_lights_active == braking and not refresh:
		return
	_brake_lights_active = braking
	_tail_light.light_energy = TAIL_BRAKE_ENERGY if braking else TAIL_RUNNING_ENERGY
	var glow := (2.8 if braking else 0.55) if _tail_light.visible else 0.08
	for lens in _tail_lenses:
		lens.emission_energy_multiplier = glow

func adjust_drive_zoom(direction: int) -> void:
	if _driver_can_control_view() and not is_cockpit_view():
		_camera_zoom_target = clampf(_camera_zoom_target + direction*PlayerCameraRig.CAMERA_ZOOM_STEP,
			DRIVE_CAMERA_MIN, DRIVE_CAMERA_MAX)


func try_enter(player: CharacterBody3D, animated: bool = false) -> bool:
	if driver != null or not is_instance_valid(player) or not player.is_input_enabled():
		return false
	if _settling_unoccupied and (_motion.length_squared()>ACCESS_STOP_MPS*ACCESS_STOP_MPS or not is_on_floor()):
		return false
	if global_position.distance_to(player.global_position) > 4.0:
		return false
	var model := player.get_node_or_null("PlayerModel") as Node3D
	var seated := _access_seat()
	var side := -1.0 if not motorcycle or to_local(player.global_position).x <= 0.0 else 1.0
	var stand := Vector3.INF
	var approach := PackedVector3Array()
	if animated and is_instance_valid(model) and is_instance_valid(seated):
		stand = _access_standing_position(player,side,player.collision_mask)
		if not stand.is_finite():
			return false
		var other_side := to_local(player.global_position).x*side < -0.14
		if other_side:
			approach = _walk_around_vehicle(player,stand,side)
			if approach.is_empty():
				return false
		elif not _access_path_clear(player,player.global_position,stand,player.collision_mask):
			return false
	driver = player
	_road_recovery.reset()
	_settling_unoccupied = false
	_bike_fallen_side = 0.0
	if motorcycle:
		_chassis.rotation.z = 0.0
	_cruise_requested = false
	_cruise_limit_mph = 0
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
	_set_lights_power(true)
	set_physics_process(true)
	var avatar_offset := model.global_position-player.global_position if is_instance_valid(model) else Vector3.ZERO
	for i in approach.size():
		approach[i] += avatar_offset
	if stand.is_finite() and _access.start(model,_chassis,seated,stand+avatar_offset,approach,side,motorcycle,false):
		_show_access_view(side)
		return true
	_finish_access_entry()
	return true


func _finish_access_entry() -> void:
	if not is_instance_valid(driver):
		return
	if motorcycle:
		_mount_visible_rider(driver)
	else:
		driver.hide()
	_apply_seated_camera()
	_reset_camera_look()
	set_process_unhandled_input(true)
	set_physics_process(true)


func try_exit(animated: bool = false) -> bool:
	if not is_instance_valid(driver) or _access.active or _dev_flying or _dev_landing:
		return false
	# Water is an escape route for the rider, not a vehicle recovery button.
	if not engine_submerged() and (_crest_airborne or absf(_forward_speed)>2.5):
		return false
	# Submerged exits must hand control to the existing swim system immediately.
	if not animated or engine_submerged():
		return release_driver(true)
	if absf(_forward_speed)>ACCESS_STOP_MPS or _actual_speed>ACCESS_STOP_MPS:
		return false
	var seated := _access_seat()
	var model := driver.get_node_or_null("PlayerModel") as Node3D
	if not is_instance_valid(model) or not is_instance_valid(seated):
		return release_driver(true)
	for side: float in [-1.0,1.0]:
		var stand := _access_standing_position(driver,side,_player_mask)
		if not stand.is_finite():
			continue
		_restore_rider()
		driver.show()
		if _access.start(model,_chassis,seated,stand+(model.global_position-driver.global_position),
				PackedVector3Array(),side,motorcycle,true):
			_exit_body_at = stand
			_show_access_view(side)
			return true
	return false


func is_access_transition() -> bool:
	return _access.active


func _access_seat() -> Marker3D:
	return _bike_saddle if motorcycle else _driver_seat


func _show_access_view(side: float) -> void:
	_access_spring_length = _camera_arm.spring_length
	_camera_arm.spring_length = 4.7 if motorcycle else 5.2
	_camera_arm.rotation = Vector3(-0.25,side*0.92,0.0)
	_camera.fov = 61.0
	_camera.make_current()
	set_process_unhandled_input(false)


func _hide_access_view() -> void:
	if _access_spring_length > 0.0:
		_camera_arm.spring_length = _access_spring_length
		_access_spring_length = 0.0
		_camera.fov = DRIVE_CAMERA_FOV


func _access_standing_position(player: CharacterBody3D, side: float, mask: int) -> Vector3:
	var target := to_global(Vector3(side*(0.90 if motorcycle else 1.16),0.08,0.21))
	return _access_validate_stand(player,target,mask)


func _access_validate_stand(player: CharacterBody3D, at: Vector3, mask: int) -> Vector3:
	if not is_instance_valid(world_map) or not world_map.ready_for_motion(at):
		return Vector3.INF
	var floor_hit := RideSurface.below(self,at,0.65,1.25,true,player.get_rid())
	if floor_hit.is_empty():
		return Vector3.INF
	var floor_y: float = floor_hit.position.y
	if absf(floor_y-(global_position.y-0.18)) > 0.52 or _wheel_immersion(Vector3(at.x,floor_y+0.18,at.z)) > 0.35:
		return Vector3.INF
	var foot_offset: float = player.global_position.y-player.world_feet_y() if player.has_method("world_feet_y") else 0.90
	var candidate := Vector3(at.x,floor_y+foot_offset+0.035,at.z)
	return candidate if _access_path_clear(player,candidate,candidate,mask) else Vector3.INF


func _access_path_clear(player: CharacterBody3D, start: Vector3, finish: Vector3, mask: int) -> bool:
	var shape := player.get_node_or_null("CollisionShape3D") as CollisionShape3D
	if shape == null or shape.shape == null:
		return false
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = shape.shape
	q.transform = Transform3D(player.global_basis,start+Vector3.UP*0.10)*shape.transform
	q.collision_mask = mask
	q.exclude = [player.get_rid(),get_rid()]
	var space := get_world_3d().direct_space_state
	if not (finish-start).is_zero_approx():
		q.motion = finish-start
		var swept := space.cast_motion(q)
		return swept.size() >= 2 and swept[0] >= 0.999
	q.transform.origin.y -= 0.10
	return space.intersect_shape(q,1).is_empty()


func _walk_around_vehicle(player: CharacterBody3D, target: Vector3, side: float) -> PackedVector3Array:
	# Use two actual exterior corners; a direct approach from the passenger
	# side would otherwise walk straight through the hood or body.
	var local := to_local(player.global_position)
	var longitudinal := -1.0 if local.z < 0.0 else 1.0
	for z: float in [longitudinal,-longitudinal]:
		var length := 1.46 if motorcycle else 2.34
		var width := 0.98 if motorcycle else 1.19
		var a := _access_validate_stand(player,to_global(Vector3(-side*width,0.1,z*length)),player.collision_mask)
		var b := _access_validate_stand(player,to_global(Vector3(side*width,0.1,z*length)),player.collision_mask)
		if a.is_finite() and b.is_finite() and _access_path_clear(player,player.global_position,a,player.collision_mask) \
				and _access_path_clear(player,a,b,player.collision_mask) and _access_path_clear(player,b,target,player.collision_mask):
			return PackedVector3Array([a,b])
	return PackedVector3Array()


func _tick_access(dt: float) -> void:
	if not is_instance_valid(driver):
		release_driver(false)
		return
	if _suspended_input:
		return
	var done := _access.update(dt)
	_set_door_open(_access.side,_access.door_fraction())
	if not done:
		return
	var exiting := _access.exiting
	_clear_access()
	if not exiting:
		_finish_access_entry()
	elif _exit_body_at.is_finite() and _access_path_clear(driver,_exit_body_at,_exit_body_at,_player_mask):
		_release_driver_at(true,_exit_body_at)
	else:
		_finish_access_entry()


func _set_door_open(side: float, fraction: float) -> void:
	var door: Node3D = _doors[0 if side < 0.0 else 1]
	if is_instance_valid(door):
		door.rotation.y = side*ACCESS_DOOR_YAW*clampf(fraction,0.0,1.0)


func _clear_access() -> void:
	if _access.active:
		_access.clear()
	_set_door_open(-1.0,0.0)
	_set_door_open(1.0,0.0)
	_hide_access_view()


func _wheel_immersion(pos:Vector3) -> float:
	if not is_instance_valid(world_map) or not world_map.has_method(&"water_still_level_at"):
		return 0.0
	var level:float = world_map.water_still_level_at(pos.x,pos.z)
	return maxf(0.0,level-(pos.y-0.18)) if WaterSurface.has_water(level) else 0.0


func engine_submerged() -> bool:
	return _intake_wet


func _swim_exit_position() -> Vector3:
	# Exit beside the seat at its current depth. The player's normal swim,
	# buoyancy and breath code handle reaching the surface, never a tow to shore.
	for axis:Vector3 in [global_basis.x,-global_basis.x,global_basis.z,-global_basis.z]:
		var at := global_position+axis*(1.24 if motorcycle else 1.85)+Vector3.UP*0.95
		if not world_map.ready_for_motion(at):
			continue
		# Check the real player capsule without moving or re-enabling its masks.
		var shape := driver.get_node_or_null("CollisionShape3D") as CollisionShape3D
		if shape != null and shape.shape != null:
			var query := PhysicsShapeQueryParameters3D.new()
			query.shape=shape.shape
			query.transform=Transform3D(driver.global_basis,at)*shape.transform
			query.collision_mask=_player_mask
			query.exclude=[driver.get_rid(),get_rid()]
			if not get_world_3d().direct_space_state.intersect_shape(query,1).is_empty():
				continue
		return at
	return Vector3.INF


func _dry_dismount_position() -> Vector3:
	if engine_submerged():
		return _swim_exit_position()
	var normal_exit := global_position+global_basis.x*2.8
	if not world_map.has_method(&"water_still_level_at"):
		normal_exit.y = maxf(float(world_map.elevation_at(normal_exit.x,normal_exit.z)),global_position.y)+1.5
		return normal_exit
	for axis: Vector3 in [global_basis.x,-global_basis.x,global_basis.z,-global_basis.z]:
		var at := global_position+axis*2.8
		var floor := RideSurface.below(self,at,1.0,2.2)
		if floor.is_empty():
			continue
		var support: Vector3 = floor.position
		return Vector3(at.x,maxf(support.y,global_position.y)+1.0,at.z)
	return Vector3.INF


func autopilot_status() -> Dictionary:
	var turn:=_autopilot.turn()
	var marker: String = "  ◀" if turn==&"left" else ("  ▶" if turn==&"right" else "")
	return {"active":_autopilot.active,"text":_autopilot.status+marker
		if _autopilot.active or Time.get_ticks_msec()<_autopilot_status_until_msec else ""}


func cancel_autopilot(reason: String) -> void:
	if _autopilot.active:
		_autopilot.cancel(reason)
		_autopilot_notice()
		_update_autopilot_indicators()


func _autopilot_notice() -> void:
	_autopilot_status_until_msec=Time.get_ticks_msec()+4500


func _update_autopilot_indicators() -> void:
	var turn:=_autopilot.turn()
	if turn!=&"through" and _autopilot_indicator.is_empty():
		var amber:=StandardMaterial3D.new()
		amber.albedo_color=Color("#ff8d19")
		amber.emission_enabled=true
		amber.emission=Color("#ff9d25")
		amber.emission_energy_multiplier=1.6
		var marker:=SphereMesh.new()
		marker.radius=0.07
		marker.height=0.10
		marker.radial_segments=10
		marker.rings=4
		for side: float in [-1.0,1.0]:
			for front: float in [-1.0,1.0]:
				var lens:=MeshInstance3D.new()
				lens.mesh=marker
				lens.material_override=amber
				_chassis.add_child(lens)
				lens.position=Vector3(side*(0.27 if motorcycle else 0.93),0.51 if motorcycle else 0.62,front*(0.97 if motorcycle else 2.13))
				lens.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				_autopilot_indicator.append(lens)
	var blink:=Time.get_ticks_msec()%780<420
	for i in _autopilot_indicator.size():
		_autopilot_indicator[i].visible=blink and ((i<2 and turn==&"left") or (i>=2 and turn==&"right"))


func release_driver(reseat: bool) -> bool:
	var exit_at := _dry_dismount_position() if reseat and is_instance_valid(driver) else Vector3.ZERO
	return _release_driver_at(reseat,exit_at)


func _release_driver_at(reseat: bool, exit_at: Vector3, preserve_motion := false) -> bool:
	if not exit_at.is_finite():
		return false
	_clear_access()
	_exit_body_at = Vector3.INF
	_cruise_requested = false
	_cruise_limit_mph = 0
	_autopilot.cancel()
	_update_autopilot_indicators()
	_restore_rider()
	if not is_instance_valid(driver):
		driver = null
		_set_lights_power(false)
		reset_developer_motion()
		set_process_unhandled_input(false)
		set_physics_process(false)
		return true
	if reseat:
		driver.global_position = exit_at
		driver.reset_physics_interpolation()
	driver.collision_layer = _player_layer
	driver.collision_mask = _player_mask
	driver.show()
	driver.set_process_input(_player_input_processing)
	driver.set_process_unhandled_input(_player_unhandled_processing)
	driver.set_input_enabled(true)
	if is_instance_valid(_player_cam):
		_player_cam.make_current()
	var coast_unoccupied := preserve_motion or (reseat and engine_submerged())
	driver = null
	_set_lights_power(false)
	_actual_speed = 0.0
	_camera.fov = DRIVE_CAMERA_FOV
	if coast_unoccupied:
		_settling_unoccupied=true
	else:
		reset_developer_motion()
	if motorcycle and not coast_unoccupied:
		_align_parked_bike.call_deferred()
	set_process_unhandled_input(false)
	set_physics_process(coast_unoccupied)
	driver_released.emit()
	return true


# Safe reset for vehicle removal / explicit relocation by the map. Toggling B or
# Space during play instead takes the controlled landing path.
func reset_developer_motion() -> void:
	_road_recovery.reset()
	_impact_recovery = 0.0
	_pending_rider_ejection = Vector3.ZERO
	_impact_dispatch_cooldowns.clear()
	_dev_flying = false
	_dev_landing = false
	_dev_lift_armed = false
	_crest_airborne = false
	_crest_release_remaining = 0.0
	_intake_wet = false
	_settling_unoccupied = false
	_bike_fallen_side = 0.0
	if motorcycle and is_instance_valid(_chassis):
		_chassis.rotation.z = 0.0
	_rear_brake = 0.0
	_steering = 0.0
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


func _driver_can_control_view() -> bool:
	if not is_instance_valid(driver) or _suspended_input or get_tree().paused \
			or get_viewport().gui_get_focus_owner() != null:
		return false
	var current := get_viewport().get_camera_3d()
	return is_instance_valid(current) and (current == _camera or current == _cockpit_camera) \
		and (not _dev_mode_active() or _dev_controls_ready())


func _reset_camera_look() -> void:
	_camera_arm.rotation = Vector3(DRIVE_REST_PITCH,0.0,0.0)
	_cockpit_look = Vector2.ZERO
	if is_instance_valid(_cockpit_camera):
		_cockpit_camera.basis = _cockpit_rest_basis


func _apply_mouse_look(delta: Vector2) -> void:
	var look := -delta*DRIVE_LOOK_SENSITIVITY
	if is_cockpit_view():
		_cockpit_look.x = clampf(_cockpit_look.x+look.x,-COCKPIT_LOOK_YAW_LIMIT,COCKPIT_LOOK_YAW_LIMIT)
		_cockpit_look.y = clampf(_cockpit_look.y+look.y,COCKPIT_LOOK_PITCH_DOWN,COCKPIT_LOOK_PITCH_UP)
		# Yaw about vehicle up; pitch about the seat's local right. Keep its fixed eye point.
		_cockpit_camera.basis = Basis(Vector3.UP,_cockpit_look.x)*_cockpit_rest_basis \
			*Basis(Vector3.RIGHT,_cockpit_look.y)
	else:
		# Rotate the collision-aware spring arm, never the chassis or its steering state.
		var yaw := wrapf(_camera_arm.rotation.y+look.x,-PI,PI)
		var pitch := clampf(_camera_arm.rotation.x+look.y,DRIVE_LOOK_PITCH_MIN,DRIVE_LOOK_PITCH_MAX)
		_camera_arm.rotation = Vector3(pitch,yaw,0.0)


func _unhandled_input(event: InputEvent) -> void:
	if not is_instance_valid(driver):
		return
	if event.is_action_pressed("rochester_autopilot",false,true):
		if _driver_can_control_view() and not _dev_flying and not _dev_landing:
			if _autopilot.active:
				_autopilot.cancel("Autopilot off")
			elif world_map.has_method("player_autopilot_route") and world_map.has_method("player_autopilot_constraints"):
				_autopilot.begin(world_map.player_autopilot_route(global_position),global_position,-global_basis.z)
			_autopilot_notice()
			get_viewport().set_input_as_handled()
		return
	if event.is_action_pressed("rochester_cruise_cap",false,true):
		if _driver_can_control_view():
			_cruise_requested = not _cruise_requested
			get_viewport().set_input_as_handled()
		return
	if event.is_action_pressed("toggle_camera_mode") and is_instance_valid(_cockpit_camera):
		if _driver_can_control_view():
			_cockpit_preferred = not _cockpit_preferred
			_apply_seated_camera()
			get_viewport().set_input_as_handled()
		return
	if event is InputEventMouseMotion:
		if _driver_can_control_view() and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
			_apply_mouse_look(event.screen_relative)
			get_viewport().set_input_as_handled()
		return
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT \
			and event.pressed and Input.mouse_mode == Input.MOUSE_MODE_VISIBLE and _driver_can_control_view():
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		get_viewport().set_input_as_handled()
		return
	if not _dev_controls_ready() or not event.is_action_pressed("build_fly_toggle"):
		return
	if _dev_flying:
		_begin_dev_landing()
	else:
		_dev_flying = true
		_dev_landing = false
		_crest_airborne = false
		_crest_release_remaining = 0.0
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
	return roundi(_actual_speed*MPH_PER_MPS)


## Use the same resolved game speed as the live road readout. The map resolves
## authored/custom, posted or road-class game defaults before this call.
## Position prevents a sample surviving a teleport or delayed map update.
func set_cruise_road_limit(on_mapped_road: bool, limit_mph: int) -> void:
	_cruise_limit_mph = limit_mph if on_mapped_road and limit_mph >= 5 and limit_mph <= 85 else 0
	_cruise_sample_position = global_position


func cruise_cap_status() -> Dictionary:
	if not _cruise_requested:
		return {"state":"off","mph":0}
	if _dev_flying or _dev_landing or _crest_airborne:
		return {"state":"airborne","mph":0}
	var mph := _cruise_active_mph()
	if mph == 0:
		return {"state":"waiting","mph":0}
	return {"state":"active","mph":mph}


func _cruise_active_mph() -> int:
	if not _cruise_requested or _cruise_limit_mph == 0 or _dev_flying or _dev_landing or _crest_airborne:
		return 0
	if global_position.distance_squared_to(_cruise_sample_position) > CRUISE_SAMPLE_MAX_AGE_M*CRUISE_SAMPLE_MAX_AGE_M:
		return 0
	return _cruise_limit_mph + CRUISE_OFFSET_MPH


func _road_propulsion_rate(speed: float) -> float:
	# Strong low-speed pull, then less acceleration as road speed rises.
	var peak := BIKE_LOW_SPEED_ACCEL if motorcycle else SEDAN_LOW_SPEED_ACCEL
	return peak*lerpf(1.0,0.43,smoothstep(4.0,34.0,speed))


func _road_coast_rate(speed: float) -> float:
	# Rolling plus quadratic drag. Releasing throttle does not apply brakes.
	return (0.40+0.00175*speed*speed) if motorcycle else (0.36+0.00160*speed*speed)


func _air_gravity() -> float:
	return BIKE_AIR_GRAVITY if motorcycle else ROAD_GRAVITY


func _steer_rate(speed:float, rear:float) -> float:
	if motorcycle:
		# Wheelbase limits low-speed curvature. Above walking pace the tire's
		# lateral acceleration budget sets yaw = a/v, not a percent of max yaw.
		return minf(minf(1.85,speed*tan(deg_to_rad(30.0))/BIKE_WHEELBASE),
			BIKE_LATERAL_ACCEL/maxf(speed,0.1))*lerpf(1.0,0.65,rear)
	var low_rate := 1.30*minf(1.0,speed/4.0)
	var road_rate := minf(low_rate,8.6/maxf(0.1,speed))
	# Rear slip enables a finite rotation on turn-in; a straight handbrake
	# stops straight. It never makes the tires steer harder at high speed.
	return lerpf(road_rate,minf(1.28,road_rate*1.6),rear*smoothstep(2.0,9.0,speed))


func _water_drag_factor(speed:float, immersion:float, dt:float)->float:
	var wet:=smoothstep(0.04,1.15,immersion)
	return 1.0/(1.0+dt*wet*(0.55+0.105*speed))


func _settle_without_driver(dt:float)->void:
	var wet:=_wheel_immersion(global_position)
	_motion *= _water_drag_factor(_motion.length(),wet,dt)
	if is_on_floor():
		if motorcycle and _bike_fallen_side!=0.0:
			var longitudinal := _motion.project(-global_basis.z)
			var sideways := _motion-longitudinal
			_motion = longitudinal.move_toward(Vector3.ZERO,dt*BIKE_FALLEN_FORWARD_DRAG) 				+ sideways.move_toward(Vector3.ZERO,dt*BIKE_FALLEN_SIDE_DRAG)
		else:
			_motion=_motion.move_toward(Vector3.ZERO,dt*_road_coast_rate(_motion.length()))
	_forward_speed = _motion.dot(-global_basis.z)
	if not world_map.ready_for_motion(global_position+_motion*dt):
		return
	var d:=smoothstep(0.04,1.15,wet)
	velocity.x=_motion.x
	velocity.z=_motion.z
	velocity.y=move_toward(velocity.y,-lerpf(30.0,2.8,d),_air_gravity()*dt*(1.0-0.68*d))
	var had_floor := is_on_floor()
	var incoming := velocity
	move_and_slide()
	_resolve_crash_contacts(incoming)
	var rebound := _resolve_landing_rebound(incoming,had_floor)
	if is_on_floor() and not rebound:
		floor_snap_length = ROAD_SNAP_LENGTH
	if motorcycle:
		var fallen:=_bike_fallen_side!=0.0
		var roll_target:=_bike_fallen_side*BIKE_FALLEN_LEAN*(1.0 if is_on_floor() and not rebound else 0.48)
		_chassis.rotation.z=lerpf(_chassis.rotation.z,roll_target,1.0-exp(-12.0*dt))
		_align_bike_visual(dt,is_on_floor())
		# Complete the settled pose even for an impact whose speed reaches
		# zero before the visual spring would ordinarily stop ticking.
		if fallen and is_on_floor() and not rebound and _motion.length_squared()<0.01:
			_chassis.rotation.z=roll_target
			_align_bike_visual(0.0,true)
	if is_on_floor() and not rebound and velocity.y<=0.10 and _motion.length_squared()<0.01:
		_motion=Vector3.ZERO
		_forward_speed=0.0
		velocity=Vector3.ZERO
		_settling_unoccupied=false
		_crest_airborne=false
		_crest_release_remaining=0.0
		set_physics_process(false)


func _physics_process(dt: float) -> void:
	_impact_recovery = maxf(0.0,_impact_recovery-dt)
	if _access.active:
		_tick_access(dt)
		return
	if not is_instance_valid(driver) and _settling_unoccupied:
		_settle_without_driver(dt)
		return
	if not is_instance_valid(driver):
		_set_lights_power(false)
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
	var guidance: Dictionary={}
	if _autopilot.active:
		if absf(throttle)>0.12 or absf(steer)>0.12 or handbrake or _dev_flying or _dev_landing or engine_submerged():
			_autopilot.cancel("Autopilot off: driver took control")
			_autopilot_notice()
		elif _suspended_input:
			guidance={"target_speed_mps":0.0,"steer":0.0,"braking":true}
		else:
			var mph: int=0 if _autopilot.has_route_limits() else world_map.player_autopilot_limit(global_position-Vector3.UP*0.18)
			guidance=_autopilot.command(global_position,-global_basis.z,absf(_forward_speed),mph,
				Callable(world_map,"player_autopilot_constraints"))
			if not _autopilot.active:
				_autopilot_notice()
			steer=float(guidance.get("steer",0.0))
	_update_autopilot_indicators()
	var active_cap_mph := _cruise_active_mph()
	# Dev flight suspends the cap explicitly. Ground boosts never bypass it.
	var boost := guidance.is_empty() and active_cap_mph == 0 and dev_controls and Input.is_action_pressed("sprint")
	var immersion := 0.0 if _dev_flying else _wheel_immersion(global_position)
	var intake := BIKE_INTAKE_M if motorcycle else SEDAN_INTAKE_M
	_intake_wet = immersion > (intake-0.12 if _intake_wet else intake)
	var wet := smoothstep(0.04,1.15,immersion)
	var pressure_build := BIKE_BRAKE_BUILD_RATE if motorcycle else 4.0
	_rear_brake = move_toward(_rear_brake,1.0 if handbrake else 0.0,dt*(pressure_build if handbrake else 2.2))
	_steering = move_toward(_steering,steer,dt*(4.75 if absf(steer)>0.01 else 6.0))
	var forward_cap := top_speed*(DEV_SPRINT_MULTIPLIER if boost else 1.0)
	var target := (forward_cap if throttle >= 0.0 else 10.0) * throttle
	var cruise_cap_mps := float(active_cap_mph)/MPH_PER_MPS
	if active_cap_mph > 0 and throttle > 0.0:
		target = minf(target,cruise_cap_mps)
	if not guidance.is_empty():
		target=float(guidance.target_speed_mps)
	var measured_before := get_real_velocity()
	var actual_along := measured_before.dot(-global_basis.z)
	# Don't start driving the other way while the body is still rolling.
	# The signed command can reach zero ahead of physical velocity.
	var opposing := target*_forward_speed < 0.0 or (absf(actual_along)>0.20 and target*actual_along<0.0)
	var motion_for_lamps := maxf(absf(_forward_speed),absf(actual_along))
	_set_brake_light(handbrake or guidance.get("braking",false) or (opposing and motion_for_lamps > BRAKE_LIGHT_SPEED_THRESHOLD))
	var rate := _road_propulsion_rate(absf(_forward_speed))
	if _dev_flying or _dev_landing or boost:
		# Preserve the lift/translation response and explicit sandbox boost.
		var dev_acceleration := 13.0 if motorcycle else 9.5
		rate = 22.0 if opposing or handbrake else (dev_acceleration if throttle != 0.0 else 2.8)
	elif handbrake:
		# Brakes have authority over the power request, even if throttle is held.
		target = 0.0
		rate = lerpf(_road_coast_rate(absf(_forward_speed)),BIKE_HANDBRAKE if motorcycle else SEDAN_HANDBRAKE,_rear_brake)
	elif opposing:
		target = 0.0
		rate = BIKE_SERVICE_BRAKE if motorcycle else SEDAN_SERVICE_BRAKE
	elif absf(target) < absf(_forward_speed):
		rate = _road_coast_rate(absf(_forward_speed))
	if active_cap_mph > 0 and _forward_speed > cruise_cap_mps and throttle > 0.0 and not handbrake:
		# A lower route limit removes propulsion smoothly. Preserve momentum
		# and braking control; this feature never presses the brakes or snaps speed.
		rate = CRUISE_ROLL_OFF_MPS2
	if guidance.get("braking",false):
		rate=BIKE_SERVICE_BRAKE if motorcycle else SEDAN_SERVICE_BRAKE
	# Real crest flight retains launch momentum until tires regain contact.
	# The separate Dev flight controls still provide steerable powered flight.
	var tire_contact := _impact_recovery <= 0.0 and not _crest_airborne and (is_on_floor() or _dev_flying or _dev_landing)
	if tire_contact and not _intake_wet:
		_forward_speed = move_toward(_forward_speed,target,rate*dt*(1.0-0.75*wet))
	var speed_ratio := clampf(absf(_forward_speed)/top_speed,0.0,1.0)
	var steering_sign := signf(_forward_speed)
	var turn := _steer_rate(absf(_forward_speed),_rear_brake)
	if _dev_flying:
		steering_sign = -1.0 if _forward_speed < -0.1 else 1.0
		turn=maxf(0.65,turn)
	if tire_contact and not _intake_wet:
		rotate_y(-_steering*turn*steering_sign*(1.0-wet*0.8)*dt)
		var desired := -global_basis.z*_forward_speed
		# Retain longitudinal braking authority independently from sideways
		# grip. Bike rear-brake slip is mild; sedan rear slip breaks away.
		var along := -global_basis.z
		var grip := lerpf(7.0,3.0,_rear_brake) if motorcycle else lerpf(5.0,0.85,_rear_brake)
		var lateral := _motion-along*_motion.dot(along)
		_motion = along*lerpf(_motion.dot(along),desired.dot(along),1.0-exp(-7.0*dt))+lateral*exp(-grip*dt)
	if wet>0.0:
		var retained:=_water_drag_factor(_motion.length(),immersion,dt)
		_motion*=retained
		_forward_speed=_motion.dot(-global_basis.z)
	var ballistic_planar := Vector3(measured_before.x,0.0,measured_before.z)
	# Never enter a tile before collision is resident. Normal 3-ring loading makes this an
	# edge/late-stream guard rather than a substitute for a throughput budget.
	var horizon := maxf(dt * 2.0,0.30)
	var next_ready: bool = world_map.ready_for_motion(global_position+_motion*horizon)
	var aerial_motion := _dev_flying or _dev_landing or _crest_airborne
	var flight_cell_ready: bool = not aerial_motion or world_map.ready_for_motion(global_position)
	if next_ready and (aerial_motion or boost):
		next_ready = flight_cell_ready and world_map.ready_for_motion(global_position+_motion*dt) \
			and world_map.ready_for_motion(global_position+_motion*horizon*0.5)
	if not next_ready:
		_motion = Vector3.ZERO
		_forward_speed = 0.0
	var takeoff := 0.0
	if next_ready and wet < 0.05 and not aerial_motion and _impact_recovery <= 0.0 \
			and _crest_release_remaining <= 0.0 and is_on_floor():
		# Another ready check for the exact measured path we would carry through the air.
		if world_map.ready_for_motion(global_position+ballistic_planar*horizon):
			var lead := BIKE_CREST_LEAD_M if motorcycle else SEDAN_CREST_LEAD_M
			takeoff = RideSurface.crest_takeoff(self,measured_before,lead,_air_gravity())
	if takeoff > 0.0:
		_crest_release_remaining = CREST_CONTACT_WINDOW_S
		floor_snap_length = 0.0
		_motion = ballistic_planar
		_forward_speed = _motion.dot(-global_basis.z)
	velocity.x = _motion.x
	velocity.z = _motion.z
	if not flight_cell_ready:
		# Arrival/streaming seams cannot turn suspended flight into a fall
		# through terrain that has not built its collider yet.
		velocity.y = 0.0
	elif _dev_flying:
		velocity.y = _flight_vertical_velocity(dt,dev_controls,boost)
	elif takeoff > 0.0:
		velocity.y = takeoff-_air_gravity()*dt
	else:
		var descent_cap := DEV_LANDING_MAX_SPEED if _dev_landing else 45.0
		var gravity := DEV_LANDING_GRAVITY if _dev_landing else _air_gravity()
		# A supported body carries only its slope tangent, sampled above at
		# possible takeoff, not the solver's transient upward seam correction.
		var normal_vertical := minf(velocity.y,0.0) if is_on_floor() and _crest_release_remaining <= 0.0 else velocity.y
		if wet>0.0 and not _dev_landing:
			# Water damps a fall continuously: keep current vertical momentum
			# and approach a sinking terminal speed instead of parking at contact.
			var sink_accel:=gravity*lerpf(1.0,0.32,wet)
			velocity.y=(normal_vertical-sink_accel*dt)/(1.0+dt*wet*absf(normal_vertical)*0.48)
		else:
			velocity.y = maxf(-descent_cap,normal_vertical-gravity*dt)
	var had_floor := is_on_floor()
	var incoming := velocity
	move_and_slide()
	var traversed_join := is_on_wall() and not _dev_flying and _cross_road_join(dt)
	if not traversed_join:
		_resolve_crash_contacts(incoming)
	if _crest_release_remaining > 0.0:
		if not is_on_floor():
			# The capsule truly left the ground. Capture this frame's resolved
			# horizontal motion once; do not supply another vertical impulse.
			_crest_airborne = true
			_crest_release_remaining = 0.0
			_motion = Vector3(velocity.x,0.0,velocity.z)
			_forward_speed = _motion.dot(-global_basis.z)
		else:
			_crest_release_remaining = maxf(0.0,_crest_release_remaining-dt)
			if _crest_release_remaining == 0.0:
				floor_snap_length = ROAD_SNAP_LENGTH
	if _crest_airborne:
		if is_on_floor():
			_crest_airborne = false
			floor_snap_length = ROAD_SNAP_LENGTH
		elif is_on_wall():
			# Carry collision's resolved momentum, not the pre-impact velocity.
			# No steering or traction reapply a cancelled wall-normal impulse.
			_motion = Vector3(velocity.x,0.0,velocity.z)
			_forward_speed = _motion.dot(-global_basis.z)
	if not _dev_flying and not _dev_landing:
		_resolve_landing_rebound(incoming,had_floor)
	if _dev_landing and is_on_floor():
		_dev_landing = false
	var planar := Vector2(get_real_velocity().x,get_real_velocity().z).length()
	var escape: Variant = _road_recovery.tick(dt,global_transform,
		next_ready and not aerial_motion and not _dev_flying and not _dev_landing
			and not _crest_airborne and _crest_release_remaining<=0.0 and wet<=0.0
			and _impact_recovery<=0.0 and _pending_rider_ejection.is_zero_approx(),
		is_on_floor(), absf(throttle)>0.35 and not opposing and not handbrake,planar,
		_road_recovery_probe,_road_recovery_clear)
	if escape is Transform3D:
		global_transform = escape
		_motion = Vector3.ZERO
		velocity = Vector3.ZERO
		_forward_speed = 0.0
		_actual_speed = 0.0
		reset_physics_interpolation()
		apply_floor_snap()
	driver.global_position = global_position + Vector3.UP * 1.65
	var lean := -_steering*atan(turn*absf(_forward_speed)/ROAD_GRAVITY) if motorcycle else -_steering*speed_ratio*0.10
	_chassis.rotation.z = lerpf(_chassis.rotation.z, lean, 1.0-exp(-7.0*dt))
	# Pitch visual chassis gently along the free trajectory, never the collider.
	var air_pitch := clampf(atan2(velocity.y,maxf(1.0,_motion.length())),-0.28,0.31) if _crest_airborne else 0.0
	if motorcycle:
		var can_align := is_on_floor() and not _dev_flying and not _crest_airborne
		# The capsule may briefly unseat at a small asphalt joint. If both
		# tires are still close to a real deck, don't snap their visual mount
		# toward a neutral airborne pose. True crest/Dev flight stays untouched.
		var visual_join := not can_align and not _dev_flying and not _dev_landing \
			and not _crest_airborne and _crest_release_remaining <= 0.0 and absf(velocity.y) < 2.5
		_align_bike_visual(dt,can_align,air_pitch,visual_join)
		_update_rider_transform()
		if not _pending_rider_ejection.is_zero_approx():
			var ejection := _pending_rider_ejection
			_pending_rider_ejection = Vector3.ZERO
			_eject_rider(ejection)
			return
	else:
		_chassis.rotation.x = lerpf(_chassis.rotation.x,air_pitch,1.0-exp(-9.0*dt))
	var measured := get_real_velocity()
	if is_on_floor() and not _bike_wheels.is_empty():
		# Render only: axle spin follows measured forward/reverse travel, not
		# throttle. Steering/lean, hull contact and all handling stay separate.
		var roll := measured.dot(global_basis.z) * dt / BIKE_TIRE_RADIUS
		_bike_wheel_spin = fposmod(_bike_wheel_spin + roll, TAU)
		for wheel: Node3D in _bike_wheels:
			wheel.rotation.x = _bike_wheel_spin
	_actual_speed = lerpf(_actual_speed,Vector2(measured.x, measured.z).length(),1.0-exp(-7.0*dt))
	var stretch := smoothstep(8.0,37.0,_actual_speed)*6.0
	_camera.fov = lerpf(_camera.fov,DRIVE_CAMERA_FOV+stretch,1.0-exp(-4.0*dt))
	_camera_arm.spring_length = lerpf(_camera_arm.spring_length,_camera_zoom_target,
		1.0-exp(-PlayerCameraRig.CAMERA_ZOOM_SMOOTH*dt))

## Resolve an actual opposing chassis contact. Surface queries and suspension
## never produce crash events. Leave tangential motion in a scrape and reflect
## only the measured normal component; there is no added propulsive kick.
func _resolve_crash_contacts(incoming: Vector3) -> void:
	if not is_on_wall():
		return
	var hits := {}
	var strongest := 0.0
	var bounce := Vector3.ZERO
	var pending_ejection := Vector3.ZERO
	var strongest_rider_impulse := 0.0
	var now := Time.get_ticks_msec()
	var soft_contact := false
	var pedestrian_loss := 0.0
	var flat_incoming := Vector3(incoming.x,0.0,incoming.z)
	for i in get_slide_collision_count():
		var contact := get_slide_collision(i)
		var surface_normal := contact.get_normal()
		if absf(surface_normal.y) >= 0.57:
			continue
		var other: Object = contact.get_collider()
		if not is_instance_valid(other):
			continue
		var normal := Vector3(surface_normal.x,0.0,surface_normal.z).normalized()
		var other_v := contact.get_collider_velocity()
		if other.has_method(&"rochester_chassis_velocity"):
			other_v = other.call(&"rochester_chassis_velocity")
		var relative := Vector3(incoming.x-other_v.x,0.0,incoming.z-other_v.z)
		var closing := -relative.dot(normal)
		if closing < BOUNCE_MIN_CLOSING_SPEED:
			continue
		var id := other.get_instance_id()
		if not hits.has(id) or closing > float(hits[id][1]):
			hits[id] = [contact,closing]
		var pedestrian := other.has_method(&"receive_rochester_impact") \
			and not other.has_method(&"receive_rochester_vehicle_impact")
		if pedestrian:
			# Transfer a small amount of speed along the incoming travel
			# vector; the capsule's side normal must not steer the chassis.
			# Repeated slides on the same actor are one contact, not new hits.
			soft_contact=true
			if now>=int(_impact_dispatch_cooldowns.get(id,0)):
				pedestrian_loss=maxf(pedestrian_loss,closing*(0.16 if motorcycle else 0.075))
			continue
		# Non-moving walls are effectively infinite mass. Movable vehicles
		# and authored breakaway fixtures use their own game inertia.
		var transfer := 1.0
		if other.has_method(&"rochester_chassis_inertia"):
			var inertia: float = other.call(&"rochester_chassis_inertia")
			transfer = inertia/maxf(0.01,inertia+rochester_chassis_inertia())
		elif other.has_method(&"rochester_fixture_inertia"):
			var inertia: float = other.call(&"rochester_fixture_inertia",contact.get_collider_shape_index())
			transfer = inertia/maxf(0.01,inertia+rochester_chassis_inertia())
		elif other is RigidBody3D and (other.collision_layer & DEBRIS_CONTACT_LAYER) != 0:
			# Native debris mass is tuned for debris simulation; use a bounded
			# share here to keep fallen hardware lighter than either chassis.
			var inertia := clampf(other.mass*0.10,0.045,0.21)
			transfer = inertia/(inertia+rochester_chassis_inertia())
		var transferred := closing*transfer
		if transferred > strongest:
			strongest = transferred
			bounce = flat_incoming+normal*transferred*1.25
		if transferred > strongest_rider_impulse:
			strongest_rider_impulse = transferred
			pending_ejection = (relative*0.36+normal*transferred*0.67).limit_length(10.0)
			pending_ejection.y = clampf(transferred*0.12,0.8,2.0)
	if strongest <= 0.0 and not soft_contact:
		_motion = Vector3(velocity.x,0.0,velocity.z)
		_forward_speed = _motion.dot(-global_basis.z)
		return
	# A simultaneous solid contact still takes precedence over a soft one.
	_motion = bounce if strongest > 0.0 else flat_incoming.move_toward(Vector3.ZERO,pedestrian_loss)
	_forward_speed = clampf(_motion.dot(-global_basis.z),-top_speed,top_speed)
	velocity.x = _motion.x
	velocity.z = _motion.z
	if strongest>0.0:
		_impact_recovery = IMPACT_CONTROL_RECOVERY
	cancel_autopilot("Autopilot off: collision")
	# Defer receiver changes until the current physics contact iteration ends.
	for id: int in _impact_dispatch_cooldowns.keys():
		if now >= _impact_dispatch_cooldowns[id]:
			_impact_dispatch_cooldowns.erase(id)
	for id: int in hits:
		if _impact_dispatch_cooldowns.has(id):
			continue
		var contact: KinematicCollision3D = hits[id][0]
		var other: Object = contact.get_collider()
		var closing: float = hits[id][1]
		if other.has_method(&"apply_rochester_vehicle_contact"):
			other.call_deferred(&"apply_rochester_vehicle_contact",contact.get_collider_shape_index(),
				contact.get_normal(),incoming,motorcycle)
		elif other.has_method(&"receive_rochester_vehicle_impact"):
			other.call_deferred(&"receive_rochester_vehicle_impact",contact.get_position(),contact.get_normal(),incoming,motorcycle)
		elif other.has_method(&"receive_rochester_impact"):
			other.call_deferred(&"receive_rochester_impact",contact.get_position(),incoming,closing)
		_impact_dispatch_cooldowns[id]=now+350
	if motorcycle and is_instance_valid(driver) and strongest_rider_impulse>=RIDER_EJECT_CLOSING_SPEED:
		_pending_rider_ejection = pending_ejection


## Physical short hop on a hard falling contact; ordinary suspension movement
## and intentional Dev landing don't trigger an impact. Use incoming vertical
## speed, never altitude or a guessed DEM height.
func _resolve_landing_rebound(incoming: Vector3, had_floor: bool) -> bool:
	var downward := -incoming.y
	if had_floor or not is_on_floor() or downward < HARD_LANDING_MIN_SPEED:
		return false
	if get_floor_normal().y<0.75 or _wheel_immersion(global_position)>0.25:
		return false
	velocity.y = minf(4.4,downward*0.24)
	floor_snap_length = 0.0
	if is_instance_valid(driver):
		_crest_release_remaining = CREST_CONTACT_WINDOW_S
		_impact_recovery = IMPACT_CONTROL_RECOVERY
		if motorcycle and downward>=BIKE_HARD_LANDING_EJECT_SPEED and _pending_rider_ejection.is_zero_approx():
			_pending_rider_ejection = Vector3(incoming.x*0.24,velocity.y,incoming.z*0.24).limit_length(9.0)
	return true


func rochester_chassis_velocity() -> Vector3:
	return Vector3(_motion.x,velocity.y,_motion.z)


func rochester_chassis_inertia() -> float:
	return 0.23 if motorcycle else 1.0


## Also invoked by a moving traffic body striking this vehicle while stopped.
func receive_rochester_vehicle_impact(_point: Vector3, normal: Vector3,
		incoming: Vector3, from_motorcycle: bool) -> void:
	if _dev_flying or _access.active:
		return
	var direction := Vector3(normal.x,0.0,normal.z).normalized()
	var closing := -(incoming-rochester_chassis_velocity()).dot(direction)
	if closing < BOUNCE_MIN_CLOSING_SPEED:
		return
	var source_inertia := 0.23 if from_motorcycle else 1.0
	var share := source_inertia/(source_inertia+rochester_chassis_inertia())
	_motion -= direction*(closing*share*1.25)
	_forward_speed = _motion.dot(-global_basis.z)
	_impact_recovery = IMPACT_CONTROL_RECOVERY
	cancel_autopilot("Autopilot off: collision")
	if not is_instance_valid(driver):
		_settling_unoccupied = true
		set_physics_process(true)
	elif motorcycle and closing*share >= RIDER_EJECT_CLOSING_SPEED*0.65:
		var ejection := _motion.limit_length(9.0)
		ejection.y = 1.5
		_eject_rider(ejection)


func _eject_rider(impulse_velocity: Vector3) -> void:
	var passenger := driver
	if not is_instance_valid(passenger):
		return
	var best := global_position+Vector3.UP*1.34
	var side := global_basis.x
	if impulse_velocity.dot(side)<0.0:
		side = -side
	for axis: Vector3 in [side,-side,Vector3.UP]:
		var candidate := best + axis*0.88
		if _access_path_clear(passenger,candidate,candidate,_player_mask):
			best = candidate
			break
	# The released capsule was carried with the bike this tick. Suppress
	# recontact with this one body until PhysicsServer has published the
	# side separation, without disabling collisions with terrain or others.
	add_collision_exception_with(passenger)
	get_tree().create_timer(0.55,false,true).timeout.connect(_clear_rider_clearance.bind(weakref(passenger)),CONNECT_ONE_SHOT)
	if not _release_driver_at(true,best,true):
		return
	# The rider and chassis now have independent trajectories. Keep this
	# tick's physical rebound, then scrub frame contact only on the ground.
	if motorcycle:
		_bike_fallen_side=-1.0 if side.dot(global_basis.x)>0.0 else 1.0
	driver_ejected.emit(passenger,impulse_velocity)
	HumanoidRagdoll.start_rider(passenger,impulse_velocity)


func _clear_rider_clearance(passenger_ref: WeakRef) -> void:
	# Map changes may retire a rider before this short-lived exception expires.
	var passenger := passenger_ref.get_ref() as CharacterBody3D
	if is_instance_valid(passenger):
		remove_collision_exception_with(passenger)


func _mount_visible_rider(player: CharacterBody3D) -> void:
	_rider_model = player.get_node_or_null("PlayerModel") as Node3D
	if not is_instance_valid(_rider_model):
		return
	_rider_previous_transform = _rider_model.transform
	_rider = BikeRider.mount(_rider_model,_chassis,_bike_saddle)
	_update_rider_transform()
	player.show()


func _update_rider_transform() -> void:
	if is_instance_valid(_rider):
		_rider.follow_bike()
	elif is_instance_valid(_rider_model):
		# Preserve unrigged/custom avatars on the ride too. They follow the
		# physical saddle, but don't get hand/foot solving on unknown bones.
		var pose := _chassis.global_basis.orthonormalized()*Basis(Vector3.UP,PI)
		var at := _bike_saddle.global_position if is_instance_valid(_bike_saddle) else _chassis.to_global(Vector3(0,0.51,0.16))
		_rider_model.global_transform = Transform3D(pose.scaled_local(_rider_previous_transform.basis.get_scale()),at + pose.y*0.10)


func _restore_rider() -> void:
	if is_instance_valid(_rider):
		_rider.restore_avatar()
	_rider = null
	if is_instance_valid(_rider_model):
		_rider_model.transform = _rider_previous_transform
	_rider_model = null


func _align_parked_bike() -> void:
	await get_tree().physics_frame
	if not is_instance_valid(driver):
		_align_bike_visual(0.0,true)


func _align_bike_visual(delta: float, supported: bool, air_pitch: float = 0.0,
		visual_join: bool = false) -> void:
	if _bike_wheels.size() != 2:
		return
	var goal_pitch := air_pitch
	var goal_heave := 0.0
	var following_surface := false
	var abrupt_join := false
	if supported or visual_join:
		var front: Node3D = _bike_wheels[0]
		var rear: Node3D = _bike_wheels[1]
		var base_front := to_global(Vector3(0,-0.18,front.position.z))
		var base_rear := to_global(Vector3(0,-0.18,rear.position.z))
		var f := RideSurface.below(self,base_front,0.60,0.85)
		var r := RideSurface.below(self,base_rear,0.60,0.85)
		if not f.is_empty() and not r.is_empty():
			var span: float = rear.position.z-front.position.z
			var height_delta: float = f.position.y-r.position.y
			if absf(height_delta) < span*0.64:
				var slope_pitch := atan2(height_delta,span)
				var ground: float = lerpf(f.position.y,r.position.y,-front.position.z/span)
				var axle_y := maxf(0.12,front.position.y)
				var lean_dot := maxf(0.76,cos(_chassis.rotation.z))
				var pitch_dot := maxf(0.82,cos(slope_pitch))
				# Tire radius is normal to the supporting slope; express it
				# vertically without making the rigid wheelbase stretch uphill.
				var tire_to_road := BIKE_TIRE_RADIUS*lean_dot/pitch_dot
				var heave := ground-global_position.y+tire_to_road-axle_y*pitch_dot*lean_dot
				if supported or (heave >= -0.23 and heave <= 0.09):
					goal_pitch = slope_pitch
					goal_heave = clampf(heave,-0.48,0.30)
					following_surface = true
					# Two nearly level decks meeting at different heights, rather
					# than ordinary sloping asphalt, need a quicker visual settle.
					var longitudinal := -global_basis.z
					var front_grade: float = absf(Vector3(f.normal).dot(longitudinal))
					var rear_grade: float = absf(Vector3(r.normal).dot(longitudinal))
					abrupt_join = absf(height_delta)>0.090 and maxf(front_grade,rear_grade)<0.04
	# Faster wheel-mesh correction after contact; physical hull, gravity and
	# launch eligibility are not affected by this render-only spring.
	var pitch_rate := 45.0 if abrupt_join else (27.0 if following_surface else 19.0)
	var heave_rate := 46.0 if abrupt_join else (33.0 if following_surface else 19.0)
	var pitch_response := 1.0 if delta <= 0.0 else 1.0-exp(-pitch_rate*delta)
	var heave_response := 1.0 if delta <= 0.0 else 1.0-exp(-heave_rate*delta)
	_bike_visual_pitch = lerpf(_bike_visual_pitch,goal_pitch,pitch_response)
	_bike_visual_heave = lerpf(_bike_visual_heave,goal_heave,heave_response)
	_chassis.rotation.x = _bike_visual_pitch
	_chassis.position.y = _bike_visual_heave
	if is_instance_valid(_headlight):
		_headlight.position = _chassis.transform*_bike_headlight_at
	if is_instance_valid(_tail_light):
		_tail_light.position = _chassis.transform*_bike_tail_light_at


## -1: unknown/no ordinary road, 0: tire-height road, 1: tire line is deeply
## embedded under driveable pavement. The top search is limited to the capsule
## itself: a comfortably clear overhead deck is not an obstruction.
func _road_recovery_probe(pose: Transform3D) -> int:
	var tire := pose.origin - Vector3.UP*0.18
	var roof := 0.61 if motorcycle else 1.12
	var hit := RideSurface.below(self,tire,roof,0.19)
	if hit.is_empty() or not RideSurface.is_ordinary_road(hit.collider as Node):
		return -1
	var offset: float=hit.position.y-tire.y
	if offset >= Recovery.MIN_BURIED_DEPTH:
		return 1
	return 0 if absf(offset)<=0.13 else -1


func _road_recovery_clear(pose: Transform3D) -> bool:
	if not world_map.ready_for_motion(pose.origin) or _road_recovery_probe(pose)!=0:
		return false
	# Test actual occupancy, including traffic, before restoring. The tiny
	# lift avoids treating normal supporting asphalt contact as penetration.
	if not is_instance_valid(_body_collision):
		return false
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape=_body_collision.shape
	q.transform=pose*_body_collision.transform
	q.transform.origin.y+=0.035
	q.collision_mask=collision_mask
	q.exclude=[get_rid()]
	return get_world_3d().direct_space_state.intersect_shape(q,1).is_empty()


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
	var lift := Vector3.UP * ROAD_SNAP_LENGTH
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
	if parking_paint.a>0.0:
		paint=parking_paint
	var silver := Color(0.28,0.37,0.45)
	var rubber := Color(0.028,0.030,0.034)
	if motorcycle:
		if _mount_optional_motorcycle_asset():
			return
		_piece(_chassis, Vector3(0.38,0.35,1.40), Vector3(0,0.22,0), paint)
		_piece(_chassis, Vector3(0.34,0.16,0.60), Vector3(0,0.49,0.13), rubber)
		_piece(_chassis, Vector3(0.78,0.07,0.07), Vector3(0,0.73,-0.52), silver)
		_bike_saddle = Marker3D.new()
		_bike_saddle.position = Vector3(0,0.58,0.17)
		_chassis.add_child(_bike_saddle)
		for z: float in [-0.82,0.82]:
			_wheel(Vector3(0,-0.12,z), 0.34, 0.13, rubber)
		_piece(_chassis, Vector3(0.25,0.14,0.08), Vector3(0,0.39,-0.86), Color(0.9,0.94,1.0), true)
		_make_tail_lens(Vector3(0.20,0.09,0.09),Vector3(0,0.37,0.88))
	else:
		if not _mount_optional_sedan_asset():
			_make_sedan_fallback(paint,rubber)


func _mount_optional_motorcycle_asset() -> bool:
	if not ResourceLoader.exists(BIKE_VISUAL_PATH,"PackedScene"):
		return false
	var packed := load(BIKE_VISUAL_PATH) as PackedScene
	if packed == null:
		return false
	var visual := packed.instantiate() as Node3D
	if visual == null:
		return false
	var front_wheel := visual.find_child("FrontWheel",true,false) as Node3D
	var rear_wheel := visual.find_child("RearWheel",true,false) as Node3D
	var head := visual.find_child("HeadlightSocket",true,false) as Marker3D
	var tail := visual.find_child("TailLightSocket",true,false) as Marker3D
	var seat := visual.find_child("RideSaddle",true,false) as Marker3D
	var front_lens := _copy_bike_lens(visual.find_child("FrontLens",true,false) as MeshInstance3D)
	var tail_lens := _copy_bike_lens(visual.find_child("TailLens",true,false) as MeshInstance3D)
	if front_wheel == null or rear_wheel == null or head == null or tail == null or seat == null \
			or front_lens == null or tail_lens == null:
		visual.free()
		push_warning("Rochester motorcycle visual is incomplete; using its drivable fallback.")
		return false
	_chassis.add_child(visual)
	_bike_headlight_at = _chassis.to_local(head.global_position)
	_bike_tail_light_at = _chassis.to_local(tail.global_position)
	_bike_wheels.assign([front_wheel,rear_wheel])
	_bike_front_lens = front_lens
	_bike_saddle = seat
	_tail_lenses.append(tail_lens)
	return true


func _copy_bike_lens(node: MeshInstance3D) -> StandardMaterial3D:
	if node == null or node.mesh == null or node.mesh.get_surface_count() != 1:
		return null
	var material := node.mesh.surface_get_material(0) as StandardMaterial3D
	if material == null:
		return null
	var lens := material.duplicate() as StandardMaterial3D
	node.set_surface_override_material(0,lens)
	return lens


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
	if parking_paint.a>0.0:
		var colors:Dictionary={}
		for part:MeshInstance3D in visual.find_children("*","MeshInstance3D",true,false):
			if part.mesh==null:
				continue
			for i in part.mesh.get_surface_count():
				var base:=part.mesh.surface_get_material(i) as StandardMaterial3D
				if base==null or not base.resource_name.begins_with("Spectral Blue"):
					continue
				if not colors.has(base):
					var coat:=base.duplicate() as StandardMaterial3D
					coat.albedo_color=parking_paint
					colors[base]=coat
				part.set_surface_override_material(i,colors[base])
	_cockpit_eye = anchor
	_driver_seat = visual.find_child("DriverSeat",true,false) as Marker3D
	_doors[0] = visual.find_child("DoorLeft",true,false) as Node3D
	_doors[1] = visual.find_child("DoorRight",true,false) as Node3D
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
		var hinge := Node3D.new()
		hinge.position = Vector3(side*0.80,0.57,-0.65)
		_chassis.add_child(hinge)
		_piece(hinge,Vector3(0.10,0.27,1.38),Vector3(0,0,0.69),paint)
		_doors[0 if side < 0.0 else 1] = hinge
		_pillar(Vector3(side*0.76,0.63,-0.83),Vector3(side*0.70,1.25,-0.02),paint)
		_pillar(Vector3(side*0.75,0.59,1.04),Vector3(side*0.70,1.25,0.84),paint)
		_piece(_chassis,Vector3(0.42,0.37,0.15),Vector3(side*0.39,0.74,0.65),cloth)
		for z: float in [-1.30,1.33]:
			_wheel(Vector3(side*0.84,-0.10,z),0.37,0.24,rubber)
		_piece(_chassis,Vector3(0.33,0.15,0.08),Vector3(side*0.56,0.29,-2.10),Color(0.93,0.94,1.0),true)
		_make_tail_lens(Vector3(0.33,0.15,0.08),Vector3(side*0.56,0.31,2.10))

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
	_driver_seat = Marker3D.new()
	_driver_seat.position = Vector3(-0.39,0.53,0.27)
	_chassis.add_child(_driver_seat)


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


func _make_tail_lens(size: Vector3, at: Vector3) -> void:
	var lens := _piece(_chassis,size,at,Color(0.93,0.085,0.12),true)
	_tail_lenses.append(lens.material_override as StandardMaterial3D)


func _piece(parent: Node3D, size: Vector3, at: Vector3, color: Color, emissive: bool = false) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = size
	mi.mesh = box
	mi.position = at
	mi.material_override = _make_material(color, emissive)
	parent.add_child(mi)
	return mi


func _make_material(color: Color, emissive: bool) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.roughness = 0.65
	mat.emission_enabled = emissive
	mat.emission = color
	return mat
