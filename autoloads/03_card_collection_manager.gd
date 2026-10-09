## CardCollectionMgr — tracks which cards the player owns and in what quantities.
## Season filtering happens HERE at the read boundary (invariant #2).
## Deck management has been moved to DeckMgr (autoload #6).
extends Node

const ProfileJSON = preload("res://shared/util/profile_json.gd")

signal card_added(card_id: StringName, source: String)
signal card_removed(card_id: StringName)
## Emitted the first time a card is owned (count goes 0 → 1), and never for duplicate copies.
## Owning a card unlocks it as a selectable profile picture, so the in-game unlock popup listens
## for this to showcase the new picture. Suppressed during bulk grants (_suspend_autosave) so
## seeding a starter deck or the dev "unlock all" cheat doesn't flood the popup.
signal card_first_acquired(card_id: StringName)
## Emitted after the entire collection is re-read from disk (Settings → Refresh Profile), so views
## that cache the owned set can rebuild. Distinct from card_added/card_removed, which are per-card.
signal collection_reloaded

## Internal storage: StringName → { count: int, source: String, date_acquired: String }
var owned_cards: Dictionary = {}
## Idempotency receipts for recoverable Shop exchanges. Additive save data; old profiles default
## to an empty set. Currency keeps the matching identity in currency.json.
var _shop_transactions: Dictionary = {}
var _storage_scope := ""
var _storage_revision := -1

## Standalone per-profile persistence file name (resolved against the active profile
## directory via ProfileMgr). The unlocked-card collection is written here immediately
## on every change so it survives restarts independent of save slots — mirroring how
## CurrencyMgr/DeckMgr persist. SaveManager still serializes it into save slots.
const COLLECTION_FILE: String = "collection.json"

## While true, bulk grants (e.g. seeding a starter deck) skip per-card disk writes so a
## 40-card grant is one write, not forty.
var _suspend_autosave: bool = false

# ---------------------------------------------------------------------------
# Lifecycle
# ---------------------------------------------------------------------------

func _ready() -> void:
	# Load the active profile's collection. When no profile exists (first run) the
	# collection stays empty until create_profile() seeds the chosen starter deck.
	# Loading a save slot calls deserialize(), which replaces this.
	# [PERSIST-DIAG] Confirm whether load is even attempted in the export. If has_profile()
	# is false here, _load_from_disk() is skipped and the collection stays empty.
	DebugLog.persist("[PERSIST-DIAG] CardCollectionMgr._ready — has_profile=%s" % str(_profile().has_profile()))
	if _profile().has_profile():
		_load_from_disk()

## Reaches ProfileMgr through the scene tree rather than its global autoload identifier.
## Referencing the global here would make this autoload statically depend on ProfileMgr,
## reintroducing the inter-autoload cyclic dependency that Godot surfaces as
## non-deterministic "Identifier not found" compile errors (see profile_manager.gd
## ::_sibling for the full rationale). The /root/ lookup resolves at runtime — ProfileMgr
## is registered before this autoload, so the node always exists by the time it is used.
func _profile() -> Node:
	return get_node("/root/ProfileMgr")

## Clears the collection and seeds it from the given starter deck, then persists it.
## Called by ProfileMgr when a profile is created (and with an empty path on delete).
func reset_for_new_profile(starter_deck_path: String) -> void:
	owned_cards.clear()
	_shop_transactions.clear()
	_storage_scope = str(_profile().get_profile_dir()) if _profile().has_profile() else ""
	_storage_revision = -1
	if starter_deck_path != "":
		grant_starter_collection(starter_deck_path)
	_save_to_disk()

## Grants one copy per card-id occurrence in a starter deck, building the correct owned
## counts (e.g. 5× apprentice flame mage). No-op if the deck can't be loaded.
func grant_starter_collection(deck_path: String) -> void:
	var deck: DeckDefinition = load(deck_path) as DeckDefinition
	if deck == null:
		push_warning("CardCollectionMgr: could not load starter deck '%s'" % deck_path)
		return
	_suspend_autosave = true
	for cid: StringName in deck.card_ids:
		add_card(cid, "starter")
	_suspend_autosave = false

