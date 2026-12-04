extends Node3D

const Layout := preload("res://ff27/airports/kroc/layout.gd")
const Runtime := preload("res://ff27/airports/kroc/runtime.gd")
const Scenery := preload("res://ff27/airports/kroc/scenery.gd")
const Surface := preload("res://ff27/airports/kroc/surface.gd")
const Ephemeris := preload("res://ff27/scripts/rochester/rochester_ephemeris.gd")
const WindowLights := preload("res://ff27/scripts/rochester/rochester_window_light_bus.gd")
const ENTER_RANGE := 24.0
const SCENERY_LOAD := 3100.0
const SCENERY_EVICT := 3500.0
var runtime: Runtime
var scenery: Scenery
var _grade: Surface
var _clock: DayNightCycle
var _camera: Camera3D
var _prior_camera: Camera3D
var _viewer: CharacterBody3D
var _airport_outline := PackedVector2Array()
var last_seconds := 0.0


func _ready() -> void:
	position = Vector3(Layout.WORLD_ORIGIN.x,0,Layout.WORLD_ORIGIN.y)
	# Clearance envelope for generated trees/buildings around the field and apron.
	for p in Layout.taxi([[67,975],[300,489],[305,409],[379,308],[489,322],
			[550,294],[632,296],[846,449],[845,519],[790,606],[610,744],[446,811],[128,997]]):
		_airport_outline.append(Vector2(p.x,p.z)+Layout.WORLD_ORIGIN)


func reserves(p: Vector2,extent: Vector2 = Vector2.ZERO) -> bool:
	if p.distance_squared_to(Layout.WORLD_ORIGIN)>2600.0*2600.0:
		return false
	if Geometry2D.is_point_in_polygon(p,_airport_outline):
		return true
	if extent!=Vector2.ZERO:
		for corner in [Vector2(-1,-1),Vector2(-1,1),Vector2(1,1),Vector2(1,-1)]:
			if Geometry2D.is_point_in_polygon(p+extent*corner,_airport_outline):
				return true
	return false


func at_door(p: Vector3) -> bool:
	return Vector2(p.x,p.z).distance_to(Layout.entrance()) <= ENTER_RANGE


func observing() -> bool:
	return is_instance_valid(_viewer)


func interact(player: CharacterBody3D) -> bool:
	if observing():
		leave_observatory()
		return true
	if not at_door(player.global_position) or not player.is_input_enabled() or not is_instance_valid(scenery):
		return false
	_prior_camera = get_viewport().get_camera_3d()
	_viewer = player
	_viewer.set_input_enabled(false)
	_camera = Camera3D.new()
	_camera.name = "ObservatoryView"
	_camera.near = 1.5
	_camera.far = 10000
	add_child(_camera)
	var eye := Layout.lookout()
	eye.y += _grade.height(eye)
	_camera.position = eye
	_aim()
	_camera.make_current()
	return true


func leave_observatory() -> void:
	if is_instance_valid(_prior_camera):
		_prior_camera.make_current()
	if is_instance_valid(_camera):
		_camera.queue_free()
	if is_instance_valid(_viewer):
		_viewer.set_input_enabled(true)
	_viewer = null
	_camera = null
	_prior_camera = null


func _aim() -> void:
	var target := Layout.chart(490,493)
	target.y = _grade.height(target)
	if is_instance_valid(runtime):
		for actor in runtime.aircraft:
			if actor.visible:
				target = actor.position
				break
	target.y += 2
	var distance_m := _camera.position.distance_to(target)
	_camera.fov = clampf(rad_to_deg(2*atan(110.0/maxf(1.0,distance_m))),8,54)
	_camera.look_at(to_global(target))


func tick(observer: Vector3) -> void:
	var d := Vector2(observer.x,observer.z).distance_to(Layout.WORLD_ORIGIN)
	if d>Runtime.CULL_RANGE:
		if is_instance_valid(runtime):
			runtime.queue_free()
			runtime = null
		_evict_scenery()
		return
	if not is_instance_valid(_clock):
		_clock = get_tree().get_first_node_in_group("day_night") as DayNightCycle
	if not is_instance_valid(_clock):
		return
	var utc := _clock.rochester_utc_seconds()
	if not is_finite(utc):
		return
	last_seconds = 22.0+(utc-Ephemeris.START_UTC)*_clock.cycle_duration/86400.0
	if not _grade:
		_grade = Surface.new(get_parent().elevation_at)
	if not is_instance_valid(runtime):
		runtime = Runtime.new()
		runtime.grade = _grade
		add_child(runtime)
	runtime.present(last_seconds,observer)
	if d<SCENERY_LOAD and not is_instance_valid(scenery):
		scenery = Scenery.new()
		scenery.grade = _grade
		scenery.pavement.asphalt = preload("res://ff27/assets/rochester_surfaces/asphalt_floor.webp")
		scenery.pavement.concrete = preload("res://ff27/assets/rochester_surfaces/smooth_concrete_floor.webp")
		add_child(scenery)
	elif d>SCENERY_EVICT:
		_evict_scenery()
	if is_instance_valid(scenery):
		scenery.set_light_strength(WindowLights.for_clock(_clock)*2.0)
	if observing():
		_aim()


func _evict_scenery() -> void:
	if observing():
		leave_observatory()
	if is_instance_valid(scenery):
		scenery.queue_free()
		scenery = null
