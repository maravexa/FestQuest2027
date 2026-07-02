## CardDatabase — loads all CardDefinition .tres files at startup and provides query API.
## This autoload is the read-only source of card schema data.
extends Node

const CARD_ART_BASE_PATH := "res://assets/card_art/"
const CARD_DIR := "res://shared/data/cards/"

# ---------------------------------------------------------------------------
# Card-art variant themes
#
# A card's art can have optional alternate "variant" images grouped by THEME (e.g. Beach, Halloween).
# The DEFAULT theme is the base/core art every card already ships with — implicit and never listed
# here. Each registered theme's images live in a same-named subfolder of the season art dir, mirroring
# the base filename convention (season prefix stripped):
#     assets/card_art/s26/halloween/ps_the_muse_hannah.png   (s26_ps_the_muse_hannah, Halloween theme)
#     assets/card_art/s26/beach/ps_the_muse_hannah.png        (s26_ps_the_muse_hannah, Beach theme)
# A card "has" a theme only when a matching image exists on disk; a missing themed image falls back to
# the base art. Variants change ART ONLY — never stats, abilities, or economy. Adding a theme is
# additive: register it here, drop the art in, and it surfaces in the shop preview's theme scroller.
const DEFAULT_ART_THEME: StringName = &"default"
const ART_THEME_DISPLAY_NAMES: Dictionary = {
	&"beach": "Beach",
	&"halloween": "Halloween",
}
# Injected into the PCK at export time by addons/card_manifest. Keep in sync with
# manifest_export_plugin.gd (CARD_DIR + MANIFEST_PATH).
const MANIFEST_PATH := "res://shared/data/cards/card_manifest.json"
const _DEBUG := false  # Set true to print startup diagnostics to the Output panel

var _cards: Dictionary = {}  # StringName → CardDefinition
var _texture_cache: Dictionary = {}  # StringName → Texture2D

func _ready() -> void:
	_load_all_cards()
	_diagnose_card_loading()  # TEMP DIAGNOSTIC — remove after root cause is found
	_preload_textures_async()
	if _DEBUG:
		push_warning("=== CardDatabase Diagnostic ===")
		push_warning("Total cards loaded: %d" % _cards.size())
		if _cards.size() > 0:
			push_warning("First 5 card IDs in database:")
			var count := 0
			for key in _cards.keys():
				push_warning("  Key type: %d  Value: '%s'" % [typeof(key), key])
				count += 1
				if count >= 5:
					break
		else:
			push_warning("WARNING: No cards loaded!")
		push_warning("=== End Diagnostic ===")

# ===== TEMP DIAGNOSTIC — remove after root cause is found =====
# Routed through DebugLog.carddb (gated stdout, not push_warning) intentionally:
# this must land on stdout so the exported binary launched from a terminal shows
# it. Silence via DebugLog.CARDDB_DIAG_ENABLED. Clearly marked for removal.
func _diagnose_card_loading() -> void:
	DebugLog.carddb("========== CARDDB DIAGNOSTIC ==========")
	DebugLog.carddb("[DIAG] context: %s (editor=%s template=%s)" % [
		"EDITOR" if OS.has_feature("editor") else "EXPORT",
		OS.has_feature("editor"), OS.has_feature("template")])
	DebugLog.carddb("[DIAG] CARD_DIR      = %s" % CARD_DIR)
	DebugLog.carddb("[DIAG] MANIFEST_PATH = %s" % MANIFEST_PATH)
	# --- Stage A: manifest presence + parse ---
	var man_exists := FileAccess.file_exists(MANIFEST_PATH)
	DebugLog.carddb("[DIAG] A. manifest file_exists = %s" % man_exists)
	var man_paths: Array = []
	if man_exists:
		var f := FileAccess.open(MANIFEST_PATH, FileAccess.READ)
		var raw := f.get_as_text()
		DebugLog.carddb("[DIAG] A. manifest bytes = %d" % raw.length())
		var data: Variant = JSON.parse_string(raw)
		if typeof(data) == TYPE_DICTIONARY and data.has("paths"):
			man_paths = data["paths"]
			DebugLog.carddb("[DIAG] A. manifest count-field = %s | paths-array = %d" % [data.get("count", "?"), man_paths.size()])
		else:
			DebugLog.carddb("[DIAG] A. manifest PARSE FAILED or missing 'paths' key")
	# --- Stage B: what directory enumeration actually sees ---
	var dir := DirAccess.open(CARD_DIR)
	if dir:
		var names := dir.get_files()
		DebugLog.carddb("[DIAG] B. DirAccess.get_files() = %d, first 5 = %s" % [names.size(), str(names.slice(0, 5))])
	else:
		DebugLog.carddb("[DIAG] B. DirAccess.open(CARD_DIR) = NULL")
	# --- Stage C: probe a concrete path (manifest's first, else known card) ---
	var probe: String = man_paths[0] if man_paths.size() > 0 else "res://shared/data/cards/s25/shadow_legion/sl_gray_fox_cadi.tres"
	DebugLog.carddb("[DIAG] C. probe = %s" % probe)
	DebugLog.carddb("[DIAG] C.   ResourceLoader.exists = %s" % ResourceLoader.exists(probe))
	var res := ResourceLoader.load(probe)
	DebugLog.carddb("[DIAG] C.   load() = %s (class=%s)" % ["NULL" if res == null else "OK", "-" if res == null else res.get_class()])
	# --- Stage D: final registered count ---
	DebugLog.carddb("[DIAG] D. registered cards in DB = %d" % _cards.size())
	DebugLog.carddb("=======================================")
