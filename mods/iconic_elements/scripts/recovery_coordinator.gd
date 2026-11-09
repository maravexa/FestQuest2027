extends RefCounted
## Profile-bound local-session ownership. Engine replay and reward receipts keep their own contracts.
const Cleanup = preload("res://mods/iconic_elements/scripts/recovery_chunk_cleanup.gd")
const Chunks = preload("res://mods/iconic_elements/scripts/recovery_chunk_store.gd")
const Store = preload("res://shared/persistence/active_session_store.gd")
const Oracle = preload("res://mods/iconic_elements/scripts/oracle_service.gd")
const Rewards = preload("res://mods/iconic_elements/scripts/reward_flow.gd")
const ProfileJSON = preload("res://shared/util/profile_json.gd")

var profile_id: String
var profile_dir: String
var store: RefCounted
var revision := 0
var session: Dictionary = {}
var context: Dictionary = {}
var error := ""
var _chunks: RefCounted
var _chunk_session_id := ""
var _cleanup_pending := false
var _cleanup_dirty := false
var cleanup_result: Dictionary = {}

func _init() -> void:
	profile_id = str(ProfileMgr.get_profile_id())
	profile_dir = str(ProfileMgr.get_profile_dir())
	store = Store.new(profile_id, profile_dir, "iconic_elements")

func is_current() -> bool:
	return ProfileMgr.has_profile() and str(ProfileMgr.get_profile_id()) == profile_id and str(ProfileMgr.get_profile_dir()) == profile_dir

func load_pending() -> bool:
	if not is_current(): return _fail("This match belongs to the profile that started it.")
	var result: Dictionary = store.load_session()
	if int(result.error) != OK: return _fail(str(result.message))
	revision = int(result.revision)
	session = result.session.duplicate(true) if bool(result.found) else {}
	context = session.get("context", {}).duplicate(true)
	error = ""
	return true

func begin(engine: RefCounted, launch_context: Dictionary) -> bool:
	if not load_pending(): return false
	if not session.is_empty(): return _fail("Resume or discard the saved match before starting another.")
	context = launch_context.duplicate(true)
	context["version"] = 1
	context["admitted"] = false
	return save(engine)

func save(engine: RefCounted) -> bool:
	if not is_current(): return _fail("This match belongs to the profile that started it.")
	if bool(engine.get_meta("iconic_elements_sandbox_used", false)):
		return _fail("Sandbox-edited matches cannot be recovered. Return to the menu and discard this session to continue.")
	if _chunks == null or _chunk_session_id != str(engine.match_id):
		_chunk_session_id = str(engine.match_id)
		_chunks = Chunks.new(profile_id, profile_dir, _chunk_session_id)
	var previous: Dictionary = session.get("payload", {})
	if not Chunks.is_manifest(previous): previous = {}
	var exported: Dictionary = _chunks.prepare(engine, previous)
	if not bool(exported.get("ok", false)): return _fail(str(exported.get("error", "The match could not be checkpointed.")))
	_cleanup_dirty = _cleanup_dirty or _chunks.last_written_bytes > 0
	var result: Dictionary = store.commit(str(engine.match_id), exported.payload, context, revision)
	if int(result.error) != OK: return _fail(str(result.message))
	revision = int(result.revision)
	session = result.session.duplicate(true)
	if _cleanup_dirty: _request_cleanup()
	error = ""
	return true

func admit_without_recovery(engine: RefCounted, catalog: RefCounted, launch_context: Dictionary) -> bool:
	if not load_pending(): return false
	if not session.is_empty(): return _fail("The saved session must be resumed or discarded first.")
	context = launch_context.duplicate(true)
	context["version"] = 1
	context["admitted"] = false
	return admit(engine, catalog, false)

