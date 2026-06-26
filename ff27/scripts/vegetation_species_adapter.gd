## VegetationSpeciesAdapter — resolves a SceneAssetRegistry vegetation asset_id to a VegetationSpecies
## (Phase 4b, inert). The override-aware bridge the 4c promotion / 4d cutover will consume: only 3 species
## are hand-authored as `.tres`, so this synthesizes the rest from the registry entry.
##
##   resolve(asset_id):
##     1. an authored ff27/data/vegetation/<id>.tres WINS (load + return);
##     2. else SYNTHESIZE from SceneAssetRegistry.get_entry(id): direct field copies + `active_scene`
##        ← entry.scene, `layer` ← ZoneProfiles scan, `growth_archetype` ← layer→archetype, variety/growth
##        left at null-safe defaults (empty ⇒ legacy 0.5*level, single instance; no tint data in registry);
##     3. out-of-scope assets (minerals layer 8, vines layer 5, or not scattered) → null + a one-time warning.
##
## Pure data — no nodes, no rendering. Nothing live references it yet (4d wires it; AUTOLOAD CANDIDATE for
## 4d so the cache/layer-index build once per session — do NOT register it as an autoload here).
class_name VegetationSpeciesAdapter
extends RefCounted

const AUTHORED_DIR: String = "res://ff27/data/vegetation/"
const OVERLAY_CONTAINER: StringName = &"Berries"  # registry model_keep_overlay bool → this container

## Vegetation layers → growth archetype (the 4b mapping; FRUIT_TREES→TREE, updating Phase-1's tentative
## SHRUB). Layers 5 (vines) and 8 (minerals) are intentionally ABSENT → any asset there is out of scope.
## subtype needs no extra override here (every in-scope asset is subtype "vegetation").
## Values are VegetationEnums.Archetype ints (CLUMP=0, SHRUB=1, TREE=2, VINE=3) — written as literals so
## this remains a valid compile-time const (no cross-class reference in the const expression).
const LAYER_ARCHETYPE: Dictionary = {
	0: 2,  # TALL_TREES → TREE
	1: 2,  # FRUIT_TREES → TREE
	2: 1,  # BUSHES → SHRUB
	3: 0,  # HERBS → CLUMP
	4: 0,  # FLOWERS → CLUMP
	6: 0,  # GRASS → CLUMP
	7: 0,  # FUNGUS → CLUMP
	9: 0,  # AQUATIC → CLUMP
}

var _cache: Dictionary = {}     # asset_id -> VegetationSpecies (or null) — cached, incl. nulls
var _layer_of: Dictionary = {}  # asset_id -> int layer (from ZoneProfiles default tables)
var _warned: Dictionary = {}    # asset_id -> true (one-time out-of-scope warning)
var _indexed: bool = false


## Resolves one asset_id (cached). Authored .tres wins; else synthesize; null (+ one-time warn) when the
## asset is out of scope (minerals/vines/not scattered) or has no registry entry.
func resolve(asset_id: StringName) -> VegetationSpecies:
	if _cache.has(asset_id):
		return _cache[asset_id]
	var result: VegetationSpecies = _resolve_uncached(asset_id)
	_cache[asset_id] = result
	return result


## Every in-scope (scattered, non-mineral, non-vine) asset → its resolved species.
func resolve_all() -> Dictionary:
	var out: Dictionary = {}
	for aid: StringName in in_scope_ids():
		var sp: VegetationSpecies = resolve(aid)
		if sp != null:
			out[aid] = sp
	return out


## The in-scope asset_ids: those scattered by ZoneProfiles in a bufferable vegetation layer.
func in_scope_ids() -> Array:
	_ensure_index()
	var out: Array = []
	for aid: StringName in _layer_of:
		if LAYER_ARCHETYPE.has(int(_layer_of[aid])):
			out.append(aid)
	return out


## Inferred layer for an asset (from ZoneProfiles defaults), or -1 if it is not scattered anywhere.
func layer_of(asset_id: StringName) -> int:
	_ensure_index()
	return int(_layer_of.get(asset_id, -1))


