## CardDatabase — loads all CardDefinition .tres files at startup and provides query API.
## This autoload is the read-only source of card schema data.
extends Node

const CARD_ART_BASE_PATH := "res://assets/card_art/"
const CARD_DIR := "res://shared/data/cards/"

# ---------------------------------------------------------------------------
# Card-art SKINS
#
# A card's art can have optional alternate images grouped into named SKINS (e.g. Beach, Halloween).
# The DEFAULT skin is the base/core art every card already ships with — implicit and never listed
# here. Each registered skin's images live in a same-named subfolder of the season art dir, mirroring
# the base filename convention (season prefix stripped):
#     assets/card_art/s26/halloween/ps_the_muse_hannah.png   (s26_ps_the_muse_hannah, Halloween skin)
#     assets/card_art/s26/beach/ps_the_muse_hannah.png        (s26_ps_the_muse_hannah, Beach skin)
# A card "has" a skin only when a matching image exists on disk; a missing skinned image falls back to
# the base art. Skins change ART ONLY — never stats, abilities, or economy. Adding a skin is
# additive: register it here, drop the art in, and it surfaces in the shop preview's skin scroller.
const DEFAULT_SKIN: StringName = &"default"
const SKIN_DISPLAY_NAMES: Dictionary = {
	&"beach": "Beach",
	&"halloween": "Halloween",
	# Art from RETIRED cards, rehomed onto the card that inherited their slot. Shadow Assassin
	# carries the old Assassin painting here — the body left the set, the art did not.
	&"conceptart": "Concept Art",
}
# Injected into the PCK at export time by addons/card_manifest. Keep in sync with
# manifest_export_plugin.gd (CARD_DIR + MANIFEST_PATH).
const MANIFEST_PATH := "res://shared/data/cards/card_manifest.json"

## How many card ids an aggregated missing-art warning names before it stops listing them.
const MISSING_ART_SAMPLE: int = 5

## Seconds to gather missing-art reports before emitting the batched warning. Long enough to
## swallow a full catalogue walk, short enough that a miss during play is still reported promptly.
const MISSING_ART_FLUSH_DELAY: float = 1.0

var _cards: Dictionary = {}  # StringName → CardDefinition

## Memoised results of the get_card() miss path: requested id → the CardDefinition a key-type
## mismatch resolved to, or null for a genuine miss. Both the O(cards) mismatch scan and the
## warning then happen once per id instead of once per lookup. Cleared whenever _cards changes
## (a mod registering a card can turn a remembered miss into a hit).
var _missing_id_resolutions: Dictionary = {}

## Resident card textures, keyed by card id (base art) or "skin|card_id" (a skin), in
## LEAST-RECENTLY-USED FIRST order. Godot Dictionaries preserve insertion order, so recency is
## maintained by erasing and re-inserting on every hit, and eviction takes the first key.
##
## Bounded by BuildProfile.card_texture_cache_cap(). Card art decodes to uncompressed RGB8, so an
## unbounded cache over the whole catalogue costs ~291 MiB resident — the single largest memory
## item in the game, and most of a low-spec machine's budget spent before a match starts.
## Misses are tracked separately (see _missing_texture_keys) so they never consume the cap.
var _texture_cache: Dictionary = {}  # StringName → Texture2D (never null)

## Cache keys already known to have no art, as a set { key: true }. Kept out of _texture_cache so
## art-less cards cost a bool rather than an eviction slot, while still short-circuiting the disk
## scan and the warning on every repeat lookup.
var _missing_texture_keys: Dictionary = {}

## Resolved art paths, keyed exactly like _texture_cache (card id, or "skin|card_id"). See
## _default_texture_path for why this is separate from — and unbounded relative to — that cache.
var _art_path_cache: Dictionary = {}

## Card ids found to have no art since the last flush. Art-less cards are legitimate — they fall
## back to a guild-coloured rectangle — so a per-card warning was 235 lines of console noise on a
## build whose S26/S27 art is deliberately incomplete. They are batched into one line instead
## (see _note_missing_art), which keeps the signal without drowning real warnings.
var _missing_art: Array[StringName] = []
var _missing_art_flush_queued: bool = false

