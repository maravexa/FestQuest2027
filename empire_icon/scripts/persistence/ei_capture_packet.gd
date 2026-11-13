extends RefCounted
## Read-only serializer adapter for the exact admitted codec/world layout. Hashed
## owners remain untouched; the persisted graph is reconstructed byte-for-byte.
const Codec = preload("res://empire_icon/scripts/persistence/ei_world_codec.gd")
const BuildIdentity = preload("res://shared/persistence/recovery_build_identity.gd")
const WorldScript = preload("res://empire_icon/scripts/world/ei_world.gd")
const ResourceScript = preload("res://empire_icon/scripts/sim/ei_resource_node.gd")
const EXPECTED := {"res://empire_icon/scripts/persistence/ei_world_codec.gd": "88994347100d149892afffbd9e8f2fb9b6e9b9e9a0bf1529544a4ed0d380e48f", "res://empire_icon/scripts/world/ei_world.gd": "9ff83f72be0753dc877b258054e8fd235b350abe5a6cf2d1fecf7dcc9f15b022", "res://empire_icon/scripts/sim/ei_resource_node.gd": "fe001018b941166ac1446f088a79bdc13ece2da7284c78374127670095544d23"}
const VIEW_FIELDS := ["_map_config", "_content_signature", "player_faction", "_enemy_factions", "tick_index", "_sim_accumulator", "_next_entity_id", "_simulation_rng", "_over", "terminal_outcome", "_fog_t", "_units", "_buildings", "_faction_states", "_ai_controllers", "_projectiles", "_hero_respawns", "_fog"]
var _resources: Dictionary = {}
var last_capture_usec := 0

static func _same_script(script: Script, path: String) -> bool:
	if script == null or script.resource_path != path: return false
	var source := str(script.source_code)
	if not source.is_empty(): return source.sha256_text() == EXPECTED[path]
	return not OS.has_feature("editor") and BuildIdentity.packaged_manifest().get("sources", {}).get(path) == EXPECTED[path]

static func supports(world: Node) -> bool:
	if not world is EIWorld or world.get_script() != WorldScript: return false
	var hashes := BuildIdentity.source_hashes(EXPECTED.keys())
	for path: String in EXPECTED:
		if hashes.get(path) != EXPECTED[path]: return false
	if not _same_script(WorldScript, "res://empire_icon/scripts/world/ei_world.gd") or not _same_script(Codec, "res://empire_icon/scripts/persistence/ei_world_codec.gd"): return false
	if not _same_script(ResourceScript, "res://empire_icon/scripts/sim/ei_resource_node.gd"): return false
	for node in world._resource_nodes:
		if not is_instance_valid(node) or node.get_script() != ResourceScript: return false
	return true

func prime(world: Node, payload: Dictionary) -> bool:
	if not supports(world) or not payload.get("resources") is Array or payload.resources.size() != world._resource_nodes.size(): return false
	_resources.clear()
	for i in world._resource_nodes.size():
		var node: EIResourceNode = world._resource_nodes[i]
		var row: Variant = payload.resources[i]
		if not row is Dictionary or int(row.get("id", -1)) != node.sim_id: return false
		var metadata: Array = [node.sim_id, var_to_bytes(node.global_position), node.resource_type, node.ore_name, var_to_bytes(node._visual_cfg)]
		_resources[node.get_instance_id()] = {"metadata": metadata.duplicate(true), "bytes": var_to_bytes(row)}
	return true

func capture(world: Node) -> Dictionary:
	var began := Time.get_ticks_usec()
	if not supports(world): return {"supported": false}
	# This view is never mounted. It borrows read-only references for this one
	# synchronous call, while the real world's arrays/flags never change.
	var view := EIWorld.new()
	for key: String in VIEW_FIELDS: view.set(key, world.get(key))
	var core: Dictionary = Codec.capture(view)
	view.free()
	var rows: Array = []
	var alive: Dictionary = {}
	for node: EIResourceNode in world._resource_nodes:
		var identity := node.get_instance_id()
		alive[identity] = true
		var metadata: Array = [node.sim_id, var_to_bytes(node.global_position), node.resource_type, node.ore_name, var_to_bytes(node._visual_cfg)]
		var cached: Dictionary = _resources.get(identity, {})
		if cached.is_empty() or cached.metadata != metadata:
			var row := {"id": node.sim_id, "position": Codec._pack(node.global_position), "fields": Codec._fields(node, Codec.RESOURCE_FIELDS)}
			cached = {"metadata": metadata.duplicate(true), "bytes": var_to_bytes(Codec._freeze_floats(row))}
			_resources[identity] = cached
		rows.append([cached.bytes, node.amount, node._fog_revealed])
	for identity in _resources.keys():
		if not alive.has(identity): _resources.erase(identity)
	var packet := {"schema": 1, "core": var_to_bytes(core), "resources": rows}
	var encoded := var_to_bytes(packet)
	last_capture_usec = Time.get_ticks_usec() - began
	return {"supported": true, "bytes": encoded, "header": core}

