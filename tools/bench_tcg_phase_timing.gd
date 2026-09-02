## bench_tcg_phase_timing.gd — deterministic, headless phase timing for the real Icons TCG match engine.
##
## This is deliberately an observation-only companion to tools/tcg_sim/sim_matches.gd.  It creates
## the shipped TCGMatchManager and AIController exactly as the balance simulator does, but does not
## modify production scripts or attach a scene/UI.  The manager's public phase_changed signal is the
## narrowest stable seam available for timing DRAW, PLAY (including AI planning + combat), and END.
##
## Usage:
##   godot --headless --path . --script tools/bench_tcg_phase_timing.gd -- --games=10
##   godot --headless --path . --script tools/bench_tcg_phase_timing.gd -- \
##       --games=20 --seed=20250 --out=user://profiling/tcg_phase_timing.json
##
## Limits: phase_changed is emitted at phase entry, so this tool cannot split PLAY into AI decision,
## action application, and combat without an async-safe observer. It reports that combined, real
## engine phase instead. Signal callbacks add a tiny observer cost; use the relative phase shares
## to choose where a deeper script-profiler capture is warranted.
extends SceneTree

const CoreEnums := preload("res://autoloads/constants/core_enums.gd")
const TCGConst := preload("res://autoloads/constants/tcg_constants.gd")

const DEFAULT_DECK_DIR := "res://shared/data/decks/exotic/"
const MATCH_MANAGER_PATH := "res://icons_tcg/scripts/tcg_match_manager.gd"
const AI_CONTROLLER_PATH := "res://icons_tcg/scripts/ai/ai_controller.gd"
const AI_PERSONALITY_PATH := "res://shared/types/ai_personality.gd"
const PHASE_NAMES := {
	TCGConst.TurnPhase.DRAW: "draw",
	TCGConst.TurnPhase.PLAY: "play_including_ai_and_combat",
	TCGConst.TurnPhase.END: "end",
}

var _frames := 0
var _games := 10
var _base_seed := 20250
var _deck_dir := DEFAULT_DECK_DIR
var _player_index := 0
var _opponent_index := 1
var _tier := 2
var _out_path := ""

var _match_manager_script: GDScript
var _ai_controller_script: GDScript
var _ai_personality_script: GDScript


func _initialize() -> void:
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--games="):
			_games = clampi(int(arg.trim_prefix("--games=")), 1, 1000)
		elif arg.begins_with("--seed="):
			_base_seed = int(arg.trim_prefix("--seed="))
		elif arg.begins_with("--decks="):
			_deck_dir = arg.trim_prefix("--decks=")
		elif arg.begins_with("--player-index="):
			_player_index = maxi(0, int(arg.trim_prefix("--player-index=")))
		elif arg.begins_with("--opponent-index="):
			_opponent_index = maxi(0, int(arg.trim_prefix("--opponent-index=")))
		elif arg.begins_with("--tier="):
			_tier = clampi(int(arg.trim_prefix("--tier=")), 1, 4)
		elif arg.begins_with("--out="):
			_out_path = arg.trim_prefix("--out=")


func _process(_delta: float) -> bool:
	# The autoloads populate after scene-tree startup; mirror sim_matches.gd's loading discipline.
	_frames += 1
	if _frames < 2:
		return false
	_run_benchmark()
	return true