func _ready() -> void:
	_load_all_cards()
	# An empty database means the manifest/scan path is broken, which is unrecoverable and
	# silent otherwise — every screen would just render nothing. Worth one loud warning.
	if _cards.is_empty():
		push_warning("CardDatabase: no cards loaded — check %s and the res:// scan path." % MANIFEST_PATH)
	# Card textures load on demand. The catalogue is NOT pre-warmed at boot: warming all 258
	# art-bearing cards cost 1.99 s of main-thread blocking loads and 291 MiB resident, to prepaint
	# art that the first screen (the title menu) does not show — and with a bounded cache the tail
	# of that walk only evicted its own head. Screens that show many cards at once should call
	# get_card_texture_async() so their loads land off the main thread.

# ---------------------------------------------------------------------------
# Texture cache (bounded LRU)
# ---------------------------------------------------------------------------

## True when [key] has already been resolved — either to a texture or to a known miss. Callers use
## this to decide whether a lookup can be answered without touching the disk.
func _cache_knows(key: StringName) -> bool:
	return key in _texture_cache or key in _missing_texture_keys

## The cached texture for [key], or null for both "not cached" and "cached miss" — the two are
## distinguished by _cache_knows. A hit refreshes recency, so the cap evicts genuinely cold art.
func _cache_fetch(key: StringName) -> Texture2D:
	if key not in _texture_cache:
		return null
	var tex: Texture2D = _texture_cache[key]
	# Re-insert to move this key to the most-recent end of the dictionary's insertion order.
	_texture_cache.erase(key)
	_texture_cache[key] = tex
	return tex

## Stores a resolved lookup. A null [tex] records a miss (costing no cache slot); a real texture
## becomes the most-recently-used entry and may evict the coldest one.
func _cache_store(key: StringName, tex: Texture2D) -> void:
	if tex == null:
		_missing_texture_keys[key] = true
		return
	_texture_cache.erase(key)
	_texture_cache[key] = tex
	var cap: int = BuildProfile.card_texture_cache_cap()
	if cap <= 0:
		return
	while _texture_cache.size() > cap:
		# keys()[0] is the least-recently-used entry: nothing has re-inserted it since it was added.
		_texture_cache.erase(_texture_cache.keys()[0])

## Records that [card_id] has no art and schedules a single batched warning. Each id reaches here
## at most once — the caller has already cached the miss — so the batch is the complete set of
## art-less cards touched since the last flush, not a running tally of repeat lookups.
##
## The flush waits on a short timer rather than call_deferred: misses arrive a few per frame (the
## texture warmer walks the catalogue in batches), and deferring to end-of-frame would emit one
## warning per frame — 30-odd lines instead of the one this is for.
func _note_missing_art(card_id: StringName) -> void:
	_missing_art.append(card_id)
	if _missing_art_flush_queued:
		return
	_missing_art_flush_queued = true
	get_tree().create_timer(MISSING_ART_FLUSH_DELAY).timeout.connect(_flush_missing_art)

## Emits one warning for every art-less card gathered this frame, naming the first few.
func _flush_missing_art() -> void:
	_missing_art_flush_queued = false
	if _missing_art.is_empty():
		return
	var total: int = _missing_art.size()
	var sample: Array[StringName] = _missing_art.slice(0, MISSING_ART_SAMPLE)
	var suffix: String = "" if total <= MISSING_ART_SAMPLE else ", +%d more" % (total - MISSING_ART_SAMPLE)
	push_warning("CardDatabase: no art for %d card(s); they render as guild-coloured placeholders (%s%s)" % [
		total, ", ".join(sample), suffix])
	_missing_art.clear()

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
			# shared/data/cards/<season>/<guild>/ — a season this build does not ship is skipped, so
			# an editor run with `--seasons=s25` sees the same catalogue an S25-only export would.
			# In a packed build the manifest has already done this filtering (addons/card_manifest).
			# Only a recognised season slug is ever filtered — an unexpected folder at this level is
			# still scanned rather than silently dropped. Mirrors the export plugin's rule.
			if path == CARD_DIR and BuildProfile.SEASON_SLUGS.has(entry) \
					and not BuildProfile.ships_season_slug(entry):
				entry = dir.get_next()
				continue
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
		# The read boundary for retired keyword ids (Constants.KEYWORD_ALIASES): from here on the
		# engine only ever sees canonical ids.
		card.canonicalize_keywords()
		_cards[card.id] = card
		return true
	return false

