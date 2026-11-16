## DeckMgr — stores and manages the player's saved decks.
## Extracted from CardCollectionMgr so that card ownership and deck management
## are separate concerns. CardCollectionMgr only tracks owned cards.
extends Node

const ProfileJSON = preload("res://shared/util/profile_json.gd")

signal deck_saved(deck: DeckDefinition)
## Emitted only when an XL deck is saved through the player deck API. Consumers with XL-specific
## behavior do not have to infer which of the two independent deck stores changed.
signal xl_deck_saved(deck: DeckDefinition)
signal deck_deleted(deck_id: StringName)
signal deck_profile_changed(deck_name: StringName, xl: bool)
## Emitted whenever the active deck changes (set explicitly, auto-adopted, or
## reassigned after the active deck is deleted). Carries the new active deck name
## (&"" when no decks remain).
signal active_deck_changed(deck_name: StringName)

## Standalone per-profile persistence file name (resolved against the active profile
## directory via ProfileMgr). Decks saved in the Deck Builder are written here
## immediately so they survive restarts independent of save slots. SaveManager still
## serializes decks into save slots via serialize()/deserialize().
const DECKS_FILE := "decks.json"
const DEV_STANDARD_DECK_DIR := "res://shared/data/decks/exotic/"
const DEV_XL_DECK_DIR := "res://shared/data/decks/xl/"
## Display-name migration for the three Mages pillar decks. Resource paths remain stable, while
## existing profiles keep their saved starter/dev deck and active selection under the new names.
const SHIPPED_DECK_RENAMES: Dictionary = {
	"Elemental Storm": "Furious Conflagration",
	"Arcane Academy": "Cold Spell",
	"Alchemical Chaos": "Nightspark Chaos",
}

## All saved decks keyed by deck_name (StringName).
var _decks: Array[DeckDefinition] = []

## The deck the player currently plays with (Campaign matches and any future
## "use my deck" flow). Defaults to the starter deck chosen on first run; changed
## only from the Deck Builder. &"" means no deck is active (no decks exist).
var _active_deck_name: StringName = &""

## The player's saved DeckXL decks (80-card doubled-limit decks, DeckMode.XL/RAINBOW), kept as a
## SEPARATE list from the standard 40-card decks: the Deck Builder's Standard/XL toggle flips
## between the two lists, and the S25 XL bounty board plays only from this one. Same lifecycle as
## _decks (saved to decks.json, serialized into save slots).
var _xl_decks: Array[DeckDefinition] = []

## The active XL deck's name — the deck XL Campaign bounties are played with. Managed exactly like
## _active_deck_name but over _xl_decks; the two actives are independent, so switching the Deck
## Builder between Standard and XL never disturbs the other mode's selection.
var _active_xl_deck_name: StringName = &""
## True once the player has explicitly saved an XL deck. This provenance bit keeps developer-seeded
## XL resources from satisfying player progression, and remains true if the earned deck is deleted.
var _has_saved_xl_deck: bool = false

func _ready() -> void:
	DevTools.button_visible_changed.connect(_on_dev_tool_flag_changed)
	DevTools.deck_editor_enabled_changed.connect(_on_dev_tool_flag_changed)
	DevTools.card_editor_enabled_changed.connect(_on_dev_tool_flag_changed)
	if _profile().has_profile():
		_load_from_disk()
		_ensure_dev_decks()

## Reaches ProfileMgr through the scene tree rather than its global autoload identifier.
## Referencing the global here would make this autoload statically depend on ProfileMgr,
## reintroducing the inter-autoload cyclic dependency that Godot surfaces as
## non-deterministic "Identifier not found" compile errors (see profile_manager.gd
## ::_sibling for the full rationale). The /root/ lookup resolves at runtime — ProfileMgr
## is registered before this autoload, so the node always exists by the time it is used.
func _profile() -> Node:
	return get_node("/root/ProfileMgr")

