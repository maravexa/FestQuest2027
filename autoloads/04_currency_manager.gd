## CurrencyMgr — manages Doubloons (stored as copper int) and Credits.
## Doubloons are the Icons card-game currency; Credits are the FF27 currency.
extends Node

signal doubloons_changed(new_amount: int)
signal credits_changed(new_amount: int)
signal currency_changed(currency_id: String, new_amount: int)

## Standalone per-profile persistence file name (resolved against the active profile
## directory via ProfileMgr). Currency totals are written here immediately on every
## change so they survive restarts independent of save slots — mirroring how DeckMgr
## persists decks. SaveManager still serializes currency into save slots.
const CURRENCY_FILE := "currency.json"
# Profile JSON round-trips numbers through IEEE doubles. Keep exact whole-unit balances.
const MAX_CUSTOM_CURRENCY := 9007199254740991
const ProfileJSON = preload("res://shared/util/profile_json.gd")
var _core_history: Dictionary = {}
var _account_transactions: Dictionary = {}
var _transactions: Dictionary = {}
var _gameplay_doubloons := 0
var _storage_revision := -1
var _storage_scope := ""
var _custom_currencies: Dictionary = {}
var _currency_definitions: Dictionary = {}

## Definitions are runtime presentation metadata; profile balances live independently of enabled mods.
func register_currency(currency_id: String, definition: Dictionary) -> Error:
	if currency_id in ["doubloons", "credits"] or not _valid_currency_id(currency_id) or str(definition.get("name", "")).is_empty():
		return ERR_INVALID_PARAMETER
	for key: String in ["name", "icon_path", "symbol_overlay"]:
		if definition.has(key) and not definition[key] is String:
			return ERR_INVALID_PARAMETER
	_currency_definitions[currency_id] = definition.duplicate(true)
	return OK

func get_currency_definition(currency_id: String) -> Dictionary:
	if currency_id == "doubloons": return {"name": "Doubloons"}
	if currency_id == "credits": return {"name": "Credits", "symbol_overlay": "C"}
	return _currency_definitions.get(currency_id, {}).duplicate(true)

func get_currency(currency_id: String) -> int:
	_recover_pending_read()
	if currency_id == "doubloons": return _doubloons
	if currency_id == "credits": return _credits
	return int(_custom_currencies.get(currency_id, {}).get("balance", 0))

func get_lifetime_currency(currency_id: String) -> int:
	_recover_pending_read()
	if currency_id == "doubloons": return _lifetime_doubloons
	return int(_custom_currencies.get(currency_id, {}).get("lifetime", 0))

func apply_currency_transaction(currency_id: String, identity: String, delta: int, files: Dictionary, profile_id: String, refund_on_interrupt: bool = false, reason: String = "", game_id: String = "", defer_publish: bool = false) -> Error:
	if currency_id in ["doubloons", "credits"]:
		return apply_profile_transaction(identity, delta, files, profile_id, refund_on_interrupt, defer_publish, reason, game_id, currency_id)
	if not _currency_definitions.has(currency_id):
		return ERR_UNCONFIGURED
	if identity.is_empty() or not _profile().has_profile() or str(_profile().get_profile_id()) != profile_id:
		return ERR_UNAUTHORIZED
	if files.has(CURRENCY_FILE) or (refund_on_interrupt and delta > 0):
		return ERR_INVALID_PARAMETER
	var recovered := _prepare_mutation()
	if recovered != OK:
		return recovered
	var entry: Dictionary = _custom_currencies.get(currency_id, {"balance": 0, "lifetime": 0, "transactions": {}}).duplicate(true)
	if entry.transactions.has(identity):
		return OK
	if delta > 0 and (int(entry.balance) > MAX_CUSTOM_CURRENCY - delta or int(entry.lifetime) > MAX_CUSTOM_CURRENCY - delta):
		return ERR_INVALID_PARAMETER
	if int(entry.balance) + delta < 0:
		return ERR_UNAVAILABLE
	var before := int(entry.balance)
	if not entry.has("history"):
		entry.history = [_history_row(currency_id, "opening", before, 0, "Opening balance — tracking began", true)]
	if delta != 0:
		entry.history.append(_history_row(currency_id, identity, before, delta, reason if not reason.is_empty() else _transaction_reason(identity), false, game_id))
	entry.balance = int(entry.balance) + delta
	entry.lifetime = int(entry.lifetime) + maxi(delta, 0)
	entry.transactions[identity] = true
	var value := serialize()
	value.custom_currencies[currency_id] = entry
	var documents := files.duplicate(true)
	documents[CURRENCY_FILE] = value
	var rollback: Dictionary = {}
	if refund_on_interrupt:
		# Refundable admission may couple existing profile documents with the debit.
		# Preserve exact before images and insertion order; never invent missing state.
		for name: Variant in files:
			if not ProfileJSON.valid_name(name): return ERR_INVALID_PARAMETER
			var path: String = str(_profile().get_profile_dir()).path_join(name)
			if not FileAccess.file_exists(path): return ERR_FILE_NOT_FOUND
			var before_file: Dictionary = ProfileJSON.read(path)
			if int(before_file.error) != OK: return before_file.error
			rollback[name] = before_file.data
		rollback[CURRENCY_FILE] = serialize()
	var result := ProfileJSON.commit(str(_profile().get_profile_dir()), documents, rollback)
	if result == OK:
		if defer_publish:
			_load_from_disk()
		else:
			reload_from_disk()
	return result

