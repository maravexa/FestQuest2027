## EIWorld — the 3D match field: ground, lighting, resource scatter, buildings, and units, plus
## the helper API every sim object calls (height sampling, spawning, camp lookup, target
## acquisition, area effects, win/lose). Lives inside the match's own SubViewport (own_world_3d)
## so it never touches the FF27 base world.
##
## Terrain is a flat ground plane for this bootstrap (robust + consistent picking; the editor
## isn't available to bake a TerrainGenerator collider here). get_height_at() is the seam to swap
## in real heightmapped terrain later. Resource nodes are tinted primitives (EIResourceNode) — the
## seam to swap in the FF27 harvestable prop scenes.
class_name EIWorld
extends Node3D

signal match_over(player_won: bool)
signal factions_ready

var half_size: float = 60.0
var player_faction: int = Constants.GuildFaction.IMPERIAL_LEGION
var enemy_faction: int = Constants.GuildFaction.SHADOW_LEGION

var _rng := RandomNumberGenerator.new()
var _units: Array[EIUnit] = []
var _buildings: Array[EIBuilding] = []
var _resource_nodes: Array[EIResourceNode] = []
var _faction_states: Dictionary = {}  # faction int → EIFactionState
var _ai: EIAIController = null
var _content_root: Node3D = null
var _over: bool = false


# ---------------------------------------------------------------------------
# Build
# ---------------------------------------------------------------------------

func build_match(map: Dictionary, player_guild: int, enemy_guild: int, hero_deck: Array, ai_personality: int) -> void:
	half_size = float(map.get("half_size", 60.0))
	player_faction = player_guild
	enemy_faction = enemy_guild
	if enemy_faction == player_faction:
		enemy_faction = (player_faction + 3) % 6  # ensure a distinct S25 guild
	_rng.seed = int(map.get("seed", 12345))

	_content_root = Node3D.new()
	_content_root.name = "Content"
	add_child(_content_root)

	_build_environment()
	_build_ground()
	_scatter_resources(int(map.get("resource_nodes", 60)))

	# Player side (negative corner), enemy side (positive corner).
	var p_hq := Vector3(-half_size * 0.7, 0.0, -half_size * 0.7)
	var e_hq := Vector3(half_size * 0.7, 0.0, half_size * 0.7)
	_setup_faction(player_faction, true, hero_deck, p_hq)
	_setup_faction(enemy_faction, false, [], e_hq)

	# AI on the enemy side.
	_ai = EIAIController.new()
	_ai.setup(_faction_states[enemy_faction], self, ai_personality)
	factions_ready.emit()


func _build_environment() -> void:
	var light := DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-55.0, -45.0, 0.0)
	light.light_energy = 1.1
	add_child(light)

	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color(0.45, 0.62, 0.85)
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color(0.55, 0.58, 0.62)
	e.ambient_light_energy = 1.0
	e.fog_enabled = true
	e.fog_light_color = Color(0.6, 0.72, 0.9)
	e.fog_density = 0.004
	env.environment = e
	add_child(env)


func _build_ground() -> void:
	var plane := PlaneMesh.new()
	plane.size = Vector2(half_size * 2.2, half_size * 2.2)
	var mi := MeshInstance3D.new()
	mi.name = "Ground"
	mi.mesh = plane
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.34, 0.45, 0.27)
	mat.roughness = 1.0
	mi.material_override = mat
	_content_root.add_child(mi)


func _scatter_resources(count: int) -> void:
	for _i in range(count):
		var pos := Vector3(
			_rng.randf_range(-half_size, half_size), 0.0,
			_rng.randf_range(-half_size, half_size))
		# Bias resource type: forests/food in the green band, ore/stone outward.
		var dist: float = Vector2(pos.x, pos.z).length() / half_size
		var roll: float = _rng.randf()
		var res: int
		if dist < 0.45:
			res = EILibrary.Resource.FOOD if roll < 0.5 else EILibrary.Resource.WOOD
		elif dist < 0.8:
			res = EILibrary.Resource.WOOD if roll < 0.55 else EILibrary.Resource.STONE
		else:
			res = EILibrary.Resource.STONE if roll < 0.55 else EILibrary.Resource.METAL
		_spawn_resource_node(res, pos)


func _spawn_resource_node(res: int, pos: Vector3) -> void:
	var node := EIResourceNode.new()
	_content_root.add_child(node)
	node.global_position = Vector3(pos.x, get_height_at(pos.x, pos.z), pos.z)
	node.setup(res, int(EILibrary.NODE_AMOUNT.get(res, 200)))
	node.tree_exited.connect(func(): _resource_nodes.erase(node))
	_resource_nodes.append(node)


