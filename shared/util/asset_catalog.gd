## AssetCatalog — the one standardized, lazy, context-aware way to fetch + filter the game's assets.
##
## Every menu that needs a DYNAMIC list of in-game assets (the dev editors' object/art/cutscene pickers,
## the Empire Icon research tree's profile pictures, the shop's card art, …) used to re-roll its own
## directory scan + filter bank. This consolidates that: ask for assets by TYPE, filter by CONTEXT (which
## layer or mod the asset is from), and get back lightweight AssetEntry rows whose thumbnails load lazily
## through the shared LazyLoader / JobSystem (so a grid of hundreds never stalls the game).
##
## It is a LAZY STATIC SERVICE (the GlbLibrary pattern), NOT an autoload: there is zero startup cost — the
## first query for a type triggers that type's scan and caches the result for the session; subsequent
## queries filter the cached arrays in memory. It owns no Node and no LazyLoader (the picker widget owns
## that), so it works while the tree is paused and is safe to call from anywhere.
##
## Under the hood it WRAPS the existing scanners rather than replacing them — ImageLibrary (images),
## GlbLibrary (models), ResourceLibrary (.tres data), CardDatabase (cards) — and decorates each row with
## its `source`/`mod_id`. Existing direct callers of those scanners keep working untouched.
class_name AssetCatalog
extends RefCounted

## The asset families the catalog can index. (TD_MAP / EI_FACTION are reserved enum slots for the
## code/library-backed data those layers own; wired when their editors migrate — see the plan.)
enum AssetType { IMAGE, MODEL, CARD, CUTSCENE, THEME, CHARACTER, DECK, TD_MAP, EI_FACTION, OTHER }

## Provenance/context — the layer (or mod) an asset belongs to. THIS is the axis the editors filter on
## ("show me only Empire Icon art", "hide mod assets", …).
enum Source { SHARED, OVERWORLD, ICONS_TCG, ICONS_TD, EMPIRE_ICON, CYBER_GIRL, MOD, UNKNOWN }

## res:// roots the IMAGE scan walks (one per layer, so source classification is clean). ImageLibrary
## dedups across roots and prunes .godot/.git/.import, so listing overlapping/broad roots is safe.
const IMAGE_ROOTS: Array[String] = [
	"res://assets/", "res://shared/", "res://ff27/",
	"res://icons_tcg/", "res://icons_td/", "res://empire_icon/", "res://cyber_girl/",
]

## Injected into the PCK at export time by addons/asset_manifest. In exported builds DirAccess can't see
## the source images/models (they ship as imported .ctex / scenes), so the catalog reads source res://
## paths from here instead — mirroring how CardDatabase falls back to its card manifest. Keep in sync
## with addons/asset_manifest/asset_manifest_export_plugin.gd.
const MANIFEST_PATH: String = "res://shared/data/asset_manifest.json"

## Where each .tres-backed data type lives (scanned recursively, remap-safe, via ResourceLibrary).
const DATA_DIRS: Dictionary = {
	AssetType.CUTSCENE: "res://shared/data/cutscenes/",
	AssetType.THEME: "res://shared/data/themes/",
	AssetType.CHARACTER: "res://shared/data/characters/",
	AssetType.DECK: "res://shared/data/decks/",
}

## First-path-segment → Source. "assets"/"shared" are the shared spine; the layer folders map to their
## layer; "mods" is handled separately (it carries a mod id).
const _LAYER_SOURCE: Dictionary = {
	"assets": Source.SHARED, "shared": Source.SHARED,
	"ff27": Source.OVERWORLD, "icons_tcg": Source.ICONS_TCG, "icons_td": Source.ICONS_TD,
	"empire_icon": Source.EMPIRE_ICON, "cyber_girl": Source.CYBER_GIRL,
}

const _SOURCE_LABELS: Dictionary = {
	Source.SHARED: "Shared", Source.OVERWORLD: "Overworld", Source.ICONS_TCG: "Icons TCG",
	Source.ICONS_TD: "Icons TD", Source.EMPIRE_ICON: "Empire Icon", Source.CYBER_GIRL: "Cyber Girl",
	Source.MOD: "Mods", Source.UNKNOWN: "Other",
}

# Per-type session cache (AssetType:int → Array[AssetEntry]), filled lazily on first query.
static var _cache: Dictionary = {}
# Parsed export manifest (only touched in exported builds), loaded once.
static var _manifest_cache: Dictionary = {}
static var _manifest_loaded: bool = false


## A filter passed to query(). Every field is "don't filter on this axis" when left empty/default
## (mirrors CardDatabase.query's empty-array convention).
class AssetQuery extends RefCounted:
	var types: Array[int] = []          # [] = all implemented types
	var sources: Array[int] = []        # [] = all sources (the context axis)
	var categories: Array[String] = []  # [] = all categories
	var search: String = ""             # case-insensitive substring over name + category
	var mod_ids: Array[String] = []     # [] = all mods
	var include_mods: bool = true       # false = hide every MOD-sourced entry outright


