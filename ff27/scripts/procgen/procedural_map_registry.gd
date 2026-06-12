## ProceduralMapRegistry — the id grammar and cache for procedurally generated maps.
##
## Procedural map ids carry their own generation parameters:
##   procgen_<seed>            — a generated overworld
##   dungeon_<seed>_<index>    — the index-th dungeon mini-map attached to that overworld
##
## Everything re-derives from the id string, so a procedural map referenced by a save file
## (FF27SaveManager records the active map_id and routes it back through MapRouter on load)
## resolves identically after a full process restart — no runtime registration step exists
## to forget. Definitions and layouts are cached per id; both are deterministic from the id,
## so the cache is purely an optimisation.
class_name ProceduralMapRegistry


const OVERWORLD_PREFIX: String = "procgen"
const DUNGEON_PREFIX: String = "dungeon"
const BLANK_PREFIX: String = "blank"

static var _definitions: Dictionary = {}
static var _layouts: Dictionary = {}


static func make_overworld_id(seed_value: int) -> StringName:
	return StringName("%s_%d" % [OVERWORLD_PREFIX, seed_value])


static func make_dungeon_id(seed_value: int, index: int) -> StringName:
	return StringName("%s_%d_%d" % [DUNGEON_PREFIX, seed_value, index])


static func make_blank_id(seed_value: int) -> StringName:
	return StringName("%s_%d" % [BLANK_PREFIX, seed_value])


static func is_procedural_id(map_id: StringName) -> bool:
	var prefix: String = String(map_id).get_slice("_", 0)
	return prefix == OVERWORLD_PREFIX or prefix == DUNGEON_PREFIX or prefix == BLANK_PREFIX


static func is_dungeon_id(map_id: StringName) -> bool:
	return String(map_id).get_slice("_", 0) == DUNGEON_PREFIX


static func is_blank_id(map_id: StringName) -> bool:
	return String(map_id).get_slice("_", 0) == BLANK_PREFIX


## The generation seed encoded in a procedural map id.
static func parse_seed(map_id: StringName) -> int:
	return int(String(map_id).get_slice("_", 1))


## The dungeon index encoded in a dungeon map id.
static func parse_dungeon_index(map_id: StringName) -> int:
	return int(String(map_id).get_slice("_", 2))


## The MapDefinition for a procedural map id (generated on first request, then cached).
## Null for non-procedural ids.
static func definition_for(map_id: StringName) -> MapDefinition:
	if _definitions.has(map_id):
		return _definitions[map_id]
	var def: MapDefinition = null
	if is_dungeon_id(map_id):
		def = MapGenerator.build_dungeon_definition(parse_seed(map_id), parse_dungeon_index(map_id))
	elif is_blank_id(map_id):
		def = MapGenerator.build_blank_definition(parse_seed(map_id))
	elif is_procedural_id(map_id):
		def = MapGenerator.build_overworld_definition(parse_seed(map_id))
	if def:
		def.map_id = map_id
		_definitions[map_id] = def
	return def


## The generated BuildLayout for a procedural map id (generated on first request, then
## cached). Null for non-procedural ids. This is only the generated BASELINE — once the
## player hits "Save to Core", the saved layout file takes over entirely.
static func layout_for(map_id: StringName) -> BuildLayout:
	if _layouts.has(map_id):
		return _layouts[map_id]
	var layout: BuildLayout = null
	if is_dungeon_id(map_id):
		layout = MapGenerator.build_dungeon_layout(parse_seed(map_id), parse_dungeon_index(map_id))
	elif is_blank_id(map_id):
		layout = MapGenerator.build_blank_layout()
	elif is_procedural_id(map_id):
		var def: MapDefinition = definition_for(map_id)
		if def:
			layout = MapGenerator.build_overworld_layout(parse_seed(map_id), def)
	if layout:
		_layouts[map_id] = layout
	return layout