# ===== END TEMP DIAGNOSTIC =====

# ---------------------------------------------------------------------------
# Internal loading
# ---------------------------------------------------------------------------

func _load_all_cards() -> void:
	# Editor: live directory scan (no .tres.remap on disk → instant auto-discovery
	# of new cards). Export: the directory scan returns *.tres.remap entries and
	# matches nothing, so load from the injected path manifest instead.
	if OS.has_feature("editor"):
		_load_from_directory(CARD_DIR)
	else:
		_load_from_manifest()

func _load_from_directory(path: String) -> void:
	_scan_directory(path)

func _scan_directory(path: String) -> void:
	var dir: DirAccess = DirAccess.open(path)
	if dir == null:
		push_warning("CardDatabase: cannot open directory '%s'" % path)
		return
	dir.list_dir_begin()
	var entry: String = dir.get_next()
	while entry != "":
		if entry == "." or entry == "..":
			entry = dir.get_next()
			continue
		var full_path: String = path.path_join(entry)
		if dir.current_is_dir():
			_scan_directory(full_path)
		elif entry.ends_with(".tres"):
			var res: Resource = ResourceLoader.load(full_path)
			_register_card(res, full_path)
		entry = dir.get_next()
	dir.list_dir_end()

# Export path: load by explicit res:// path. ResourceLoader.load() follows the
# .tres.remap, so this works in the packed build where the dir scan cannot.
func _load_from_manifest() -> void:
	if not FileAccess.file_exists(MANIFEST_PATH):
		push_error("CardDatabase: FATAL: manifest missing at %s — exported build will have ZERO cards. Was the Card Manifest plugin enabled at export time?" % MANIFEST_PATH)
		return
	var f: FileAccess = FileAccess.open(MANIFEST_PATH, FileAccess.READ)
	var data: Variant = JSON.parse_string(f.get_as_text())
	if typeof(data) != TYPE_DICTIONARY or not data.has("paths"):
		push_error("CardDatabase: FATAL: manifest malformed at %s" % MANIFEST_PATH)
		return
	var loaded: int = 0
	for p in data["paths"]:
		var res: Resource = ResourceLoader.load(p)
		if res == null:
			push_warning("CardDatabase: manifest path failed to load: %s" % p)
			continue
		if _register_card(res, p):
			loaded += 1
	DebugLog.carddb("CardDatabase: Loaded %d/%d cards from manifest." % [loaded, data["paths"].size()])
	if loaded == 0:
		push_error("CardDatabase: FATAL: manifest had paths but ZERO loaded — likely a CardDefinition script/sub-resource binding failure in export.")

# Shared registration — identical for the editor scan and the manifest loader.
# Returns true when a card was registered. Behavior preserved byte-for-byte from
# the original inline scan logic (type check + empty-id guard + keyed by card.id).
func _register_card(res: Resource, source_path: String) -> bool:
	if res is CardDefinition:
		var card: CardDefinition = res as CardDefinition
		if card.id == &"":
			push_warning("CardDatabase: card at '%s' has no id, skipping" % source_path)
			return false
		_cards[card.id] = card
		return true
	return false