func _setup_faction(guild: int, is_player: bool, hero_deck: Array, hq_pos: Vector3) -> void:
	var fs := EIFactionState.new()
	fs.world = self
	fs.configure(guild, is_player, hero_deck)
	_faction_states[guild] = fs

	# Command center (instant at start).
	var hq := place_building(EILibrary.building_def(&"command_center"), guild, is_player, hq_pos, true)
	fs.hq = hq

	# Wire civ-tier listeners: each level-up unlocks two god abilities + summons a hero.
	fs.civ.levelup_finished.connect(func(tier: int):
		fs.god.unlock_for_tier(tier)
		fs.summon_hero_for_tier(tier))

	# Three starting villagers.
	for i in range(3):
		var angle: float = float(i) * 0.7
		var vpos: Vector3 = hq_pos + Vector3(cos(angle) * 4.0, 0.0, sin(angle) * 4.0 + 4.0)
		var cost: int = EILibrary.pop_cost_for(Constants.Rarity.COMMON)
		fs.economy.add_pop_used(cost)
		var v := spawn_unit(fs.villager_card(), guild, is_player, vpos)
		if not is_player and v != null:
			var node := nearest_resource_node(vpos, -1)
			if node != null:
				v.command_gather(node)

	# Summon the first hero (COMMON tier).
	fs.summon_hero_for_tier(Constants.Rarity.COMMON)


# ---------------------------------------------------------------------------
# Spawning / placement
# ---------------------------------------------------------------------------

func spawn_unit(card: CardDefinition, faction: int, is_player: bool, pos: Vector3) -> EIUnit:
	var u := EIUnit.new()
	_content_root.add_child(u)
	u.global_position = Vector3(pos.x, get_height_at(pos.x, pos.z), pos.z)
	u.setup(card, faction, is_player, self)
	_units.append(u)
	return u


func place_building(def: EIBuildingDef, faction: int, is_player: bool, pos: Vector3, instant: bool = false) -> EIBuilding:
	var b := EIBuilding.new()
	_content_root.add_child(b)
	b.global_position = Vector3(pos.x, get_height_at(pos.x, pos.z), pos.z)
	b.setup(def, faction, is_player, self, instant)
	_buildings.append(b)
	return b


# ---------------------------------------------------------------------------
# Sim helper API (called by EIUnit / EIBuilding / EIAIController / EIGodAbilities)
# ---------------------------------------------------------------------------

func get_height_at(_x: float, _z: float) -> float:
	return 0.0  # flat field (seam for real terrain later)


func in_bounds(pos: Vector3) -> bool:
	return absf(pos.x) <= half_size and absf(pos.z) <= half_size


## True if a building of the given footprint can be placed at pos (in-bounds and not overlapping
## an existing building or resource node).
func can_place_building(pos: Vector3, footprint: float) -> bool:
	if not in_bounds(pos):
		return false
	for b in _buildings:
		if not is_instance_valid(b):
			continue
		if b.global_position.distance_to(pos) < (footprint + b.def.footprint):
			return false
	for n in _resource_nodes:
		if is_instance_valid(n) and n.global_position.distance_to(pos) < footprint + 0.8:
			return false
	return true


func player_economy() -> EIEconomy:
	return economy(player_faction)


func player_state() -> EIFactionState:
	return faction_state(player_faction)


func get_all_buildings() -> Array[EIBuilding]:
	var out: Array[EIBuilding] = []
	for b in _buildings:
		if is_instance_valid(b):
			out.append(b)
	return out


func get_resource_nodes() -> Array[EIResourceNode]:
	var out: Array[EIResourceNode] = []
	for n in _resource_nodes:
		if is_instance_valid(n) and n.has_amount():
			out.append(n)
	return out


func faction_state(faction: int) -> EIFactionState:
	return _faction_states.get(faction, null)


func economy(faction: int) -> EIEconomy:
	var fs: EIFactionState = faction_state(faction)
	return fs.economy if fs != null else null


func deposit(faction: int, res: int, amount: int) -> void:
	var eco: EIEconomy = economy(faction)
	if eco != null and amount > 0:
		eco.add(res, amount)


## Nearest finished drop-off for a resource (to from_pos): a matching camp, or the command
## center (which accepts all resources, AoE-town-center style).
func find_nearest_camp(faction: int, res: int, from_pos: Vector3):
	var best = null
	var best_d: float = INF
	for b in _buildings:
		if not is_instance_valid(b) or b.faction != faction or b.under_construction:
			continue
		var accepts: bool = b.is_command_center() or (res in b.def.accepts_resources)
		if not accepts:
			continue
		var d: float = b.global_position.distance_to(from_pos)
		if d < best_d:
			best_d = d
			best = b
	return best


func nearest_resource_node(pos: Vector3, res: int) -> EIResourceNode:
	var best: EIResourceNode = null
	var best_d: float = INF
	for n in _resource_nodes:
		if not is_instance_valid(n) or not n.has_amount():
			continue
		if res >= 0 and n.resource_type != res:
			continue
		var d: float = n.global_position.distance_to(pos)
		if d < best_d:
			best_d = d
			best = n
	return best


