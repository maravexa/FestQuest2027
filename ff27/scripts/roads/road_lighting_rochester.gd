## Rochester-only lighting pilot for downtown and the westbound I-490 bridge.
## Both sites share one night-light budget.
## A later road graph baker can feed placements without changing the light pool.
extends Node3D

const BRIDGE_PATH := [
	Vector2(5185.21, 1189.05), Vector2(5243.26, 1209.82),
	Vector2(5310.01, 1233.86), Vector2(5321.70, 1238.06)
]
const WEST_MAIN_PATH := [
	Vector2(-143.43, -268.78), Vector2(-88.06, -285.06), Vector2(-61.94, -292.81)
]
const LAMP_SPACING_M := 23.0
const POLE_HEIGHT_M := 6.0
const OUTREACH_M := 3.45
const SPOT_RANGE_M := 7.7
const SPOT_ANGLE_DEG := 34.0
# Stronger pools without enlarging the cone or increasing the light budget.
const SPOT_ENERGY := 12.0
const LIGHT_BUDGET := 3
const LIGHT_DISTANCE_M := 96.0
const VISUAL_DISTANCE_M := 200.0
const CELL_M := 64.0
const REFRESH_SEC := 0.15

var _cycle: DayNightCycle
var _night := false
var _elapsed := 0.0
var _spots: Array[SpotLight3D] = []
var _assignments: Array[int] = []
var _fixtures: Array[Dictionary] = []
var _fixture_cells: Dictionary = {}
var _lamp_material: StandardMaterial3D


func _ready() -> void:
	# Child _ready runs before the streamed map parent is initialized.
	call_deferred("_start")


func _start() -> void:
	var map := get_parent()
	if not is_instance_valid(map) or not map.has_method("is_content_ready") or not map.is_content_ready():
		return
	_build_path(map, BRIDGE_PATH, 1.0, "I-490", 4.8)
	_build_path(map, WEST_MAIN_PATH, 0.0, "West Main Street", 6.5)
	if _fixtures.is_empty():
		return
	_build_visuals()
	for i in LIGHT_BUDGET:
		var light := SpotLight3D.new()
		light.name = "RoadSpot%d" % i
		light.rotation_degrees.x = -90.0
		light.spot_range = SPOT_RANGE_M
		light.spot_angle = SPOT_ANGLE_DEG
		light.spot_attenuation = 1.20
		light.spot_angle_attenuation = 1.1
		light.light_energy = SPOT_ENERGY
		light.light_color = Color(1.0, 0.85, 0.65)
		light.shadow_enabled = false
		light.hide()
		add_child(light)
		_spots.append(light)
		_assignments.append(-1)
	_elapsed = REFRESH_SEC
	_link_clock()


func _build_path(map: Node3D, path: Array, level: float, street: String, offset: float) -> void:
	var traversed := 0.0
	# Offset the pattern so the production overpass lies in a light footprint.
	var station := 17.0
	for i in range(1, path.size()):
		var a: Vector2 = path[i - 1]
		var b: Vector2 = path[i]
		var length := a.distance_to(b)
		var across := (b - a).normalized().orthogonal()
		while station < traversed + length:
			var p := a.lerp(b, (station - traversed)/length)
			var deck_y: float = map._deck_height(p, level, street)
			var target := Vector3(p.x, deck_y, p.y)
			if map.street_at(target) == street:
				var outward := Vector3(across.x, 0, across.y)
				var base := target + outward*offset
				var head := base + Vector3.UP*POLE_HEIGHT_M - outward*OUTREACH_M
				var cell := Vector2i(floori(base.x/CELL_M), floori(base.z/CELL_M))
				_fixtures.append({"base": base, "head": head, "outward": outward, "cell": cell, "street": street})
			station += LAMP_SPACING_M
		traversed += length