# ---------------------------------------------------------------------------
# Public API
# ---------------------------------------------------------------------------

## Returns the CardDefinition with the given id, or null if not found.
func get_card(id: StringName) -> CardDefinition:
	if id not in _cards:
		# Check for String vs StringName key type mismatch before reporting not-found.
		var id_str := str(id)
		for key in _cards.keys():
			if str(key) == id_str:
				push_warning("CardDatabase: key type mismatch — searched StringName '%s' but stored as type %d '%s'" % [id, typeof(key), key])
				return _cards[key]
		push_warning("CardDatabase: card id '%s' not found. Total cards: %d" % [id, _cards.size()])
		return null
	return _cards[id]

## Returns all loaded CardDefinition resources.
func get_all_cards() -> Array[CardDefinition]:
	var result: Array[CardDefinition] = []
	for card: CardDefinition in _cards.values():
		result.append(card)
	return result

## Returns cards matching all provided filters. Pass empty arrays to skip a filter.
## creature_tag: pass &"" to skip tag filtering.
func query(
	seasons: Array,
	rarities: Array,
	creature_tag: StringName = &""
) -> Array[CardDefinition]:
	var result: Array[CardDefinition] = []
	for card: CardDefinition in _cards.values():
		if seasons.size() > 0 and card.season not in seasons:
			continue
		if rarities.size() > 0 and card.rarity not in rarities:
			continue
		if creature_tag != &"" and card.creature_tag != creature_tag:
			continue
		result.append(card)
	return result

## Registers a single mod card into the database. The card's id should follow
## the convention "mod_{mod_id}_{card_name}" so unregister_mod_cards can remove it.
func register_mod_card(card_def: CardDefinition) -> void:
	_cards[card_def.id] = card_def

## Removes all cards whose id starts with "mod_{mod_id}_".
func unregister_mod_cards(mod_id: String) -> void:
	var prefix := "mod_%s_" % mod_id
	var to_remove: Array[StringName] = []
	for key: StringName in _cards.keys():
		if str(key).begins_with(prefix):
			to_remove.append(key)
	for key: StringName in to_remove:
		_cards.erase(key)

## Returns the exotic card associated with a specific Icon character.
func get_exotic_for_character(char_id: StringName) -> CardDefinition:
	for card: CardDefinition in _cards.values():
		if card.is_exotic() and card.unlock_source == char_id:
			return card
	return null

## Returns all cards matching a given creature_tag.
func get_cards_by_creature(tag: StringName) -> Array[CardDefinition]:
	var result: Array[CardDefinition] = []
	for card: CardDefinition in _cards.values():
		if card.creature_tag == tag:
			result.append(card)
	return result

## Returns a Texture2D for the given card id, using convention-based path lookup.
## Searches s25/, s26/, s27/ subfolders in order, then the base folder.
## Returns null if no image is found; callers should display a guild-colored fallback.
##
## `theme` selects an art variant: DEFAULT (the base art, the original behavior) or a registered
## theme (see ART_THEME_DISPLAY_NAMES). A themed image lives in a same-named subfolder; if the card
## has no art for that theme, this falls back to the base art so the card always renders.
func get_card_texture(card_id: StringName, theme: StringName = DEFAULT_ART_THEME) -> Texture2D:
	# DEFAULT theme keeps the original card_id-keyed cache + ModLoader path byte-for-byte unchanged.
	if theme == &"" or theme == DEFAULT_ART_THEME:
		return _get_default_texture(card_id)

	var cache_key: StringName = StringName("%s|%s" % [theme, card_id])
	if cache_key in _texture_cache:
		return _texture_cache[cache_key]
	var themed: Texture2D = _load_theme_texture(card_id, theme)
	if themed == null:
		# Themed art missing → fall back to the base art so the card never renders blank.
		themed = _get_default_texture(card_id)
	_texture_cache[cache_key] = themed
	return themed