## The opening balance is observed now, never backdated into fabricated history.
func ensure_currency_history(currency_id: String) -> Error:
	if not _profile().has_profile(): return ERR_UNAUTHORIZED
	if currency_id in ["doubloons", "credits"]:
		if _prepare_mutation() != OK: return ERR_CANT_OPEN
		_record_core(currency_id, get_currency(currency_id), 0, "Opening balance — earlier reasons unknown", "", "opening")
		return _save_to_disk()
	return apply_currency_transaction(currency_id, "currency-history-opening:v1", 0, {}, str(_profile().get_profile_id()))

func get_currency_history(currency_id: String) -> Array:
	_recover_pending_read()
	if currency_id in ["doubloons", "credits"]: return _core_history.get(currency_id, []).duplicate(true)
	return _custom_currencies.get(currency_id, {}).get("history", []).duplicate(true)

func _history_row(currency_id: String, identity: String, before: int, delta: int, reason: String, opening := false, game_id := "") -> Dictionary:
	return {"kind": "detail", "match_id": identity, "match_count": 1, "settled_at": int(Time.get_unix_time_from_system()),
		"score_before": before, "score_delta": delta, "score_after": before + delta,
		"game_id": game_id if not game_id.is_empty() else ("iconic_elements" if currency_id.begins_with("iconic_elements:") and not opening else ""),
		"won": delta >= 0, "reason": reason, "opening": opening, "currency_id": currency_id}

func _transaction_reason(identity: String) -> String:
	if identity.begins_with("oracle:"): return "Oracle reward"
	if identity.begins_with("iconic_elements:entry:"): return "Campaign entry fee"
	if identity.begins_with("iconic_elements:spin:"): return "Spoils of War reel reward"
	if identity.begins_with("iconic_elements:reward:"): return "Campaign reward"
	if identity.begins_with("iconic_elements:dev:"): return "Developer balance adjustment"
	return "Balance adjustment — reason unspecified"

func _valid_currency_id(currency_id: String) -> bool:
	var legacy_parts := currency_id.split(":")
	if legacy_parts.size() == 2 and not legacy_parts[0].is_empty() and not legacy_parts[1].is_empty(): return true
	if currency_id.is_empty(): return false
	for character: String in currency_id:
		if not (character.to_lower() in "abcdefghijklmnopqrstuvwxyz0123456789_:-"): return false
	return true