# ── Public query API ─────────────────────────────────────────────────────────────────────────────

## All entries of one type, building + caching the type's index on first call.
static func entries_of_type(t: int) -> Array[AssetEntry]:
	if _cache.has(t):
		return _cache[t]
	var rows: Array[AssetEntry] = _scan_type(t)
	_cache[t] = rows
	return rows


## Filter the cached per-type indices by `q`. No disk work after each requested type's first scan.
static func query(q: AssetQuery) -> Array[AssetEntry]:
	var types: Array[int] = q.types if not q.types.is_empty() else implemented_types()
	var search_lc: String = q.search.to_lower()
	var out: Array[AssetEntry] = []
	for t: int in types:
		for e: AssetEntry in entries_of_type(t):
			if not q.include_mods and e.source == Source.MOD:
				continue
			if not q.sources.is_empty() and e.source not in q.sources:
				continue
			if not q.mod_ids.is_empty() and e.mod_id not in q.mod_ids:
				continue
			if not q.categories.is_empty() and e.category not in q.categories:
				continue
			if search_lc != "" and not (e.name.to_lower().contains(search_lc) or e.category.to_lower().contains(search_lc)):
				continue
			out.append(e)
	return out


## The distinct sources present among a type's entries, in enum order — for populating a filter dropdown.
static func sources_present(t: int) -> Array[int]:
	var seen: Dictionary = {}
	for e: AssetEntry in entries_of_type(t):
		seen[e.source] = true
	var out: Array[int] = []
	for s: int in [Source.SHARED, Source.OVERWORLD, Source.ICONS_TCG, Source.ICONS_TD,
			Source.EMPIRE_ICON, Source.CYBER_GIRL, Source.MOD, Source.UNKNOWN]:
		if seen.has(s):
			out.append(s)
	return out


## The distinct categories present among a type's entries (optionally restricted to `sources`), sorted.
static func categories_present(t: int, sources: Array[int] = []) -> Array[String]:
	var seen: Dictionary = {}
	for e: AssetEntry in entries_of_type(t):
		if not sources.is_empty() and e.source not in sources:
			continue
		seen[e.category] = true
	var out: Array[String] = []
	for c: Variant in seen.keys():
		out.append(String(c))
	out.sort_custom(func(a: String, b: String) -> bool: return a.naturalnocasecmp_to(b) < 0)
	return out


## The asset types the catalog actually indexes today (excludes the reserved TD_MAP/EI_FACTION slots).
static func implemented_types() -> Array[int]:
	return [AssetType.IMAGE, AssetType.MODEL, AssetType.CARD,
		AssetType.CUTSCENE, AssetType.THEME, AssetType.CHARACTER, AssetType.DECK]


## Human-readable label for a Source (for filter-bar dropdowns).
static func source_label(source: int) -> String:
	return _SOURCE_LABELS.get(source, "Other")


## Drop the cached index for one type (or all, t < 0) so the next query rescans. Called by ModLoader on
## any mod mutation and by editors after a Save-to-Core / Upload, so open pickers pick up new assets.
static func invalidate(t: int = -1) -> void:
	if t < 0:
		_cache.clear()
	else:
		_cache.erase(t)


# ── Path classification (shared with GlbLibrary) ─────────────────────────────────────────────────

## The Source a res:// (or user://) path belongs to: a "mods/<id>/…" path is MOD, otherwise the first
## path segment selects the layer (see _LAYER_SOURCE), defaulting to UNKNOWN.
static func source_for(path: String) -> int:
	var rel: String = path.trim_prefix("res://").trim_prefix("user://")
	var parts: PackedStringArray = rel.split("/")
	if parts.size() >= 2 and parts[0] == "mods":
		return Source.MOD
	if parts.size() > 0:
		return _LAYER_SOURCE.get(parts[0], Source.UNKNOWN)
	return Source.UNKNOWN


## The owning mod id for a "mods/<id>/…" path, else "".
static func mod_id_for(path: String) -> String:
	var rel: String = path.trim_prefix("res://").trim_prefix("user://")
	var parts: PackedStringArray = rel.split("/")
	if parts.size() >= 2 and parts[0] == "mods":
		return parts[1]
	return ""


