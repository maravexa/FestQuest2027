## Authoritative local-world checkpoints. Only this explicit schema crosses persistence.
## Resources are resolved from installed rules content; scene objects and caches never do.
extends RefCounted

const SCHEMA := 1
const Store = preload("res://shared/persistence/active_session_store.gd")
const RULES := "empire-fixed-60-v1"
const BuildIdentity = preload("res://shared/persistence/recovery_build_identity.gd")
const RULES_SOURCES := ["res://empire_icon/scripts/sim/ei_ai_controller.gd", "res://empire_icon/scripts/sim/ei_building.gd", "res://empire_icon/scripts/sim/ei_civ_progression.gd", "res://empire_icon/scripts/sim/ei_economy.gd", "res://empire_icon/scripts/sim/ei_faction_state.gd", "res://empire_icon/scripts/sim/ei_fire_control.gd", "res://empire_icon/scripts/sim/ei_god_abilities.gd", "res://empire_icon/scripts/sim/ei_projectile.gd", "res://empire_icon/scripts/sim/ei_resource_node.gd", "res://empire_icon/scripts/sim/ei_unit.gd", "res://empire_icon/scripts/world/ei_world.gd", "res://empire_icon/scripts/world/ei_terrain.gd", "res://empire_icon/scripts/world/ei_scatter_planner.gd", "res://empire_icon/scripts/world/ei_map_type.gd", "res://empire_icon/scripts/world/ei_fog_of_war.gd", "res://empire_icon/scripts/ei_library.gd", "res://empire_icon/scripts/persistence/ei_world_codec.gd", "res://shared/combat/card_stat_profile.gd", "res://shared/types/card_definition.gd", "res://shared/types/card_ability.gd", "res://autoloads/constants/constants.gd", "res://autoloads/constants/tcg_constants.gd", "res://empire_icon/types/ei_building_def.gd", "res://empire_icon/types/ei_faction_def.gd", "res://empire_icon/types/ei_god_ability_def.gd", "res://empire_icon/types/ei_research_effect.gd", "res://empire_icon/types/ei_research_item.gd", "res://empire_icon/types/ei_ship_def.gd", "res://autoloads/constants/core_enums.gd", "res://autoloads/constants/overworld_constants.gd", "res://shared/combat/icon_unit_profile.gd"]
const MAX_ENTITIES := 40000
const MAX_NUMBER := 1000000000000.0
const UNIT_FIELDS := ["faction", "is_player", "role", "max_hp", "current_hp", "attack_damage", "attack_range", "is_ranged_attacker", "move_speed", "pop_cost", "attack_type", "armor", "carry_capacity", "gather_rate", "build_rate", "garrison_capacity_bonus", "granted_keywords", "_base_attack", "_base_max_hp", "_base_move_speed", "_base_attack_range", "_base_armor", "_base_carry_capacity", "_base_gather_rate", "_base_build_rate", "_base_fish_rate", "_base_fish_capacity", "level", "xp", "kills", "resources_harvested", "structures_built", "_xp_frac", "_harvest_frac", "alias", "state", "move_target", "gather_res_kind", "carried", "_attack_cd", "_aggro_cd", "garrisoned", "is_ship", "ship_radius", "_ship_height", "fish_point", "fish_capacity", "fish_rate"]
const UNIT_REFS := ["gather_node", "deposit_target", "combat_target", "garrison_target", "build_target", "garrison_building"]
const BUILDING_FIELDS := ["faction", "is_player", "alias", "ever_seen", "max_hp", "current_hp", "_damage", "_repair_accum", "under_construction", "build_cost", "build_progress", "level", "leveling", "level_remaining", "_level_total", "_produce_remaining", "_produce_total", "_repair_active_t", "queued_task", "rally_point", "water_spawn", "converting_to_cc", "cc_convert_remaining", "_cc_convert_total", "_food_cycle"]
const FACTION_FIELDS := ["faction", "is_player", "_heroes_summoned", "_research_pop_bonus", "_deposit_bonus", "_farm_food_bonus", "_farm_cycle_mult", "_aura_move_bonus", "_aura_carry_mult"]
const CIV_FIELDS := ["current_tier", "_researched", "leveling", "level_remaining", "_target_tier", "researching", "research_remaining", "_research_total"]
const GOD_FIELDS := ["faction", "_cooldown", "_unlocked", "research_gated", "unlocked_count"]
const AI_FIELDS := ["personality", "_think_cd", "_attacking", "_target_villagers"]
const RESOURCE_FIELDS := ["resource_type", "amount", "ore_name", "_fog_revealed", "_visual_cfg"]

static func _fail(error: String) -> Dictionary:
	return {"ok": false, "error": error}

static func _number(v: Variant) -> bool:
	return typeof(v) in [TYPE_INT, TYPE_FLOAT] and is_finite(float(v)) and absf(float(v)) <= MAX_NUMBER

static func _integer(v: Variant, low: int = 0, high: int = 2147483647) -> bool:
	return _number(v) and float(v) == floorf(float(v)) and float(v) >= low and float(v) <= high

## Typed leaves retain integer-keyed dictionaries and engine vectors across JSON.
static func _pack(v: Variant) -> Variant:
	match typeof(v):
		TYPE_VECTOR3: return {"vector3": [v.x, v.y, v.z]}
		TYPE_COLOR: return {"color": [v.r, v.g, v.b, v.a]}
		TYPE_DICTIONARY:
			var entries: Array = []
			for k in v: entries.append([_pack(k), _pack(v[k])])
			return {"dictionary": entries}
		TYPE_ARRAY:
			var entries: Array = []
			for x in v: entries.append(_pack(x))
			return entries
		TYPE_STRING_NAME: return str(v)
		_: return v