## Atomically coordinates profile documents with an idempotent currency mutation.
## A non-OK result can leave a committed journal: retry the SAME identity.
func apply_profile_transaction(identity: String, delta: int, files: Dictionary, profile_id: String, refund_on_interrupt: bool = false, defer_publish: bool = false, reason: String = "", game_id: String = "", account_id: String = "doubloons", gameplay_credit: int = 0) -> Error:
	var declared := _declared_currency(game_id, account_id)
	if gameplay_credit < 0 or gameplay_credit > maxi(delta, 0): return ERR_INVALID_PARAMETER
	if gameplay_credit > 0 and (declared != "doubloons" or refund_on_interrupt or game_id not in ["icons_and_minions", "icons_td", "empire_icon", "icon_arena", "icon_brawl"]): return ERR_INVALID_PARAMETER
	if declared not in ["doubloons", "credits"]:
		return apply_currency_transaction(declared, identity, delta, files, profile_id, refund_on_interrupt, reason, game_id, defer_publish)
	account_id = declared

	if account_id not in ["doubloons", "credits"]: return ERR_INVALID_PARAMETER
	if identity.is_empty(): return ERR_INVALID_PARAMETER
	if identity.is_empty() or not _profile().has_profile() or str(_profile().get_profile_id()) != profile_id:
		return ERR_UNAUTHORIZED
	if files.has(CURRENCY_FILE):
		return ERR_INVALID_PARAMETER
	if refund_on_interrupt and (not files.is_empty() or delta > 0):
		return ERR_INVALID_PARAMETER
	var recovered := _prepare_mutation()
	if recovered != OK:
		return recovered
	var receipts: Dictionary = _transactions if account_id == "doubloons" else _account_transactions.get(account_id, {})
	if receipts.has(identity):
		return OK
	var balance := get_currency(account_id)
	if delta > 0 and balance > MAX_CUSTOM_CURRENCY - delta: return ERR_INVALID_PARAMETER
	if balance + delta < 0:
		return ERR_UNAVAILABLE
	var value := serialize()
	var rows: Array = value.core_history.get(account_id, []).duplicate(true)
	if rows.is_empty(): rows.append(_history_row(account_id, "opening", balance, 0, "Opening balance — earlier reasons unknown", true))
	if delta != 0: rows.append(_history_row(account_id, identity, balance, delta, reason if not reason.is_empty() else "Balance adjustment — reason unspecified", false, game_id))
	value.core_history[account_id] = rows
	value[account_id] += delta
	if account_id == "doubloons":
		value.lifetime_doubloons += maxi(delta, 0)
		value.gameplay_earnings.doubloons = mini(MAX_CUSTOM_CURRENCY, _gameplay_doubloons + gameplay_credit)
	if account_id == "doubloons":
		value.transactions = _transactions.duplicate(true)
		value.transactions[identity] = true
	else:
		value.account_transactions[account_id] = receipts.duplicate(true)
		value.account_transactions[account_id][identity] = true
	var documents := files.duplicate(true)
	documents[CURRENCY_FILE] = value
	var rollback := {CURRENCY_FILE: serialize()} if refund_on_interrupt else {}
	var result := ProfileJSON.commit(str(_profile().get_profile_dir()), documents, rollback)
	if result == OK:
		if defer_publish:
			_load_from_disk()
		else:
			reload_from_disk()
	return result

## Read a profile transaction receipt only after pending journals and cached state
## are reconciled. Settlement services use this to detect inconsistent participants.
func profile_transaction_status(identity: String, profile_id: String, currency_id: String = "doubloons") -> Dictionary:
	if not _profile().has_profile() or str(_profile().get_profile_id()) != profile_id:
		return {"error": ERR_UNAUTHORIZED, "applied": false}
	var result := _prepare_mutation()
	if result != OK: return {"error": result, "applied": false}
	var receipts: Dictionary = _transactions if currency_id == "doubloons" else (_account_transactions.get(currency_id, {}) if currency_id == "credits" else _custom_currencies.get(currency_id, {}).get("transactions", {}))
	return {"error": OK, "applied": receipts.has(identity)}

## Emits the already-loaded core currency state after another transaction participant has
## published its committed after-image. This keeps Shop observers from seeing half-published state.
func publish_profile_transaction() -> void:
	doubloons_changed.emit(_doubloons)
	credits_changed.emit(_credits)
	for currency_id: String in _currency_definitions:
		currency_changed.emit(currency_id, get_currency(currency_id))