# ---------------------------------------------------------------------------
# Public API
# ---------------------------------------------------------------------------

## Returns the CardDefinition with the given id, or null if not found.
## Card ids that were RENAMED after cards had already been saved into player collections and decks.
##
## A save file stores raw ids, so renaming one silently deletes the card from every existing
## collection and every player-built deck that held it — the card simply stops resolving. This map
## keeps the old id working; there is no other id-migration mechanism in the project.
##
## Add an entry whenever a shipped card id changes, and never remove one.
const LEGACY_CARD_IDS: Dictionary = {
	&"s26_ra_special_wrath_of_rachel": &"s26_ra_special_crimson_wrath",
	&"s26_ra_special_powder_keg": &"s26_ra_special_chainball_cannon",
	&"s26_ra_special_red_thirst": &"s26_ra_special_blood_empress_reserve",

	# S26 display-name, faction and Boarding Hook replacements.
	&"s26_ra_corsair_initiate": &"s26_ra_redfang_initiate",
	&"s26_ra_ironhull_sentinel": &"s26_ra_redfang_lancer",
	&"s26_ra_special_bloodlust": &"s26_ra_special_blood_empress_reserve",
	&"s26_ra_flamespitter": &"s26_sh_flamespitter",
	&"s26_ra_barbed_jack": &"s26_ra_boarding_jacket",
	&"s26_ra_crimson_fang": &"s26_ra_redfang_corsair",
	&"s26_ra_night_raider": &"s26_ra_blood_ravager",
	&"s26_ra_fangguard_buckler": &"s26_ra_crimson_plunger",
	&"s26_ra_warlords_standard": &"s26_ra_sea_saw",
	&"s26_ra_silver_edge_blade": &"s26_bb_silver_sword",
	&"s26_ra_storm_raider": &"s26_bb_storm_raider",
	&"s26_ps_tattoo_deep": &"s26_ps_tattoo_the_deep",
	&"s26_bb_slayer_jenna": &"s26_bb_blade_jenna",
	&"s26_ra_boarding_hook": &"s26_ra_special_boarding_hook",
	&"s26_ra_special_no_survivors": &"s26_ra_special_boarding_hook",

	# This id has been renamed TWICE. It shipped as Mass Dispel, became Mass Reset, and in 0.6.0
	# went back to Mass Dispel with a new effect (DISABLE_GEAR every enemy's gear). Both historical
	# spellings therefore have to resolve to the live card, so a save written under EITHER name keeps
	# its copies — which is why the first entry is a self-referencing no-op rather than a deletion:
	# the old `mass_dispel -> mass_reset` row would now point at a card that no longer exists.
	&"mg_special_mass_reset": &"mg_special_mass_dispel",
	&"sl_assassin": &"sl_minor_vampire",  # Assassin retired; its slot is the Minor Vampire
	# 0.5.7 display-name pass: four cards were given fuller names and their ids follow the names.
	# Same card, same stats — only the label and the id changed, so every old save resolves straight
	# through to the renamed definition.
	&"il_recruit": &"il_legion_recruit",      # Recruit  -> Legion Recruit
	&"gg_griller": &"gg_griller_apprentice",  # Griller  -> Griller Apprentice
	&"gg_forager": &"gg_gourmet_forager",     # Forager  -> Gourmet Forager (NOT gg_forager_jerren)
	&"gg_barista": &"gg_barkeep",             # Barista  -> Barkeep
}