static func _unpack(v: Variant) -> Variant:
	if v is Dictionary and v.has("float64"):
		return _decode_float(v)
	if v is Array:
		var out: Array = []
		for x in v: out.append(_unpack(x))
		return out
	if v is Dictionary:
		if v.has("vector3"): return Vector3(_unpack(v.vector3[0]), _unpack(v.vector3[1]), _unpack(v.vector3[2]))
		if v.has("color"): return Color(_unpack(v.color[0]), _unpack(v.color[1]), _unpack(v.color[2]), _unpack(v.color[3]))
		var out: Dictionary = {}
		for pair in v.dictionary:
			var key: Variant = _unpack(pair[0])
			if typeof(key) == TYPE_FLOAT and key == floorf(key): key = int(key)
			out[key] = _unpack(pair[1])
		return out
	if typeof(v) == TYPE_FLOAT and v == floorf(v): return int(v)
	return v

static func _plain_leaf(v: Variant, depth: int = 0) -> bool:
	if depth > 24: return false
	match typeof(v):
		TYPE_NIL, TYPE_BOOL: return true
		TYPE_INT, TYPE_FLOAT: return _number(v)
		TYPE_STRING: return v.length() <= 4096
		TYPE_ARRAY:
			if v.size() > MAX_ENTITIES: return false
			for x in v:
				if not _plain_leaf(x, depth + 1): return false
			return true
		TYPE_DICTIONARY:
			if v.has("float64"): return _decode_float(v) != null
			if v.size() != 1: return false
			if v.has("vector3") or v.has("color"):
				var values: Variant = v.get("vector3", v.get("color"))
				if not values is Array or values.size() != (3 if v.has("vector3") else 4): return false
				for x in values:
					if not _number(x) and not (x is Dictionary and _decode_float(x) != null): return false
				return true
			if not v.has("dictionary") or not v.dictionary is Array or v.dictionary.size() > MAX_ENTITIES: return false
			var seen: Dictionary = {}
			for pair in v.dictionary:
				if not pair is Array or pair.size() != 2: return false
				if not (pair[0] is String or _integer(pair[0], -2147483647)): return false
				if seen.has(pair[0]) or not _plain_leaf(pair[1], depth + 1): return false
				seen[pair[0]] = true
			return true
	return false

static func _fields(object: Object, names: Array) -> Dictionary:
	var out: Dictionary = {}
	for key in names: out[key] = _pack(object.get(key))
	return out

static func _valid_fields(value: Variant, object: Object, names: Array) -> bool:
	if not value is Dictionary or value.size() != names.size(): return false
	for key in names:
		if not value.has(key) or not _plain_leaf(value[key]): return false
		var old: Variant = object.get(key)
		var v: Variant = _unpack(value[key])
		match typeof(old):
			TYPE_INT:
				if not _integer(v, -2147483647): return false
			TYPE_FLOAT:
				if not _number(v): return false
			TYPE_STRING, TYPE_STRING_NAME:
				if not v is String: return false
			TYPE_BOOL:
				if not v is bool: return false
			TYPE_ARRAY:
				if not v is Array: return false
				var typed: int = old.get_typed_builtin()
				for x in v:
					if typed == TYPE_FLOAT and not _number(x): return false
					if typed == TYPE_BOOL and not x is bool: return false
					if typed == TYPE_STRING_NAME and not x is String: return false
			TYPE_DICTIONARY:
				if not v is Dictionary: return false
			_:
				if typeof(v) != typeof(old): return false
	return true

static func _apply(object: Object, values: Dictionary, names: Array) -> void:
	for key in names:
		var old: Variant = object.get(key)
		var value: Variant = _unpack(values[key])
		if old is Array and old.is_typed():
			old.clear()
			for x in value:
				old.append(StringName(x) if old.get_typed_builtin() == TYPE_STRING_NAME else x)
		elif typeof(old) == TYPE_STRING_NAME: object.set(key, StringName(value))
		elif typeof(old) == TYPE_INT: object.set(key, int(value))
		else: object.set(key, value)

## Exported rule inputs are hashed by value. Art/model substitutions do not change rules.
static func _definition(resource: Resource, depth: int = 0) -> Variant:
	if resource == null: return null
	if resource is Texture2D or resource is PackedScene: return resource.resource_path
	if depth > 12: return null
	var out: Dictionary = {}
	for prop in resource.get_property_list():
		if not (int(prop.usage) & PROPERTY_USAGE_SCRIPT_VARIABLE) or not (int(prop.usage) & PROPERTY_USAGE_STORAGE): continue
		var key := str(prop.name)
		if key in ["art_battle", "art_thumbnail", "art_focus", "model_scene", "model_character_id", "model_shape", "model_path", "thumbnail_path", "icon_path", "building_model_overrides", "building_thumb_overrides"]: continue
		var value: Variant = resource.get(key)
		if value is Resource: out[key] = _definition(value, depth + 1)
		elif value is Array:
			var items: Array = []
			for x in value: items.append(_definition(x, depth + 1) if x is Resource else _pack(x))
			out[key] = items
		else: out[key] = _pack(value)
	return out

static func content_signature() -> String:
	var source := BuildIdentity.source_identity(RULES_SOURCES)
	if source.is_empty(): return ""
	var values: Array = [RULES, source, str(Engine.get_version_info().string), _pack(EILibrary.maps())]
	for card in CardDatabase.query([Constants.Season.S25], [], &""): values.append(_definition(card))
	for def in EILibrary.building_defs(): values.append(_definition(def))
	for def in EILibrary.ship_defs(): values.append(_definition(def))
	for faction in EILibrary.editor_faction_ids(): values.append(_definition(EILibrary.faction_def(faction)))
	return JSON.stringify(values).sha256_text()