func _prepare_mutation() -> Error:
	if not _profile().has_profile():
		return OK
	var scope: String = _profile().get_profile_dir()
	_ensure_storage_scope(scope)
	var result := ProfileJSON.recover(scope)
	if result != OK:
		return result
	var loaded := ProfileJSON.read(scope.path_join(CURRENCY_FILE))
	if loaded.error != OK:
		return loaded.error
	if FileAccess.file_exists(scope.path_join(CURRENCY_FILE)):
		if not _valid_currency(loaded.data):
			return ERR_FILE_CORRUPT
		_load_from_disk()
	return OK

func _valid_currency(value: Dictionary) -> bool:
	if value.has("gameplay_earnings"):
		var earned: Variant = value.gameplay_earnings
		if not earned is Dictionary or earned.get("version") != 1: return false
		var count: Variant = earned.get("doubloons")
		if not (count is int or count is float) or not is_finite(float(count)) or count != floor(count) or count < 0 or count > MAX_CUSTOM_CURRENCY: return false
	if not value.has("doubloons") or not value.has("credits") or not value.get("transactions", {}) is Dictionary:
		return false
	for key: String in ["doubloons", "credits", "lifetime_doubloons"]:
		var count: Variant = value.get(key, 0)
		if not (count is int or count is float) or not is_finite(float(count)) or float(count) != floor(float(count)) or float(count) < 0:
			return false
	for identity: Variant in value.get("transactions", {}):
		if not identity is String or value.transactions[identity] != true:
			return false
	var account_receipts: Variant = value.get("account_transactions", {})
	if not account_receipts is Dictionary: return false
	for account: Variant in account_receipts:
		if account != "credits" or not account_receipts[account] is Dictionary: return false
		for identity: Variant in account_receipts[account]:
			if not identity is String or account_receipts[account][identity] != true: return false
	var core: Variant = value.get("core_history", {})
	if not core is Dictionary: return false
	for id: Variant in core:
		if id not in ["doubloons", "credits"] or not core[id] is Array: return false
		if not preload("res://shared/util/currency_ledger.gd").reconcile(core[id], str(id), int(value[id])).is_empty(): return false
	var custom: Variant = value.get("custom_currencies", {})
	if not custom is Dictionary:
		return false
	for currency_id: Variant in custom:
		if not currency_id is String or not _valid_currency_id(currency_id) or currency_id in ["doubloons", "credits"] or not custom[currency_id] is Dictionary:
			return false
		var entry: Dictionary = custom[currency_id]
		for key: String in ["balance", "lifetime"]:
			var count: Variant = entry.get(key)
			if not (count is int or count is float) or not is_finite(float(count)) or float(count) != floor(float(count)) or float(count) < 0 or float(count) > MAX_CUSTOM_CURRENCY:
				return false
		if not entry.get("transactions") is Dictionary:
			return false
		if entry.has("history"):
			if not entry.history is Array or entry.history.is_empty(): return false
			if not entry.history[0] is Dictionary or not entry.history[0].get("opening", false) or int(entry.history[0].get("score_delta", 1)) != 0: return false
			var previous := -1
			for row: Variant in entry.history:
				if not row is Dictionary or str(row.get("currency_id", "")) != currency_id or not row.get("reason") is String: return false
				for field in ["score_before", "score_after", "score_delta", "settled_at"]:
					var number: Variant = row.get(field)
					if not (number is int or number is float) or not is_finite(float(number)) or float(number) != floor(float(number)): return false
				if int(row.score_before) < 0 or int(row.score_after) < 0 or int(row.settled_at) <= 0 or int(row.score_before) + int(row.score_delta) != int(row.score_after): return false
				if previous >= 0 and int(row.score_before) != previous: return false
				previous = int(row.score_after)
			if previous != int(entry.balance): return false
		for identity: Variant in entry.transactions:
			if not identity is String or entry.transactions[identity] != true:
				return false
	return true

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
	_core_history.clear()
	_account_transactions.clear()
	_transactions.clear()
	_custom_currencies.clear()
	_storage_scope = str(_profile().get_profile_dir()) if _profile().has_profile() else ""
	_storage_revision = -1
	_doubloons = starting_doubloons
	_credits = 0
	_lifetime_doubloons = maxi(starting_doubloons, 0)
	_gameplay_doubloons = 0
	_save_to_disk()
	doubloons_changed.emit(_doubloons)
	credits_changed.emit(_credits)