func get_card(id: StringName) -> CardDefinition:
	if id not in _cards and LEGACY_CARD_IDS.has(id):
		return _cards.get(LEGACY_CARD_IDS[id], null)
	if id not in _cards:
		# The miss path resolves ONCE per id and is then memoised. A stale deck or save naming a
		# removed card asks for it on every hand and board refresh, so leaving this unguarded meant an
		# O(cards) key walk plus a backtrace per lookup — the shape that drowned a sweep in 30k lines.
		if _missing_id_resolutions.has(id):
			return _missing_id_resolutions[id]
		# Check for String vs StringName key type mismatch before reporting not-found.
		var id_str := str(id)
		for key in _cards.keys():
			if str(key) == id_str:
				push_warning("CardDatabase: key type mismatch — searched StringName '%s' but stored as type %d '%s'" % [id, typeof(key), key])
				_missing_id_resolutions[id] = _cards[key]
				return _cards[key]
		push_warning("CardDatabase: card id '%s' not found. Total cards: %d" % [id, _cards.size()])
		_missing_id_resolutions[id] = null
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
##
## A mod may never REPLACE a shipped card. The mod_ prefix is only a naming convention, so before
## this guard a colliding id silently swapped a shipped definition for the rest of the session —
## invisible to a seeded balance diff, because both runs then measure the same wrong card.
func register_mod_card(card_def: CardDefinition) -> void:
	var existing: CardDefinition = _cards.get(card_def.id, null)
	if existing != null and not str(card_def.id).begins_with("mod_"):
		push_warning("CardDatabase: mod card '%s' refused — that id belongs to a shipped card. Mod card ids must start with 'mod_'." % card_def.id)
		return
	card_def.canonicalize_keywords()
	_cards[card_def.id] = card_def
	_missing_id_resolutions.clear()

## Removes all cards whose id starts with "mod_{mod_id}_".
func unregister_mod_cards(mod_id: String) -> void:
	var prefix := "mod_%s_" % mod_id
	var to_remove: Array[StringName] = []
	for key: StringName in _cards.keys():
		if str(key).begins_with(prefix):
			to_remove.append(key)
	for key: StringName in to_remove:
		_cards.erase(key)
	if not to_remove.is_empty():
		_missing_id_resolutions.clear()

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

## True when this card has base art on disk, WITHOUT loading (or caching) the image.
##
## For a grid that only paints the cards on screen, "which cards have art" is a list-building
## question and "what does this card look like" is a per-tile one — asking the second to answer the
## first is what made the profile picture picker load all 258 art-bearing cards to decide which
## cells to build. This answers it from `_default_texture_path`'s memo instead: at most four
## `ResourceLoader.exists()` probes the first time a card is asked about (~20 ms across the whole
## catalogue, cold) and a dictionary hit thereafter, against ~1 s of blocking image loads.
##
## A mod-supplied texture counts, matching what get_card_texture would actually resolve.
func has_card_art(card_id: StringName) -> bool:
	var mod_loader: Node = get_node_or_null("/root/ModLoader")
	if mod_loader and mod_loader.has_method("get_mod_texture") and mod_loader.get_mod_texture(card_id) != null:
		return true
	return _default_texture_path(card_id) != ""

## Returns a Texture2D for the given card id, using convention-based path lookup.
## Searches s25/, s26/, s27/ subfolders in order, then the base folder.
## Returns null if no image is found; callers should display a guild-colored fallback.
##
## `skin` selects an art skin: DEFAULT (the base art, the original behavior) or a registered
## skin (see SKIN_DISPLAY_NAMES). A skinned image lives in a same-named subfolder; if the card
## has no art for that skin, this falls back to the base art so the card always renders.
func get_card_texture(card_id: StringName, skin: StringName = DEFAULT_SKIN) -> Texture2D:
	# DEFAULT skin keeps the original card_id-keyed cache + ModLoader path byte-for-byte unchanged.
	if skin == &"" or skin == DEFAULT_SKIN:
		return _get_default_texture(card_id)

	var cache_key: StringName = StringName("%s|%s" % [skin, card_id])
	if _cache_knows(cache_key):
		return _cache_fetch(cache_key)
	var skinned: Texture2D = _load_skin_texture(card_id, skin)
	if skinned == null:
		# Skinned art missing → fall back to the base art so the card never renders blank.
		skinned = _get_default_texture(card_id)
	_cache_store(cache_key, skinned)
	return skinned

