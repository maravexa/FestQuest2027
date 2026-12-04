extends Node

const Codec = preload("res://ff27/scripts/roads/road_graph_document.gd")
const Store = preload("res://ff27/scripts/roads/road_graph_document_store.gd")
const Presets = preload("res://ff27/scripts/roads/road_graph_presets.gd")
const MAP := "fq_road_contract"
const REFERENCE := "road-import-v1"
const STARTER := "res://shared/data/decks/s25_starter_decks/imperial_legion.tres"

var _passed := 0
var _failures := 0


class DisposableStore extends Store:
	func _init(map: String, base: String, profile := "") -> void:
		super(map, base, profile)

	## Do not write to the developer's repository from a verification scene.
	func _core_path() -> String:
		return "user://road_contract_core/" + _map_id + SUFFIX


func _ready() -> void:
	var root := OS.get_environment("FQ_CONTRACT_USER_ROOT")
	if root.is_empty() or not OS.get_user_data_dir().begins_with(root + "/"):
		push_error("A disposable FQ_CONTRACT_USER_ROOT is required.")
		get_tree().quit(2)
		return
	_run.call_deferred()


func _run() -> void:
	var base := REFERENCE.sha256_text()
	var graph := _graph(MAP)
	var production := Store.new(MAP, base)
	var store := DisposableStore.new(MAP, base)
	_check(production._core_path() == "res://ff27/data/roads/fq_road_contract.road_graph.json",
		"Production Core graph resolves to one stable map-specific source path")
	var empty := store.load_core()
	_check(empty.ok and not empty.found and empty.revision.is_empty(), "Uninitialized map leaves shipped import untouched")
	DevTools.set_dev_tools_enabled(false)
	_check(store.save_core(graph, "").error == ERR_UNAUTHORIZED and not FileAccess.file_exists(store._core_path()),
		"Without DEV TOOLS, Core path is not created")
	DevTools.set_dev_tools_enabled(true)
	_check(OS.has_feature("editor"), "Core save is exercised from the actual Godot editor binary")
	var first := store.save_core(graph, "")
	if not _check(first.ok and first.changed, "Valid graph saves through staged, editor-gated Core-write path"):
		_finish()
		return
	var first_bytes := FileAccess.get_file_as_bytes(store._core_path())
	var reopen := DisposableStore.new(MAP, base)
	_check(reopen.load_core().revision == first.revision and reopen.load_core().baked == first.baked,
		"An independent store reopens and bakes the saved graph identically")
	_check(store.save_core(graph, "").error == ERR_BUSY and FileAccess.get_file_as_bytes(store._core_path()) == first_bytes,
		"A stale editor cannot replace an existing revision")
	var bad := graph.duplicate(true)
	bad.nodes.east.position = [0.0, 0.0, 0.0]
	_check(store.save_core(bad, first.revision).error == ERR_INVALID_DATA
		and FileAccess.get_file_as_bytes(store._core_path()) == first_bytes and reopen.load_core().baked == first.baked,
		"Invalid baked geometry leaves the previous-good file and collision graph intact")
	var edited := graph.duplicate(true)
	edited.profiles.painted_pavement.lane_width_m = 3.55
	edited.profiles.painted_pavement.markings = "lane_and_edge_lines"
	var final := store.save_core(edited, first.revision)
	if not _check(final.ok and final.changed and final.revision != first.revision, "Visible lane-profile edit records a new revision"):
		_finish()
		return
	var reopened := reopen.load_core()
	_check(reopened.ok and reopened.graph.profiles.painted_pavement.lane_width_m == 3.55
		and reopened.baked.profiles.painted_pavement.mark_kinds.size() == 3
		and reopened.revision == final.revision,
		"Reopening restores edited widths and paint, with the transformed bake")
	_check(store.save_core(edited, final.revision).get("changed", true) == false, "Identical saves do not replace the file")
	var swapped := DisposableStore.new(MAP, "next-road-import".sha256_text())
	_check(swapped.load_core().error == ERR_INVALID_DATA
		and swapped.save_core(edited, "").error == ERR_INVALID_DATA
		and reopen.load_core().revision == final.revision,
		"New import hash reports conflict instead of silently relocating previous edits")
	var other := DisposableStore.new("fq_unrelated", base)
	_check(other.load_core().ok and not other.load_core().found and other.save_core(edited, "").error == ERR_INVALID_DATA,
		"Another map cannot read or write this map's graph")
	var invalid := Store.new("../bad", base)
	_check(invalid.load_core().error == ERR_INVALID_PARAMETER, "Map identity cannot escape the document root")
	var unsupported := edited.duplicate(true)
	unsupported.profiles.painted_pavement.future = Vector3.ONE
	_check(not Codec.encode(MAP, base, unsupported).ok, "Codec refuses unknown fields and non-JSON editor objects")
	var orphan := store._core_path() + ".interrupted.tmp"
	_check(_write_file(orphan, "truncated temporary payload".to_utf8_buffer()) and store.load_core().revision == final.revision,
		"Unfinished staging bytes never become a playable document")

	ProfileMgr.create_profile("Disposable Road Author", STARTER)
	DevTools.set_dev_tools_enabled(true)
	var active_path: String = ProfileMgr.get_profile_dir()
	var draft_store := DisposableStore.new(MAP, base, active_path)
	var draft := edited.duplicate(true)
	draft.profiles.painted_pavement.lane_width_m = 4.2
	var draft_save := draft_store.save_draft(draft, "")
	_check(draft_save.ok and draft_store.load_draft().revision == draft_save.revision
		and draft_store._draft_path().begins_with(active_path + "overworld/roads/")
		and draft_store.load_core().revision == final.revision,
		"Active dev profile can write a separate local draft without shadowing Core")
	DevTools.set_dev_tools_enabled(false)
	_check(draft_store.load_core().revision == final.revision and draft_store.load_draft().error == ERR_UNAUTHORIZED
		and draft_store.save_draft(draft, draft_save.revision).error == ERR_UNAUTHORIZED,
		"Normal play reads verified Core without developer access or local draft overlay")
	DevTools.set_dev_tools_enabled(true)
	var different_profile := DisposableStore.new(MAP, base, "user://profiles/other")
	_check(different_profile.load_draft().error == ERR_UNAUTHORIZED
		and different_profile.save_draft(draft, "").error == ERR_UNAUTHORIZED,
		"DEV TOOLS cannot select a different profile's draft path")
	var tampered: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(store._core_path()))
	tampered.graph.profiles.painted_pavement.lane_width_m = 5.65
	var tampered_bytes := JSON.stringify(tampered).to_utf8_buffer()
	_check(_write_file(store._core_path(), tampered_bytes) and store.load_core().error == ERR_FILE_CORRUPT
		and not store.save_core(edited, final.revision).ok and FileAccess.get_file_as_bytes(store._core_path()) == tampered_bytes,
		"On-disk checksum conflict is reported and never silently overwritten")
	_finish()