## Directly sets the doubloon total (dev/testing tool — used by the splash-screen
## doubloon editor to exercise currency-gated features on a fresh save).
func set_doubloons(copper_amount: int, reason: String = "Developer balance adjustment", game_id: String = "") -> void:
	if _prepare_mutation() != OK:
		return
	_record_core("doubloons", _doubloons, maxi(copper_amount, 0) - _doubloons, reason, game_id)
	_doubloons = maxi(copper_amount, 0)
	if _save_to_disk() != OK:
		_load_from_disk()
		return
	doubloons_changed.emit(_doubloons)

# ---------------------------------------------------------------------------
# Doubloons
# ---------------------------------------------------------------------------

func add_doubloons(copper_amount: int, reason: String = "Balance adjustment — reason unspecified", game_id: String = "") -> void:
	var declared := _declared_currency(game_id, "doubloons")
	if declared != "doubloons":
		apply_currency_transaction(declared, Crypto.new().generate_random_bytes(16).hex_encode(), copper_amount, {}, str(_profile().get_profile_id()), false, reason, game_id)
		return

	if _prepare_mutation() != OK:
		return
	if _doubloons + copper_amount < 0:
		return
	_record_core("doubloons", _doubloons, copper_amount, reason, game_id)
	_doubloons += copper_amount
	if copper_amount > 0:
		_lifetime_doubloons += copper_amount
	if _save_to_disk() != OK:
		_load_from_disk()
		return
	doubloons_changed.emit(_doubloons)

## Attempts to spend copper_amount doubloons. Returns false if insufficient.
func spend_doubloons(copper_amount: int, reason: String = "Balance adjustment — reason unspecified", game_id: String = "") -> bool:
	var declared := _declared_currency(game_id, "doubloons")
	if declared != "doubloons":
		if copper_amount < 0: return false
		var result := apply_currency_transaction(declared, Crypto.new().generate_random_bytes(16).hex_encode(), -copper_amount, {}, str(_profile().get_profile_id()), false, reason, game_id)
		return result == OK

	if copper_amount < 0 or _prepare_mutation() != OK:
		return false
	if _doubloons < copper_amount:
		return false
	_record_core("doubloons", _doubloons, -copper_amount, reason, game_id)
	_doubloons -= copper_amount
	if _save_to_disk() != OK:
		_load_from_disk()
		return false
	doubloons_changed.emit(_doubloons)
	return true

## Returns raw copper total.
func get_doubloons_raw() -> int:
	_recover_pending_read()
	return _doubloons

## Qualified positive payouts since this counter was introduced. Never inferred from history.
func get_gameplay_doubloons() -> int:
	return _gameplay_doubloons if _profile().has_profile() and _prepare_mutation() == OK else 0

## Legacy lifetime balance statistic; includes starting funds and generic credits.
func get_lifetime_doubloons() -> int:
	_recover_pending_read()
	return _lifetime_doubloons

## Returns a display-friendly breakdown: {gold: int, silver: int, copper: int}.
func get_doubloons_display() -> Dictionary:
	_recover_pending_read()
	var remaining: int = _doubloons
	var gold: int = int(remaining / float(Constants.GOLD))
	remaining -= gold * Constants.GOLD
	var silver: int = int(remaining / float(Constants.SILVER))
	remaining -= silver * Constants.SILVER
	return {"gold": gold, "silver": silver, "copper": remaining}

# ---------------------------------------------------------------------------
# Credits
# ---------------------------------------------------------------------------