static func _dictionary_bytes(encoded: PackedByteArray) -> bool:
	return encoded.size() >= 16 and encoded.size() <= 32 * 1024 * 1024 and encoded.decode_u32(0) == TYPE_DICTIONARY and encoded.decode_u32(4) <= Codec.MAX_ENTITIES

# Shape admission for this exact-source private adapter. Semantic world recovery
# remains Codec.validate on main; worker publication must still refuse omitted or
# truncated rows instead of letting Store's generic plain-data contract admit them.
static func _keys(value: Variant, keys: Array) -> bool:
	if not value is Dictionary or value.size() != keys.size(): return false
	for key in keys:
		if not value.has(key): return false
	return true

static func _core_shape(core: Dictionary) -> bool:
	if not _keys(core, ["schema", "rules", "content", "map", "player", "enemies", "tick", "accumulator", "next_id", "rng", "rng_seed", "over", "outcome", "fog_time", "units", "buildings", "resources", "factions", "ai", "projectiles", "respawns", "fog"]): return false
	if core.schema != Codec.SCHEMA or core.rules != Codec.RULES or not core.content is String or core.content.is_empty() or not core.rng is String or not core.rng_seed is String or not core.over is bool or not core.enemies is Array: return false
	if not _keys(core.fog, ["current", "explored", "generation"]): return false
	var layouts := {
		"units": ["id", "card", "ship", "position", "yaw", "fields", "refs", "hosted", "fire", "effects"],
		"buildings": ["id", "def", "position", "yaw", "fields", "queue", "garrison", "builders", "attackers", "fire"],
		"resources": ["id", "position", "fields"],
		"factions": ["fields", "hq", "deck", "stock", "pop_used", "pop_cap", "civ", "research", "god"],
		"ai": ["faction", "fields"],
		"projectiles": ["id", "position", "target", "source", "damage", "life", "last", "color"],
		"respawns": ["faction", "card", "remaining"]}
	var fields := {"units": Codec.UNIT_FIELDS, "buildings": Codec.BUILDING_FIELDS, "resources": Codec.RESOURCE_FIELDS, "factions": Codec.FACTION_FIELDS, "ai": Codec.AI_FIELDS}
	for kind: String in layouts:
		if not core[kind] is Array or core[kind].size() > Codec.MAX_ENTITIES: return false
		for row: Variant in core[kind]:
			if not _keys(row, layouts[kind]): return false
			if fields.has(kind) and not _keys(row.fields, fields[kind]): return false
			match kind:
				"units":
					if not _keys(row.refs, Codec.UNIT_REFS) or not row.hosted is Array or not row.effects is Array: return false
				"buildings":
					if not row.queue is Array or not row.garrison is Array or not row.builders is Array or not row.attackers is Array: return false
					for entry: Variant in row.queue:
						if not _keys(entry, ["card", "ship", "time", "pop"]): return false
				"factions":
					if not _keys(row.civ, Codec.CIV_FIELDS) or not _keys(row.god, Codec.GOD_FIELDS) or not row.deck is Array: return false
	return true

static func resolve(encoded: PackedByteArray) -> Dictionary:
	if not _dictionary_bytes(encoded): return {"ok": false, "error": "Invalid captured world bytes."}
	var packet: Variant = bytes_to_var(encoded)
	if not packet is Dictionary or packet.size() != 3 or packet.get("schema") != 1 or not packet.get("core") is PackedByteArray or not packet.get("resources") is Array or packet.resources.size() > Codec.MAX_ENTITIES:
		return {"ok": false, "error": "Invalid captured world packet."}
	if not _dictionary_bytes(packet.core): return {"ok": false, "error": "Invalid captured header bytes."}
	var core: Variant = bytes_to_var(packet.core)
	if not core is Dictionary or not core.get("resources") is Array or not core.resources.is_empty(): return {"ok": false, "error": "Invalid captured world header."}
	for tuple in packet.resources:
		if not tuple is Array or tuple.size() != 3 or not tuple[0] is PackedByteArray or not tuple[1] is float or not is_finite(tuple[1]) or tuple[1] < 0.0 or not tuple[2] is bool: return {"ok": false, "error": "Invalid captured resource packet."}
		if not _dictionary_bytes(tuple[0]): return {"ok": false, "error": "Invalid captured metadata bytes."}
		var row: Variant = bytes_to_var(tuple[0])
		if not row is Dictionary or row.size() != 3 or not row.get("fields") is Dictionary: return {"ok": false, "error": "Invalid captured resource metadata."}
		row.fields.amount = Codec._freeze_floats(tuple[1])
		row.fields._fog_revealed = tuple[2]
		core.resources.append(row)
	if not _core_shape(core): return {"ok": false, "error": "Invalid captured world schema or row shape."}
	return {"ok": true, "payload": core, "error": ""}