# ---------------------------------------------------------------------------
# Card ownership
# ---------------------------------------------------------------------------
## Adds `copies` of every card belonging to ONE season, unlocking that season's collection without
## touching the others. Returns how many distinct cards were granted.
##
## The season-scoped twin of grant_all_cards, and it suspends autosave the same way: writing the
## collection to disk once per card turns a few hundred grants into a few hundred file writes.
func grant_cards_for_season(season: int, copies: int, source: String) -> int:
	if copies <= 0:
		return 0
	var granted: int = 0
	_suspend_autosave = true
	for card: CardDefinition in CardDatabase.get_all_cards():
		if card.id == &"" or card.season != season:
			continue
		for _i: int in range(copies):
			add_card(card.id, source)
		granted += 1
	_suspend_autosave = false
	_save_to_disk()
	return granted


## Dev/cheat: grants `copies` of every card in the database, unlocking the full collection.
## Routes through add_card (invariant #4) but suspends per-card disk writes so the whole grant
## is a single save instead of one write per copy. Returns the number of distinct cards granted.
func grant_all_cards(copies: int, source: String) -> int:
	if copies <= 0:
		return 0
	var granted: int = 0
	_suspend_autosave = true
	for card: CardDefinition in CardDatabase.get_all_cards():
		if card.id == &"":
			continue
		for _i: int in range(copies):
			add_card(card.id, source)
		granted += 1
	_suspend_autosave = false
	_save_to_disk()
	return granted

## Adds one copy of a card to the collection. Emits card_added.
func add_card(id: StringName, source: String) -> void:
	var is_first_copy: bool = not owned_cards.has(id)
	if owned_cards.has(id):
		owned_cards[id]["count"] += 1
	else:
		owned_cards[id] = {
			"count": 1,
			"source": source,
			"date_acquired": Time.get_date_string_from_system(),
		}
	_save_to_disk()
	card_added.emit(id, source)
	# A brand-new card unlocks it as a profile picture — announce it, but not while a bulk grant
	# (starter seed / dev unlock-all) is suspending writes, so those never flood the unlock popup.
	if is_first_copy and not _suspend_autosave:
		card_first_acquired.emit(id)

## Removes one copy of a card. Removes the entry when count reaches 0. Emits card_removed.
func remove_card(id: StringName) -> void:
	if not owned_cards.has(id):
		push_warning("CardCollectionMgr.remove_card: card '%s' not owned" % id)
		return
	owned_cards[id]["count"] -= 1
	if owned_cards[id]["count"] <= 0:
		owned_cards.erase(id)
	_save_to_disk()
	card_removed.emit(id)

## Returns true if the player owns at least one copy of the card.
func has_card(id: StringName) -> bool:
	return owned_cards.has(id) and owned_cards[id]["count"] > 0

## Returns the number of distinct cards the player owns at least one copy of
## (the unique-cards-unlocked stat shown on the player profile).
func get_unique_card_count() -> int:
	var count: int = 0
	for id: StringName in owned_cards.keys():
		if owned_cards[id]["count"] > 0:
			count += 1
	return count

## Returns the number of copies of a card the player owns.
func get_owned_count(id: StringName) -> int:
	if not owned_cards.has(id):
		return 0
	return owned_cards[id]["count"]

## Recovers any pending profile journal and refreshes the collection before a Shop candidate is
## prepared. The profile id binds delayed UI callbacks to the profile that opened the Shop.
func prepare_shop_transaction(profile_id: String) -> Error:
	if not _profile().has_profile() or str(_profile().get_profile_id()) != profile_id:
		return ERR_UNAUTHORIZED
	var scope: String = str(_profile().get_profile_dir())
	var result := ProfileJSON.recover(scope)
	if result != OK:
		return result
	var loaded := ProfileJSON.read(scope.path_join(COLLECTION_FILE), {"owned_cards": {}})
	if loaded.error != OK or not _valid_document(loaded.data):
		return loaded.error if loaded.error != OK else ERR_FILE_CORRUPT
	if _storage_scope != scope or _storage_revision != ProfileJSON.revision(scope):
		_load_from_data(loaded.data)
		_storage_scope = scope
		_storage_revision = ProfileJSON.revision(scope)
	return OK