## Base-art lookup (the DEFAULT theme). Preserves the original cache key (card_id) and ModLoader path.
func _get_default_texture(card_id: StringName) -> Texture2D:
	if card_id in _texture_cache:
		return _texture_cache[card_id]

	# Check ModLoader for mod textures
	var mod_loader: Node = get_node_or_null("/root/ModLoader")
	if mod_loader and mod_loader.has_method("get_mod_texture"):
		var mod_texture: Texture2D = mod_loader.get_mod_texture(card_id)
		if mod_texture:
			_texture_cache[card_id] = mod_texture
			return mod_texture

	var art_path: String = _default_texture_path(card_id)
	if art_path != "":
		var texture: Texture2D = load(art_path) as Texture2D
		if texture:
			_texture_cache[card_id] = texture
			return texture

	# Cache the miss so art-less cards (graceful guild-color fallback) don't re-scan disk
	# and re-warn on every board refresh. The top-of-function guard returns this null next time.
	_texture_cache[card_id] = null
	push_warning("CardDatabase: card art not found for: %s" % card_id)
	return null

## The on-disk res:// path of a card's base art, or "" when no image exists. Searches the
## season subfolders in order, then the flat base folder — the convention the sync and async
## texture getters both resolve through.
func _default_texture_path(card_id: StringName) -> String:
	for season_folder: String in ["s25", "s26", "s27"]:
		var filename: String = str(card_id).trim_prefix(season_folder + "_")
		var path: String = CARD_ART_BASE_PATH + season_folder + "/" + filename + ".png"
		if ResourceLoader.exists(path):
			return path
	var flat_path: String = CARD_ART_BASE_PATH + str(card_id) + ".png"
	if ResourceLoader.exists(flat_path):
		return flat_path
	return ""

## Loads the themed variant image for a card, or null when none exists on disk (no fallback, no
## warning — callers decide how to fall back). Not cached here; get_card_texture owns the cache.
func _load_theme_texture(card_id: StringName, theme: StringName) -> Texture2D:
	var path: String = _theme_texture_path(card_id, theme)
	if path == "":
		return null
	return load(path) as Texture2D

## The on-disk res:// path of a card's themed art, or "" when no such image exists. Mirrors the base
## season-folder search but inserts the theme subfolder (e.g. s26/halloween/<filename>.png).
func _theme_texture_path(card_id: StringName, theme: StringName) -> String:
	for season_folder: String in ["s25", "s26", "s27"]:
		var filename: String = str(card_id).trim_prefix(season_folder + "_")
		var path: String = CARD_ART_BASE_PATH + season_folder + "/" + str(theme) + "/" + filename + ".png"
		if ResourceLoader.exists(path):
			return path
	return ""

# ---------------------------------------------------------------------------
# Card-art variant theme queries
# ---------------------------------------------------------------------------

## All registered (non-default) art themes, in declaration order.
func get_registered_art_themes() -> Array[StringName]:
	var result: Array[StringName] = []
	for key: StringName in ART_THEME_DISPLAY_NAMES.keys():
		result.append(key)
	return result

## Human-readable label for a theme (DEFAULT → "Default"). Falls back to a capitalized id for
## unregistered themes so a mod-supplied theme still shows a sensible name.
func get_art_theme_display_name(theme: StringName) -> String:
	if theme == &"" or theme == DEFAULT_ART_THEME:
		return "Default"
	return ART_THEME_DISPLAY_NAMES.get(theme, str(theme).capitalize())

## True if the card has a real image for this theme (DEFAULT is always true). Uses an on-disk
## existence check, NOT the texture cache, so a base-art fallback is never mistaken for themed art.
func card_has_theme_art(card_id: StringName, theme: StringName) -> bool:
	if theme == &"" or theme == DEFAULT_ART_THEME:
		return true
	return _theme_texture_path(card_id, theme) != ""

## The art themes that actually exist for this card — DEFAULT first, then every registered theme with
## a matching image. Drives the shop preview's theme scroller (further filtered by unlock state in
## CardVariantMgr).
func get_available_art_themes(card_id: StringName) -> Array[StringName]:
	var result: Array[StringName] = [DEFAULT_ART_THEME]
	for theme: StringName in ART_THEME_DISPLAY_NAMES.keys():
		if card_has_theme_art(card_id, theme):
			result.append(theme)
	return result

## Texture for a card using the player's currently-active variant theme (CardVariantMgr). This is the
## single resolution point for "show the chosen variant" — used by the live match board (creature
## slots, hand cards, flash art) and the detail-panel previews so a card's art is consistent
## everywhere it is drawn. Decoupled via a /root lookup: when CardVariantMgr is absent (isolated
## tools/tests) it falls back to the DEFAULT base art, byte-identical to pre-variant output.
func get_active_card_texture(card_id: StringName) -> Texture2D:
	var theme: StringName = DEFAULT_ART_THEME
	var mgr: Node = get_node_or_null("/root/CardVariantMgr")
	if mgr != null and mgr.has_method("get_active_theme"):
		theme = mgr.get_active_theme(card_id)
	return get_card_texture(card_id, theme)