## Reloads decks for the active profile (or clears them when none is active).
## Called by ProfileMgr on profile create/delete.
func reload_for_profile() -> void:
	_decks.clear()
	_active_deck_name = &""
	_xl_decks.clear()
	_active_xl_deck_name = &""
	_has_saved_xl_deck = false
	if _profile().has_profile():
		_load_from_disk()
		_ensure_dev_decks()

## The Mods screen flips three granular flags in sequence. Defer until all three setters have run,
## then seed every shipped Standard deck and every XL test deck into this
## profile's two rosters. Existing decks are never replaced, so a developer's edits survive.
var _dev_seed_pending: bool = false

func _on_dev_tool_flag_changed(_enabled: bool) -> void:
	if not _dev_seed_pending:
		_dev_seed_pending = true
		_ensure_dev_decks.call_deferred()

func _ensure_dev_decks() -> void:
	_dev_seed_pending = false
	# Headless balance/verification runs deliberately pass --no-mods so they cannot mutate or read
	# the developer's real profile as an input. Honor that isolation for dev-roster seeding too.
	if "--no-mods" in OS.get_cmdline_user_args():
		return
	if not _profile().has_profile() or not DevTools.is_dev_tools_enabled():
		return
	var added_standard: Array[DeckDefinition] = _append_missing_resource_decks(
		"res://shared/data/decks/", _decks, true)
	var added_xl: Array[DeckDefinition] = _append_missing_resource_decks(
		DEV_XL_DECK_DIR, _xl_decks, true)
	if added_standard.is_empty() and added_xl.is_empty():
		return
	var active_changed: bool = false
	if _active_deck_name == &"" and not _decks.is_empty():
		_active_deck_name = StringName(_decks[0].deck_name)
		active_changed = true
	if _active_xl_deck_name == &"" and not _xl_decks.is_empty():
		_active_xl_deck_name = StringName(_xl_decks[0].deck_name)
		active_changed = true
	_save_to_disk()
	for deck: DeckDefinition in added_standard:
		deck_saved.emit(deck)
	for deck: DeckDefinition in added_xl:
		xl_deck_saved.emit(deck)
	if active_changed:
		active_deck_changed.emit(_active_deck_name)

func _append_missing_resource_decks(dir_path: String, destination: Array[DeckDefinition],
		recursive: bool) -> Array[DeckDefinition]:
	var added: Array[DeckDefinition] = []
	var known: Dictionary = {}
	for existing: DeckDefinition in destination:
		known[StringName(existing.deck_name)] = true
		if existing.has_meta("dev_source"):
			known[str(existing.get_meta("dev_source"))] = true
	for path: String in ResourceLibrary.list_resource_paths(dir_path, recursive):
		var source: DeckDefinition = load(path) as DeckDefinition
		if source == null or known.has(path):
			continue
		if (dir_path == DEV_XL_DECK_DIR) != (source.card_ids.size() > 40):
			continue
		var seasons: Array = source.get_season_set(CardDatabase)
		if seasons.any(func(season: int) -> bool: return not BuildProfile.ships_season(season)):
			continue
		if destination.any(func(saved: DeckDefinition) -> bool:
			return saved.deck_name == source.deck_name and saved.card_ids == source.card_ids):
			continue
		var copy := DeckDefinition.new()
		copy.deck_name = source.deck_name
		var suffix: int = 2
		while known.has(StringName(copy.deck_name)):
			copy.deck_name = "%s (DEV %d)" % [source.deck_name, suffix]
			suffix += 1
		copy.set_meta("dev_source", path)
		known[path] = true
		copy.card_ids = source.card_ids.duplicate()
		copy.profile_card_id = source.profile_card_id
		copy.campaign_difficulty = source.campaign_difficulty
		destination.append(copy)
		added.append(copy)
		known[StringName(copy.deck_name)] = true
	return added