## Base-art lookup (the DEFAULT skin). Preserves the original cache key (card_id) and ModLoader path.
func _get_default_texture(card_id: StringName) -> Texture2D:
	if _cache_knows(card_id):
		return _cache_fetch(card_id)

	# Check ModLoader for mod textures
	var mod_loader: Node = get_node_or_null("/root/ModLoader")
	if mod_loader and mod_loader.has_method("get_mod_texture"):
		var mod_texture: Texture2D = mod_loader.get_mod_texture(card_id)
		if mod_texture:
			_cache_store(card_id, mod_texture)
			return mod_texture

	var art_path: String = _default_texture_path(card_id)
	if art_path != "":
		var texture: Texture2D = load(art_path) as Texture2D
		if texture:
			_cache_store(card_id, texture)
			return texture

	# Record the miss so art-less cards (graceful guild-color fallback) don't re-scan disk
	# and re-warn on every board refresh. The top-of-function guard returns null next time.
	_cache_store(card_id, null)
	_note_missing_art(card_id)
	return null

## The on-disk res:// path of a card's base art, or "" when no image exists. Searches the
## season subfolders in order, then the flat base folder — the convention the sync and async
## texture getters both resolve through.
##
## Memoised, because the search is up to four ResourceLoader.exists() probes and it is NOT covered
## by the texture cache: a card whose art the LRU has evicted resolves its path again on the next
## lookup, and a virtualised card grid re-asks for every card that scrolls back into view. Card art
## does not appear or disappear at run time, so the answer is stable for the session; the memo holds
## one short string per card looked up, against a texture cache measured in MiB.
func _default_texture_path(card_id: StringName) -> String:
	if card_id in _art_path_cache:
		return _art_path_cache[card_id]
	var resolved: String = ""
	for season_folder: String in BuildProfile.shipped_seasons():
		var filename: String = str(card_id).trim_prefix(season_folder + "_")
		var path: String = CARD_ART_BASE_PATH + season_folder + "/" + filename + ".png"
		if ResourceLoader.exists(path):
			resolved = path
			break
	if resolved == "":
		var flat_path: String = CARD_ART_BASE_PATH + str(card_id) + ".png"
		if ResourceLoader.exists(flat_path):
			resolved = flat_path
	_art_path_cache[card_id] = resolved
	return resolved

## Loads the skin image for a card, or null when none exists on disk (no fallback, no
## warning — callers decide how to fall back). Not cached here; get_card_texture owns the cache.
func _load_skin_texture(card_id: StringName, skin: StringName) -> Texture2D:
	var path: String = _skin_texture_path(card_id, skin)
	if path == "":
		return null
	return load(path) as Texture2D

## The on-disk res:// path of a card's skinned art, or "" when no such image exists. Mirrors the base
## season-folder search but inserts the skin subfolder (e.g. s26/halloween/<filename>.png).
## Memoised on the same "skin|id" key shape the texture cache uses — see _default_texture_path.
func _skin_texture_path(card_id: StringName, skin: StringName) -> String:
	var key: StringName = StringName("%s|%s" % [skin, card_id])
	if key in _art_path_cache:
		return _art_path_cache[key]
	var resolved: String = ""
	for season_folder: String in BuildProfile.shipped_seasons():
		var filename: String = str(card_id).trim_prefix(season_folder + "_")
		var path: String = CARD_ART_BASE_PATH + season_folder + "/" + str(skin) + "/" + filename + ".png"
		if ResourceLoader.exists(path):
			resolved = path
			break
	_art_path_cache[key] = resolved
	return resolved

# ---------------------------------------------------------------------------
# Card-art skin queries
# ---------------------------------------------------------------------------

## All registered (non-default) art skins, in declaration order.
func get_registered_skins() -> Array[StringName]:
	var result: Array[StringName] = []
	for key: StringName in SKIN_DISPLAY_NAMES.keys():
		result.append(key)
	return result

## Human-readable label for a skin (DEFAULT → "Default"). Falls back to a capitalized id for
## unregistered skins so a mod-supplied skin still shows a sensible name.
func get_skin_display_name(skin: StringName) -> String:
	if skin == &"" or skin == DEFAULT_SKIN:
		return "Default"
	return SKIN_DISPLAY_NAMES.get(skin, str(skin).capitalize())

## True if the card has a real image for this skin (DEFAULT is always true). Uses an on-disk
## existence check, NOT the texture cache, so a base-art fallback is never mistaken for skinned art.
func card_has_skin_art(card_id: StringName, skin: StringName) -> bool:
	if skin == &"" or skin == DEFAULT_SKIN:
		return true
	return _skin_texture_path(card_id, skin) != ""