func add_credits(amount: int, reason: String = "Balance adjustment — reason unspecified", game_id: String = "") -> void:
	var declared := _declared_currency(game_id, "credits")
	if declared != "credits":
		apply_currency_transaction(declared, Crypto.new().generate_random_bytes(16).hex_encode(), amount, {}, str(_profile().get_profile_id()), false, reason, game_id)
		return

	if _prepare_mutation() != OK:
		return
	if _credits + amount < 0:
		return
	_record_core("credits", _credits, amount, reason, game_id)
	_credits += amount
	if _save_to_disk() != OK:
		_load_from_disk()
		return
	credits_changed.emit(_credits)

## Attempts to spend credits. Returns false if insufficient.
func spend_credits(amount: int, reason: String = "Balance adjustment — reason unspecified", game_id: String = "") -> bool:
	var declared := _declared_currency(game_id, "credits")
	if declared != "credits":
		if amount < 0: return false
		var result := apply_currency_transaction(declared, Crypto.new().generate_random_bytes(16).hex_encode(), -amount, {}, str(_profile().get_profile_id()), false, reason, game_id)
		return result == OK

	if amount < 0 or _prepare_mutation() != OK:
		return false
	if _credits < amount:
		return false
	_record_core("credits", _credits, -amount, reason, game_id)
	_credits -= amount
	if _save_to_disk() != OK:
		_load_from_disk()
		return false
	credits_changed.emit(_credits)
	return true

func get_credits() -> int:
	_recover_pending_read()
	return _credits

func _recover_pending_read() -> void:
	if not _profile().has_profile():
		return
	var scope: String = _profile().get_profile_dir()
	if _storage_scope != scope or _storage_revision != ProfileJSON.revision(scope) or FileAccess.file_exists(str(_profile().get_profile_path(ProfileJSON.JOURNAL))):
		_load_from_disk()

# ---------------------------------------------------------------------------
# Serialization helpers (called by SaveManager)
# ---------------------------------------------------------------------------

func serialize() -> Dictionary:
	_recover_pending_read()
	return {
		"doubloons": _doubloons,
		"credits": _credits,
		"lifetime_doubloons": _lifetime_doubloons,
		"gameplay_earnings": {"version": 1, "doubloons": _gameplay_doubloons},
		"transactions": _transactions.duplicate(true),
		"custom_currencies": _custom_currencies.duplicate(true),
		"core_history": _core_history.duplicate(true),
		"account_transactions": _account_transactions.duplicate(true),
	}

func deserialize(data: Dictionary) -> void:
	if not _valid_currency(data) or _prepare_mutation() != OK:
		return
	_record_core("doubloons", _doubloons, int(data.get("doubloons", 0)) - _doubloons, "Save-slot balance restore", "")
	_record_core("credits", _credits, int(data.get("credits", 0)) - _credits, "Save-slot balance restore", "")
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

func _save_to_disk() -> Error:
	# [PERSIST-DIAG] Trigger confirmation: every mutator (add/spend/set/deserialize) funnels
	# here, so this entry line proves the save trigger fired. Logs the gate + runtime values.
	var has_prof: bool = _profile().has_profile()
	DebugLog.persist("[PERSIST-DIAG] CurrencyMgr._save_to_disk ENTRY — has_profile=%s doubloons=%d credits=%d lifetime=%d" % [str(has_prof), _doubloons, _credits, _lifetime_doubloons])
	if not has_prof:
		DebugLog.persist("[PERSIST-DIAG] CurrencyMgr._save_to_disk SKIPPED — no active profile; write will NOT land on disk")
		return ERR_UNCONFIGURED
	var path: String = _profile().get_profile_path(CURRENCY_FILE)
	DebugLog.persist("[PERSIST-DIAG] CurrencyMgr save path='%s' abs='%s'" % [path, ProjectSettings.globalize_path(path)])
	var result := ProfileJSON.recover(str(_profile().get_profile_dir()))
	if result == OK:
		result = ProfileJSON.write(path, serialize())
	if result != OK:
		push_warning("CurrencyMgr: cannot write currency to '%s'" % path)
		return result
	# [PERSIST-DIAG] Confirm the explicit close ran and the bytes actually landed.
	var landed: bool = FileAccess.file_exists(path)
	var nbytes: int = FileAccess.get_file_as_bytes(path).size() if landed else -1
	DebugLog.persist("[PERSIST-DIAG] CurrencyMgr wrote+closed — file_exists=%s size=%d" % [str(landed), nbytes])
	return OK

