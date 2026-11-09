extends RefCounted
## Recovery retains both committed generations, not an unbounded replay archive.
## Only verified, owned, unreachable blobs may be reclaimed. Unknown files stay intact.
const Chunks = preload("res://mods/iconic_elements/scripts/recovery_chunk_store.gd")
const Recovery = preload("res://mods/iconic_elements/scripts/match_recovery.gd")
const MAX_ENTRIES := 4096
static var _running: Dictionary = {}
var _profile_id: String
var _profile_dir: String
var _root: String

func _init(profile_id: String, profile_dir: String) -> void:
	_profile_id = profile_id
	_profile_dir = profile_dir
	_root = profile_dir.path_join("active_sessions/iconic_elements_chunks")

func _allowed(guard: Callable) -> bool:
	return not guard.is_valid() or bool(guard.call())

func _failed(message: String) -> Dictionary:
	return {"ok": false, "error": message, "deleted": 0}

func run(store: RefCounted, guard: Callable = Callable()) -> Dictionary:
	if _running.has(_root): return _failed("Recovery cleanup is already active.")
	var binding := Chunks.new(_profile_id, _profile_dir, "cleanup")
	if not binding._binding_valid(): return _failed("Invalid recovery cleanup binding.")
	_running[_root] = true
	var result: Dictionary = await _run_owned(store, guard)
	_running.erase(_root)
	return result

func _unchanged(store: RefCounted, revision: int, signature: String, guard: Callable) -> bool:
	if not _allowed(guard): return false
	var current: Dictionary = store.read_generations()
	return int(current.error) == OK and int(current.revision) == revision and JSON.stringify(current.generations, "", true, true).sha256_text() == signature