func has_shop_transaction(identity: String) -> bool:
	return _shop_transactions.has(identity)

## Builds a detached collection after-image. No runtime state or signals change here.
func prepare_shop_collection_change(id: StringName, delta: int, source: String, identity: String) -> Dictionary:
	if id == &"" or delta == 0 or identity.is_empty():
		return {}
	var candidate := serialize()
	var key := str(id)
	var owned: Dictionary = candidate.owned_cards
	var old_count := int(owned.get(key, {}).get("count", 0))
	if old_count + delta < 0:
		return {}
	if old_count == 0 and delta > 0:
		owned[key] = {"count": delta, "source": source, "date_acquired": Time.get_date_string_from_system()}
	elif old_count + delta == 0:
		owned.erase(key)
	else:
		owned[key]["count"] = old_count + delta
	candidate.shop_transactions[identity] = true
	return candidate

## Publishes a collection after-image only after CurrencyMgr reports the journal committed.
func accept_shop_transaction(candidate: Dictionary, id: StringName, delta: int, source: String) -> void:
	var was_owned := has_card(id)
	_load_from_data(candidate)
	_storage_scope = str(_profile().get_profile_dir())
	_storage_revision = ProfileJSON.revision(_storage_scope)
	if delta > 0:
		card_added.emit(id, source)
		if not was_owned:
			card_first_acquired.emit(id)
	else:
		card_removed.emit(id)

## Returns owned CardDefinitions filtered to the provided season list.
## Pass [Constants.Season.S25] for Act 1, [S25, S26] for Act 2, etc.
func get_available_cards(seasons: Array) -> Array[CardDefinition]:
	var result: Array[CardDefinition] = []
	for id: StringName in owned_cards.keys():
		var card: CardDefinition = CardDatabase.get_card(id)
		if card == null:
			continue
		if card.matches_season_filter(seasons):
			result.append(card)
	return result

# ---------------------------------------------------------------------------
# Serialization helpers (called by SaveManager)
# ---------------------------------------------------------------------------

func serialize() -> Dictionary:
	var owned_data: Dictionary = {}
	for id: StringName in owned_cards.keys():
		owned_data[str(id)] = owned_cards[id].duplicate(true)
	return {"owned_cards": owned_data, "shop_transactions": _shop_transactions.duplicate(true)}

func deserialize(data: Dictionary) -> void:
	# Save-slot rollback may replace owned counts, but transaction identities belong to the live
	# profile documents just like CurrencyMgr's identities and must not roll backward with a slot.
	_load_from_data(data, false)
	_save_to_disk()

func _load_from_data(data: Dictionary, update_transactions: bool = true) -> void:
	owned_cards.clear()
	for key: String in data.get("owned_cards", {}).keys():
		owned_cards[StringName(key)] = data.owned_cards[key]
	if update_transactions:
		_shop_transactions = data.get("shop_transactions", {}).duplicate(true)

func _valid_document(value: Variant) -> bool:
	if not value is Dictionary or not value.get("owned_cards", {}) is Dictionary or not value.get("shop_transactions", {}) is Dictionary:
		return false
	for key: Variant in value.get("owned_cards", {}):
		var entry: Variant = value.owned_cards[key]
		if not key is String or not entry is Dictionary:
			return false
		var count: Variant = entry.get("count", 0)
		if not (count is int or count is float) or not is_finite(float(count)) or float(count) != floor(float(count)) or int(count) <= 0:
			return false
	for identity: Variant in value.get("shop_transactions", {}):
		if not identity is String or identity.is_empty() or value.shop_transactions[identity] != true:
			return false
	return true