# ---------------------------------------------------------------------------
# Deck mutations
# ---------------------------------------------------------------------------

## Saves a deck. If a deck with the same deck_name already exists it is replaced.
func save_deck(deck: DeckDefinition) -> Error:
	if deck == null:
		push_warning("DeckMgr.save_deck: null deck")
		return ERR_INVALID_PARAMETER
	var previous_decks: Array[DeckDefinition] = _decks.duplicate()
	var previous_active: StringName = _active_deck_name
	var replaced: bool = false
	for i: int in range(_decks.size()):
		if _decks[i].deck_name == deck.deck_name:
			_decks[i] = deck
			replaced = true
			break
	if not replaced:
		_decks.append(deck)
	# The very first saved deck becomes the active deck automatically so there is
	# always something to play with once a deck exists.
	var adopted: bool = false
	if _active_deck_name == &"":
		_active_deck_name = StringName(deck.deck_name)
		adopted = true
	if not _save_to_disk():
		_decks = previous_decks
		_active_deck_name = previous_active
		return ERR_CANT_CREATE
	deck_saved.emit(deck)
	if adopted:
		active_deck_changed.emit(_active_deck_name)
	return OK

## Removes a deck by name.
func delete_deck(deck_name: StringName) -> void:
	for i: int in range(_decks.size()):
		if _decks[i].deck_name == deck_name:
			var removed: DeckDefinition = _decks[i]
			_decks.remove_at(i)
			var was_active: bool = _active_deck_name == StringName(removed.deck_name)
			if was_active:
				_reassign_active_after_removal()
			_save_to_disk()
			deck_deleted.emit(removed.deck_name)
			if was_active:
				active_deck_changed.emit(_active_deck_name)
			return

# ---------------------------------------------------------------------------
# Active deck
# ---------------------------------------------------------------------------

## Marks a saved deck as the active deck (the deck used in Campaign matches).
## No-op if the named deck doesn't exist.
func set_active_deck(deck_name: StringName) -> void:
	if get_deck(deck_name) == null:
		push_warning("DeckMgr.set_active_deck: no deck named '%s'" % deck_name)
		return
	if _active_deck_name == deck_name:
		return
	_active_deck_name = deck_name
	_save_to_disk()
	active_deck_changed.emit(_active_deck_name)

## The active deck's name, or &"" when no deck is active.
func get_active_deck_name() -> StringName:
	return _active_deck_name

## The active DeckDefinition, or null when no deck is active.
func get_active_deck() -> DeckDefinition:
	if _active_deck_name == &"":
		return null
	return get_deck(_active_deck_name)

## True when the named deck is the active deck.
func is_active_deck(deck_name: StringName) -> bool:
	return _active_deck_name != &"" and _active_deck_name == deck_name

## Picks a new active deck after the current one was removed: the first remaining
## deck, or &"" when none remain.
func _reassign_active_after_removal() -> void:
	_active_deck_name = StringName(_decks[0].deck_name) if not _decks.is_empty() else &""

## Clamps the active deck to an existing one after a bulk load (falls back to the
## first deck, or &"" when none exist).
func _ensure_valid_active() -> void:
	if _active_deck_name != &"" and get_deck(_active_deck_name) != null:
		return
	_reassign_active_after_removal()

# ---------------------------------------------------------------------------
# Deck queries
# ---------------------------------------------------------------------------

## Returns the deck with the given name, or null if not found.
func get_deck(deck_name: StringName) -> DeckDefinition:
	for deck: DeckDefinition in _decks:
		if deck.deck_name == deck_name:
			return deck
	return null

## Returns all saved decks.
func get_all_decks() -> Array[DeckDefinition]:
	return _decks.duplicate()

## Returns the type vector [Living, Undead, Mech] for a deck.
func get_deck_type_vector(deck: DeckDefinition) -> Vector3i:
	return deck.get_type_vector(CardDatabase)

