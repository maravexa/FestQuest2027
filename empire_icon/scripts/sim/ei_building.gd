## EIBuilding — a placed RTS building (command center, camp, or tent) in the 3D world.
##
## Handles construction progress, HP, and (for the command center) a production queue that spawns
## villagers and fighters. Resource camps are passive drop-off points; tents/HQ contribute to the
## population cap when finished. Like EIUnit, it talks to the match via a `world` reference.
class_name EIBuilding
extends Node3D

const CONSTRUCT_ALPHA: float = 0.45

var def: EIBuildingDef = null
var faction: int = 0
var is_player: bool = false
var world = null  # EIWorld

var max_hp: int = 400
var current_hp: int = 400
var under_construction: bool = true
var build_remaining: float = 0.0

## Production queue entries: {card: CardDefinition, time: float, pop: int}
var _queue: Array[Dictionary] = []
var _produce_remaining: float = 0.0
## Where freshly produced units are told to gather/stand.
var rally_point: Vector3 = Vector3.ZERO

## Units garrisoned inside (outpost = fighters, farm = villagers).
var garrisoned: Array = []
## Fractional shot/food accumulators (production scales with garrison count).
var _fire_accum: float = 0.0
var _food_accum: float = 0.0

var selected: bool = false
var _model: Node3D = null
var _select_ring: MeshInstance3D = null


func setup(building_def: EIBuildingDef, faction_id: int, player_owned: bool, world_ref, instant: bool = false) -> void:
	def = building_def
	faction = faction_id
	is_player = player_owned
	world = world_ref
	max_hp = building_def.hp
	current_hp = max_hp if instant else maxi(int(max_hp * 0.1), 1)
	under_construction = not instant
	build_remaining = 0.0 if instant else building_def.build_time
	rally_point = global_position
	_build_visual()
	if not under_construction:
		_apply_finished()


func _build_visual() -> void:
	var fill: Color = Constants.GUILD_FILL_COLORS.get(faction, Color(0.5, 0.5, 0.5))
	var edge: Color = Color(0.85, 0.85, 0.85)
	var size: float = def.footprint
	var height: float = def.model_height if def.model_height > 0.0 else size * 1.2
	_model = UnitModelFactory.build_primitive(def.model_shape, fill, edge, height, size)
	add_child(_model)
	_select_ring = _make_select_ring(size + 0.4)
	add_child(_select_ring)
	_select_ring.visible = false
	_apply_construction_look()


func _make_select_ring(radius: float) -> MeshInstance3D:
	var torus := TorusMesh.new()
	torus.inner_radius = radius
	torus.outer_radius = radius + 0.18
	torus.rings = 16
	torus.ring_segments = 6
	var mi := MeshInstance3D.new()
	mi.mesh = torus
	mi.position = Vector3(0.0, 0.05, 0.0)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.2, 1.0, 0.3) if is_player else Color(1.0, 0.3, 0.2)
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mi.material_override = mat
	return mi


func _apply_construction_look() -> void:
	if _model == null:
		return
	var alpha: float = CONSTRUCT_ALPHA if under_construction else 1.0
	for child in _model.get_children():
		if child is MeshInstance3D and child.material_override is StandardMaterial3D:
			var mat: StandardMaterial3D = child.material_override
			if under_construction:
				mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
				mat.albedo_color.a = alpha
			else:
				mat.transparency = BaseMaterial3D.TRANSPARENCY_DISABLED
				mat.albedo_color.a = 1.0


func set_selected(v: bool) -> void:
	selected = v
	if _select_ring != null:
		_select_ring.visible = v


func is_alive() -> bool:
	return current_hp > 0


func take_hit(dmg: int, _attacker = null) -> void:
	current_hp -= maxi(dmg, 0)
	if current_hp <= 0:
		_die()


func _die() -> void:
	_release_garrison()
	if world != null and world.has_method("report_building_died"):
		world.report_building_died(self)
	queue_free()


func is_command_center() -> bool:
	return def != null and def.is_command_center


# ---------------------------------------------------------------------------
# Garrison (outpost = fighters → projectiles; farm = villagers → food)
# ---------------------------------------------------------------------------

func garrison_kind() -> int:
	return def.garrison_kind if def != null else EIBuildingDef.Garrison.NONE


func garrison_count() -> int:
	return garrisoned.size()


func garrison_capacity() -> int:
	return def.garrison_capacity if def != null else 0


## True if `unit` may garrison here right now (kind matches, has room, finished, same faction).
func can_garrison(unit) -> bool:
	if def == null or def.garrison_kind == EIBuildingDef.Garrison.NONE:
		return false
	if under_construction or unit == null or not is_instance_valid(unit):
		return false
	if unit.faction != faction or not unit.is_alive() or unit.garrisoned:
		return false
	if garrisoned.size() >= def.garrison_capacity:
		return false
	match def.garrison_kind:
		EIBuildingDef.Garrison.FIGHTER:
			return unit.role != EIUnit.Role.VILLAGER  # fighters + heroes man an outpost
		EIBuildingDef.Garrison.VILLAGER:
			return unit.role == EIUnit.Role.VILLAGER   # villagers work a farm
		_:
			return false