## The asset category for a path: the folder just inside an "assets/" dir (characters, gear, props, …),
## else the top-level layer folder. Lifted here from GlbLibrary._category_for so the heuristic lives in
## exactly one place; GlbLibrary now delegates to it (behaviour preserved).
static func category_for(path: String) -> String:
	var rel: String = path.trim_prefix("res://").trim_prefix("user://")
	var parts: PackedStringArray = rel.split("/")
	var ai: int = -1
	for i: int in parts.size():
		if parts[i] == "assets":
			ai = i
			break
	# A subfolder exists between "assets/" and the file → that subfolder is the category.
	if ai >= 0 and ai + 1 < parts.size() - 1:
		return parts[ai + 1]
	return parts[0] if parts.size() > 0 else "other"


# ── Type scanners (wrap the existing libraries, decorate with source/mod_id) ─────────────────────

static func _scan_type(t: int) -> Array[AssetEntry]:
	match t:
		AssetType.IMAGE:
			return _scan_images()
		AssetType.MODEL:
			return _scan_models()
		AssetType.CARD:
			return _scan_cards()
		AssetType.CHARACTER:
			return _scan_characters()
		AssetType.CUTSCENE, AssetType.THEME, AssetType.DECK:
			return _scan_data(t)
		_:
			return []  # TD_MAP / EI_FACTION reserved; OTHER has no source


## Codebase images + any runtime mod art ModLoader has loaded into memory.
static func _scan_images() -> Array[AssetEntry]:
	var out: Array[AssetEntry] = _entries_from_paths(_image_paths(), AssetType.IMAGE)
	# Mod images are indexed by path; thumbnail decoding belongs to the picker loader.
	var mod_loader: Node = _autoload("ModLoader")
	if mod_loader != null and mod_loader.has_method("get_mod_art_paths"):
		var paths: Dictionary = mod_loader.get_mod_art_paths()
		for key: Variant in paths:
			var e := AssetEntry.new()
			e.asset_type = AssetType.IMAGE
			e.name = String(key)
			e.path = paths[key]
			e.category = "mod"
			e.source = Source.MOD
			out.append(e)
		# Explicit in-memory artwork has no path; retain that compatibility without decoding files.
		if mod_loader.has_method("get_mod_runtime_textures"):
			var textures: Dictionary = mod_loader.get_mod_runtime_textures()
			for key: Variant in textures:
				if textures[key] == null:
					continue
				var e := AssetEntry.new()
				e.asset_type = AssetType.IMAGE
				e.name = String(key)
				e.category = "mod"
				e.source = Source.MOD
				e.runtime_texture = textures[key]
				out.append(e)
	return out


## 3D models. category_for(path) reproduces GlbLibrary's bucketing (it now delegates to that same helper).
static func _scan_models() -> Array[AssetEntry]:
	return _entries_from_paths(_model_paths(), AssetType.MODEL)


## Build typed entries from a flat path list (name = file stem; source/category/mod_id from the path).
static func _entries_from_paths(paths: Array[String], t: int) -> Array[AssetEntry]:
	var out: Array[AssetEntry] = []
	for p: String in paths:
		var e := AssetEntry.new()
		e.asset_type = t
		e.path = p
		e.name = p.get_file().get_basename()
		e.category = category_for(p)
		e.source = source_for(p)
		e.mod_id = mod_id_for(p)
		out.append(e)
	return out


## Image source paths: a live ImageLibrary walk in the editor; the export manifest in a packed build
## (where DirAccess can't see source pictures — they ship as imported .ctex).
static func _image_paths() -> Array[String]:
	if OS.has_feature("editor"):
		var out: Array[String] = []
		for row: Dictionary in ImageLibrary.scan_images(IMAGE_ROOTS):
			out.append(String(row["path"]))
		return out
	return _manifest_paths("images")


## Where GlbLibrary lives. Loaded by path rather than named as a class — see _model_paths().
const GLB_LIBRARY_PATH: String = "res://shared/util/glb_library.gd"

## Model source paths: GlbLibrary's live walk in the editor; the export manifest in a packed build.
##
## GlbLibrary is reached through a run-time load() instead of its class name because AssetCatalog is
## on ModLoader's parse graph, and GlbLibrary names Node3D. The Icons TCG standalone's engine
## template is built with disable_3d=yes, where resolving that at parse time is a boot failure
## (see BuildProfile.has_3d). The load only ever happens in the editor, which is never that build.
static func _model_paths() -> Array[String]:
	if OS.has_feature("editor"):
		var out: Array[String] = []
		var glb: GDScript = load(GLB_LIBRARY_PATH) as GDScript
		if glb == null:
			return out
		for row: Dictionary in glb.scan_models():
			out.append(String(row["path"]))
		return out
	return _manifest_paths("models")


