## OutfitRegistry — the single source of truth for every worn OUTFIT (skinned clothing set), merging
## three sources into one list, mirroring CharacterRegistry:
##
##   1. builtin — the shipped Modular Fantasy outfits, seeded in code (their part paths under res://).
##   2. core    — OutfitDefinition .tres under CORE_DIR (res://shared/data/outfits/). Developer-authored,
##                ADD-ONLY (added / overwritten, never deleted in-game), like core characters.
##   3. mod     — OutfitDefinition entries loaded from user://mods/<mod>/outfits.json by ModLoader, kept
##                per mod so a mod can be unregistered cleanly. This is how CUSTOM CLOTHES are loaded.
##
## Pure static data — no autoload, no scene deps, no ff27 dependency — lazily initialised on first
## access, exactly like CharacterRegistry / CharacterRoster / CosmeticsCatalog. EquipmentData routes its
## outfit queries (is_skinned / parts_for / slot_for / hides / fit) through here, and ItemDatabase
## synthesises an inventory entry for any registered outfit lacking a hand-authored ITEMS row, so a
## mod / core outfit lists, equips and renders exactly like the built-ins.
class_name OutfitRegistry

## Folder holding developer core OutfitDefinition .tres files.
const CORE_DIR: String = "res://shared/data/outfits/"
## Where the shipped Modular Fantasy parts live (built-in seed paths).
const _MODULAR_DIR: String = "res://ff27/assets/gear/ModularOutfitsFantasy/Exports/glTF (Godot-Unreal)/Modular Parts/"

static var _initialized: bool = false
static var _builtin: Array[OutfitDefinition] = []
static var _core: Array[OutfitDefinition] = []
## mod_id(String) → Array[OutfitDefinition] for that mod (preserves grouping for unregister).
static var _mod: Dictionary = {}


# ── Initialisation ────────────────────────────────────────────────────────────────────────────────

static func _ensure_init() -> void:
	if _initialized:
		return
	_initialized = true
	_seed_builtin()
	_scan_core()


## (Re)scans CORE_DIR for OutfitDefinition .tres. Called once at init and again after a Save-to-Core.
static func reload_core() -> void:
	_initialized = true
	_seed_builtin()
	_scan_core()


static func _seed_builtin() -> void:
	_builtin.clear()
	_builtin.append(_mk("outfit_peasant_m", "Peasant Garb",
		"A humble set of commoner's clothes — tunic, sleeves, trousers and worn shoes.",
		["Male_Peasant_Body", "Male_Peasant_Arms", "Male_Peasant_Legs", "Male_Peasant_Feet"]))
	_builtin.append(_mk("outfit_peasant_f", "Peasant Dress",
		"A humble set of commoner's clothes — bodice, sleeves, skirt and worn shoes.",
		["Female_Peasant_Body", "Female_Peasant_Arms", "Female_Peasant_Legs", "Female_Peasant_Feet"]))
	_builtin.append(_mk("outfit_ranger_m", "Ranger's Attire",
		"A wanderer's outfit: hooded jerkin, pauldrons, gloves, leggings and travelling boots.",
		["Male_Ranger_Body", "Male_Ranger_Arms", "Male_Ranger_Legs", "Male_Ranger_Feet_Boots",
			"Male_Ranger_Head_Hood", "Male_Ranger_Acc_Pauldron"]))
	_builtin.append(_mk("outfit_ranger_f", "Ranger's Attire",
		"A wanderer's outfit: hooded jerkin, pauldrons, gloves, leggings and travelling boots.",
		["Female_Ranger_Body", "Female_Ranger_Arms", "Female_Ranger_Legs", "Female_Ranger_Feet",
			"Female_Ranger_Head_Hood", "Female_Ranger_Acc_Pauldrons"]))


## Builds a built-in OutfitDefinition: full-body (hides BELOW_NECK), parts resolved under _MODULAR_DIR.
static func _mk(id: String, display_name: String, description: String, part_files: Array) -> OutfitDefinition:
	var def := OutfitDefinition.new()
	def.id = StringName(id)
	def.display_name = display_name
	def.description = description
	def.slot = OutfitDefinition.SLOT_ARMOR
	def.hides = BodyRegion.BELOW_NECK
	var parts: Array[String] = []
	for f: String in part_files:
		parts.append("%s%s.gltf" % [_MODULAR_DIR, f])
	def.parts = parts
	def.source = &"builtin"
	return def


static func _scan_core() -> void:
	_core.clear()
	var dir: DirAccess = DirAccess.open(CORE_DIR)
	if dir == null:
		return  # No core outfits authored yet — totally normal.
	dir.list_dir_begin()
	var file_name: String = dir.get_next()
	while file_name != "":
		if not dir.current_is_dir() and file_name.ends_with(".tres"):
			var path: String = CORE_DIR + file_name
			var res: Resource = load(path)
			if res is OutfitDefinition:
				var def: OutfitDefinition = res as OutfitDefinition
				def.source = &"core"
				def.tres_path = path
				if def.id == &"":
					def.id = StringName(file_name.get_basename())
				_core.append(def)
			else:
				push_warning("OutfitRegistry: '%s' is not an OutfitDefinition; skipped." % path)
		file_name = dir.get_next()
	dir.list_dir_end()