## The art skins that actually exist for this card — DEFAULT first, then every registered skin with
## a matching image. Drives the shop preview's skin scroller (further filtered by unlock state in
## CardSkinMgr).
func get_available_skins(card_id: StringName) -> Array[StringName]:
	var result: Array[StringName] = [DEFAULT_SKIN]
	for skin: StringName in SKIN_DISPLAY_NAMES.keys():
		if card_has_skin_art(card_id, skin):
			result.append(skin)
	return result

## Texture for a card using the player's currently-active skin (CardSkinMgr). This is the
## single resolution point for "show the chosen skin" — used by the live match board (creature
## slots, hand cards, flash art) and the detail-panel previews so a card's art is consistent
## everywhere it is drawn. Decoupled via a /root lookup: when CardSkinMgr is absent (isolated
## tools/tests) it falls back to the DEFAULT base art, byte-identical to pre-skin output.
func get_active_card_texture(card_id: StringName) -> Texture2D:
	var skin: StringName = DEFAULT_SKIN
	var mgr: Node = get_node_or_null("/root/CardSkinMgr")
	if mgr != null and mgr.has_method("get_active_skin"):
		skin = mgr.get_active_skin(card_id)
	return get_card_texture(card_id, skin)

## Async counterpart of get_card_texture, for UI floods (card grids, browsers): a cached
## texture — or a cached miss — invokes `apply` immediately; otherwise the image loads on the
## ResourceLoader's background thread and `apply` runs with the result when it lands. `apply`
## receives the resolved Texture2D or null (callers keep their guild-color fallback).
## Resolution order and cache keys match the sync getter exactly, so the two can be mixed —
## whichever resolves a card first primes the shared cache for the other.
func get_card_texture_async(card_id: StringName, apply: Callable, skin: StringName = DEFAULT_SKIN) -> void:
	var cache_key: StringName = card_id
	if skin != &"" and skin != DEFAULT_SKIN:
		cache_key = StringName("%s|%s" % [skin, card_id])
	if _cache_knows(cache_key):
		apply.call(_cache_fetch(cache_key))
		return
	# Mod textures are already in memory — resolve them synchronously, like the sync getter.
	if skin == &"" or skin == DEFAULT_SKIN:
		var mod_loader: Node = get_node_or_null("/root/ModLoader")
		if mod_loader and mod_loader.has_method("get_mod_texture"):
			var mod_texture: Texture2D = mod_loader.get_mod_texture(card_id)
			if mod_texture:
				_cache_store(card_id, mod_texture)
				apply.call(mod_texture)
				return
	_load_texture_async(card_id, skin, cache_key, apply)

## Async skin resolution point, mirroring get_active_card_texture.
func get_active_card_texture_async(card_id: StringName, apply: Callable) -> void:
	var skin: StringName = DEFAULT_SKIN
	var mgr: Node = get_node_or_null("/root/CardSkinMgr")
	if mgr != null and mgr.has_method("get_active_skin"):
		skin = mgr.get_active_skin(card_id)
	get_card_texture_async(card_id, apply, skin)

## The background half of get_card_texture_async: resolves the on-disk path (skinned art falls
## back to the base art, matching the sync getter), loads it off the main thread, fills the
## shared cache, and delivers. Coroutine — fire-and-forget from get_card_texture_async.
func _load_texture_async(card_id: StringName, skin: StringName, cache_key: StringName, apply: Callable) -> void:
	var path: String
	if skin == &"" or skin == DEFAULT_SKIN:
		path = _default_texture_path(card_id)
		if path == "":
			_cache_store(cache_key, null)
			_note_missing_art(card_id)
			apply.call(null)
			return
	else:
		path = _skin_texture_path(card_id, skin)
		if path == "":
			# Skinned art missing → fall back to the base art so the card never renders blank.
			path = _default_texture_path(card_id)
		if path == "":
			_cache_store(cache_key, null)
			apply.call(null)
			return
	var texture: Texture2D = await ThreadedLoads.load_async(get_tree(), path, "Texture2D") as Texture2D
	# A concurrent request (sync or async) may have filled the cache first — first write wins,
	# so every caller applies the same instance.
	if not _cache_knows(cache_key):
		_cache_store(cache_key, texture)
	if apply.is_valid():
		apply.call(_cache_fetch(cache_key))