# ---------------------------------------------------------------------------
# Standalone disk persistence (per-profile, independent of save slots)
# ---------------------------------------------------------------------------

func _save_to_disk() -> void:
	# [PERSIST-DIAG] Trigger confirmation: every mutator (add_card/remove_card/grant/deserialize)
	# funnels here, so this entry line proves the save trigger fired. Logs the gate + size.
	var has_prof: bool = _profile().has_profile()
	DebugLog.persist("[PERSIST-DIAG] CardCollectionMgr._save_to_disk ENTRY — suspend=%s has_profile=%s unique_cards=%d" % [str(_suspend_autosave), str(has_prof), get_unique_card_count()])
	if _suspend_autosave or not has_prof:
		DebugLog.persist("[PERSIST-DIAG] CardCollectionMgr._save_to_disk SKIPPED — suspend=%s has_profile=%s; write will NOT land" % [str(_suspend_autosave), str(has_prof)])
		return
	var path: String = _profile().get_profile_path(COLLECTION_FILE)
	DebugLog.persist("[PERSIST-DIAG] CardCollectionMgr save path='%s' abs='%s'" % [path, ProjectSettings.globalize_path(path)])
	var file: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		DebugLog.persist("[PERSIST-DIAG] CardCollectionMgr FileAccess.open(WRITE) returned null — open_error=%d" % FileAccess.get_open_error())
		push_warning("CardCollectionMgr: cannot write collection to profile dir")
		return
	file.store_string(JSON.stringify(serialize(), "\t"))
	file.close()
	# [PERSIST-DIAG] Confirm the explicit close ran and the bytes actually landed.
	var landed: bool = FileAccess.file_exists(path)
	var nbytes: int = FileAccess.get_file_as_bytes(path).size() if landed else -1
	DebugLog.persist("[PERSIST-DIAG] CardCollectionMgr wrote+closed — file_exists=%s size=%d" % [str(landed), nbytes])

## Public recovery entry point: re-reads this profile's collection.json from disk and notifies
## listeners via collection_reloaded. Used by the Settings → Refresh Profile button (and as a
## safety net if the startup load was ever skipped). No-op without an active profile.
func reload_from_disk() -> void:
	if not _profile().has_profile():
		return
	_load_from_disk()
	collection_reloaded.emit()


func _load_from_disk() -> void:
	var path: String = _profile().get_profile_path(COLLECTION_FILE)
	var scope: String = str(_profile().get_profile_dir())
	if ProfileJSON.recover(scope) != OK:
		return
	# [PERSIST-DIAG] Show the exact resolved read path and whether the file is found.
	DebugLog.persist("[PERSIST-DIAG] CardCollectionMgr._load_from_disk ENTRY — path='%s' abs='%s' file_exists=%s" % [path, ProjectSettings.globalize_path(path), str(FileAccess.file_exists(path))])
	if not FileAccess.file_exists(path):
		DebugLog.persist("[PERSIST-DIAG] CardCollectionMgr load: file absent → keeping empty collection")
		return
	var file: FileAccess = FileAccess.open(path, FileAccess.READ)
	if file == null:
		DebugLog.persist("[PERSIST-DIAG] CardCollectionMgr FileAccess.open(READ) returned null — open_error=%d" % FileAccess.get_open_error())
		push_warning("CardCollectionMgr: cannot read collection from profile dir")
		return
	var text: String = file.get_as_text()
	file.close()
	# [PERSIST-DIAG] Raw on-disk bytes actually read back (truncated to first 512 chars).
	DebugLog.persist("[PERSIST-DIAG] CardCollectionMgr load raw(<=512)='%s'" % text.substr(0, 512))
	var parsed: Variant = JSON.parse_string(text)
	if _valid_document(parsed):
		_load_from_data(parsed)
		_storage_scope = scope
		_storage_revision = ProfileJSON.revision(scope)
	# [PERSIST-DIAG] Parsed collection size actually applied to runtime state.
	DebugLog.persist("[PERSIST-DIAG] CardCollectionMgr load applied — unique_cards=%d" % get_unique_card_count())
