## BuildingRegistry — the runtime index of player-authored structures (BuildingLibrary's .tres), the
## seam that lets the map generator spawn hand-built structures by biome. Lazily loads every
## BuildingDefinition once, indexing them by id and by the biomes their biome_weights name. ZoneProfiles
## folds entries_for(biome) into each biome's structures table, and ChunkManager spawns the merged build
## (BuildingMeshMerger) when a picked structure id resolves to a building here instead of a preset scene.
##
## Pure static (mirrors GlbLibrary / CutsceneLibrary). Loaded on the main thread (structure placement is
## main-thread only); call reload() after the Building editor saves so new structures appear without a
## restart.
class_name BuildingRegistry
extends RefCounted

static var _ready: bool = false
static var _by_id: Dictionary = {}      # building_id -> BuildingDefinition
static var _by_biome: Dictionary = {}   # biome (ZoneData.Territory int) -> Array[{structure_id, weight}]


static func _ensure() -> void:
	if _ready:
		return
	_ready = true
	for def: BuildingDefinition in BuildingLibrary.load_all():
		if def.building_id == &"":
			continue
		_by_id[def.building_id] = def
		for biome_key: Variant in def.biome_weights:
			var biome: int = int(biome_key)
			var w: float = float(def.biome_weights[biome_key])
			if w <= 0.0:
				continue
			if not _by_biome.has(biome):
				_by_biome[biome] = []
			(_by_biome[biome] as Array).append({"structure_id": def.building_id, "weight": w})


## Re-reads the buildings dir + drops the merged-mesh cache (call after the editor saves a structure).
static func reload() -> void:
	_ready = false
	_by_id.clear()
	_by_biome.clear()
	BuildingMeshMerger.clear_cache()


static func has_building(id: StringName) -> bool:
	_ensure()
	return _by_id.has(id)


static func get_building(id: StringName) -> BuildingDefinition:
	_ensure()
	return _by_id.get(id, null)


## The {structure_id, weight} entries for player buildings that spawn in `biome` (empty when none) —
## ZoneProfiles appends these to the biome's default structures table.
static func entries_for(biome: int) -> Array:
	_ensure()
	return _by_biome.get(biome, [])
