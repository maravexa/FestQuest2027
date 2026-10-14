## One TD attempt's launch provenance and retryable terminal settlement.
class_name TDRunSession
extends RefCounted

var _run: Dictionary = {}
var _terminal: Dictionary = {}
var _saved_result: Dictionary = {}

func begin(level_id: StringName, mode: String = "quickplay", developer: bool = false, modded: bool = false, opponent_id: StringName = &"") -> void:
	var root: Node = Engine.get_main_loop().root
	var profile: Node = root.get_node("ProfileMgr")
	_run = {"run_id": Crypto.new().generate_random_bytes(16).hex_encode(),
		"profile_id": profile.get_profile_id() if profile.has_profile() else "",
		"level_id": str(level_id), "opponent_id": str(opponent_id), "mode": mode, "developer": developer,
		"modded": modded or has_td_mods() or not TDLevelLibrary.mod_id_for(level_id).is_empty()}
	_terminal.clear()
	_saved_result.clear()
	var mods: Node = root.get_node_or_null("ModLoader")
	if mods != null and not mods.mod_enabled_changed.is_connected(_on_mod_changed):
		mods.mod_enabled_changed.connect(_on_mod_changed)


static func has_td_mods() -> bool:
	var loader: Node = Engine.get_main_loop().root.get_node_or_null("ModLoader")
	if loader == null:
		return false
	for entry: Dictionary in loader.get_loaded_mods():
		if bool(entry.get("builtin", false)): continue
		var games: Array = entry.get("games", [])
		if not games.is_empty() and "icons_td" not in games: continue
		# Imported cards are MOD-season and cannot replace shipped IDs. Unused maps
		# do not affect this run; begin() checks the selected map's provenance separately.
		if bool(entry.get("enabled", false)) and FileAccess.file_exists(str(entry.get("path", "")).path_join("hook.gd")):
			return true
	return false

func _on_mod_changed(_mod_id: StringName, enabled: bool) -> void:
	if _terminal.is_empty() and enabled and _owner_active() and has_td_mods():
		_run["modded"] = true

func _owner_active() -> bool:
	var profile: Node = Engine.get_main_loop().root.get_node("ProfileMgr")
	return profile.has_profile() and profile.get_profile_id() == str(_run.get("profile_id", ""))

func get_provenance() -> Dictionary:
	return _run.duplicate(true)

func mark_modded() -> void:
	if _terminal.is_empty(): _run["modded"] = true

func mark_developer() -> void:
	if _terminal.is_empty():
		_run["developer"] = true

func settle(won: bool, stars: int, summary: Dictionary) -> Dictionary:
	if not _saved_result.is_empty():
		var duplicate := _saved_result.duplicate()
		duplicate["duplicate"] = true
		return duplicate
	var root: Node = Engine.get_main_loop().root
	if _terminal.is_empty():
		if _owner_active() and has_td_mods():
			_run["modded"] = true
		_terminal = {"won": won, "stars": stars, "summary": summary.duplicate(true),
			"run": _run.duplicate(true)}
	var result: Dictionary = root.get_node("IconsTDSaveManager").settle_run(
		_terminal["run"], bool(_terminal["won"]), int(_terminal["stars"]), _terminal["summary"])
	if bool(result["saved"]):
		_saved_result = result.duplicate()
		if not bool(result.get("duplicate", false)):
			# Runtime Special identities use StringName; the public observer accepts plain JSON data.
			var metrics: Dictionary = JSON.parse_string(JSON.stringify(_terminal["summary"]))
			ModRegistry.observe(&"mini_game_result", {"api_version": 1, "game_id": "icons_td",
				"profile_id": _run.get("profile_id", ""), "run_id": _run.get("run_id", ""),
				"outcome": "victory" if bool(_terminal["won"]) else "defeat",
				"qualified": bool(result.get("qualified", false)), "metrics": metrics})
	return result

func retry() -> TDRunSession:
	var next := TDRunSession.new()
	next.begin(StringName(str(_run.get("level_id", ""))), str(_run.get("mode", "quickplay")),
		bool(_run.get("developer", true)), bool(_run.get("modded", true)), StringName(str(_run.get("opponent_id", ""))))
	# Retrying cannot silently transfer an attempt into another profile.
	next._run["profile_id"] = str(_run.get("profile_id", ""))
	return next

func record_wave(wave: int) -> void:
	if not _terminal.is_empty() or not _owner_active(): return
	if has_td_mods(): _run["modded"] = true
	Engine.get_main_loop().root.get_node("IconsTDSaveManager").record_endless_milestone(_run, wave)


func record_tower_level(level: int) -> void:
	if not _terminal.is_empty() or not _owner_active(): return
	if has_td_mods(): _run["modded"] = true
	Engine.get_main_loop().root.get_node("IconsTDSaveManager").record_tower_level(_run, level)