static func _id(object) -> int:
	if is_instance_valid(object) and object is EIResourceNode and (object.amount <= 0 or object.is_queued_for_deletion()): return 0
	return int(object.sim_id) if is_instance_valid(object) and object.get("sim_id") != null and (not object.has_method("is_alive") or object.is_alive()) else 0

static func _ids(objects: Array) -> Array:
	var out: Array = []
	for object in objects:
		var id := _id(object)
		if id > 0: out.append(id)
	return out

static func _effect_index() -> Dictionary:
	var out: Dictionary = {}
	for faction in EILibrary.editor_faction_ids():
		for item in EILibrary.faction_research_items(faction):
			for effect in item.effects: out[JSON.stringify(_definition(effect)).sha256_text()] = effect
	return out

static func capture(world: EIWorld) -> Dictionary:
	var state := {"schema": SCHEMA, "rules": RULES, "content": world._content_signature, "map": _pack(world._map_config), "player": world.player_faction, "enemies": Array(world._enemy_factions), "tick": world.tick_index, "accumulator": world._sim_accumulator, "next_id": world._next_entity_id, "rng": str(world._simulation_rng.state), "rng_seed": str(world._simulation_rng.seed), "over": world._over, "outcome": world.terminal_outcome, "fog_time": world._fog_t, "units": [], "buildings": [], "resources": [], "factions": [], "ai": [], "projectiles": [], "respawns": []}
	for unit in world._units:
		if not is_instance_valid(unit) or not unit.is_alive(): continue
		var refs: Dictionary = {}
		for key in UNIT_REFS: refs[key] = _id(unit.get(key))
		# Resource nodes do not expose is_alive().
		refs.gather_node = _id(unit.gather_node)
		var effects: Array = []
		for effect in unit._active_effects: effects.append(JSON.stringify(_definition(effect)).sha256_text())
		state.units.append({"id": unit.sim_id, "card": str(unit.definition.id) if unit.definition != null else "", "ship": str(unit.ship_def.id) if unit.ship_def != null else "", "position": _pack(unit.global_position), "yaw": unit.rotation.y, "fields": _fields(unit, UNIT_FIELDS), "refs": refs, "hosted": _ids(unit.hosted), "fire": unit._fire._accum, "effects": effects})
	for building in world._buildings:
		if not is_instance_valid(building) or not building.is_alive(): continue
		var queue: Array = []
		for entry in building._queue: queue.append({"card": str(entry.card.id) if entry.has("card") else "", "ship": str(entry.ship.id) if entry.has("ship") else "", "time": entry.time, "pop": entry.pop})
		state.buildings.append({"id": building.sim_id, "def": str(building.def.id), "position": _pack(building.global_position), "yaw": building.rotation.y, "fields": _fields(building, BUILDING_FIELDS), "queue": queue, "garrison": _ids(building.garrisoned), "builders": _ids(building._build_contributors.values()), "attackers": _ids(building._damage_contributors.values()), "fire": building._fire._accum})
	for node in world._resource_nodes:
		if not is_instance_valid(node): continue
		var metadata: Array = [node.sim_id, var_to_bytes(node.global_position), node.resource_type, node.ore_name, var_to_bytes(node._visual_cfg)]
		if node._recovery_cache.is_empty() or metadata != node._recovery_metadata:
			node._recovery_metadata = metadata.duplicate(true)
			node._recovery_cache = _freeze_floats({"id": node.sim_id, "position": _pack(node.global_position), "fields": _fields(node, RESOURCE_FIELDS)})
		# Native POD bytes compare exact float bits, including signed zero. Mutating
		# position/type/identity/name/visuals invalidates it before the next snapshot.
		var row: Dictionary = node._recovery_cache.duplicate(true)
		row.fields.amount = _freeze_floats(node.amount)
		row.fields._fog_revealed = node._fog_revealed
		state.resources.append(row)
	for fs in world._faction_states.values():
		var hero_deck: Array = []
		for card in fs._hero_deck: hero_deck.append(str(card.id))
		state.factions.append({"fields": _fields(fs, FACTION_FIELDS), "hq": _id(fs.hq), "deck": hero_deck, "stock": _pack(fs.economy._stock), "pop_used": fs.economy.pop_used, "pop_cap": fs.economy.pop_cap, "civ": _fields(fs.civ, CIV_FIELDS), "research": str(fs.civ.researching_item_id()), "god": _fields(fs.god, GOD_FIELDS)})
	for ai in world._ai_controllers: state.ai.append({"faction": ai.state.faction, "fields": _fields(ai, AI_FIELDS)})
	for p in world._projectiles: state.projectiles.append({"id": p.sim_id, "position": _pack(p.global_position), "target": _id(p._target), "source": _id(p._source), "damage": p._damage, "life": p._life, "last": _pack(p._last_target_pos), "color": _pack(p._color)})
	for entry in world._hero_respawns: state.respawns.append({"faction": entry.faction, "card": str(entry.card.id), "remaining": entry.remaining})
	state.fog = {"current": Marshalls.raw_to_base64(world._fog._current), "explored": Marshalls.raw_to_base64(world._fog._explored), "generation": world._fog.explored_generation}
	var resource_rows: Array = state.resources
	state.resources = []
	var frozen: Dictionary = _freeze_floats(state)
	frozen.resources = resource_rows
	return frozen

