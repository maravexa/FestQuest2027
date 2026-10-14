## CardDatabase — loads all CardDefinition .tres files at startup and provides query API.
## This autoload is the read-only source of card schema data.
extends Node
const ArtworkService = preload("res://icons_tcg/scripts/presentation/card_artwork_service.gd")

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
var _reported_missing_art: Dictionary = {}

## Memoised results of the get_card() miss path: requested id → the CardDefinition a key-type
## mismatch resolved to, or null for a genuine miss. Both the O(cards) mismatch scan and the
## warning then happen once per id instead of once per lookup. Cleared whenever _cards changes
## (a mod registering a card can turn a remembered miss into a hit).
var _missing_id_resolutions: Dictionary = {}

## Explicit editor preview overrides, retained for compatibility. Source artwork lives in the
## shared artwork service's LRU; catalogue definitions do not retain decoded source textures.
var _texture_cache: Dictionary = {}  # StringName → Texture2D (never null)

## Resolved art paths, keyed by card id or "skin|card_id". These contain no textures. See
## _default_texture_path for the memoized, import-remap-safe source lookup.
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
# Editor overrides (compatibility with authored-resource previews)
# ---------------------------------------------------------------------------

func set_card_texture_override(card_id: StringName, texture: Texture2D) -> void:
	_texture_cache.erase(card_id)
	if texture != null:
		_texture_cache[card_id] = texture
	var cap: int = BuildProfile.card_texture_cache_cap()
	while cap > 0 and _texture_cache.size() > cap:
		_texture_cache.erase(_texture_cache.keys()[0])

## Records that [card_id] has no art and schedules a single batched warning. Each id reaches here
## at most once in the pending batch, so it is the complete set of
## art-less cards touched since the last flush, not a running tally of repeat lookups.
##
## The flush waits on a short timer rather than call_deferred: misses arrive a few per frame (the
## texture warmer walks the catalogue in batches), and deferring to end-of-frame would emit one
## warning per frame — 30-odd lines instead of the one this is for.
func _note_missing_art(card_id: StringName) -> void:
	if _reported_missing_art.has(card_id):
		return
	_reported_missing_art[card_id] = true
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
	return not get_card_artwork_reference(card_id).is_empty()

## Metadata-only resolution, also used by detached browser renderers. Editor overrides remain
## compatible; base/skin/mod paths otherwise share the artwork service's bounded cache.
func get_card_artwork_reference(card_id: StringName, skin: StringName = DEFAULT_SKIN) -> Dictionary:
	var key := card_id if skin == &"" or skin == DEFAULT_SKIN else StringName("%s|%s" % [skin, card_id])
	if _texture_cache.has(key):
		return {"texture": _texture_cache[key]}
	var path := _skin_texture_path(card_id, skin) if skin != &"" and skin != DEFAULT_SKIN else ""
	if path.is_empty():
		if _texture_cache.has(card_id):
			return {"texture": _texture_cache[card_id]}
		var mod_loader := get_node_or_null("/root/ModLoader")
		if mod_loader != null and mod_loader.has_method("get_mod_art_reference"):
			var reference: Dictionary = mod_loader.get_mod_art_reference(card_id)
			if not reference.is_empty():
				return reference
		if path.is_empty():
			path = _default_texture_path(card_id)
	return {"path": path} if not path.is_empty() else {}

func get_active_card_artwork_reference(card_id: StringName) -> Dictionary:
	var manager := get_node_or_null("/root/CardSkinMgr")
	var skin: StringName = manager.get_active_skin(card_id) if manager != null and manager.has_method("get_active_skin") else DEFAULT_SKIN
	return get_card_artwork_reference(card_id, skin)

func get_card_texture(card_id: StringName, skin: StringName = DEFAULT_SKIN) -> Texture2D:
	var reference := get_card_artwork_reference(card_id, skin)
	if reference.is_empty():
		_note_missing_art(card_id)
		return null
	return ArtworkService.shared().load_now(reference) as Texture2D

func _get_default_texture(card_id: StringName) -> Texture2D:
	return get_card_texture(card_id)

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
	ArtworkService.shared().deliver(get_card_artwork_reference(card_id, skin), self, apply)

func get_active_card_texture_async(card_id: StringName, apply: Callable) -> void:
	ArtworkService.shared().deliver(get_active_card_artwork_reference(card_id), self, apply)