func _run_benchmark() -> void:
	if root.get_node_or_null("CardDatabase") == null:
		_fail("CardDatabase autoload is unavailable")
		return
	_warn_if_mods_loaded()
	_match_manager_script = load(MATCH_MANAGER_PATH)
	_ai_controller_script = load(AI_CONTROLLER_PATH)
	_ai_personality_script = load(AI_PERSONALITY_PATH)
	if _match_manager_script == null or _ai_controller_script == null or _ai_personality_script == null:
		_fail("required TCG scripts did not load")
		return

	var decks := _load_decks(_deck_dir)
	if _player_index >= decks.size() or _opponent_index >= decks.size():
		_fail("requested deck index is outside the %d loaded decks" % decks.size())
		return
	var player_deck: DeckDefinition = decks[_player_index]
	var opponent_deck: DeckDefinition = decks[_opponent_index]

	var runs: Array[Dictionary] = []
	for game: int in range(_games):
		var pair_index: int = _player_index * decks.size() + _opponent_index
		var match_seed: int = 1 + absi(hash([_base_seed, pair_index, game]))
		# sim_matches derives personalities from a per-pair stream. Recreate its first N draws rather
		# than using global state, keeping the selected game comparable to a normal sweep cell.
		var modes: Array = TCGConst.AIPersonalityMode.values()
		var personality_rng := RandomNumberGenerator.new()
		personality_rng.seed = 1 + absi(hash([_base_seed, pair_index, "personalities"]))
		var player_mode := 0
		var opponent_mode := 0
		for _prior_game: int in range(game + 1):
			player_mode = modes[personality_rng.randi() % modes.size()]
			opponent_mode = modes[personality_rng.randi() % modes.size()]
		var run := _play_and_time(player_deck, opponent_deck, player_mode, opponent_mode, match_seed)
		run["game"] = game
		run["seed"] = match_seed
		run["player_mode"] = player_mode
		run["opponent_mode"] = opponent_mode
		runs.append(run)

	var deterministic := true
	for run: Dictionary in runs:
		# Games intentionally have different seeds. Determinism means a given invocation's fixed
		# game 0 replay matches itself, verified below rather than comparing separate game seeds.
		deterministic = deterministic and run.has("signature")
	var replay := _play_and_time(player_deck, opponent_deck, runs[0]["player_mode"], runs[0]["opponent_mode"], runs[0]["seed"])
	deterministic = deterministic and String(replay["signature"]) == String(runs[0]["signature"])

	var payload := {
		"benchmark": "icons_tcg_match_phase_timing",
		"engine": Engine.get_version_info().get("string", "unknown"),
		"case": {
			"deck_dir": _deck_dir,
			"player_deck": player_deck.deck_name,
			"opponent_deck": opponent_deck.deck_name,
			"player_index": _player_index,
			"opponent_index": _opponent_index,
			"base_seed": _base_seed,
			"tier": _tier,
		},
		"method": {
			"setup": "wall-clock around TCGMatchManager.setup_match",
			"player_ai_setup": "wall-clock around AIController.setup",
			"match": "wall-clock around synchronous TCGMatchManager.start_match",
			"phases": "intervals between TCGMatchManager.phase_changed signals",
			"unavailable": ["AI planning vs action application vs combat inside PLAY"],
		},
		"runs": runs,
		"summary": _summarize(runs),
		"replay_signature": replay["signature"],
		"deterministic_replay": deterministic,
	}
	print(JSON.stringify(payload, "\t"))
	if not _out_path.is_empty():
		_write_payload(payload)
	if not deterministic:
		_fail("fixed-seed replay produced a different match outcome")
		return
	quit(0)


func _load_decks(dir_path: String) -> Array[DeckDefinition]:
	var normalized := dir_path if dir_path.ends_with("/") else dir_path + "/"
	var dir := DirAccess.open(normalized)
	if dir == null:
		return []
	var names: Array[String] = []
	for entry: String in dir.get_files():
		if entry.ends_with(".tres"):
			names.append(entry)
	names.sort()
	var decks: Array[DeckDefinition] = []
	for name: String in names:
		var deck := load(normalized + name)
		if deck is DeckDefinition:
			decks.append(deck)
	return decks


## Mirror sim_matches.gd's catalogue guard: timing a modded card set is valid only when that is
## explicitly the case being profiled.  `--no-mods` is handled by ModLoader before this tool runs.
func _warn_if_mods_loaded() -> void:
	var mod_loader: Node = root.get_node_or_null("ModLoader")
	if mod_loader == null or mod_loader.mods_disabled:
		return
	var mod_count: int = mod_loader.get_loaded_mods().size()
	if mod_count > 0:
		printerr("bench_tcg_phase_timing: WARNING — %d mod(s) are loaded; use --no-mods for shipped-catalogue timings." % mod_count)