static func _card(id: String, faction: int = -1) -> CardDefinition:
	var card: CardDefinition = CardDatabase.get_card(StringName(id))
	if card != null: return card
	if faction >= 0 and id == "ei_villager_%d" % faction:
		var fs := EIFactionState.new()
		fs.faction = faction
		return fs._synth_villager()
	return null

static func _ref(value: Variant, ids: Dictionary, types: Array) -> bool:
	return _integer(value) and (int(value) == 0 or ids.get(int(value), "") in types)

static func _enum_stock(value: Variant) -> bool:
	if not _plain_leaf(value) or not _unpack(value) is Dictionary: return false
	for key in _unpack(value):
		if not _integer(key, 0, 3) or not _number(_unpack(value)[key]) or float(_unpack(value)[key]) < 0: return false
	return true

static func _visual(value: Dictionary) -> bool:
	var allowed := ["tree", "tree_scene", "foliage_color", "scene", "scale", "scale_override", "rock", "mineral_color", "ore_name"]
	for key in value:
		if key not in allowed: return false
		match key:
			"scene":
				if not value[key] is String or value[key].get_file() not in ["bush_plain.tscn", "bush_plain_verdant.tscn", "bush_plain_amber.tscn", "bush_plain_shade.tscn", "rock.tscn", "rock_mineral.tscn"] or value[key] != EILibrary.PROP_BASE + value[key].get_file(): return false
			"tree_scene":
				if not value[key] is String or not value[key].begins_with(EILibrary.TERRAIN_BASE) or value[key].contains("..") or not value[key].ends_with(".glb"): return false
			"tree", "rock":
				if not value[key] is bool: return false
			"foliage_color", "mineral_color":
				if not value[key] is Color: return false
			"scale", "scale_override":
				if not _number(value[key]) or value[key] <= 0 or value[key] > 20: return false
			"ore_name":
				if not value[key] is String: return false
	return true

static func validate(state: Dictionary) -> Dictionary:
	var bounded: Dictionary = Store.copy_plain(state)
	if not bounded.ok or JSON.stringify(state, "", true, true).to_utf8_buffer().size() > Store.MAX_BYTES: return _fail("Checkpoint exceeds plain-data depth/size bounds.")
	if not _strict_integer_transport(bounded.value): return _fail("Encoded float wrappers are not integer/control identities.")
	var thawed: Variant = _thaw_floats(bounded.value)
	if not thawed is Dictionary: return _fail("Invalid floating-point transport.")
	state = thawed
	var keys := ["schema", "rules", "content", "map", "player", "enemies", "tick", "accumulator", "next_id", "rng", "rng_seed", "over", "outcome", "fog_time", "units", "buildings", "resources", "factions", "ai", "projectiles", "respawns", "fog"]
	if state.size() != keys.size(): return _fail("Unsupported checkpoint fields.")
	for key in keys:
		if not state.has(key): return _fail("Missing checkpoint field: " + key)
	if not _integer(state.schema, SCHEMA, SCHEMA) or state.rules != RULES or (content_signature().is_empty() or state.content != content_signature()): return _fail("Installed Empire rules/content do not match this checkpoint.")
	if not _plain_leaf(state.map) or not _unpack(state.map) is Dictionary: return _fail("Invalid map.")
	var map: Dictionary = _unpack(state.map)
	if not map.get("id") is String or EILibrary.get_map(StringName(map.id)).is_empty() or not _number(map.get("half_size")) or map.half_size < 10 or map.half_size > 1000 or not _integer(map.get("seed"), -2147483647) or not _integer(map.get("map_type"), 0, 4): return _fail("Invalid map identity or dimensions.")
	if BuildIdentity.checksum(_pack(map)) != BuildIdentity.checksum(_pack(EILibrary.get_map(StringName(map.id)))): return _fail("Saved map does not match the installed map contract.")
	if not _integer(state.player) or not EILibrary.is_known_faction(int(state.player)) or not state.enemies is Array or state.enemies.is_empty() or state.enemies.size() > 8: return _fail("Invalid faction roster.")
	var factions: Dictionary = {int(state.player): true}
	for f in state.enemies:
		if not _integer(f) or not EILibrary.is_known_faction(int(f)) or factions.has(int(f)): return _fail("Invalid enemy faction.")
		factions[int(f)] = true
	if not _integer(state.tick) or not _integer(state.next_id, 1) or not _number(state.accumulator) or state.accumulator < 0 or state.accumulator > 3600 or not state.over is bool or not _integer(state.outcome, -1, 1) or state.over != (int(state.outcome) >= 0) or not _number(state.fog_time): return _fail("Invalid simulation clock.")
	for key in ["rng", "rng_seed"]:
		if not state[key] is String or not state[key].is_valid_int() or str(int(state[key])) != state[key]: return _fail("Invalid RNG state.")
	var ids: Dictionary = {}
	var rows: Dictionary = {}
	for kind in ["resources", "buildings", "units", "projectiles"]:
		if not state[kind] is Array or state[kind].size() > MAX_ENTITIES: return _fail("Invalid entity list.")
		for entry in state[kind]:
			if not entry is Dictionary or not _integer(entry.get("id"), 1) or ids.has(int(entry.id)) or entry.id >= state.next_id or not _plain_leaf(entry.get("position")) or not _unpack(entry.position) is Vector3: return _fail("Invalid/duplicate entity identity or position.")
			ids[int(entry.id)] = kind
			rows[int(entry.id)] = entry
	var unit := EIUnit.new()
	var building := EIBuilding.new()
	var node := EIResourceNode.new()
	var result := _validate_rows(state, ids, rows, factions, unit, building, node)
	unit.free()
	building.free()
	node.free()
	return result

