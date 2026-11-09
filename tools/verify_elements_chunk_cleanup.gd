extends Node
const Store = preload("res://shared/persistence/active_session_store.gd")
const Chunks = preload("res://mods/iconic_elements/scripts/recovery_chunk_store.gd")
const Coordinator = preload("res://mods/iconic_elements/scripts/recovery_coordinator.gd")
const Cleanup = preload("res://mods/iconic_elements/scripts/recovery_chunk_cleanup.gd")
const Recovery = preload("res://mods/iconic_elements/scripts/match_recovery.gd")
const Guard = preload("res://mods/iconic_elements/tests/test_profile_guard.gd")
class FixtureEngine extends RefCounted:
	var match_id := "automatic_cleanup"
	func export_recovery_header(include_base: bool = true) -> Dictionary:
		var header := {"ok": true, "command_count": 0, "match_id": match_id,
			"state": {"level_id": 1, "timer_seconds": -1, "timer_duration": 0, "players": [], "sandbox_used": false}}
		if include_base: header["base"] = {"version": Recovery.VERSION, "match_id": match_id, "identity": {}, "setup": {}, "initial_digest": "a".repeat(64)}
		return header
	func export_recovery_commands(_first: int, _count: int) -> Dictionary:
		return {"ok": true, "commands": []}
var checks := 0
var failures := 0
func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(label)
func _ready() -> void:
	if not Guard.require_isolated("Elements chunk cleanup"):
		AudioMgr.request_quit(2); return
	run.call_deferred()
func blob_path(chunks: RefCounted, reference: Dictionary) -> String:
	return chunks._directory().path_join(str(reference.hash) + ".json")
func commands(label: String) -> Array:
	var entries: Array = []
	for index in 32: entries.append({"command": {"cmd": "fixture", "label": label, "index": index}, "digest": "a".repeat(64)})
	return entries
func manifest(chunks: RefCounted, references: Array = []) -> Dictionary:
	var base: Dictionary = chunks._write_blob("base", {"version": Recovery.VERSION, "match_id": chunks._session_id, "identity": {}, "setup": {}, "initial_digest": "a".repeat(64)})
	return {"format": Chunks.FORMAT, "version": Chunks.VERSION, "base": base.reference, "chunks": references, "tail": [], "command_count": references.size() * 32,
		"state": {"level_id": 1, "timer_seconds": -1, "timer_duration": 0, "players": [], "sandbox_used": false}, "last_digest": "a".repeat(64)}
func put(path: String, bytes: PackedByteArray) -> void:
	var file := FileAccess.open(path, FileAccess.WRITE); file.store_buffer(bytes); file.close()