func _play_and_time(player_deck: DeckDefinition, opponent_deck: DeckDefinition, player_mode: int, opponent_mode: int, match_seed: int) -> Dictionary:
	var mm: Node = _match_manager_script.new()
	mm.ai_action_delay = 0.0
	mm.turn_time_limit = 0.0
	mm.record_combat_events = false
	var timers := {"phase_started_us": -1, "phase_name": "", "phase_us": {}, "phase_entries": {}}
	var close_phase: Callable = func() -> void:
		if int(timers["phase_started_us"]) < 0:
			return
		var name: String = timers["phase_name"]
		var elapsed: int = Time.get_ticks_usec() - int(timers["phase_started_us"])
		var totals: Dictionary = timers["phase_us"]
		totals[name] = int(totals.get(name, 0)) + elapsed
		timers["phase_started_us"] = -1
	mm.phase_changed.connect(func(phase: int) -> void:
		close_phase.call()
		var name: String = String(PHASE_NAMES.get(phase, "unknown_%d" % phase))
		var entries: Dictionary = timers["phase_entries"]
		entries[name] = int(entries.get(name, 0)) + 1
		timers["phase_name"] = name
		timers["phase_started_us"] = Time.get_ticks_usec())
	mm.match_ended.connect(func(_result: String) -> void: close_phase.call())

	var setup_started := Time.get_ticks_usec()
	mm.setup_match(player_deck, opponent_deck, _personality(opponent_mode, &"timing_opponent"), [CoreEnums.Season.S25], false, match_seed, false)
	var setup_us := Time.get_ticks_usec() - setup_started
	mm.board_state.compute_display_projections = false
	var player_ai: RefCounted = _ai_controller_script.new()
	var ai_setup_started := Time.get_ticks_usec()
	player_ai.setup(_personality(player_mode, &"timing_player"), mm.board_state, true)
	var player_ai_setup_us := Time.get_ticks_usec() - ai_setup_started
	mm.player_ai = player_ai

	var result := [""]
	mm.match_ended.connect(func(value: String) -> void: result[0] = value)
	var match_started := Time.get_ticks_usec()
	mm.start_match()
	var match_us := Time.get_ticks_usec() - match_started
	var phases: Dictionary = timers["phase_us"]
	var phase_total_us := 0
	for elapsed: Variant in phases.values():
		phase_total_us += int(elapsed)
	var signature := JSON.stringify({
		"result": result[0], "turns": mm.current_turn,
		"player_hp": mm.board_state.get_hp(true), "opponent_hp": mm.board_state.get_hp(false),
		"stats": mm.get_match_stats(),
	}).sha256_text()
	var outcome := {
		"setup_us": setup_us,
		"player_ai_setup_us": player_ai_setup_us,
		"match_us": match_us,
		"phase_total_us": phase_total_us,
		"outside_phase_us": maxi(0, match_us - phase_total_us),
		"phase_us": phases,
		"phase_entries": timers["phase_entries"],
		"result": result[0],
		"turns": mm.current_turn,
		"player_hp": mm.board_state.get_hp(true),
		"opponent_hp": mm.board_state.get_hp(false),
		"signature": signature,
	}
	mm.free()
	return outcome


func _personality(mode: int, id: StringName) -> Resource:
	var personality: Resource = _ai_personality_script.new()
	personality.mode = mode
	personality.difficulty_tier = _tier
	personality.personality_id = id
	return personality


func _summarize(runs: Array[Dictionary]) -> Dictionary:
	var totals := {"setup_us": 0, "player_ai_setup_us": 0, "match_us": 0, "phase_total_us": 0, "outside_phase_us": 0, "phase_us": {}, "phase_entries": {}}
	for run: Dictionary in runs:
		for key: String in ["setup_us", "player_ai_setup_us", "match_us", "phase_total_us", "outside_phase_us"]:
			totals[key] = int(totals[key]) + int(run[key])
		for phase: String in (run["phase_us"] as Dictionary):
			var phase_totals: Dictionary = totals["phase_us"]
			phase_totals[phase] = int(phase_totals.get(phase, 0)) + int(run["phase_us"][phase])
		for phase: String in (run["phase_entries"] as Dictionary):
			var entry_totals: Dictionary = totals["phase_entries"]
			entry_totals[phase] = int(entry_totals.get(phase, 0)) + int(run["phase_entries"][phase])
	var n := maxi(1, runs.size())
	for key: String in ["setup_us", "player_ai_setup_us", "match_us", "phase_total_us", "outside_phase_us"]:
		totals["mean_" + key] = float(totals[key]) / float(n)
	var mean_phase_us := {}
	for phase: String in (totals["phase_us"] as Dictionary):
		mean_phase_us[phase] = float(totals["phase_us"][phase]) / float(n)
	totals["mean_phase_us"] = mean_phase_us
	totals["runs"] = runs.size()
	return totals


func _write_payload(payload: Dictionary) -> void:
	var absolute := ProjectSettings.globalize_path(_out_path)
	DirAccess.make_dir_recursive_absolute(absolute.get_base_dir())
	var file := FileAccess.open(_out_path, FileAccess.WRITE)
	if file == null:
		push_error("bench_tcg_phase_timing: could not write %s" % _out_path)
		return
	file.store_string(JSON.stringify(payload, "\t") + "\n")
	print("bench_tcg_phase_timing: wrote %s" % _out_path)


func _fail(message: String) -> void:
	printerr("bench_tcg_phase_timing: %s" % message)
	quit(1)