func admit(engine: RefCounted, catalog: RefCounted, checkpoint: bool = true) -> bool:
	if not is_current(): return _fail("This match belongs to the profile that started it.")
	if not _valid_context(): return _fail("Unsupported saved match context; the session was preserved.")
	if bool(context.admitted): return true
	var cost := int(context.entry_cost)
	var pet_id := str(context.pet_id)
	if not checkpoint:
		# No recoverable engine exists to retain a retry identity in an unsupported build.
		# Admission therefore refunds every participant if the transaction is interrupted.
		var documents: Dictionary = {}
		if not pet_id.is_empty():
			var oracle := Oracle.new()
			oracle.configure(catalog)
			var prepared: Dictionary = oracle.prepare_pet_admission(pet_id, str(engine.match_id))
			if int(prepared.error) != OK: return _fail("Oracle pet admission could not be prepared; entry was not charged.")
			# An already committed debit must agree with its atomic pet participant.
			CurrencyMgr.get_currency("iconic_elements:electrum")
			var account: Dictionary = CurrencyMgr.serialize().get("custom_currencies", {}).get("iconic_elements:electrum", {})
			var charged: bool = account.get("transactions", {}).has("iconic_elements:entry:" + str(engine.match_id))
			if charged != bool(prepared.get("already_applied", false)):
				return _fail("Entry and Oracle admission receipts disagree; saved files were preserved.")
			documents[Oracle.FILE_NAME] = prepared.data
		var paid: Error = CurrencyMgr.apply_currency_transaction("iconic_elements:electrum", "iconic_elements:entry:" + str(engine.match_id), -cost, documents, profile_id, true)
		if paid != OK: return _fail("Admission could not be saved. Entry and pet use will be rolled back when storage recovers.")
	else:
		if cost > 0:
			var paid: Error = CurrencyMgr.apply_currency_transaction("iconic_elements:electrum", "iconic_elements:entry:" + str(engine.match_id), -cost, {}, profile_id, true)
			if paid != OK: return _fail("Challenge entry could not be saved. Retry resume when storage is available.")
		if not pet_id.is_empty():
			var oracle := Oracle.new()
			oracle.configure(catalog)
			if not oracle.consume_pet_battle(pet_id, str(engine.match_id)):
				return _fail("The saved Oracle pet could not be admitted. The session was preserved.")
	context["admitted"] = true
	if not checkpoint: return true
	if not save(engine):
		context["admitted"] = false
		return false
	return true

func restore(engine: RefCounted, catalog: RefCounted) -> bool:
	if not load_pending(): return false
	if session.is_empty(): return _fail("No saved match is available.")
	if not _valid_context(): return _fail("Unsupported saved match context; the session was preserved.")
	var payload: Dictionary = session.payload
	if Chunks.is_manifest(payload):
		_chunk_session_id = str(session.session_id)
		_chunks = Chunks.new(profile_id, profile_dir, _chunk_session_id)
		var assembled: Dictionary = _chunks.materialize(payload)
		if not bool(assembled.get("ok", false)): return _fail(str(assembled.get("error", "Saved recovery chunks are unavailable.")))
		payload = assembled.payload
	var restored: Dictionary = engine.restore_recovery(payload)
	if not bool(restored.get("ok", false)): return _fail(str(restored.get("error", "The saved match is incompatible.")))
	if str(engine.match_id) != str(session.session_id): return _fail("Saved match identity mismatch; the session was preserved.")
	engine.set_meta("iconic_elements_entry_cost", int(context.entry_cost))
	engine.set_meta("iconic_elements_practice", str(context.mode) == "quickplay")
	engine.set_meta("iconic_elements_reward_profile", profile_id)
	engine.set_meta("iconic_elements_reward_path", profile_dir.path_join(Rewards.RECEIPT_FILE))
	return admit(engine, catalog)

