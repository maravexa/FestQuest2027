## ProceduralMapRegistry — the id grammar and cache for procedurally generated maps.
##
## Procedural map ids carry their own generation parameters:
##   procgen_<seed>            — a generated (finite) overworld
##   dungeon_<seed>_<index>    — the index-th dungeon mini-map attached to that overworld
##   infinite_<seed>           — the endless chunked biome overworld (InfiniteMap)
##   idungeon_<seed>_<index>   — a region dungeon entered FROM the infinite overworld
##                               (same generated dungeon content; the distinct prefix
##                               routes the return portal back to the infinite map)
##   island_<seed>             — the generated "Island Map" test (one big island in a sea)
##   isldungeon_<seed>_<index> — a dungeon entered from an islet portal on the island map
##                               (same generated dungeon content; the distinct prefix routes
##                               the return portal back to the island map)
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
const INFINITE_PREFIX: String = "infinite"
const INFINITE_DUNGEON_PREFIX: String = "idungeon"
const ISLAND_PREFIX: String = "island"
const ISLAND_DUNGEON_PREFIX: String = "isldungeon"

static var _definitions: Dictionary = {}
static var _layouts: Dictionary = {}


static func make_overworld_id(seed_value: int) -> StringName:
	return StringName("%s_%d" % [OVERWORLD_PREFIX, seed_value])


static func make_dungeon_id(seed_value: int, index: int) -> StringName:
	return StringName("%s_%d_%d" % [DUNGEON_PREFIX, seed_value, index])


static func make_blank_id(seed_value: int) -> StringName:
	return StringName("%s_%d" % [BLANK_PREFIX, seed_value])


static func make_infinite_id(seed_value: int) -> StringName:
	return StringName("%s_%d" % [INFINITE_PREFIX, seed_value])


## The infinite-map id carrying a custom generation config (the map-maker's output). A
## default config encodes no token, so this returns the plain `infinite_<seed>` form and
## existing maps stay byte-identical. See MapGenConfig for the token grammar.
static func make_infinite_id_for(config: MapGenConfig) -> StringName:
	var token: String = config.to_token()
	if token.is_empty():
		return make_infinite_id(config.seed_value)
	return StringName("%s_%d_%s" % [INFINITE_PREFIX, config.seed_value, token])


## Decodes the MapGenConfig carried by an infinite-map id (seed in slice 1, the optional
## config token in slice 2). A plain `infinite_<seed>` yields the default config.
static func parse_infinite_config(map_id: StringName) -> MapGenConfig:
	var token: String = String(map_id).get_slice("_", 2)
	return MapGenConfig.from_token(parse_seed(map_id), token)


static func make_infinite_dungeon_id(seed_value: int, index: int) -> StringName:
	return StringName("%s_%d_%d" % [INFINITE_DUNGEON_PREFIX, seed_value, index])


## The island map id for `seed_value`, optionally tagged with a central-layout TEMPLATE token (see
## IslandOceanProvider — "circle" / "crimson"). The plain `island_<seed>` form is the default Circle
## Island, so existing ids and saves keep working; other templates append "_<token>".
static func make_island_id(seed_value: int, template: StringName = &"circle") -> StringName:
	if template == &"" or template == &"circle":
		return StringName("%s_%d" % [ISLAND_PREFIX, seed_value])
	return StringName("%s_%d_%s" % [ISLAND_PREFIX, seed_value, template])


## The island id carrying a full authored generation config (the Map Maker's output). A default-knob
## config encodes only its template (or nothing for default Circle), so existing ids stay byte-identical.
## See IslandGenConfig for the suffix grammar.
static func make_island_id_for(config: IslandGenConfig) -> StringName:
	var suffix: String = config.id_suffix()
	if suffix.is_empty():
		return make_island_id(config.seed_value)
	return StringName("%s_%d_%s" % [ISLAND_PREFIX, config.seed_value, suffix])


## The central-layout template token encoded in an island id (the head of its suffix slice), or "circle".
static func parse_island_template(map_id: StringName) -> StringName:
	return IslandGenConfig.template_of_suffix(_island_suffix(map_id))