static func _validate_rows(s: Dictionary, ids: Dictionary, rows: Dictionary, factions: Dictionary, unit: EIUnit, building: EIBuilding, node: EIResourceNode) -> Dictionary:
	var effects := _effect_index()
	# Validate all row shapes before following any cross-row reference.
	for e in s.units:
		if not e.get("refs") is Dictionary or e.refs.size() != UNIT_REFS.size() or not _valid_fields(e.get("fields"), unit, UNIT_FIELDS): return _fail("Invalid referenced unit row.")
		for key in UNIT_REFS:
			if not _integer(e.refs.get(key)): return _fail("Invalid referenced unit link.")
	for e in s.units:
		if e.size() != 10 or not e.get("card") is String or not e.get("ship") is String or not _number(e.get("yaw")) or not _valid_fields(e.get("fields"), unit, UNIT_FIELDS) or not e.get("refs") is Dictionary or e.refs.size() != UNIT_REFS.size() or not _number(e.get("fire")) or e.fire < 0 or not e.get("effects") is Array: return _fail("Invalid unit fields.")
		var f: Dictionary = _unpack_fields(e.fields)
		if not factions.has(int(f.faction)) or f.is_player != (int(f.faction) == int(s.player)) or not _integer(f.role, 0, 3) or not _integer(f.state, 0, 8) or f.state == EIUnit.State.DEAD or f.current_hp <= 0 or f.current_hp > f.max_hp or not _integer(f.level, 1, 4) or not _enum_stock(e.fields.carried): return _fail("Invalid unit state.")
		if f.is_ship:
			if e.card != "" or EILibrary.ship_def(StringName(e.ship)) == null or f.role != EIUnit.Role.SHIP: return _fail("Missing ship definition.")
		elif e.ship != "" or _card(e.card, int(f.faction)) == null or _card(e.card, int(f.faction)).faction != int(f.faction): return _fail("Missing card definition.")
		for key in UNIT_REFS:
			var types: Array = ["resources"] if key == "gather_node" else (["units", "buildings"] if key in ["combat_target", "garrison_building", "garrison_target"] else ["buildings"])
			if not _ref(e.refs.get(key), ids, types): return _fail("Invalid unit reference.")
		if f.garrisoned != (int(e.refs.garrison_building) != 0): return _fail("Invalid hosted unit state.")
		if not _valid_ids(e.get("hosted"), ids, ["units"]): return _fail("Invalid ship garrison.")
		for id in e.hosted:
			if int(rows[int(id)].get("refs", {}).get("garrison_building", -1)) != int(e.id): return _fail("Inconsistent ship garrison.")
		for effect in e.effects:
			if not effect is String or not effects.has(effect): return _fail("Missing research effect.")
	for e in s.buildings:
		if e.size() != 10 or not e.get("def") is String or EILibrary.building_def(StringName(e.def)) == null or not _number(e.get("yaw")) or not _valid_fields(e.get("fields"), building, BUILDING_FIELDS) or not e.get("queue") is Array or e.queue.size() > 1000 or not _number(e.get("fire")) or e.fire < 0: return _fail("Invalid building fields.")
		var f: Dictionary = _unpack_fields(e.fields)
		if not factions.has(int(f.faction)) or f.is_player != (int(f.faction) == int(s.player)) or f.current_hp <= 0 or f.current_hp > f.max_hp or not _integer(f.level, 1, 4) or f.queued_task not in ["", "research", "level_up"]: return _fail("Invalid building state.")
		for key in ["garrison", "builders", "attackers"]:
			if not _valid_ids(e.get(key), ids, ["units"]): return _fail("Invalid building contributor/garrison.")
		for id in e.garrison:
			if int(rows[int(id)].get("refs", {}).get("garrison_building", -1)) != int(e.id): return _fail("Inconsistent building garrison.")
		for q in e.queue:
			if not q is Dictionary or q.size() != 4 or not q.get("card") is String or not q.get("ship") is String or not _number(q.get("time")) or q.time <= 0 or not _integer(q.get("pop")): return _fail("Invalid production queue.")
			if (q.card == "") == (q.ship == ""): return _fail("Ambiguous production definition.")
			if q.card != "" and _card(q.card, int(f.faction)) == null: return _fail("Missing queued card.")
			if q.ship != "" and EILibrary.ship_def(StringName(q.ship)) == null: return _fail("Missing queued ship.")
	for e in s.units:
		var f: Dictionary = _unpack_fields(e.fields)
		if not f.is_ship and not e.hosted.is_empty(): return _fail("Land units cannot host units.")
		if not f.garrisoned: continue
		if f.is_ship: return _fail("Ships cannot be garrisoned.")
		var host: Dictionary = rows[int(e.refs.garrison_building)]
		if int(host.fields.faction) != int(f.faction): return _fail("Foreign garrison host.")
		if ids[int(host.id)] == "units":
			if not host.fields.is_ship or host.fields.garrisoned or not _contains_id(host.hosted, int(e.id)) or host.hosted.size() > EILibrary.ship_def(StringName(host.ship)).garrison_capacity + int(host.fields.garrison_capacity_bonus): return _fail("Invalid ship host membership/capacity.")
		else:
			var def := EILibrary.building_def(StringName(host.def))
			if not _contains_id(host.garrison, int(e.id)) or host.garrison.size() > def.garrison_capacity or def.garrison_kind == EIBuildingDef.Garrison.NONE or (f.role == EIUnit.Role.VILLAGER) != (def.garrison_kind == EIBuildingDef.Garrison.VILLAGER): return _fail("Invalid building host membership/capacity.")
	for e in s.resources:
		if e.size() != 3 or not _valid_fields(e.get("fields"), node, RESOURCE_FIELDS): return _fail("Invalid resource fields.")
		var f: Dictionary = _unpack_fields(e.fields)
		if not _integer(f.resource_type, 0, 3) or f.amount < 0 or not _visual(f._visual_cfg): return _fail("Invalid resource state.")
	if not s.factions is Array or s.factions.size() != factions.size(): return _fail("Invalid faction state list.")
	var seen: Dictionary = {}
	for e in s.factions:
		var fs := EIFactionState.new()
		if not e is Dictionary or e.size() != 9 or not _valid_fields(e.get("fields"), fs, FACTION_FIELDS) or not _valid_fields(e.get("civ"), fs.civ, CIV_FIELDS) or not _valid_fields(e.get("god"), fs.god, GOD_FIELDS) or not _enum_stock(e.get("stock")) or not _integer(e.get("pop_used")) or not _integer(e.get("pop_cap")) or not _ref(e.get("hq"), ids, ["buildings"]) or not e.get("deck") is Array or e.deck.size() > 4 or not e.get("research") is String: return _fail("Invalid faction fields.")
		var f: Dictionary = _unpack_fields(e.fields)
		if not factions.has(int(f.faction)) or seen.has(int(f.faction)) or f.is_player != (int(f.faction) == int(s.player)): return _fail("Invalid faction identity.")
		seen[int(f.faction)] = true
		if e.hq != 0 and (int(rows[int(e.hq)].fields.faction) != int(f.faction) or not EILibrary.building_def(StringName(rows[int(e.hq)].def)).is_command_center): return _fail("Invalid default HQ.")
		for card in e.deck:
			if not card is String or _card(card) == null or _card(card).faction != int(f.faction): return _fail("Missing roster card.")
		var research: Dictionary = {}
		for item in EILibrary.faction_research_items(int(f.faction)): research[str(item.id)] = item
		var civ: Dictionary = _unpack_fields(e.civ)
		if civ.current_tier not in EILibrary.CIV_TIERS or (civ.researching != (e.research != "")) or (e.research != "" and not research.has(e.research)): return _fail("Missing active research.")
		for key in civ._researched:
			if not research.has(str(key)) or civ._researched[key] != true: return _fail("Missing completed research.")
		fs.faction = int(f.faction)
		fs.configure(int(f.faction), bool(f.is_player), [])
		var god: Dictionary = _unpack_fields(e.god)
		if god._cooldown.size() != fs.god.slots.size() or god._unlocked.size() != fs.god.slots.size() or god.faction != f.faction: return _fail("Invalid ability slots.")
		var unlocked := 0
		for x in god._cooldown:
			if x < 0: return _fail("Invalid cooldown.")
		for x in god._unlocked:
			if x: unlocked += 1
		if unlocked != int(god.unlocked_count): return _fail("Invalid ability unlock count.")
	if not s.ai is Array or s.ai.size() != s.enemies.size(): return _fail("Invalid AI list.")
	seen.clear()
	for e in s.ai:
		if not e is Dictionary or e.size() != 2 or not _integer(e.get("faction")) or int(e.faction) == int(s.player) or not factions.has(int(e.faction)) or seen.has(int(e.faction)) or not _valid_fields(e.get("fields"), EIAIController.new(), AI_FIELDS): return _fail("Invalid AI state.")
		seen[int(e.faction)] = true
	for e in s.projectiles:
		if e.size() != 8 or not _ref(e.get("target"), ids, ["units", "buildings"]) or not _ref(e.get("source"), ids, ["units", "buildings"]) or not _integer(e.get("damage")) or not _number(e.get("life")) or e.life <= 0 or e.life > EIProjectile.LIFETIME or not _plain_leaf(e.get("last")) or not _unpack(e.last) is Vector3 or not _plain_leaf(e.get("color")) or not _unpack(e.color) is Color: return _fail("Invalid projectile state.")
	if not s.respawns is Array or s.respawns.size() > 1000: return _fail("Invalid hero respawns.")
	for e in s.respawns:
		if not e is Dictionary or e.size() != 3 or not _integer(e.get("faction")) or not factions.has(int(e.faction)) or not e.get("card") is String or _card(e.card) == null or _card(e.card).faction != int(e.faction) or not _number(e.get("remaining")) or e.remaining < 0: return _fail("Invalid hero respawn.")
	if not s.fog is Dictionary or s.fog.size() != 3 or not s.fog.get("current") is String or not s.fog.get("explored") is String or not _integer(s.fog.get("generation")): return _fail("Invalid fog knowledge.")
	var current := Marshalls.base64_to_raw(s.fog.current)
	var explored := Marshalls.base64_to_raw(s.fog.explored)
	if current.size() != EIFogOfWar.GRID * EIFogOfWar.GRID or explored.size() != current.size(): return _fail("Invalid fog dimensions.")
	for i in current.size():
		if current[i] > 1 or explored[i] > 1 or current[i] > explored[i]: return _fail("Invalid fog mask.")
	return {"ok": true, "error": ""}

