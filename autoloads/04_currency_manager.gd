## CurrencyMgr — manages Doubloons (stored as copper int) and Credits.
## Doubloons are the FestQuest 2D currency; Credits are the FF27 currency.
extends Node

signal doubloons_changed(new_amount: int)
signal credits_changed(new_amount: int)

## Standalone per-profile persistence file name (resolved against the active profile
## directory via ProfileMgr). Currency totals are written here immediately on every
## change so they survive restarts independent of save slots — mirroring how DeckMgr
## persists decks. SaveManager still serializes currency into save slots.
const CURRENCY_FILE := "currency.json"

var _doubloons: int = 0  # stored in copper units
var _credits: int = 0
## Cumulative doubloons ever earned (never decremented by spending). Powers the
## "lifetime doubloons" player stat. Only add_doubloons (legitimate income) advances
## it — the dev set_doubloons editor does not.
var _lifetime_doubloons: int = 0

func _ready() -> void:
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

## Resets currency for a freshly created (or deleted) profile and persists it.
## Called by ProfileMgr; starting_doubloons seeds the new profile's purse.
func reset_for_new_profile(starting_doubloons: int) -> void:
	_doubloons = starting_doubloons
	_credits = 0
	_lifetime_doubloons = maxi(starting_doubloons, 0)
	_save_to_disk()
	doubloons_changed.emit(_doubloons)
	credits_changed.emit(_credits)

## Directly sets the doubloon total (dev/testing tool — used by the splash-screen
## doubloon editor to exercise currency-gated features on a fresh save).
func set_doubloons(copper_amount: int) -> void:
	_doubloons = maxi(copper_amount, 0)
	_save_to_disk()
	doubloons_changed.emit(_doubloons)

# ---------------------------------------------------------------------------
# Doubloons
# ---------------------------------------------------------------------------

func add_doubloons(copper_amount: int) -> void:
	_doubloons += copper_amount
	if copper_amount > 0:
		_lifetime_doubloons += copper_amount
	_save_to_disk()
	doubloons_changed.emit(_doubloons)

## Attempts to spend copper_amount doubloons. Returns false if insufficient.
func spend_doubloons(copper_amount: int) -> bool:
	if _doubloons < copper_amount:
		return false
	_doubloons -= copper_amount
	_save_to_disk()
	doubloons_changed.emit(_doubloons)
	return true

## Returns raw copper total.
func get_doubloons_raw() -> int:
	return _doubloons

## Returns the cumulative doubloons ever earned (never reduced by spending).
func get_lifetime_doubloons() -> int:
	return _lifetime_doubloons

## Returns a display-friendly breakdown: {gold: int, silver: int, copper: int}.
func get_doubloons_display() -> Dictionary:
	var remaining: int = _doubloons
	var gold: int = int(remaining / float(Constants.GOLD))
	remaining -= gold * Constants.GOLD
	var silver: int = int(remaining / float(Constants.SILVER))
	remaining -= silver * Constants.SILVER
	return {"gold": gold, "silver": silver, "copper": remaining}

# ---------------------------------------------------------------------------
# Credits
# ---------------------------------------------------------------------------

func add_credits(amount: int) -> void:
	_credits += amount
	_save_to_disk()
	credits_changed.emit(_credits)

## Attempts to spend credits. Returns false if insufficient.
func spend_credits(amount: int) -> bool:
	if _credits < amount:
		return false
	_credits -= amount
	_save_to_disk()
	credits_changed.emit(_credits)
	return true

func get_credits() -> int:
	return _credits

# ---------------------------------------------------------------------------
# Serialization helpers (called by SaveManager)
# ---------------------------------------------------------------------------

func serialize() -> Dictionary:
	return {
		"doubloons": _doubloons,
		"credits": _credits,
		"lifetime_doubloons": _lifetime_doubloons,
	}

func deserialize(data: Dictionary) -> void:
	_doubloons = data.get("doubloons", 0)
	_credits = data.get("credits", 0)
	# Legacy saves predate lifetime tracking — seed it from the current balance so the
	# stat is never lower than what the player is holding.
	_lifetime_doubloons = int(data.get("lifetime_doubloons", _doubloons))
	_save_to_disk()
	doubloons_changed.emit(_doubloons)
	credits_changed.emit(_credits)

# ---------------------------------------------------------------------------
# Standalone disk persistence (independent of save slots)
# ---------------------------------------------------------------------------

func _save_to_disk() -> void:
	if not _profile().has_profile():
		return
	var path: String = _profile().get_profile_path(CURRENCY_FILE)
	var file: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		push_warning("CurrencyMgr: cannot write currency to '%s'" % path)
		return
	file.store_string(JSON.stringify(serialize(), "\t"))
	file.close()

func _load_from_disk() -> void:
	var path: String = _profile().get_profile_path(CURRENCY_FILE)
	if not FileAccess.file_exists(path):
		return
	var file: FileAccess = FileAccess.open(path, FileAccess.READ)
	if file == null:
		push_warning("CurrencyMgr: cannot read currency from '%s'" % path)
		return
	var text: String = file.get_as_text()
	file.close()
	var parsed: Variant = JSON.parse_string(text)
	if parsed is Dictionary:
		_doubloons = int((parsed as Dictionary).get("doubloons", 0))
		_credits = int((parsed as Dictionary).get("credits", 0))
		_lifetime_doubloons = int((parsed as Dictionary).get("lifetime_doubloons", _doubloons))