## The full IslandGenConfig encoded in an island id (template + tuned knobs); defaults for a plain id.
static func parse_island_config(map_id: StringName) -> IslandGenConfig:
	return IslandGenConfig.from_suffix(parse_seed(map_id), _island_suffix(map_id))


## The id's suffix slice (everything after `island_<seed>_`): the template token, optionally dotted
## with the tuned config fields. Empty for a plain `island_<seed>`.
static func _island_suffix(map_id: StringName) -> String:
	return String(map_id).get_slice("_", 2)


## A dungeon entered from the island map. The optional `template` token (appended as a 4th slice) is the
## parent island's template, so the dungeon's return portal can route home to the SAME island variant
## (e.g. the tutorial island, not the default circle). A circle/empty template keeps the plain
## `isldungeon_<seed>_<index>` form, so existing islet-dungeon ids stay byte-identical.
static func make_island_dungeon_id(seed_value: int, index: int, template: StringName = &"circle") -> StringName:
	if template == &"" or template == &"circle":
		return StringName("%s_%d_%d" % [ISLAND_DUNGEON_PREFIX, seed_value, index])
	return StringName("%s_%d_%d_%s" % [ISLAND_DUNGEON_PREFIX, seed_value, index, template])


## The parent island's template token carried by an island-dungeon id (4th slice), or "circle".
static func parse_island_dungeon_template(map_id: StringName) -> StringName:
	var tok: String = String(map_id).get_slice("_", 3)
	return StringName(tok) if tok != "" else &"circle"


## NOTE: the plain infinite overworld is deliberately NOT "procedural" here — it has
## no MapDefinition / BuildLayout (chunks generate themselves), so the finite-map
## pipelines (definition_for, layout restore, the build-mode dungeon list) must not
## claim it. Its dungeons ARE procedural: they reuse the generated dungeon content.
static func is_procedural_id(map_id: StringName) -> bool:
	var prefix: String = String(map_id).get_slice("_", 0)
	return prefix == OVERWORLD_PREFIX or prefix == DUNGEON_PREFIX or prefix == BLANK_PREFIX \
			or prefix == INFINITE_DUNGEON_PREFIX or prefix == ISLAND_PREFIX \
			or prefix == ISLAND_DUNGEON_PREFIX


## True for BOTH dungeon flavours — finite-overworld dungeons and infinite-overworld
## region dungeons share the same generated content and dungeon map scene.
static func is_dungeon_id(map_id: StringName) -> bool:
	var prefix: String = String(map_id).get_slice("_", 0)
	return prefix == DUNGEON_PREFIX or prefix == INFINITE_DUNGEON_PREFIX \
			or prefix == ISLAND_DUNGEON_PREFIX


static func is_blank_id(map_id: StringName) -> bool:
	return String(map_id).get_slice("_", 0) == BLANK_PREFIX


static func is_infinite_id(map_id: StringName) -> bool:
	return String(map_id).get_slice("_", 0) == INFINITE_PREFIX


static func is_infinite_dungeon_id(map_id: StringName) -> bool:
	return String(map_id).get_slice("_", 0) == INFINITE_DUNGEON_PREFIX


## True for the generated island overworld (NOT its islet dungeons — those are dungeon ids).
static func is_island_id(map_id: StringName) -> bool:
	return String(map_id).get_slice("_", 0) == ISLAND_PREFIX


## True for a dungeon entered from an islet portal on the island map.
static func is_island_dungeon_id(map_id: StringName) -> bool:
	return String(map_id).get_slice("_", 0) == ISLAND_DUNGEON_PREFIX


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
	elif is_island_id(map_id):
		def = IslandMapGenerator.build_island_definition(parse_seed(map_id))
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
	elif is_island_id(map_id):
		var idef: MapDefinition = definition_for(map_id)
		if idef:
			layout = IslandMapGenerator.build_island_layout(parse_seed(map_id), idef)
	elif is_procedural_id(map_id):
		var def: MapDefinition = definition_for(map_id)
		if def:
			layout = MapGenerator.build_overworld_layout(parse_seed(map_id), def)
	if layout:
		_layouts[map_id] = layout
	return layout