## Garrison `unit`. Returns true on success.
func garrison(unit) -> bool:
	if not can_garrison(unit):
		return false
	garrisoned.append(unit)
	unit.enter_garrison(self)
	return true


## Release every garrisoned unit around the building (called when it is destroyed).
func _release_garrison() -> void:
	var n: int = garrisoned.size()
	for i in range(n):
		var u = garrisoned[i]
		if u != null and is_instance_valid(u):
			var ang: float = TAU * float(i) / float(maxi(n, 1))
			var ring: float = def.footprint + 1.6
			var pos: Vector3 = global_position + Vector3(cos(ang) * ring, 0.0, sin(ang) * ring)
			u.leave_garrison(pos)
	garrisoned.clear()


## Prune freed garrisoned units (defensive — garrisoned units are invulnerable so this is rare).
func _prune_garrison() -> void:
	var alive: Array = []
	for u in garrisoned:
		if u != null and is_instance_valid(u) and u.is_alive():
			alive.append(u)
	if alive.size() != garrisoned.size():
		garrisoned = alive


# ---------------------------------------------------------------------------
# Production (command center)
# ---------------------------------------------------------------------------

func enqueue(card: CardDefinition, build_time: float, pop: int) -> void:
	_queue.append({"card": card, "time": build_time, "pop": pop})
	if _produce_remaining <= 0.0:
		_advance_queue()


func queue_size() -> int:
	return _queue.size()


func _advance_queue() -> void:
	if _queue.is_empty():
		_produce_remaining = 0.0
		return
	_produce_remaining = float(_queue[0]["time"])


# ---------------------------------------------------------------------------
# Tick
# ---------------------------------------------------------------------------

func _process(delta: float) -> void:
	if under_construction:
		build_remaining -= delta
		if build_remaining <= 0.0:
			under_construction = false
			current_hp = max_hp  # finished buildings come up to full health
			_apply_construction_look()
			_apply_finished()
		return

	# Garrison output: outposts fire projectiles, farms produce food. Both scale with the count.
	if def != null and def.garrison_kind != EIBuildingDef.Garrison.NONE and not garrisoned.is_empty():
		_prune_garrison()
		match def.garrison_kind:
			EIBuildingDef.Garrison.FIGHTER:
				_tick_outpost_fire(delta)
			EIBuildingDef.Garrison.VILLAGER:
				_tick_farm_production(delta)

	if _queue.is_empty():
		return
	_produce_remaining -= delta
	if _produce_remaining <= 0.0:
		var entry: Dictionary = _queue.pop_front()
		_spawn_produced(entry)
		_advance_queue()


## One projectile per garrisoned fighter per fire_interval seconds → DPS scales with the count.
func _tick_outpost_fire(delta: float) -> void:
	var count: int = garrisoned.size()
	if count <= 0 or def.fire_interval <= 0.0:
		return
	_fire_accum += float(count) * delta / def.fire_interval
	# Never bank more than one full volley, so an outpost can't burst after sitting idle.
	_fire_accum = minf(_fire_accum, float(count))
	while _fire_accum >= 1.0:
		if not _fire_one_projectile():
			_fire_accum = 0.0  # no target in range — don't hoard shots
			break
		_fire_accum -= 1.0


func _fire_one_projectile() -> bool:
	if world == null or not world.has_method("acquire_enemy_unit"):
		return false
	var target = world.acquire_enemy_unit(faction, global_position, def.attack_range)
	if target == null or not is_instance_valid(target):
		return false
	if world.has_method("spawn_projectile"):
		var color: Color = Constants.GUILD_FILL_COLORS.get(faction, Color(1.0, 0.85, 0.3))
		var muzzle: Vector3 = global_position + Vector3(0.0, def.model_height if def.model_height > 0.0 else 2.0, 0.0)
		world.spawn_projectile(muzzle, target, def.projectile_damage, color)
	return true


## Food/sec scales with the garrisoned villager count; deposited into the faction economy.
func _tick_farm_production(delta: float) -> void:
	var count: int = garrisoned.size()
	if count <= 0 or def.food_per_villager <= 0.0:
		return
	_food_accum += float(count) * def.food_per_villager * delta
	if _food_accum >= 1.0:
		var whole: int = int(floor(_food_accum))
		_food_accum -= float(whole)
		if world != null and world.has_method("deposit"):
			world.deposit(faction, EILibrary.ResourceKind.FOOD, whole)


func _spawn_produced(entry: Dictionary) -> void:
	if world == null or not world.has_method("spawn_unit"):
		return
	var spawn_pos: Vector3 = global_position + Vector3(def.footprint + 1.5, 0.0, 0.0)
	var unit = world.spawn_unit(entry["card"], faction, is_player, spawn_pos)
	if unit != null and rally_point != global_position:
		unit.command_move(rally_point)


func _apply_finished() -> void:
	if world != null and world.has_method("on_building_finished"):
		world.on_building_finished(self)