## Nearest enemy unit to `unit` within radius (no buildings — keeps villagers from being hunted).
func acquire_target(unit: EIUnit, radius: float):
	var best = null
	var best_d: float = radius
	for u in _units:
		if not is_instance_valid(u) or not u.is_alive() or u.faction == unit.faction:
			continue
		var d: float = u.global_position.distance_to(unit.global_position)
		if d < best_d:
			best_d = d
			best = u
	return best


func get_units(faction: int) -> Array:
	var out: Array = []
	for u in _units:
		if is_instance_valid(u) and u.is_alive() and u.faction == faction:
			out.append(u)
	return out


func get_units_by_role(faction: int, role: int) -> Array:
	var out: Array = []
	for u in _units:
		if is_instance_valid(u) and u.is_alive() and u.faction == faction and u.role == role:
			out.append(u)
	return out


func get_combat_units(faction: int) -> Array:
	var out: Array = []
	for u in _units:
		if is_instance_valid(u) and u.is_alive() and u.faction == faction and u.role != EIUnit.Role.VILLAGER:
			out.append(u)
	return out


func enemy_hq(faction: int):
	for b in _buildings:
		if is_instance_valid(b) and b.faction != faction and b.is_command_center():
			return b
	# Fall back to any enemy building.
	for b in _buildings:
		if is_instance_valid(b) and b.faction != faction:
			return b
	return null


func enemy_hq_pos(faction: int) -> Vector3:
	var hq = enemy_hq(faction)
	return hq.global_position if hq != null else Vector3.ZERO


## Damage enemies (or heal friendlies) within def.radius of pos.
func apply_area_effect(caster_faction: int, pos: Vector3, def: EIGodAbilityDef) -> void:
	_spawn_blast_fx(pos, def.radius, def.is_heal)
	for u in _units:
		if not is_instance_valid(u) or not u.is_alive():
			continue
		if u.global_position.distance_to(pos) > def.radius:
			continue
		if def.is_heal:
			if u.faction == caster_faction:
				u.current_hp = mini(u.current_hp + def.power, u.max_hp)
		else:
			if u.faction != caster_faction:
				u.take_hit(def.power, null)
	# God damage also hits enemy buildings.
	if not def.is_heal:
		for b in _buildings:
			if is_instance_valid(b) and b.faction != caster_faction and b.global_position.distance_to(pos) <= def.radius:
				b.take_hit(int(def.power / 2), null)


func _spawn_blast_fx(pos: Vector3, radius: float, is_heal: bool) -> void:
	var sph := SphereMesh.new()
	sph.radius = radius
	sph.height = radius * 2.0
	sph.radial_segments = 12
	sph.rings = 6
	var mi := MeshInstance3D.new()
	mi.mesh = sph
	var mat := StandardMaterial3D.new()
	mat.albedo_color = (Color(0.3, 1.0, 0.4, 0.4) if is_heal else Color(1.0, 0.4, 0.2, 0.4))
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mi.material_override = mat
	_content_root.add_child(mi)
	mi.global_position = pos + Vector3(0.0, 0.5, 0.0)
	var tw := mi.create_tween()
	tw.tween_property(mi, "scale", Vector3.ONE * 1.4, 0.4)
	tw.parallel().tween_property(mat, "albedo_color:a", 0.0, 0.4)
	tw.tween_callback(mi.queue_free)


# ---------------------------------------------------------------------------
# Death bookkeeping + victory
# ---------------------------------------------------------------------------

func report_unit_died(unit: EIUnit) -> void:
	_units.erase(unit)
	var eco: EIEconomy = economy(unit.faction)
	if eco != null:
		eco.add_pop_used(-unit.pop_cost)


func report_building_died(b: EIBuilding) -> void:
	_buildings.erase(b)
	if b.is_command_center():
		_check_victory()


func on_building_finished(b: EIBuilding) -> void:
	var eco: EIEconomy = economy(b.faction)
	if eco != null and b.def.pop_provided > 0:
		eco.add_pop_cap(b.def.pop_provided)


func _check_victory() -> void:
	if _over:
		return
	var player_has_hq: bool = false
	var enemy_has_hq: bool = false
	for b in _buildings:
		if not is_instance_valid(b) or not b.is_command_center():
			continue
		if b.faction == player_faction:
			player_has_hq = true
		elif b.faction == enemy_faction:
			enemy_has_hq = true
	if not enemy_has_hq:
		_over = true
		match_over.emit(true)
	elif not player_has_hq:
		_over = true
		match_over.emit(false)


# ---------------------------------------------------------------------------
# Tick
# ---------------------------------------------------------------------------

func _process(delta: float) -> void:
	if _over:
		return
	for fs in _faction_states.values():
		fs.civ.tick(delta)
		fs.god.tick(delta)
	if _ai != null:
		_ai.tick(delta)
