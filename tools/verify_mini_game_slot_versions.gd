extends Node
const Orchestrator = preload("res://core/save_orchestrator.gd")
var failures: int = 0

class SlotPlugin extends IMiniGame:
	var loaded: Dictionary = {}
	func get_game_id() -> StringName: return &"version_fixture"
	func get_save_version() -> int: return 2
	func load_save(data: Dictionary) -> void: loaded = data.duplicate(true)
	func extract_save() -> Dictionary: return loaded.duplicate(true)
	func migrate_save(data: Dictionary, version: int) -> Dictionary:
		var migrated := data.duplicate(true)
		migrated["migrated_from"] = version
		return migrated

class Loader extends Node:
	var plugin: IMiniGame
	func get_all_game_ids() -> Array[StringName]: return [plugin.get_game_id()]
	func get_plugin(id: StringName) -> IMiniGame: return plugin if id == plugin.get_game_id() else null

class Owner extends Orchestrator:
	var loader: Node
	func _get_loader() -> Node: return loader

func _check(ok: bool, label: String) -> void:
	print(("PASS " if ok else "FAIL ") + label)
	if not ok: failures += 1

func _ready() -> void:
	var plugin := SlotPlugin.new()
	var loader := Loader.new()
	loader.plugin = plugin
	var owner := Owner.new()
	owner.loader = loader
	add_child(plugin)
	add_child(loader)
	add_child(owner)
	var future: Dictionary = {"version": 3, "data": {"future_schema": ["unrecognized", {"preserve": true}]}, "opaque": "keep"}
	var absent: Dictionary = {"version": 17, "data": {"disabled_mod": "keep"}}
	owner.restore_all({"version_fixture": future, "missing_fixture": absent})
	_check(plugin.loaded.is_empty(), "future version never reaches owner")
	var extracted: Dictionary = owner.extract_all()
	_check(extracted.version_fixture == future and extracted.missing_fixture == absent, "future and unregistered envelopes survive extraction verbatim")
	owner.restore_all({"version_fixture": {"version": 1, "data": {"old": true}}})
	_check(plugin.loaded.old and plugin.loaded.migrated_from == 1, "older supported version invokes plugin migration")
	_check(owner.extract_all().version_fixture.version == 2, "accepted migration writes current envelope version")
	owner.restore_all({"version_fixture": {"data": {"unversioned": true}}})
	_check(plugin.loaded.unversioned and plugin.loaded.migrated_from == 0, "historic unversioned payload routes as version zero")
	for malformed: Variant in [17, {"version": "2", "data": {}}, {"version": 2.5, "data": {}}, {"version": 2, "data": []}]:
		var before: Dictionary = plugin.loaded.duplicate(true)
		owner.restore_all({"version_fixture": malformed})
		_check(plugin.loaded == before and owner.extract_all().version_fixture == malformed, "malformed envelope preserved without application")
	var compatibility := IMiniGame.new()
	_check(compatibility.load_save_versioned({}, 0) and not compatibility.load_save_versioned({}, 1), "default legacy interface accepts supported current shape and rejects future")
	compatibility.free()
	print("MINI GAME SLOT VERSIONS: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	AudioMgr.request_quit(0 if failures == 0 else 1)