# ---------------------------------------------------------------------------
# DeckXL decks — the parallel 80-card list. Thin mirrors of the standard API
# over _xl_decks; both lists share the deck_saved / deck_deleted /
# active_deck_changed signals (consumers re-read whichever list they show).
# ---------------------------------------------------------------------------

## Saves an XL deck, replacing any XL deck with the same deck_name.
func save_xl_deck(deck: DeckDefinition) -> Error:
	if deck == null:
		push_warning("DeckMgr.save_xl_deck: null deck")
		return ERR_INVALID_PARAMETER
	var previous_decks: Array[DeckDefinition] = _xl_decks.duplicate()
	var previous_active: StringName = _active_xl_deck_name
	var previous_saved_xl: bool = _has_saved_xl_deck
	var replaced: bool = false
	for i: int in range(_xl_decks.size()):
		if _xl_decks[i].deck_name == deck.deck_name:
			_xl_decks[i] = deck
			replaced = true
			break
	if not replaced:
		_xl_decks.append(deck)
	var adopted: bool = false
	if _active_xl_deck_name == &"":
		_active_xl_deck_name = StringName(deck.deck_name)
		adopted = true
	_has_saved_xl_deck = true
	if not _save_to_disk():
		_xl_decks = previous_decks
		_active_xl_deck_name = previous_active
		_has_saved_xl_deck = previous_saved_xl
		return ERR_CANT_CREATE
	deck_saved.emit(deck)
	xl_deck_saved.emit(deck)
	if adopted:
		active_deck_changed.emit(_active_xl_deck_name)
	return OK

## Removes an XL deck by name.
func delete_xl_deck(deck_name: StringName) -> void:
	for i: int in range(_xl_decks.size()):
		if _xl_decks[i].deck_name == deck_name:
			var removed: DeckDefinition = _xl_decks[i]
			_xl_decks.remove_at(i)
			var was_active: bool = _active_xl_deck_name == StringName(removed.deck_name)
			if was_active:
				_active_xl_deck_name = StringName(_xl_decks[0].deck_name) if not _xl_decks.is_empty() else &""
			_save_to_disk()
			deck_deleted.emit(removed.deck_name)
			if was_active:
				active_deck_changed.emit(_active_xl_deck_name)
			return

## Marks a saved XL deck as the active XL deck (what XL Campaign bounties are played with).
func set_active_xl_deck(deck_name: StringName) -> void:
	if get_xl_deck(deck_name) == null:
		push_warning("DeckMgr.set_active_xl_deck: no XL deck named '%s'" % deck_name)
		return
	if _active_xl_deck_name == deck_name:
		return
	_active_xl_deck_name = deck_name
	_save_to_disk()
	active_deck_changed.emit(_active_xl_deck_name)

## The active XL deck's name, or &"" when none is active.
func get_active_xl_deck_name() -> StringName:
	return _active_xl_deck_name

## The active XL DeckDefinition, or null when no XL deck is active.
func get_active_xl_deck() -> DeckDefinition:
	if _active_xl_deck_name == &"":
		return null
	return get_xl_deck(_active_xl_deck_name)

## True when the named XL deck is the active XL deck.
func is_active_xl_deck(deck_name: StringName) -> bool:
	return _active_xl_deck_name != &"" and _active_xl_deck_name == deck_name

## Returns the XL deck with the given name, or null if not found.
func get_xl_deck(deck_name: StringName) -> DeckDefinition:
	for deck: DeckDefinition in _xl_decks:
		if deck.deck_name == deck_name:
			return deck
	return null

## Returns all saved XL decks.
func get_all_xl_decks() -> Array[DeckDefinition]:
	return _xl_decks.duplicate()

## Whether the player has ever explicitly saved an XL deck on this profile. Unlike testing whether
## the XL roster is non-empty, this excludes decks inserted by developer tooling.
func has_saved_xl_deck() -> bool:
	return _has_saved_xl_deck