func run() -> void:
	ProfileMgr.create_profile("Elements chunk retention", "res://icons_tcg/data/test/test_player_deck.tres")
	var profile := str(ProfileMgr.get_profile_id())
	var directory := str(ProfileMgr.get_profile_dir())
	var store := Store.new(profile, directory, "iconic_elements")
	var chunks := Chunks.new(profile, directory, "first_session")
	var retained: Dictionary = chunks._write_blob("commands", commands("retained"))
	var old := manifest(chunks, [retained.reference])
	check(int(store.commit("first_session", old, {}, 0).error) == OK, "older manifest committed")
	var current := manifest(chunks)
	check(int(store.commit("first_session", current, {}, 1).error) == OK, "newer manifest excludes older-only chunk")
	var orphan: Dictionary = chunks._write_blob("commands", commands("orphan"))
	var cleaner := Cleanup.new(profile, directory)
	var cleaned: Dictionary = await cleaner.run(store)
	check(cleaned.ok and int(cleaned.deleted) == 1, "only unreachable owned blob reclaimed")
	check(FileAccess.file_exists(blob_path(chunks, retained.reference)), "older committed generation still retains its unique chunk")
	check(FileAccess.file_exists(blob_path(chunks, current.base)), "shared base stays retained")
	check(not FileAccess.file_exists(blob_path(chunks, orphan.reference)), "uncommitted orphan removed")
	orphan = chunks._write_blob("commands", commands("retry_orphan"))
	var slot := directory.path_join("active_sessions/iconic_elements.0.json")
	var saved := FileAccess.get_file_as_bytes(slot)
	put(slot, "broken".to_utf8_buffer())
	cleaned = await cleaner.run(store)
	check(not cleaned.ok and FileAccess.file_exists(blob_path(chunks, orphan.reference)), "corrupt committed generation prevents all cleanup")
	put(slot, saved)
	var referenced_path := blob_path(chunks, retained.reference)
	var original := FileAccess.get_file_as_bytes(referenced_path)
	put(referenced_path, "broken".to_utf8_buffer())
	cleaned = await cleaner.run(store)
	check(not cleaned.ok and FileAccess.file_exists(blob_path(chunks, orphan.reference)), "unreadable older referenced chunk prevents all cleanup")
	put(referenced_path, original)
	var unsupported := current.duplicate(true); unsupported.version = 99
	check(int(store.commit("first_session", unsupported, {}, 2).error) == OK, "unknown manifest fixture commits")
	cleaned = await cleaner.run(store)
	check(not cleaned.ok and FileAccess.file_exists(blob_path(chunks, orphan.reference)), "unknown committed manifest version preserves all chunks")
	check(int(store.commit("first_session", old, {}, 3).error) == OK and int(store.commit("first_session", current, {}, 4).error) == OK, "replace unsupported fixture in both generations")
	var foreign := Chunks.new("foreign_profile", directory, "first_session")
	var foreign_blob: Dictionary = foreign._write_blob("commands", commands("foreign"))
	cleaned = await cleaner.run(store)
	check(not cleaned.ok and FileAccess.file_exists(blob_path(chunks, foreign_blob.reference)) and FileAccess.file_exists(blob_path(chunks, orphan.reference)), "foreign profile document is never deleted")
	DirAccess.remove_absolute(blob_path(chunks, foreign_blob.reference))
	var invalid_path := chunks._directory().path_join("f".repeat(64) + ".json")
	put(invalid_path, "{invalid JSON".to_utf8_buffer())
	cleaned = await cleaner.run(store)
	check(not cleaned.ok and FileAccess.file_exists(invalid_path) and FileAccess.file_exists(blob_path(chunks, orphan.reference)), "malformed recognized orphan fails quietly and preserves every file")
	DirAccess.remove_absolute(invalid_path)
	var wrong_store := Store.new(profile, directory, "other_game")
	check(int(wrong_store.commit("first_session", current, {}, 0).error) == OK, "other game retention fixture")
	cleaned = await cleaner.run(wrong_store)
	check(not cleaned.ok and FileAccess.file_exists(blob_path(chunks, orphan.reference)), "cleanup refuses retention roots belonging to another game")
	var canceled := {"calls": 0}
	cleaned = await cleaner.run(store, func() -> bool:
		canceled.calls += 1
		return canceled.calls < 3)
	check(not cleaned.ok and FileAccess.file_exists(blob_path(chunks, orphan.reference)), "cancellation preserves pending orphan")
	var changed := {"done": false}
	cleaned = await cleaner.run(store, func() -> bool:
		if not changed.done:
			changed.done = true
			return true
		if changed.get("committed", false) == false:
			changed["committed"] = true
			store.commit("first_session", current, {"changed": true}, 5)
		return true)
	check(not cleaned.ok and FileAccess.file_exists(blob_path(chunks, orphan.reference)), "generation change during yielded work aborts before deletion")
	var second := Chunks.new(profile, directory, "second_session")
	check(int(store.retire("first_session", 6).error) == OK, "retire old session")
	cleaned = await cleaner.run(store)
	check(cleaned.ok and FileAccess.file_exists(blob_path(chunks, current.base)), "tombstone keeps prior live generation base")
	var next := manifest(second)
	check(int(store.commit("second_session", next, {}, 7).error) == OK, "new session replaces older live generation")
	cleaned = await cleaner.run(store)
	check(cleaned.ok and not FileAccess.file_exists(blob_path(chunks, current.base)), "old session reclaimed only when absent from both generations")
	check(FileAccess.file_exists(blob_path(second, next.base)), "new session protected")
	var unrelated := directory.path_join("active_sessions/other_game.json")
	put(unrelated, "other game".to_utf8_buffer())
	var unmanaged := second._directory().path_join("notes.txt")
	put(unmanaged, "keep me".to_utf8_buffer())
	cleaned = await cleaner.run(store)
	check(cleaned.ok and FileAccess.get_file_as_string(unrelated) == "other game" and FileAccess.get_file_as_string(unmanaged) == "keep me", "other game paths and unrecognized files remain intact")
	var target_dir := directory.path_join("outside_chunks")
	DirAccess.make_dir_recursive_absolute(target_dir)
	var link_path := second._directory().path_join("linked")
	var link_result := DirAccess.open("user://").create_link(ProjectSettings.globalize_path(target_dir), ProjectSettings.globalize_path(link_path))
	check(link_result == OK, "symlink fixture created")
	if link_result == OK:
		cleaned = await cleaner.run(store)
		check(not cleaned.ok and DirAccess.dir_exists_absolute(target_dir), "linked paths stop cleanup without traversing or deleting target")
		DirAccess.remove_absolute(link_path)
	var references: Array = []
	for index in 3: references.append(second._write_blob("commands", commands("async_" + str(index))).reference)
	var expanded := manifest(second, references)
	check(int(store.commit("second_session", expanded, {}, 8).error) == OK, "multi-chunk materialization fixture commits")
	var sync: Dictionary = second.materialize(expanded)
	var async_result: Dictionary = await second.materialize_async(expanded)
	check(sync.ok and async_result.ok and Recovery.digest(sync.payload) == Recovery.digest(async_result.payload), "cooperative assembly preserves portable payload exactly")
	var total_read: int = second.last_read_bytes
	var remaining := {"calls": 0}
	var assembled: Dictionary = await second.materialize_async(expanded, func() -> bool:
		remaining.calls += 1
		return remaining.calls < 4)
	check(not assembled.ok and second.last_read_bytes > 0 and second.last_read_bytes < total_read, "cancellation during chunk reads returns no partial payload")
	var profile_orphan: Dictionary = second._write_blob("commands", commands("profile_switch"))
	var profile_calls := {"calls": 0}
	cleaned = await cleaner.run(store, func() -> bool:
		profile_calls.calls += 1
		if profile_calls.calls == 3:
			ProfileMgr.create_profile("Cleanup changed profile", "res://icons_tcg/data/test/test_player_deck.tres")
		return str(ProfileMgr.get_profile_id()) == profile)
	check(not cleaned.ok and FileAccess.file_exists(blob_path(second, profile_orphan.reference)), "profile switch while cleanup yields preserves old profile files")
	# A real coordinator schedules maintenance after committing, never during the save.
	var coordinator := Coordinator.new()
	var engine := FixtureEngine.new()
	check(coordinator.begin(engine, {}), "coordinator commits fixture and schedules maintenance")
	var automatic := Chunks.new(coordinator.profile_id, coordinator.profile_dir, engine.match_id)
	var automatic_orphan: Dictionary = automatic._write_blob("commands", commands("automatic_orphan"))
	check(FileAccess.file_exists(blob_path(automatic, automatic_orphan.reference)), "save acknowledgment precedes deferred cleanup")
	for _frame in 120:
		if not coordinator._cleanup_pending: break
		await get_tree().process_frame
	check(bool(coordinator.cleanup_result.get("ok", false)) and not FileAccess.file_exists(blob_path(automatic, automatic_orphan.reference)), "deferred coordinator lifecycle actually reclaims orphan")
	check(FileAccess.file_exists(blob_path(automatic, coordinator.session.payload.base)), "automatic cleanup retains committed live base")
	print("ELEMENTS CHUNK CLEANUP: %d checks; %d failures" % [checks, failures])
	AudioMgr.request_quit(0 if failures == 0 else 1)