func restore_async(engine: RefCounted, catalog: RefCounted, guard: Callable = Callable()) -> bool:
	if not load_pending(): return false
	if session.is_empty(): return _fail("No saved match is available.")
	if not _valid_context(): return _fail("Unsupported saved match context; the session was preserved.")
	var expected_revision := revision
	var expected_identity := str(session.session_id)
	var current := func() -> bool: return is_current() and (not guard.is_valid() or guard.call())
	var payload: Dictionary = session.payload
	if Chunks.is_manifest(payload):
		_chunk_session_id = expected_identity
		_chunks = Chunks.new(profile_id, profile_dir, _chunk_session_id)
		var assembled: Dictionary = await _chunks.materialize_async(payload, current)
		if not bool(assembled.get("ok", false)): return _fail(str(assembled.get("error", "Saved recovery chunks are unavailable.")))
		payload = assembled.payload
	var restored: Dictionary = await engine.restore_recovery_async(payload, current)
	if not bool(restored.get("ok", false)): return _fail(str(restored.get("error", "Recovery failed.")))
	if not current.call(): return _fail("Recovery was canceled; saved match preserved.")
	# Another UI or writer may have retired/replaced the session while replay yielded.
	if not load_pending(): return false
	if revision != expected_revision or str(session.get("session_id", "")) != expected_identity:
		return _fail("The saved match changed during recovery. Reopen Resume Saved Match.")
	if str(engine.match_id) != expected_identity: return _fail("Saved match identity mismatch; the session was preserved.")
	engine.set_meta("iconic_elements_entry_cost", int(context.entry_cost))
	engine.set_meta("iconic_elements_practice", str(context.mode) == "quickplay")
	engine.set_meta("iconic_elements_reward_profile", profile_id)
	engine.set_meta("iconic_elements_reward_path", profile_dir.path_join(Rewards.RECEIPT_FILE))
	return admit(engine, catalog)

func discard() -> bool:
	if not is_current(): return _fail("This match belongs to the profile that started it.")
	if session.is_empty(): return true
	var result: Dictionary = store.retire(str(session.session_id), revision)
	if int(result.error) != OK: return _fail(str(result.message))
	revision = int(result.revision)
	session = {}
	context = {}
	_chunks = null
	_chunk_session_id = ""
	_request_cleanup()
	error = ""
	return true

func retire_if_settled(engine: RefCounted) -> bool:
	if not is_current(): return false
	if engine.winner < 0: return false
	if str(context.get("mode", "")) == "quickplay": return discard()
	if ProfileJSON.recover(profile_dir) != OK: return false
	var loaded: Dictionary = ProfileJSON.read(profile_dir.path_join(Rewards.RECEIPT_FILE))
	if int(loaded.error) != OK: return false
	var matches: Variant = loaded.data.get("matches", {})
	if not matches is Dictionary or not matches.has(str(engine.match_id)): return false
	return discard()

func _valid_context() -> bool:
	return context.get("version") == 1 and context.get("mode") in ["campaign", "quickplay"] \
		and context.get("admitted") is bool and context.get("opponent_ids") is Array \
		and context.get("opponent_name") is String and context.get("pet_id") is String \
		and _integer(context.get("entry_cost"), 0, 1000000) and _integer(context.get("level"), 0, 6)

func _integer(value: Variant, minimum: int, maximum: int) -> bool:
	return (value is int or value is float) and is_finite(float(value)) and float(value) == floorf(float(value)) and value >= minimum and value <= maximum

func _fail(message: String) -> bool:
	error = message
	return false

## Cleanup is maintenance, never part of admitting an action or acknowledging a save.
## One cooperative job per profile; a concurrent save cancels its stale snapshot.
func _request_cleanup() -> void:
	if _cleanup_pending: return
	_cleanup_pending = true
	_cleanup_dirty = false
	_run_cleanup.call_deferred()

func _run_cleanup() -> void:
	if not is_current() or not store.has_method("read_generations"):
		_cleanup_pending = false
		return
	var cleaner := Cleanup.new(profile_id, profile_dir)
	cleanup_result = await cleaner.run(store, is_current)
	_cleanup_pending = false