static func _valid_ids(value: Variant, ids: Dictionary, kinds: Array) -> bool:
	if not value is Array: return false
	var seen: Dictionary = {}
	for id in value:
		if not _ref(id, ids, kinds) or id == 0 or seen.has(int(id)): return false
		seen[int(id)] = true
	return true

static func _unpack_fields(fields: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	for key in fields: out[key] = _unpack(fields[key])
	return out

## Only a new, unpublished world may be reconstructed. Validation precedes all scene mutation.
static func restore(world: EIWorld, state: Dictionary) -> Dictionary:
	var valid := validate(state)
	if not valid.ok: return valid
	if world._content_root != null: return _fail("Restore requires an empty candidate world.")
	world.simulation_enabled = false
	await world.build_match(_unpack(state.map), int(state.player), state.enemies, [], [], true)
	var objects: Dictionary = {}
	for e in state.factions:
		var f: Dictionary = _unpack_fields(e.fields)
		var fs := EIFactionState.new()
		fs.world = world
		var deck: Array = []
		for id in e.deck: deck.append(_card(id))
		fs.configure(int(f.faction), bool(f.is_player), deck)
		_apply(fs, e.fields, FACTION_FIELDS)
		_apply(fs.civ, e.civ, CIV_FIELDS)
		_apply(fs.god, e.god, GOD_FIELDS)
		fs.economy._stock = _unpack(e.stock)
		fs.economy.pop_used = int(e.pop_used)
		fs.economy.pop_cap = int(e.pop_cap)
		for item in EILibrary.faction_research_items(fs.faction):
			if str(item.id) == e.research: fs.civ._researching_item = item
		world._faction_states[fs.faction] = fs
		world._wire_faction_signals(fs)
	var plan: Array = []
	for e in state.resources:
		var f: Dictionary = _unpack_fields(e.fields)
		var pos: Vector3 = _unpack(e.position)
		plan.append({"res": int(f.resource_type), "x": pos.x, "z": pos.z, "amount": int(ceil(f.amount)), "visual": f._visual_cfg})
	world._forest.build_from_plan(plan)
	for i in state.resources.size():
		var e: Dictionary = state.resources[i]
		world._instantiate_node(plan[i])
		var node: EIResourceNode = world._resource_nodes.back()
		node.sim_id = int(e.id)
		_apply(node, e.fields, RESOURCE_FIELDS)
		node.global_position = _unpack(e.position)
		node._fog_revealed = false
		objects[node.sim_id] = node
		if i % 100 == 99: await world.get_tree().process_frame
	for e in state.buildings:
		var f: Dictionary = _unpack_fields(e.fields)
		# place_building clears vegetation and grants no pop; explicit restore must not clear saved nodes.
		var b := EIBuilding.new()
		world._content_root.add_child(b)
		b.global_position = _unpack(e.position)
		b.sim_id = int(e.id)
		b.setup(EILibrary.building_def(StringName(e.def)), int(f.faction), bool(f.is_player), world, false)
		_apply(b, e.fields, BUILDING_FIELDS)
		b.rotation.y = float(_unpack(e.yaw))
		b._fire._accum = float(_unpack(e.fire))
		world._buildings.append(b)
		objects[b.sim_id] = b
		for q in e.queue:
			var entry := {"time": float(_unpack(q.time)), "pop": int(q.pop)}
			if q.card != "": entry.card = _card(q.card, b.faction)
			else: entry.ship = EILibrary.ship_def(StringName(q.ship))
			b._queue.append(entry)
		b._apply_hp()
		b.restore_presentation()
	var effects := _effect_index()
	for e in state.units:
		var f: Dictionary = _unpack_fields(e.fields)
		var u := EIUnit.new()
		world._content_root.add_child(u)
		u.global_position = _unpack(e.position)
		u.sim_id = int(e.id)
		if bool(f.is_ship): u.setup_ship(EILibrary.ship_def(StringName(e.ship)), int(f.faction), bool(f.is_player), world)
		else: u.setup(_card(e.card, int(f.faction)), int(f.faction), bool(f.is_player), world)
		_apply(u, e.fields, UNIT_FIELDS)
		u.rotation.y = float(_unpack(e.yaw))
		u._anim_prev_pos = u.global_position
		u._fire._accum = float(_unpack(e.fire))
		for key in e.effects: u._active_effects.append(effects[key])
		world._units.append(u)
		objects[u.sim_id] = u
	for e in state.units:
		var u: EIUnit = objects[int(e.id)]
		for key in UNIT_REFS: u.set(key, objects.get(int(e.refs[key])))
		for id in e.hosted: u.hosted.append(objects[int(id)])
		u.visible = not u.garrisoned
	for e in state.buildings:
		var b: EIBuilding = objects[int(e.id)]
		for id in e.garrison: b.garrisoned.append(objects[int(id)])
		for id in e.builders: b._build_contributors[int(id)] = objects[int(id)]
		for id in e.attackers: b._damage_contributors[int(id)] = objects[int(id)]
		b._update_rally_flag()
	for e in state.factions: world._faction_states[int(e.fields.faction)].hq = objects.get(int(e.hq))
	for e in state.ai:
		var ai := EIAIController.new()
		ai.setup(world._faction_states[int(e.faction)], world, int(e.fields.personality))
		_apply(ai, e.fields, AI_FIELDS)
		world._ai_controllers.append(ai)
	for e in state.projectiles:
		var p := EIProjectile.new()
		p.world = world
		p.sim_id = int(e.id)
		p.recycler = Callable(world, "_recycle_projectile")
		world._content_root.add_child(p)
		p.global_position = _unpack(e.position)
		p.setup(objects.get(int(e.target)), int(e.damage), _unpack(e.color), objects.get(int(e.source)))
		p._life = float(_unpack(e.life))
		p._last_target_pos = _unpack(e.last)
		world._projectiles.append(p)
	for e in state.respawns: world._hero_respawns.append({"faction": int(e.faction), "card": _card(e.card), "remaining": float(_unpack(e.remaining))})
	world._content_signature = str(state.content)
	world.tick_index = int(state.tick)
	world._sim_accumulator = float(_unpack(state.accumulator))
	world._next_entity_id = int(state.next_id)
	world._simulation_rng.seed = int(state.rng_seed)
	world._simulation_rng.state = int(state.rng)
	world._over = bool(state.over)
	world.terminal_outcome = int(state.outcome)
	world._fog_t = float(_unpack(state.fog_time))
	world._fog._current = Marshalls.base64_to_raw(state.fog.current)
	world._fog._explored = Marshalls.base64_to_raw(state.fog.explored)
	world._fog.explored_generation = int(state.fog.generation)
	world._fog._write_texture()
	world._unit_grid_frame = -1
	world._apply_fog_visibility()
	world.factions_ready.emit()
	return {"ok": true, "error": ""}


static func _contains_id(values: Array, id: int) -> bool:
	for value in values:
		if int(value) == id: return true
	return false


## Godot JSON decimal parsing is not an idempotent transport for every world double.
## Frozen IEEE754 bytes preserve negative zero, small fractions and exact tick continuation.
static func _freeze_floats(value: Variant) -> Variant:
	if typeof(value) == TYPE_FLOAT:
		var bytes := PackedByteArray()
		bytes.resize(8)
		bytes.encode_double(0, value)
		return {"float64": bytes.hex_encode()}
	if value is Array:
		var out: Array = []
		for item in value: out.append(_freeze_floats(item))
		return out
	if value is Dictionary:
		var out: Dictionary = {}
		for key in value: out[key] = _freeze_floats(value[key])
		return out
	return value

static func _decode_float(value: Dictionary) -> Variant:
	if value.size() != 1 or not value.get("float64") is String or value.float64.length() != 16: return null
	for ch: String in value.float64:
		if not "0123456789abcdef".contains(ch): return null
	var number: float = value.float64.hex_decode().decode_double(0)
	return number if is_finite(number) and absf(number) <= MAX_NUMBER else null

static func _thaw_floats(value: Variant, depth: int = 0) -> Variant:
	if depth > 64: return null
	if value is Dictionary:
		if value.has("float64"): return _decode_float(value)
		var out: Dictionary = {}
		for key in value: out[key] = _thaw_floats(value[key], depth + 1)
		return out
	if value is Array:
		var out: Array = []
		for item in value: out.append(_thaw_floats(item, depth + 1))
		return out
	return value


static func _integers(values: Variant) -> bool:
	if not values is Array: return false
	for value in values:
		if not _integer(value, -2147483647): return false
	return true

static func _integer_fields(fields: Variant, prototype: Object, names: Array) -> bool:
	if not fields is Dictionary: return false
	for key in names:
		if typeof(prototype.get(key)) == TYPE_INT and not _integer(fields.get(key), -2147483647): return false
	return true

## Validation thaws float fields; restoration preserves their encoded bits. Control
## identities therefore admit only actual JSON integers (parsed integral doubles),
## never a float wrapper that a later raw integer conversion could reinterpret.
static func _strict_integer_transport(s: Dictionary) -> bool:
	for key in ["schema", "player", "tick", "next_id", "outcome"]:
		if not _integer(s.get(key), -2147483647): return false
	if not _integers(s.get("enemies")): return false
	for kind in ["units", "buildings", "resources", "projectiles", "factions", "ai", "respawns"]:
		if not s.get(kind) is Array: return false
		for row in s[kind]:
			if not row is Dictionary: return false
			if kind in ["units", "buildings", "resources", "projectiles"] and not _integer(row.get("id"), 1): return false
	var unit := EIUnit.new()
	var building := EIBuilding.new()
	var resource := EIResourceNode.new()
	var ok := _strict_rows(s, unit, building, resource)
	unit.free()
	building.free()
	resource.free()
	return ok

static func _strict_rows(s: Dictionary, unit: EIUnit, building: EIBuilding, resource: EIResourceNode) -> bool:
	for row in s.units:
		if not _integer_fields(row.get("fields"), unit, UNIT_FIELDS) or not row.get("refs") is Dictionary or not _integers(row.refs.values()) or not _integers(row.get("hosted")) or not _enum_stock(row.fields.get("carried")): return false
	for row in s.buildings:
		if not _integer_fields(row.get("fields"), building, BUILDING_FIELDS): return false
		for key in ["garrison", "builders", "attackers"]:
			if not _integers(row.get(key)): return false
		if not row.get("queue") is Array: return false
		for q in row.queue:
			if not q is Dictionary or not _integer(q.get("pop")): return false
	for row in s.resources:
		if not _integer_fields(row.get("fields"), resource, RESOURCE_FIELDS): return false
	for row in s.factions:
		var fs := EIFactionState.new()
		if not _integer_fields(row.get("fields"), fs, FACTION_FIELDS) or not _integer_fields(row.get("civ"), fs.civ, CIV_FIELDS) or not _integer_fields(row.get("god"), fs.god, GOD_FIELDS) or not _enum_stock(row.get("stock")): return false
		for key in ["hq", "pop_used", "pop_cap"]:
			if not _integer(row.get(key)): return false
	for row in s.ai:
		if not _integer(row.get("faction")) or not _integer_fields(row.get("fields"), EIAIController.new(), AI_FIELDS): return false
	for row in s.projectiles:
		for key in ["target", "source", "damage"]:
			if not _integer(row.get(key)): return false
	for row in s.respawns:
		if not _integer(row.get("faction")): return false
	return s.get("fog") is Dictionary and _integer(s.fog.get("generation"))
