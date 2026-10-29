extends RefCounted
## Explicitly load the mod-local native Original engine without adding a dependency to other games.
const EXTENSION_PATH := "res://mods/iconic_elements/native/bin/iconic_elements.gdextension"
const CLASS_NAME := &"IconicElementsNative"
const RULES_REVISION := Constants.BUILD_VERSION
const Metrics = preload("res://shared/util/runtime_work_metrics.gd")
var error := ""
var _native: Object

func _init() -> void:
	if not ClassDB.class_exists(CLASS_NAME):
		if not FileAccess.file_exists(EXTENSION_PATH):
			error = "Original rules engine is not built. Run python3 mods/iconic_elements/native/build_native.py, then reopen IconicElements."
			return
		var status := GDExtensionManager.load_extension(EXTENSION_PATH)
		if status not in [GDExtensionManager.LOAD_STATUS_OK, GDExtensionManager.LOAD_STATUS_ALREADY_LOADED]:
			error = "The Original rules engine could not load on this platform. Build its native extension for this platform and reopen IconicElements."
			return
	if ClassDB.class_exists(CLASS_NAME):
		_native = ClassDB.instantiate(CLASS_NAME)
	if _native == null:
		error = "The Original rules engine did not register its Godot adapter. Rebuild the native extension."
		return
	var metadata: Dictionary = request({"cmd": "metadata"})
	if not metadata.get("ok", false) or str(metadata.get("rules_revision", "")) != RULES_REVISION or int(metadata.get("presentation_version", 0)) != 12:
		_native = null
		error = "The native Elements engine is outdated. Rebuild it for this platform, then restart the game (required rules %s)." % RULES_REVISION

func is_available() -> bool:
	return _native != null

func request(command: Dictionary) -> Dictionary:
	if _native == null:
		return {"ok": false, "error": error}
	command = command.duplicate()
	command["compact"] = true
	var started := Time.get_ticks_usec()
	var encoded := JSON.stringify(command)
	Metrics.record(&"elements.encode", Time.get_ticks_usec() - started, {"bytes": encoded.length()})
	started = Time.get_ticks_usec()
	var raw: String = str(_native.request(encoded))
	Metrics.record(StringName("elements.native." + str(command.get("cmd", "unknown"))), Time.get_ticks_usec() - started)
	started = Time.get_ticks_usec()
	var parser := JSON.new()
	var result: int = parser.parse(raw)
	Metrics.record(&"elements.decode", Time.get_ticks_usec() - started, {"bytes": raw.length()})
	if result != OK or not parser.data is Dictionary:
		error = "The Original engine returned an invalid response."
		return {"ok": false, "error": error}
	var response: Dictionary = parser.data
	if not response.get("ok", false):
		error = str(response.get("error", "The Original engine rejected the request."))
	else:
		error = ""
	return response