# ---------------------------------------------------------------------------
# Serialization (called by SaveManager)
# ---------------------------------------------------------------------------

func serialize() -> Dictionary:
	var decks_data: Array = []
	for deck: DeckDefinition in _decks:
		var ids: Array = []
		for cid: StringName in deck.card_ids:
			ids.append(str(cid))
		decks_data.append({"deck_name": deck.deck_name, "card_ids": ids, "profile_card_id": str(deck.profile_card_id), "campaign_difficulty": deck.campaign_difficulty, "dev_source": str(deck.get_meta("dev_source", ""))})
	var xl_data: Array = []
	for deck: DeckDefinition in _xl_decks:
		var ids: Array = []
		for cid: StringName in deck.card_ids:
			ids.append(str(cid))
		xl_data.append({"deck_name": deck.deck_name, "card_ids": ids, "profile_card_id": str(deck.profile_card_id), "campaign_difficulty": deck.campaign_difficulty, "dev_source": str(deck.get_meta("dev_source", ""))})
	return {
		"player_decks": decks_data, "active_deck": str(_active_deck_name),
		"xl_decks": xl_data, "active_xl_deck": str(_active_xl_deck_name),
		"has_saved_xl_deck": _has_saved_xl_deck,
	}

func deserialize(data: Dictionary) -> void:
	_decks.clear()
	var used_names: Dictionary = {}
	var migrated_names: Dictionary = {}
	for deck_data: Dictionary in data.get("player_decks", []):
		var deck: DeckDefinition = DeckDefinition.new()
		deck.profile_card_id = StringName(str(deck_data.get("profile_card_id", "")))
		var difficulty: Variant = deck_data.get("campaign_difficulty", 0)
		deck.campaign_difficulty = _saved_campaign_difficulty(difficulty)
		if not str(deck_data.get("dev_source", "")).is_empty():
			deck.set_meta("dev_source", str(deck_data["dev_source"]))
		var old_name: String = str(deck_data.get("deck_name", ""))
		var base_name: String = _migrated_shipped_deck_name(old_name)
		deck.deck_name = base_name
		# Players may have saved multiple rarity variants of the same shipped archetype.
		# Keep every list addressable after dropping their former distinguishing prefixes.
		var suffix: int = 2
		while used_names.has(deck.deck_name):
			deck.deck_name = "%s (%d)" % [base_name, suffix]
			suffix += 1
		used_names[deck.deck_name] = true
		migrated_names[old_name] = deck.deck_name
		for cid: String in deck_data.get("card_ids", []):
			deck.card_ids.append(StringName(cid))
		_decks.append(deck)
	var old_active: String = str(data.get("active_deck", ""))
	_active_deck_name = StringName(migrated_names.get(old_active, _migrated_shipped_deck_name(old_active)))
	_xl_decks.clear()
	for deck_data: Dictionary in data.get("xl_decks", []):
		var deck: DeckDefinition = DeckDefinition.new()
		deck.profile_card_id = StringName(str(deck_data.get("profile_card_id", "")))
		var difficulty: Variant = deck_data.get("campaign_difficulty", 0)
		deck.campaign_difficulty = _saved_campaign_difficulty(difficulty)
		if not str(deck_data.get("dev_source", "")).is_empty():
			deck.set_meta("dev_source", str(deck_data["dev_source"]))
		deck.deck_name = deck_data.get("deck_name", "")
		for cid: String in deck_data.get("card_ids", []):
			deck.card_ids.append(StringName(cid))
		_xl_decks.append(deck)
	# Profiles written before this provenance field existed can only contain player-saved XL decks;
	# developer seeding writes the explicit false value on its first save.
	_has_saved_xl_deck = bool(data.get("has_saved_xl_deck", not _xl_decks.is_empty()))
	_active_xl_deck_name = StringName(str(data.get("active_xl_deck", "")))
	if _active_xl_deck_name != &"" and get_xl_deck(_active_xl_deck_name) == null:
		_active_xl_deck_name = StringName(_xl_decks[0].deck_name) if not _xl_decks.is_empty() else &""
	_ensure_valid_active()