# ── Queries ───────────────────────────────────────────────────────────────────────────────────────

## Every outfit (builtin → core → mod), de-duplicated by id (first occurrence wins, so a built-in is
## never shadowed by a same-id custom entry).
static func all_outfits() -> Array[OutfitDefinition]:
	_ensure_init()
	var out: Array[OutfitDefinition] = []
	var seen: Dictionary = {}
	for def: OutfitDefinition in _flatten():
		if seen.has(def.id):
			continue
		seen[def.id] = true
		out.append(def)
	return out


## The OutfitDefinition for `item_id`, or null when it isn't a registered outfit.
static func get_outfit(item_id: String) -> OutfitDefinition:
	for def: OutfitDefinition in all_outfits():
		if String(def.id) == item_id:
			return def
	return null


## True when `item_id` is a registered outfit (a skinned clothing set).
static func is_outfit(item_id: String) -> bool:
	return get_outfit(item_id) != null


## Every outfit id, in order. Folded into EquipmentData.all_ids().
static func all_ids() -> Array[String]:
	var out: Array[String] = []
	for def: OutfitDefinition in all_outfits():
		out.append(String(def.id))
	return out


# ── Core registration (ADD-ONLY — no delete, like CharacterRegistry) ────────────────────────────────

static func register_core(_def: OutfitDefinition) -> void:
	reload_core()


# ── Mod registration (ModLoader-driven) ─────────────────────────────────────────────────────────────

## Registers one mod outfit, replacing any prior def with the same id within that mod (clean reload).
static func register_mod_outfit(def: OutfitDefinition) -> void:
	_ensure_init()
	var list: Array = _mod.get(def.mod_id, [])
	list = list.filter(func(d: OutfitDefinition) -> bool: return d.id != def.id)
	list.append(def)
	_mod[def.mod_id] = list


## Drops every outfit contributed by `mod_id` (ModLoader.disable_mod / unregister_mod).
static func unregister_mod(mod_id: String) -> void:
	_mod.erase(mod_id)


## Builds a mod OutfitDefinition from an outfits.json entry. The id is prefixed "mod_<mod_id>_" (like
## ModLoader's cards / characters) to prevent collisions. `mod_path` resolves relative part filenames to
## the mod folder so a mod can ship its own glTF/glb parts. Returns null when malformed.
static func from_json(data: Dictionary, mod_id: String, mod_path: String) -> OutfitDefinition:
	var raw_id: String = str(data.get("id", "")).strip_edges()
	if raw_id == "":
		push_warning("OutfitRegistry: mod '%s' has an outfit with no id; skipped." % mod_id)
		return null
	var def := OutfitDefinition.new()
	def.id = StringName("mod_%s_%s" % [mod_id, raw_id])
	def.display_name = str(data.get("display_name", raw_id))
	def.description = str(data.get("description", ""))
	def.slot = int(data.get("slot", OutfitDefinition.SLOT_ARMOR))
	def.parts = _resolve_parts(data.get("parts", []), mod_path)
	if data.has("hides"):
		def.hides = BodyRegion.from_string_array(data.get("hides", []))
	else:
		def.hides = BodyRegion.BELOW_NECK  # default: a full-body outfit replaces the below-neck body
	def.fit_scale = float(data.get("fit_scale", 1.0))
	def.fit_offset = _to_vec3(data.get("fit_offset", null))
	def.neck_clip_offset = float(data.get("neck_clip_offset", 0.0))
	def.source = &"mod"
	def.mod_id = mod_id
	if def.parts.is_empty():
		push_warning("OutfitRegistry: mod '%s' outfit '%s' has no parts; skipped." % [mod_id, raw_id])
		return null
	return def


# ── Helpers ─────────────────────────────────────────────────────────────────────────────────────────

## builtin + core + every mod's outfits (mods sorted by id for a stable order).
static func _flatten() -> Array[OutfitDefinition]:
	var out: Array[OutfitDefinition] = []
	out.append_array(_builtin)
	out.append_array(_core)
	var mod_ids: Array = _mod.keys()
	mod_ids.sort()
	for mid: String in mod_ids:
		for def: OutfitDefinition in _mod[mid]:
			out.append(def)
	return out


## Resolves a JSON part list to absolute paths: a res:// / user:// path is kept; a bare filename is
## joined onto the mod folder so a mod can ship its parts alongside outfits.json.
static func _resolve_parts(raw: Variant, mod_path: String) -> Array[String]:
	var out: Array[String] = []
	if raw is Array:
		for p: Variant in raw:
			var s: String = str(p).strip_edges()
			if s == "":
				continue
			if s.begins_with("res://") or s.begins_with("user://"):
				out.append(s)
			else:
				out.append(mod_path.path_join(s))
	return out


static func _to_vec3(raw: Variant) -> Vector3:
	if raw is Array and raw.size() >= 3:
		return Vector3(float(raw[0]), float(raw[1]), float(raw[2]))
	return Vector3.ZERO