func _run_owned(store: RefCounted, guard: Callable) -> Dictionary:
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null or not _allowed(guard): return _failed("Recovery cleanup canceled.")
	await tree.process_frame
	var snapshot: Dictionary = store.read_generations()
	if int(snapshot.error) != OK: return _failed(str(snapshot.message))
	# No committed ownership history means staged files are preserved for investigation.
	if snapshot.generations.is_empty(): return {"ok": true, "deleted": 0}
	var revision: int = int(snapshot.revision)
	var signature := JSON.stringify(snapshot.generations, "", true, true).sha256_text()
	var retained: Dictionary = {}
	for record: Dictionary in snapshot.generations:
		if record.get("profile_id") != _profile_id or record.get("game_id") != "iconic_elements": return _failed("Recovery retention belongs to another profile or game; files preserved.")
		if bool(record.retired): continue
		var chunks := Chunks.new(_profile_id, _profile_dir, str(record.session_id))
		if not chunks._manifest_valid(record.payload): return _failed("Unsupported committed recovery payload; chunks preserved.")
		var references: Array = [{"reference": record.payload.base, "kind": "base"}]
		for reference: Dictionary in record.payload.chunks:
			references.append({"reference": reference, "kind": "commands"})
		for item: Dictionary in references:
			var path: String = chunks._directory().path_join(str(item.reference.hash) + ".json")
			if retained.has(path): continue
			if _linked_path(path): return _failed("Linked recovery path; chunks preserved.")
			var loaded: Dictionary = chunks._read_blob(item.reference, item.kind)
			if not bool(loaded.get("ok", false)): return _failed("Unreadable referenced recovery chunk; files preserved.")
			if item.kind == "base":
				if not chunks._base_valid(loaded.data):
					return _failed("Unsupported referenced recovery base; files preserved.")
			elif not chunks._commands_valid(loaded.data, Chunks.CHUNK_SIZE): return _failed("Invalid referenced recovery commands; files preserved.")
			retained[path] = true
			await tree.process_frame
			if not _allowed(guard): return _failed("Recovery cleanup canceled.")
	if _linked_path(_root): return _failed("Linked recovery directory; files preserved.")
	var directory := DirAccess.open(_root)
	if directory == null: return {"ok": true, "deleted": 0}
	var candidates: Array[String] = []
	var session_directories: Array[String] = []
	var scanned := 0
	directory.list_dir_begin()
	var session_name := directory.get_next()
	while not session_name.is_empty():
		scanned += 1
		if scanned > MAX_ENTRIES: return _failed("Recovery cleanup entry budget exceeded; files preserved.")
		var chunks := Chunks.new(_profile_id, _profile_dir, session_name)
		if directory.is_link(session_name): return _failed("Linked recovery session; files preserved.")
		if directory.current_is_dir() and chunks._binding_valid():
			session_directories.append(_root.path_join(session_name))
			var child := DirAccess.open(_root.path_join(session_name))
			if child == null: return _failed("Unreadable recovery session directory; files preserved.")
			child.list_dir_begin()
			var name := child.get_next()
			while not name.is_empty():
				scanned += 1
				if scanned > MAX_ENTRIES: return _failed("Recovery cleanup entry budget exceeded; files preserved.")
				var path := _root.path_join(session_name).path_join(name)
				if child.is_link(name): return _failed("Linked recovery blob; files preserved.")
				if not child.current_is_dir() and name.ends_with(".json") and chunks._hash_valid(name.trim_suffix(".json")) and not retained.has(path):
					if not _owned_blob(chunks, path): return _failed("Unrecognized recovery blob; files preserved.")
					candidates.append(path)
				await tree.process_frame
				if not _allowed(guard): return _failed("Recovery cleanup canceled.")
				name = child.get_next()
			child.list_dir_end()
		session_name = directory.get_next()
	directory.list_dir_end()
	# No suspension between the last generation check and each individual unlink.
	var deleted := 0
	for path: String in candidates:
		if not _unchanged(store, revision, signature, guard) or _linked_path(path):
			return {"ok": false, "error": "Recovery changed during cleanup; remaining files preserved.", "deleted": deleted}
		var chunks := Chunks.new(_profile_id, _profile_dir, path.get_base_dir().get_file())
		if not _owned_blob(chunks, path): return {"ok": false, "error": "Recovery blob changed during cleanup; remaining files preserved.", "deleted": deleted}
		if DirAccess.remove_absolute(path) != OK: return {"ok": false, "error": "Recovery blob could not be reclaimed.", "deleted": deleted}
		deleted += 1
		await tree.process_frame
	for path: String in session_directories:
		if not _unchanged(store, revision, signature, guard) or _linked_path(path):
			return {"ok": false, "error": "Recovery changed during cleanup; remaining directories preserved.", "deleted": deleted}
		var empty := DirAccess.open(path)
		if empty != null:
			empty.list_dir_begin()
			var entry := empty.get_next()
			empty.list_dir_end()
			if entry.is_empty(): DirAccess.remove_absolute(path)
		await tree.process_frame
	return {"ok": true, "deleted": deleted}

func _owned_blob(chunks: RefCounted, path: String) -> bool:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null or file.get_length() > Chunks.MAX_BYTES: return false
	var size := file.get_length()
	var parser := JSON.new()
	if parser.parse(file.get_as_text()) != OK: return false
	var raw: Variant = parser.data
	if not raw is Dictionary or raw.get("kind") not in ["base", "commands"]: return false
	var loaded: Dictionary = chunks._read_blob({"hash": path.get_file().trim_suffix(".json"), "bytes": size}, str(raw.kind))
	if not bool(loaded.get("ok", false)): return false
	if raw.kind == "commands": return chunks._commands_valid(loaded.data, Chunks.CHUNK_SIZE)
	return chunks._base_valid(loaded.data)

func _linked_path(path: String) -> bool:
	# Refuse links at every component beneath user://, including profile ancestors.
	var current := "user://"
	for part: String in path.trim_prefix("user://").split("/", false):
		var parent := DirAccess.open(current)
		if parent == null: return false
		if parent.is_link(part): return true
		current = current.path_join(part)
	return false
