## CurrencyMgr — manages Doubloons (stored as copper int) and Credits.
## Doubloons are the Icons card-game currency; Credits are the FF27 currency.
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
	# [PERSIST-DIAG] Confirm whether load is even attempted in the export. If has_profile()
	# is false here, _load_from_disk() is skipped and runtime keeps the in-script defaults.
	DebugLog.persist("[PERSIST-DIAG] CurrencyMgr._ready — has_profile=%s" % str(_profile().has_profile()))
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
	# [PERSIST-DIAG] Trigger confirmation: every mutator (add/spend/set/deserialize) funnels
	# here, so this entry line proves the save trigger fired. Logs the gate + runtime values.
	var has_prof: bool = _profile().has_profile()
	DebugLog.persist("[PERSIST-DIAG] CurrencyMgr._save_to_disk ENTRY — has_profile=%s doubloons=%d credits=%d lifetime=%d" % [str(has_prof), _doubloons, _credits, _lifetime_doubloons])
	if not has_prof:
		DebugLog.persist("[PERSIST-DIAG] CurrencyMgr._save_to_disk SKIPPED — no active profile; write will NOT land on disk")
		return
	var path: String = _profile().get_profile_path(CURRENCY_FILE)
	DebugLog.persist("[PERSIST-DIAG] CurrencyMgr save path='%s' abs='%s'" % [path, ProjectSettings.globalize_path(path)])
	var file: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		DebugLog.persist("[PERSIST-DIAG] CurrencyMgr FileAccess.open(WRITE) returned null — open_error=%d" % FileAccess.get_open_error())
		push_warning("CurrencyMgr: cannot write currency to '%s'" % path)
		return
	file.store_string(JSON.stringify(serialize(), "\t"))
	file.close()
	# [PERSIST-DIAG] Confirm the explicit close ran and the bytes actually landed.
	var landed: bool = FileAccess.file_exists(path)
	var nbytes: int = FileAccess.get_file_as_bytes(path).size() if landed else -1
	DebugLog.persist("[PERSIST-DIAG] CurrencyMgr wrote+closed — file_exists=%s size=%d" % [str(landed), nbytes])

## Public recovery entry point: re-reads this profile's currency.json from disk and re-broadcasts
## the refreshed totals. Used by the Settings → Refresh Profile button (and as a safety net if the
## startup load was ever skipped). No-op without an active profile.
func reload_from_disk() -> void:
	if not _profile().has_profile():
		return
	_load_from_disk()
	doubloons_changed.emit(_doubloons)
	credits_changed.emit(_credits)


func _load_from_disk() -> void:
	var path: String = _profile().get_profile_path(CURRENCY_FILE)
	# [PERSIST-DIAG] Show the exact resolved read path and whether the file is found.
	DebugLog.persist("[PERSIST-DIAG] CurrencyMgr._load_from_disk ENTRY — path='%s' abs='%s' file_exists=%s" % [path, ProjectSettings.globalize_path(path), str(FileAccess.file_exists(path))])
	if not FileAccess.file_exists(path):
		DebugLog.persist("[PERSIST-DIAG] CurrencyMgr load: file absent → keeping defaults (doubloons=%d credits=%d)" % [_doubloons, _credits])
		return
	var file: FileAccess = FileAccess.open(path, FileAccess.READ)
	if file == null:
		DebugLog.persist("[PERSIST-DIAG] CurrencyMgr FileAccess.open(READ) returned null — open_error=%d" % FileAccess.get_open_error())
		push_warning("CurrencyMgr: cannot read currency from '%s'" % path)
		return
	var text: String = file.get_as_text()
	file.close()
	# [PERSIST-DIAG] Raw on-disk bytes actually read back.
	DebugLog.persist("[PERSIST-DIAG] CurrencyMgr load raw='%s'" % text)
	var parsed: Variant = JSON.parse_string(text)
	if parsed is Dictionary:
		_doubloons = int((parsed as Dictionary).get("doubloons", 0))
		_credits = int((parsed as Dictionary).get("credits", 0))
		_lifetime_doubloons = int((parsed as Dictionary).get("lifetime_doubloons", _doubloons))
	# [PERSIST-DIAG] Parsed values actually applied to runtime state.
	DebugLog.persist("[PERSIST-DIAG] CurrencyMgr load applied — doubloons=%d credits=%d lifetime=%d" % [_doubloons, _credits, _lifetime_doubloons])