## Public recovery entry point: re-reads this profile's currency.json from disk and re-broadcasts
## the refreshed totals. Used by the Settings → Refresh Profile button (and as a safety net if the
## startup load was ever skipped). No-op without an active profile.
func reload_from_disk() -> void:
	if not _profile().has_profile():
		return
	_load_from_disk()
	doubloons_changed.emit(_doubloons)
	credits_changed.emit(_credits)

	for currency_id: String in _currency_definitions:
		currency_changed.emit(currency_id, get_currency(currency_id))

## A missing or malformed document on another profile must never inherit the previous purse.
func _ensure_storage_scope(scope: String) -> void:
	if _storage_scope == scope:
		return
	_storage_scope = scope
	_storage_revision = -1
	_core_history.clear()
	_account_transactions.clear()
	_transactions.clear()
	_custom_currencies.clear()
	_doubloons = 0
	_credits = 0
	_lifetime_doubloons = 0
	_gameplay_doubloons = 0

func _load_from_disk() -> void:
	_ensure_storage_scope(str(_profile().get_profile_dir()))
	if ProfileJSON.recover(str(_profile().get_profile_dir())) != OK:
		return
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
	if parsed is Dictionary and _valid_currency(parsed):
		_storage_revision = ProfileJSON.revision(str(_profile().get_profile_dir()))
		_account_transactions = parsed.get("account_transactions", {}).duplicate(true)
		_core_history = parsed.get("core_history", {}).duplicate(true)
		_custom_currencies = parsed.get("custom_currencies", {}).duplicate(true)
		_transactions = parsed.get("transactions", {}).duplicate(true) if parsed.get("transactions", {}) is Dictionary else {}
		_doubloons = int((parsed as Dictionary).get("doubloons", 0))
		_credits = int((parsed as Dictionary).get("credits", 0))
		_lifetime_doubloons = int((parsed as Dictionary).get("lifetime_doubloons", _doubloons))
		_gameplay_doubloons = int(parsed.get("gameplay_earnings", {}).get("doubloons", 0))
	# [PERSIST-DIAG] Parsed values actually applied to runtime state.
	DebugLog.persist("[PERSIST-DIAG] CurrencyMgr load applied — doubloons=%d credits=%d lifetime=%d" % [_doubloons, _credits, _lifetime_doubloons])

func _record_core(id: String, before: int, delta: int, reason: String, game_id: String, identity := "") -> void:
	if not _core_history.has(id): _core_history[id] = [_history_row(id, "opening", before, 0, "Opening balance — earlier reasons unknown", true)]
	if delta == 0: return
	_core_history[id].append(_history_row(id, identity if not identity.is_empty() else Crypto.new().generate_random_bytes(16).hex_encode(), before, delta, reason, false, game_id))

func account_ids() -> Array:
	_recover_pending_read()
	var ids: Array = ["doubloons", "credits"]
	for id: String in _currency_definitions:
		if id not in ids: ids.append(id)
	for id: String in _custom_currencies:
		if not str(_custom_currencies[id].get("merged_into", "")).is_empty():
			ids.erase(id)
			continue
		if id not in ids: ids.append(id)
	return ids

## Resolve presentation declarations at the mutation boundary without changing callers' pricing.
func _declared_currency(game_id: String, fallback: String) -> String:
	if game_id.is_empty(): return fallback
	var loader := get_node_or_null("/root/PluginLoader")
	if loader == null or loader.get_plugin(StringName(game_id)) == null: return fallback
	var info: Dictionary = loader.get_ui_descriptor(StringName(game_id), false)
	var id := str(info.get("currency_id", fallback))
	if id not in ["doubloons", "credits"]:
		register_currency(id, {"name": str(info.currency_label), "icon_path": str(info.currency_icon)})
	return id