## Migrate old archetype names and remove redundant rarity labels from saved deck names.
static func _migrated_shipped_deck_name(old_name: String) -> String:
	var name: String = old_name
	for rarity: String in ["COMMON", "ODD", "RARE", "EXOTIC"]:
		for separator: String in [" - ", " -- ", " – ", " — "]:
			name = name.trim_prefix(rarity + separator)
	if SHIPPED_DECK_RENAMES.has(name):
		return str(SHIPPED_DECK_RENAMES[name])
	return name if name in SHIPPED_DECK_RENAMES.values() else old_name

# ---------------------------------------------------------------------------
# Standalone disk persistence (independent of save slots)
# ---------------------------------------------------------------------------

func _save_to_disk() -> bool:
	if not _profile().has_profile():
		return false
	var path: String = _profile().get_profile_path(DECKS_FILE)
	var error: Error = ProfileJSON.write(path, serialize())
	if error != OK:
		push_warning("DeckMgr: cannot write decks to '%s' (%s)" % [path, error_string(error)])
	return error == OK

func _load_from_disk() -> void:
	var path: String = _profile().get_profile_path(DECKS_FILE)
	if not FileAccess.file_exists(path):
		return
	var file: FileAccess = FileAccess.open(path, FileAccess.READ)
	if file == null:
		push_warning("DeckMgr: cannot read decks from '%s'" % path)
		return
	var text: String = file.get_as_text()
	file.close()
	var parsed: Variant = JSON.parse_string(text)
	if parsed is Dictionary:
		deserialize(parsed)


## A cosmetic edit persists immediately without committing working card changes or awarding
## XL-save progression. Failure restores the previous choice and emits no success signal.
func set_deck_profile_card(deck_name: StringName, card_id: StringName, xl: bool = false,
		working_ids: Array[StringName] = []) -> Error:
	var deck: DeckDefinition = get_xl_deck(deck_name) if xl else get_deck(deck_name)
	var card: CardDefinition = CardDatabase.get_card(card_id)
	var allowed_ids: Array[StringName] = working_ids if not working_ids.is_empty() else (deck.card_ids if deck != null else [])
	if deck == null or card == null or card_id not in allowed_ids or card.card_class != Constants.CardClass.ICON:
		return ERR_INVALID_PARAMETER
	var previous: StringName = deck.profile_card_id
	deck.profile_card_id = card_id
	if not _save_to_disk():
		deck.profile_card_id = previous
		return ERR_CANT_CREATE
	deck_profile_changed.emit(deck_name, xl)
	return OK


## Apply a player's saved portrait preference to a shipped deck without replacing its composition.
func resolve_profile_card_id(deck: DeckDefinition, xl: bool = false) -> StringName:
	if deck == null:
		return &""
	var saved: DeckDefinition = get_xl_deck(StringName(deck.deck_name)) if xl else get_deck(StringName(deck.deck_name))
	if saved != null and saved.profile_card_id != &"" and saved.profile_card_id in deck.card_ids:
		var card: CardDefinition = CardDatabase.get_card(saved.profile_card_id)
		if card != null and card.card_class == Constants.CardClass.ICON:
			return saved.profile_card_id
	return deck.get_profile_card_id(CardDatabase)

## JSON decodes numbers as floats; accept integral rungs, with legacy fallback for other values.
static func _saved_campaign_difficulty(value: Variant) -> int:
	if typeof(value) not in [TYPE_INT, TYPE_FLOAT]:
		return 0
	if float(value) < 0.0 or float(value) > 4.0 or not is_finite(float(value)):
		return 0
	return int(value) if float(value) == floor(float(value)) else 0