## Async counterpart of get_card_texture, for UI floods (card grids, browsers): a cached
## texture — or a cached miss — invokes `apply` immediately; otherwise the image loads on the
## ResourceLoader's background thread and `apply` runs with the result when it lands. `apply`
## receives the resolved Texture2D or null (callers keep their guild-color fallback).
## Resolution order and cache keys match the sync getter exactly, so the two can be mixed —
## whichever resolves a card first primes the shared cache for the other.
func get_card_texture_async(card_id: StringName, apply: Callable, theme: StringName = DEFAULT_ART_THEME) -> void:
	var cache_key: StringName = card_id
	if theme != &"" and theme != DEFAULT_ART_THEME:
		cache_key = StringName("%s|%s" % [theme, card_id])
	if cache_key in _texture_cache:
		apply.call(_texture_cache[cache_key])
		return
	# Mod textures are already in memory — resolve them synchronously, like the sync getter.
	if theme == &"" or theme == DEFAULT_ART_THEME:
		var mod_loader: Node = get_node_or_null("/root/ModLoader")
		if mod_loader and mod_loader.has_method("get_mod_texture"):
			var mod_texture: Texture2D = mod_loader.get_mod_texture(card_id)
			if mod_texture:
				_texture_cache[card_id] = mod_texture
				apply.call(mod_texture)
				return
	_load_texture_async(card_id, theme, cache_key, apply)

## Async variant-theme resolution point, mirroring get_active_card_texture.
func get_active_card_texture_async(card_id: StringName, apply: Callable) -> void:
	var theme: StringName = DEFAULT_ART_THEME
	var mgr: Node = get_node_or_null("/root/CardVariantMgr")
	if mgr != null and mgr.has_method("get_active_theme"):
		theme = mgr.get_active_theme(card_id)
	get_card_texture_async(card_id, apply, theme)

## The background half of get_card_texture_async: resolves the on-disk path (themed art falls
## back to the base art, matching the sync getter), loads it off the main thread, fills the
## shared cache, and delivers. Coroutine — fire-and-forget from get_card_texture_async.
func _load_texture_async(card_id: StringName, theme: StringName, cache_key: StringName, apply: Callable) -> void:
	var path: String
	if theme == &"" or theme == DEFAULT_ART_THEME:
		path = _default_texture_path(card_id)
		if path == "":
			_texture_cache[cache_key] = null
			push_warning("CardDatabase: card art not found for: %s" % card_id)
			apply.call(null)
			return
	else:
		path = _theme_texture_path(card_id, theme)
		if path == "":
			# Themed art missing → fall back to the base art so the card never renders blank.
			path = _default_texture_path(card_id)
		if path == "":
			_texture_cache[cache_key] = null
			apply.call(null)
			return
	var texture: Texture2D = await ThreadedLoads.load_async(get_tree(), path, "Texture2D") as Texture2D
	# A concurrent request (sync or async) may have filled the cache first — first write wins,
	# so every caller applies the same instance.
	if cache_key not in _texture_cache:
		_texture_cache[cache_key] = texture
	if apply.is_valid():
		apply.call(_texture_cache[cache_key])

## Preloads all card textures into cache. Blocking variant — used by tests/tools.
## At runtime the autoload calls _preload_textures_async() instead so startup
## does not stall on ~300 texture loads.
func preload_all_textures() -> void:
	for card: CardDefinition in get_all_cards():
		get_card_texture(card.id)
	push_warning("CardDatabase: Preloaded %d card textures" % _texture_cache.size())

## Warms the texture cache a few cards per frame so the first frame can paint
## immediately. Any caller that hits get_card_texture() before the warmer
## reaches that card simply primes the cache early — no duplicated work.
func _preload_textures_async() -> void:
	await get_tree().process_frame
	const BATCH_SIZE: int = 8
	var i: int = 0
	for card: CardDefinition in get_all_cards():
		get_card_texture(card.id)
		i += 1
		if i % BATCH_SIZE == 0:
			await get_tree().process_frame
	push_warning("CardDatabase: Preloaded %d card textures" % _texture_cache.size())