# ── internals ──────────────────────────────────────────────────────────────────

func _resolve_uncached(asset_id: StringName) -> VegetationSpecies:
	var authored: VegetationSpecies = _load_authored(asset_id)
	if authored != null:
		return authored
	var entry: Dictionary = SceneAssetRegistry.get_entry(asset_id)
	if entry.is_empty():
		_warn_once(asset_id, "no SceneAssetRegistry entry")
		return null
	var layer: int = layer_of(asset_id)
	if not LAYER_ARCHETYPE.has(layer):
		_warn_once(asset_id, "out of scope (layer %d is not a bufferable vegetation layer)" % layer)
		return null
	return _synthesize(asset_id, entry, layer)


func _load_authored(asset_id: StringName) -> VegetationSpecies:
	var path: String = AUTHORED_DIR + String(asset_id) + ".tres"
	if not ResourceLoader.exists(path):
		return null
	return load(path) as VegetationSpecies


func _synthesize(asset_id: StringName, entry: Dictionary, layer: int) -> VegetationSpecies:
	var s: VegetationSpecies = VegetationSpecies.new()
	s.id = asset_id
	s.display_name = String(entry.get("name", String(asset_id)))
	s.layer = layer
	s.growth_archetype = int(LAYER_ARCHETYPE[layer])
	s.subtype = StringName(entry.get("subtype", SceneAssetRegistry.SUBTYPE_VEGETATION))
	s.base_scale = float(entry.get("scale", 1.0))
	s.model_height = float(entry.get("model_height", 0.0))
	var meshes: Array[String] = []
	var model: String = String(entry.get("model", ""))
	if model != "":
		meshes.append(model)  # single stage; a TREE sapling stage is a known gap (coverage doc)
	s.stage_meshes = meshes
	s.active_scene = String(entry.get("scene", ""))
	# Aquatic plants carry no GLB (empty stage_meshes); the kind tells VegetationMeshBaker which
	# AquaticMeshBuilder blade fan to source. Land plants leave this empty.
	if bool(entry.get(AquaticMeshBuilder.AQUATIC_MESH_FLAG, false)):
		s.aquatic_kind = StringName(entry.get(AquaticMeshBuilder.AQUATIC_KIND_META, &"reed"))
	s.harvest_kind = StringName(entry.get("harvest", &""))
	s.yield_item = StringName(entry.get("yield_item", &""))
	var overlay: Array[StringName] = []
	if bool(entry.get("model_keep_overlay", false)):
		overlay.append(OVERLAY_CONTAINER)
	s.keep_overlay = overlay
	var src: Array[StringName] = [asset_id]
	s.source_asset_ids = src
	# Variety + growth fields stay at their null-safe defaults: empty growth arrays ⇒ legacy 0.5*level
	# single instance; rotation_y_random defaults true; tint_palette empty (no registry variant data).
	return s


## Builds asset_id → layer from the ZoneProfiles DEFAULT tables (not build-mode edits). Warns on the
## (none-known) data smell of an asset listed under two different layers.
func _ensure_index() -> void:
	if _indexed:
		return
	_indexed = true
	var profiles: Dictionary = ZoneProfiles.defaults()
	for territory: int in profiles:
		var layers: Array = (profiles[territory] as Dictionary).get("layers", [])
		for layer: int in range(layers.size()):
			for entry: Dictionary in layers[layer]:
				var aid: StringName = StringName(entry.get("asset_id", &""))
				if aid == &"" or aid == ZoneProfiles.VINE_SPECIES:
					continue
				if _layer_of.has(aid):
					if int(_layer_of[aid]) != layer:
						push_warning("VegetationSpeciesAdapter: '%s' appears in layers %d and %d (data smell)" % [aid, int(_layer_of[aid]), layer])
				else:
					_layer_of[aid] = layer


func _warn_once(asset_id: StringName, reason: String) -> void:
	if _warned.has(asset_id):
		return
	_warned[asset_id] = true
	push_warning("VegetationSpeciesAdapter: '%s' → null (%s)" % [asset_id, reason])
