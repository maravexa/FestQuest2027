extends Node
const Catalog = preload("res://mods/iconic_elements/scripts/catalog.gd")
const Match = preload("res://mods/iconic_elements/scripts/match.gd")
const Store = preload("res://shared/persistence/active_session_store.gd")
const Chunks = preload("res://mods/iconic_elements/scripts/recovery_chunk_store.gd")
const Coordinator = preload("res://mods/iconic_elements/scripts/recovery_coordinator.gd")
const Recovery = preload("res://mods/iconic_elements/scripts/match_recovery.gd")
const Guard = preload("res://mods/iconic_elements/tests/test_profile_guard.gd")
var failures := 0
var checks := 0
class FailedStore extends RefCounted:
	func commit(_id: String, _payload: Dictionary, _context: Dictionary, _revision: int) -> Dictionary:
		return {"error": ERR_CANT_CREATE, "message": "Injected manifest failure"}
func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(label)
func _ready() -> void:
	if not Guard.require_isolated("Elements recovery performance"):
		AudioMgr.request_quit(2); return
	run.call_deferred()
func run() -> void:
	ProfileMgr.create_profile("Elements recovery work", "res://icons_tcg/data/test/test_player_deck.tres")
	var owner := str(ProfileMgr.get_profile_id())
	var catalog := Catalog.new(); catalog.rebuild([])
	var engine := Match.new()
	var deck: Array = []; deck.resize(128); deck.fill("etg_v_1002")
	check(engine.start(catalog.cards, [deck, deck], [6, 7], 2027, 0), "native long-journal fixture starts")
	var coordinator := Coordinator.new()
	var context := {"mode": "quickplay", "entry_cost": 0, "level": 1, "pet_id": "", "opponent_ids": deck, "opponent_name": "Fixture"}
	check(coordinator.begin(engine, context) and coordinator.admit(engine, catalog), "initial recovery admission persists")
	var legacy := Store.new(owner, ProfileMgr.get_profile_dir(), "elements_performance_legacy")
	var legacy_revision := 0
	var max_copied := 0
	for count in range(1, 2049):
		# Real accepted native configure commands isolate journal growth from game length.
		engine.configure_level({"id": 1, "hp": 100 + count % 1000, "mark_power": 1 + count / 1000})
		if count == 32:
			var real_store: RefCounted = coordinator.store
			coordinator.store = FailedStore.new()
			check(not coordinator.save(engine), "manifest failure does not acknowledge a newly sealed chunk")
			check(int(real_store.load_session().session.payload.command_count) == 31, "orphan chunk cannot advance committed recovery")
			coordinator.store = real_store
		var started := Time.get_ticks_usec()
		var saved: bool = coordinator.save(engine)
		var incremental_us := Time.get_ticks_usec() - started
		max_copied = maxi(max_copied, coordinator._chunks.last_prepared_commands)
		if not saved:
			check(false, "incremental save failed: " + coordinator.error)
			finish(); return
		if count not in [32, 128, 512, 2048]: continue
		started = Time.get_ticks_usec()
		var full: Dictionary = engine.export_recovery()
		var export_us := Time.get_ticks_usec() - started
		started = Time.get_ticks_usec()
		var committed: Dictionary = legacy.commit(engine.match_id, full.payload, {}, legacy_revision)
		var legacy_us := Time.get_ticks_usec() - started
		legacy_revision = int(committed.revision)
		var manifest_bytes := JSON.stringify(coordinator.session.payload).to_utf8_buffer().size()
		var full_bytes := JSON.stringify(full.payload).to_utf8_buffer().size()
		check(int(committed.error) == OK, "baseline full save remains supported")
		if count >= 128:
			check(manifest_bytes * 4 < full_bytes, "manifest is at least four times smaller than growing full journal")
			check(coordinator._chunks.last_written_bytes > 0, "sample writes a new sealed command chunk rather than reusing an identical blob")
		print("ELEMENTS RECOVERY WORK commands=%d full_bytes=%d manifest_bytes=%d full_export_us=%d full_store_us=%d incremental_save_us=%d copied_commands=%d new_blob_bytes=%d" % [count, full_bytes, manifest_bytes, export_us, legacy_us, incremental_us, coordinator._chunks.last_prepared_commands, coordinator._chunks.last_written_bytes])
	check(max_copied <= Chunks.CHUNK_SIZE, "each accepted-action save copies at most one bounded command chunk")
	var manifest: Dictionary = coordinator.session.payload.duplicate(true)
	check(manifest.chunks.size() == 64 and manifest.tail.is_empty(), "2048 accepted commands produce 64 immutable chunks")
	var materialized: Dictionary = coordinator._chunks.materialize(manifest)
	check(bool(materialized.get("ok", false)) and Recovery.digest(materialized.payload) == Recovery.digest(engine.export_recovery().payload), "chunk materialization is identical to portable full recovery")
	var target := Match.new()
	check(target.start(catalog.cards, [deck, deck], [6, 7], 91, 0), "detached publication target starts")
	var target_before := Recovery.digest(target.export_recovery())
	var remaining := {"checks": 6}
	var cancelled: bool = await coordinator.restore_async(target, catalog, func() -> bool:
		remaining.checks -= 1
		return remaining.checks > 0)
	check(not cancelled and Recovery.digest(target.export_recovery()) == target_before, "cancel during yielded replay never publishes partial state")
	_switch_profile_after_frames()
	var switched: bool = await coordinator.restore_async(target, catalog)
	check(not switched and str(ProfileMgr.get_profile_id()) != owner and Recovery.digest(target.export_recovery()) == target_before, "profile change during replay preserves target and saved owner")
	ProfileMgr.switch_profile(owner)
	var retry := Coordinator.new()
	var restored := Match.new()
	var started := Time.get_ticks_usec()
	var resumed: bool = await retry.restore_async(restored, catalog)
	var restore_us := Time.get_ticks_usec() - started
	check(resumed, "cancelled recovery remains retryable: " + retry.error)
	check(restored.state_hash == engine.state_hash and restored.revision == engine.revision, "async replay verifies the complete long journal")
	print("ELEMENTS RECOVERY ASYNC commands=2048 elapsed_us=%d" % restore_us)
	for _step in 4:
		check(engine.ai_step() and restored.ai_step() and engine._recovery_journal[-1].digest == restored._recovery_journal[-1].digest, "next real AI/random result matches after long recovery")
	var reference: Dictionary = manifest.chunks[0]
	var path := coordinator.profile_dir.path_join("active_sessions/iconic_elements_chunks").path_join(engine.match_id).path_join(str(reference.hash) + ".json")
	var original_bytes := FileAccess.get_file_as_bytes(path)
	var file := FileAccess.open(path, FileAccess.WRITE); file.store_string("corrupt"); file.close()
	check(not coordinator._chunks.materialize(manifest).ok, "corrupt referenced chunk fails closed")
	check(not Chunks.new(owner, coordinator.profile_dir, engine.match_id).prepare(engine).ok and FileAccess.get_file_as_string(path) == "corrupt", "retry cannot overwrite a mismatched existing chunk")
	file = FileAccess.open(path, FileAccess.WRITE); file.store_buffer(original_bytes); file.close()
	check(DirAccess.rename_absolute(path, path + ".missing") == OK, "missing-chunk fixture")
	check(not coordinator._chunks.materialize(manifest).ok, "missing referenced chunk cannot fall back to older history")
	check(DirAccess.rename_absolute(path + ".missing", path) == OK, "restore missing fixture")
	var bad := manifest.duplicate(true); bad.chunks[0].hash = "../escape"
	check(not coordinator._chunks.materialize(bad).ok, "chunk names cannot escape session directory")
	check(not Chunks.new("foreign_profile", coordinator.profile_dir, engine.match_id).materialize(manifest).ok, "chunk content is bound to initiating profile")
	check(coordinator._chunks.materialize(manifest).ok, "failed reads preserve valid recovery for later retry")
	finish()
func _switch_profile_after_frames() -> void:
	await get_tree().process_frame
	await get_tree().process_frame
	ProfileMgr.create_profile("Elements recovery interruption", "res://icons_tcg/data/test/test_player_deck.tres")
func finish() -> void:
	print("ELEMENTS RECOVERY PERFORMANCE: %d checks; %d failures" % [checks, failures])
	AudioMgr.request_quit(0 if failures == 0 else 1)