func _graph(map_id: String) -> Dictionary:
	return {
		"format": 1, "map_id": map_id,
		"nodes": {
			"west": {"position": [-22, 0, 0], "grade": 0},
			"center": {"position": [0, 0, 0], "grade": 0},
			"east": {"position": [22, 0, 0], "grade": 0},
			"north": {"position": [0, 0, -22], "grade": 0}
		},
		"profiles": {"painted_pavement": Presets.profiles().painted_pavement},
		"segments": {
			"west": {"from": "west", "to": "center", "profile": "painted_pavement"},
			"east": {"from": "center", "to": "east", "profile": "painted_pavement"},
			"north": {"from": "center", "to": "north", "profile": "painted_pavement"}
		}
	}


func _write_file(path: String, bytes: PackedByteArray) -> bool:
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return false
	file.store_buffer(bytes)
	file.close()
	return FileAccess.get_file_as_bytes(path) == bytes


func _check(condition: bool, label: String) -> bool:
	if condition:
		_passed += 1
		print("FQ_ROAD_DOC PASS ", label)
	else:
		_failures += 1
		push_error("FQ_ROAD_DOC FAIL " + label)
	return condition


func _finish() -> void:
	print("FQ_ROAD_DOC SUMMARY %d passed, %d failed" % [_passed, _failures])
	get_tree().quit(int(_failures > 0))
