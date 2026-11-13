extends Node
## Fresh processes verify real profile/store recovery; authoritative world parity has its own fixture.
const Session = preload("res://empire_icon/scripts/persistence/ei_session_coordinator.gd")
const Codec = preload("res://empire_icon/scripts/persistence/ei_world_codec.gd")
const Fixture = preload("res://tools/verify_empire_session.gd")
const MANIFEST := "user://empire_session_restart_fixture.json"
const STARTER := "res://shared/data/decks/s25_starter_decks/imperial_legion.tres"
var failures := 0
var stage := ""

func _ready() -> void:
	var isolated := OS.get_environment("TCG_CONTRACT_USER_ROOT")
	if isolated.is_empty() or not OS.get_user_data_dir().begins_with(isolated + "/"):
		get_tree().quit(2)
		return
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--ei-session-restart="): stage = arg.trim_prefix("--ei-session-restart=")
	_run.call_deferred()

func _check(ok: bool, label: String) -> void:
	print(("PASS " if ok else "FAIL ") + label)
	if not ok: failures += 1

func _config() -> Dictionary:
	return {"map_id": "ei_island_verdant", "player_faction": Constants.GuildFaction.IMPERIAL_LEGION,
		"enemy_factions": [Constants.GuildFaction.SHADOW_LEGION], "ai_personalities": [0], "hero_deck": []}

func _state() -> Dictionary:
	return {"tick": 101, "nested": {"owned": [1, 2]}, "content": EIWorld.recovery_content_signature(),
		"map": Codec._pack({"id": "ei_island_verdant"}), "player": Constants.GuildFaction.IMPERIAL_LEGION,
		"enemies": [Constants.GuildFaction.SHADOW_LEGION], "factions": [{"fields": {"faction": Constants.GuildFaction.IMPERIAL_LEGION, "is_player": true}, "deck": []}],
		"ai": [{"faction": Constants.GuildFaction.SHADOW_LEGION, "fields": {"personality": 0}}], "over": false, "outcome": -1}

func _write(data: Dictionary) -> void:
	var file := FileAccess.open(MANIFEST, FileAccess.WRITE)
	file.store_string(JSON.stringify(data))
	file.close()

func _run() -> void:
	ModLoader.set_mod_enabled("example_ei", false)
	ModLoader.set_mod_enabled("example_td", false)
	if stage == "seed":
		ProfileMgr.create_profile("Empire session restart", STARTER)
		_check(EmpireIconSaveManager.set_hero_deck([]), "seed persists explicit empty roster")
		var world := Fixture.FixtureWorld.new()
		world.state = _state()
		world.tick_index = 101
		add_child(world)
		var receipt: Dictionary = EmpireIconSaveManager.begin_run(&"ei_island_verdant")
		var session := Session.new()
		_check(session.attach(world, _config(), receipt) and session.checkpoint(), "seed stores a discoverable live checkpoint")
		_write({"owner": str(ProfileMgr.get_profile_id()), "receipt": receipt, "revision": session.revision})
		session.close()
		world.queue_free()
	elif stage in ["terminal", "settle", "verify"]:
		var manifest: Variant = JSON.parse_string(FileAccess.get_file_as_string(MANIFEST))
		if not manifest is Dictionary:
			_check(false, "prior process manifest exists")
			_finish()
			return
		_check(str(ProfileMgr.get_profile_id()) == manifest.owner and EmpireIconSaveManager._runs.is_empty(), "fresh process restores owner without transient runs")
		var loaded: Dictionary = Session.read_current()
		var valid: Dictionary = Session.validate_loaded(loaded)
		_check(valid.ok, "fresh process discovers validated retained session")
		if not valid.ok:
			_finish()
			return
		var world := Fixture.FixtureWorld.new()
		world.state = loaded.session.payload.duplicate(true)
		world.tick_index = int(world.state.tick)
		add_child(world)
		var session := Session.new()
		_check(session.attach(world, _config(), manifest.receipt, loaded), "fresh coordinator binds exact retained generation")
		if stage == "terminal":
			_check(world.tick_index == 101 and EmpireIconSaveManager.get_wins() == 0, "live checkpoint survives a process boundary without settlement")
			_check(EmpireIconSaveManager.adopt_session_receipt(loaded.session.context.receipt).ok, "restored candidate adopts full receipt")
			world.tick_index += 47
			world.state.over = true
			world.state.outcome = 1
			_check(session.prepare_terminal(true), "terminal process freezes victory before progression")
			_check(EmpireIconSaveManager.get_wins() == 0 and Session.read_current().session.context.terminal.won, "interruption before settlement preserves pending outcome")
		elif stage == "settle":
			_check(world.tick_index == 148 and loaded.session.context.terminal.won and EmpireIconSaveManager.get_wins() == 0, "new process resumes frozen terminal with no prior award")
			var blocker: String = ProfileMgr.get_profile_dir().path_join("active_sessions/empire_icon.%d.json.tmp" % ((session.revision + 1) % 2))
			DirAccess.make_dir_recursive_absolute(blocker)
			var result: Dictionary = session.settle_terminal()
			_check(not result.saved and EmpireIconSaveManager.get_wins() == 1 and Session.read_current().found, "interrupted retirement retains world after durable once-only award")
			DirAccess.remove_absolute(blocker)
		else:
			_check(EmpireIconSaveManager.get_wins() == 1 and EmpireIconSaveManager.get_hero_deck().is_empty(), "another process retains progression and empty roster")
			var result: Dictionary = session.settle_terminal()
			_check(result.saved and result.duplicate and EmpireIconSaveManager.get_wins() == 1 and not Session.read_current().found, "restart retries committed receipt then retires without a duplicate win")
			ProfileMgr.create_profile("Empire session later profile", STARTER)
			_check(not Session.read_current().found and EmpireIconSaveManager.get_wins() == 0 and not EmpireIconSaveManager.adopt_session_receipt(manifest.receipt).ok and not session.checkpoint(), "later profile cannot inherit or write the retained attempt")
			ProfileMgr.switch_profile(str(manifest.owner))
			_check(EmpireIconSaveManager.get_wins() == 1 and not Session.read_current().found, "returning owner retains once-only progression and retired recovery")
		session.close()
		world.queue_free()
	else:
		_check(false, "explicit supported restart stage required")
	_finish()

func _finish() -> void:
	print("EMPIRE SESSION RESTART: %s [%s] (%d failures)" % ["PASS" if failures == 0 else "FAIL", stage, failures])
	AudioMgr.request_quit(0 if failures == 0 else 1)