## The source paths recorded under `key` in the export manifest (loaded + cached once). Empty (with a
## warning) when the manifest is absent — same failure posture as CardDatabase's manifest loader.
static func _manifest_paths(key: String) -> Array[String]:
	if not _manifest_loaded:
		_manifest_loaded = true
		if FileAccess.file_exists(MANIFEST_PATH):
			var f: FileAccess = FileAccess.open(MANIFEST_PATH, FileAccess.READ)
			var data: Variant = JSON.parse_string(f.get_as_text())
			if data is Dictionary:
				_manifest_cache = data as Dictionary
		else:
			push_warning("AssetCatalog: asset_manifest.json missing — image/model lists are empty in this export build. Was the Asset Manifest plugin enabled at export time?")
	var out: Array[String] = []
	for p: Variant in _manifest_cache.get(key, []):
		out.append(String(p))
	return out


## Cards (CardDatabase) — the id-correct path: texture is resolved through get_card_texture (mod-aware,
## cached), NOT a raw walk of assets/card_art. Mod cards (season MOD) are tagged Source.MOD.
static func _scan_cards() -> Array[AssetEntry]:
	var out: Array[AssetEntry] = []
	var carddb: Node = _autoload("CardDatabase")
	if carddb == null:
		return out
	for card: CardDefinition in carddb.get_all_cards():
		var e := AssetEntry.new()
		e.asset_type = AssetType.CARD
		e.card_id = card.id
		e.name = card.card_name
		if card.season == Constants.Season.MOD:
			e.source = Source.MOD
			e.category = "mod"
		else:
			e.source = Source.SHARED
			e.category = _season_name(card.season)
		out.append(e)
	out.sort_custom(func(a: AssetEntry, b: AssetEntry) -> bool: return a.name.naturalnocasecmp_to(b.name) < 0)
	return out


## Authored .tres data (cutscenes / themes / decks). Remap-safe scan via ResourceLibrary;
## name is the file stem and category the immediate parent folder (no .tres is loaded here — stays cheap).
## CHARACTER has its own scanner (_scan_characters) because its rows need the loaded def's id + name.
static func _scan_data(t: int) -> Array[AssetEntry]:
	var out: Array[AssetEntry] = []
	var dir: String = String(DATA_DIRS.get(t, ""))
	if dir == "":
		return out
	for p: String in ResourceLibrary.list_resource_paths(dir, true, PackedStringArray([".tres"])):
		var e := AssetEntry.new()
		e.asset_type = t
		e.path = p
		e.name = p.get_file().get_basename()
		e.category = p.get_base_dir().get_file()
		e.source = source_for(p)
		e.mod_id = mod_id_for(p)
		out.append(e)
	out.sort_custom(func(a: AssetEntry, b: AssetEntry) -> bool: return a.name.naturalnocasecmp_to(b.name) < 0)
	return out


## Save-to-Core characters (CharacterDef .tres under res://shared/data/characters/) — what the Card
## Editor's 3D box lists so a card can map to a saved character via `model_character_id`. Unlike the
## other .tres types these rows ARE loaded so each carries the character's real id + display name (an id
## may differ from the file stem, and the display name reads nicer than a stem). Few in number (a dev's
## saved roster), so the one-time load stays cheap and is session-cached like every other type. Loading a
## CharacterDef is pure data (no rig build), so this works even without the ff27 avatar pipeline present.
static func _scan_characters() -> Array[AssetEntry]:
	var out: Array[AssetEntry] = []
	var dir: String = String(DATA_DIRS.get(AssetType.CHARACTER, ""))
	if dir == "":
		return out
	for p: String in ResourceLibrary.list_resource_paths(dir, true, PackedStringArray([".tres"])):
		var def: CharacterDef = load(p) as CharacterDef
		if def == null:
			continue
		var e := AssetEntry.new()
		e.asset_type = AssetType.CHARACTER
		e.path = p
		# CharacterRegistry defaults an empty id to the file stem; mirror that so the mapped id matches.
		e.character_id = def.id if def.id != &"" else StringName(p.get_file().get_basename())
		e.name = def.display_name if def.display_name != "" else String(e.character_id)
		e.category = p.get_base_dir().get_file()
		e.source = source_for(p)
		e.mod_id = mod_id_for(p)
		out.append(e)
	out.sort_custom(func(a: AssetEntry, b: AssetEntry) -> bool: return a.name.naturalnocasecmp_to(b.name) < 0)
	return out


# ── Internals ─────────────────────────────────────────────────────────────────────────────────

## Fetch an autoload by name without a Node of our own (the catalog is a static RefCounted). Returns null
## when the main loop isn't a SceneTree or the autoload isn't present (tests / early boot) — callers guard.
static func _autoload(n: String) -> Node:
	var loop: MainLoop = Engine.get_main_loop()
	if loop is SceneTree:
		return (loop as SceneTree).root.get_node_or_null("/root/" + n)
	return null


static func _season_name(season: int) -> String:
	if season == Constants.Season.S25:
		return "s25"
	if season == Constants.Season.S26:
		return "s26"
	if season == Constants.Season.S27:
		return "s27"
	return "other"