func _build_visuals() -> void:
	var pole_material := StandardMaterial3D.new()
	pole_material.albedo_color = Color(0.25, 0.29, 0.30)
	pole_material.roughness = 0.65
	_lamp_material = StandardMaterial3D.new()
	_lamp_material.albedo_color = Color(0.78, 0.71, 0.6)
	_lamp_material.emission = Color(1.0, 0.78, 0.52)
	_lamp_material.emission_energy_multiplier = 2.0
	var body_mesh := BoxMesh.new()
	body_mesh.material = pole_material
	var lens_mesh := BoxMesh.new()
	lens_mesh.material = _lamp_material
	var by_cell := {}
	for fixture in _fixtures:
		var cell: Vector2i = fixture.cell
		if not by_cell.has(cell):
			by_cell[cell] = []
		by_cell[cell].append(fixture)
	for cell: Vector2i in by_cell:
		var group := Node3D.new()
		group.name = "Fixtures_%d_%d" % [cell.x, cell.y]
		add_child(group)
		group.hide()
		_fixture_cells[cell] = group
		var frames: Array[Transform3D] = []
		var lenses: Array[Transform3D] = []
		for fixture: Dictionary in by_cell[cell]:
			var base: Vector3 = fixture.base
			var head: Vector3 = fixture.head
			var outward: Vector3 = fixture.outward
			var arm_basis := Basis.looking_at(outward)
			frames.append(Transform3D(Basis.from_scale(Vector3(0.22, POLE_HEIGHT_M, 0.22)),
				base + Vector3.UP*POLE_HEIGHT_M*0.5))
			frames.append(Transform3D(arm_basis.scaled_local(Vector3(0.18, 0.18, OUTREACH_M)),
				head + outward*OUTREACH_M*0.5))
			lenses.append(Transform3D(arm_basis.scaled_local(Vector3(0.46, 0.14, 0.68)), head))
		_add_batch(group, body_mesh, frames)
		_add_batch(group, lens_mesh, lenses)


func _add_batch(parent: Node3D, mesh: Mesh, frames: Array[Transform3D]) -> void:
	var instances := MultiMesh.new()
	instances.transform_format = MultiMesh.TRANSFORM_3D
	instances.mesh = mesh
	instances.instance_count = frames.size()
	for i in frames.size():
		instances.set_instance_transform(i, frames[i])
	var batch := MultiMeshInstance3D.new()
	batch.multimesh = instances
	batch.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(batch)


func _link_clock() -> void:
	if is_instance_valid(_cycle):
		return
	_cycle = get_tree().get_first_node_in_group("day_night") as DayNightCycle
	if not is_instance_valid(_cycle):
		return
	_cycle.phase_changed.connect(_on_phase)
	_on_phase(_cycle._get_phase_name())


func _on_phase(phase: String) -> void:
	_night = phase == "night"
	_lamp_material.emission_enabled = _night
	if not _night:
		_disable_spots()
	_elapsed = REFRESH_SEC


func _process(delta: float) -> void:
	if _fixtures.is_empty():
		return
	_elapsed += delta
	if _elapsed < REFRESH_SEC:
		return
	_elapsed = 0.0
	_link_clock()
	var camera := get_viewport().get_camera_3d()
	if not is_instance_valid(camera):
		_disable_spots()
		return
	_refresh(camera.global_position)


func _refresh(world_observer: Vector3) -> void:
	var observer := to_local(world_observer)
	for cell: Vector2i in _fixture_cells:
		var midpoint := (Vector2(cell) + Vector2.ONE*0.5)*CELL_M
		_fixture_cells[cell].visible = midpoint.distance_squared_to(Vector2(observer.x, observer.z)) < VISUAL_DISTANCE_M*VISUAL_DISTANCE_M
	if not _night:
		return
	var candidates: Array[Dictionary] = []
	for i in _fixtures.size():
		var d := observer.distance_squared_to(_fixtures[i].head)
		if d <= LIGHT_DISTANCE_M*LIGHT_DISTANCE_M:
			# A small keep-alive margin avoids exchanging equal-distance fixtures.
			candidates.append({"id": i, "d": d*0.90 if _assignments.has(i) else d})
	candidates.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return a.d < b.d if not is_equal_approx(a.d, b.d) else a.id < b.id)
	var desired: Array[int] = []
	for i in mini(candidates.size(), LIGHT_BUDGET):
		desired.append(candidates[i].id)
	for i in _assignments.size():
		if not desired.has(_assignments[i]):
			_assignments[i] = -1
			_spots[i].hide()
	for id in desired:
		if _assignments.has(id):
			continue
		var slot := _assignments.find(-1)
		_assignments[slot] = id
		_spots[slot].position = _fixtures[id].head
		_spots[slot].show()


func _disable_spots() -> void:
	for i in _spots.size():
		_spots[i].hide()
		_assignments[i] = -1
