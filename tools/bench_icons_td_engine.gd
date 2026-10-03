## bench_icons_td_engine.gd — deterministic, headless CPU benchmark for the real IconsTD engine.
##
## Runs generated wave 40 on the real Endless TDMapDef, with a fixed four-Icon
## layout resolved from the live CardDatabase. It deliberately owns no scene, renderer, audio, saves,
## or production gameplay code: this measures the RefCounted TDEngine's update path only.
##
## Usage:
##   godot --headless --script tools/bench_icons_td_engine.gd
##   godot --headless --script tools/bench_icons_td_engine.gd -- --runs=5 --out=user://profiling/td_engine.json
##
## The output's "usec_per_tick" is wall-clock CPU cost per simulation update on this machine. It is
## not desktop CPU-utilisation percentage; Godot exposes no portable process-CPU-time counter here.
extends SceneTree

const LEVEL_LIBRARY_PATH := "res://icons_td/scripts/data/td_level_library.gd"
const ENGINE_PATH := "res://icons_td/scripts/sim/td_engine.gd"
const CASE_ID := &"td_l5_throne_siege"
const TARGET_WAVE_INDEX := 39 # Stable wave-40 workload for comparison across tuning changes.
const FIXED_SEED := 27012027
const MAX_TICKS := 12000
const LAYOUT_SIZE := Vector2(1800, 1100)
const TOWER_CELLS: Array[Vector2i] = [
	Vector2i(2, 2), Vector2i(6, 2), Vector2i(10, 2), Vector2i(14, 2),
]

var _frames := 0
var _runs := 3
var _out_path := ""


func _initialize() -> void:
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--runs="):
			_runs = clampi(int(arg.trim_prefix("--runs=")), 1, 20)
		elif arg.begins_with("--out="):
			_out_path = arg.trim_prefix("--out=")


func _process(_delta: float) -> bool:
	# CardDatabase autoload data is populated after scene-tree startup.
	_frames += 1
	if _frames < 3:
		return false
	_run_benchmark()
	return true


func _run_benchmark() -> void:
	var card_db: Node = root.get_node_or_null("CardDatabase")
	if card_db == null:
		_fail("CardDatabase autoload is unavailable")
		return
	var level_library: GDScript = load(LEVEL_LIBRARY_PATH)
	var engine_script: GDScript = load(ENGINE_PATH)
	if level_library == null or engine_script == null:
		_fail("required IconsTD scripts did not load")
		return
	var source_def: Resource = level_library.get_level(CASE_ID)
	if source_def == null:
		_fail("Endless TDMapDef is unavailable")
		return
	var tower_cards := _fixed_tower_cards(card_db)
	if tower_cards.size() != TOWER_CELLS.size():
		_fail("need %d S25 Icon cards, found %d" % [TOWER_CELLS.size(), tower_cards.size()])
		return

	var trials: Array[Dictionary] = []
	var reference_signature := ""
	for run_index: int in range(_runs):
		seed(FIXED_SEED)
		var started_us := Time.get_ticks_usec()
		var result := _run_case(source_def, engine_script, tower_cards)
		if result.has("error"):
			_fail(str(result.error))
			return
		if not bool(result.target_wave_resolved):
			_fail("target wave did not resolve within the benchmark tick limit")
			return
		result["elapsed_us"] = Time.get_ticks_usec() - started_us
		result["usec_per_tick"] = float(result["elapsed_us"]) / float(maxi(1, result["ticks"]))
		result["ticks_per_second"] = float(result["ticks"]) * 1000000.0 / float(maxi(1, result["elapsed_us"]))
		if reference_signature.is_empty():
			reference_signature = String(result["signature"])
		result["matches_first_run"] = String(result["signature"]) == reference_signature
		trials.append(result)

	var total_us := 0
	var total_ticks := 0
	var deterministic := true
	for trial: Dictionary in trials:
		total_us += int(trial["elapsed_us"])
		total_ticks += int(trial["ticks"])
		deterministic = deterministic and bool(trial["matches_first_run"])
	var payload: Dictionary = {
		"benchmark": "icons_td_engine_high_wave",
		"engine": Engine.get_version_info().get("string", "unknown"),
		"case": {
			"map": String(CASE_ID),
			"source_wave": TARGET_WAVE_INDEX + 1,
			"seed": FIXED_SEED,
			"tower_cells": TOWER_CELLS.map(func(cell: Vector2i) -> Array[int]: return [cell.x, cell.y]),
			"tower_card_ids": tower_cards.map(func(card: Resource) -> String: return String(card.id)),
		},
		"runs": trials,
		"summary": {
			"runs": trials.size(),
			"ticks": total_ticks,
			"elapsed_us": total_us,
			"usec_per_tick": float(total_us) / float(maxi(1, total_ticks)),
			"ticks_per_second": float(total_ticks) * 1000000.0 / float(maxi(1, total_us)),
			"deterministic": deterministic,
		},
	}
	print(JSON.stringify(payload, "\t"))
	if not _out_path.is_empty():
		_write_payload(payload)
	if not deterministic:
		_fail("determinism mismatch between repeated fixed-seed trials")
		return
	quit(0)


func _fixed_tower_cards(card_db: Node) -> Array[Resource]:
	var cards: Array[Resource] = []
	for card: Resource in card_db.get_all_cards():
		if card.season == Constants.Season.S25 and card.card_class == Constants.CardClass.ICON:
			cards.append(card)
	cards.sort_custom(func(a: Resource, b: Resource) -> bool: return String(a.id) < String(b.id))
	return cards.slice(0, TOWER_CELLS.size())


func _run_case(source_def: Resource, engine_script: GDScript, tower_cards: Array[Resource]) -> Dictionary:
	# Keep the real map's path, faction, and authored wave payload. Empty precursor waves preserve
	# the final wave's runtime index (and therefore its kill-essence rules) without benchmarking
	# thirty-nine earlier waves instead of the high-wave scenario this tool names.
	var def: Resource = source_def.duplicate(true)
	var waves: Array[Dictionary] = []
	for _i: int in range(TARGET_WAVE_INDEX):
		waves.append({"groups": [], "count": 0, "interval": 0.0, "reward": 0, "hp_mult": 1.0})
	waves.append(load(LEVEL_LIBRARY_PATH).generated_wave(TARGET_WAVE_INDEX + 1))
	def.endless = false
	def.waves = waves
	# Benchmark-only capacity prevents an early loss from shortening the final-wave work.
	def.base_hp = 999999
	def.start_essence = 100000

	var engine: RefCounted = engine_script.new()
	var loadout: Array[CardDefinition] = []
	loadout.assign(tower_cards)
	engine.setup(def, loadout, FIXED_SEED)
	engine.set_layout(LAYOUT_SIZE)
	for i: int in range(TOWER_CELLS.size()):
		if not engine.try_place_tower(TOWER_CELLS[i], tower_cards[i]):
			return {"ticks": 0, "error": "failed tower placement %d" % i, "signature": "placement_failure"}
	engine.start_next_wave()

	var ticks := 0
	while ticks < MAX_TICKS:
		engine.update(1.0 / 60.0)
		ticks += 1
		# The real UI leaves a clear wave idle for the player. This harness advances only the empty
		# precursors automatically, then lets the real target wave run to completion.
		if engine.can_start_wave() and not engine.is_wave_active():
			engine.start_next_wave()
		if engine.wave_index == TARGET_WAVE_INDEX and not engine.is_wave_active() and engine.enemies.is_empty():
			break
	return {
		"ticks": ticks,
		"game_over": engine.game_over,
		"won": engine.won,
		"kills": engine.kills,
		"base_hp": engine.base_hp,
		"essence": engine.essence,
		"target_wave_resolved": engine.wave_index == TARGET_WAVE_INDEX and not engine.is_wave_active(),
		"signature": _signature(engine),
	}


func _signature(engine: RefCounted) -> String:
	var towers: Array = []
	for tower: Variant in engine.towers:
		towers.append({
			"id": String(tower.definition.id), "kills": tower.kills, "level": tower.level,
			"xp": tower.xp, "cooldown": snappedf(tower.cooldown_remaining, 0.000001),
		})
	return JSON.stringify({
		"game_over": engine.game_over, "won": engine.won, "kills": engine.kills,
		"base_hp": engine.base_hp, "essence": engine.essence, "wave_index": engine.wave_index,
		"enemies": engine.enemies.size(), "towers": towers,
	}).sha256_text()


func _write_payload(payload: Dictionary) -> void:
	var absolute := ProjectSettings.globalize_path(_out_path)
	DirAccess.make_dir_recursive_absolute(absolute.get_base_dir())
	var file := FileAccess.open(_out_path, FileAccess.WRITE)
	if file == null:
		push_error("bench_icons_td_engine: could not write %s" % _out_path)
		return
	file.store_string(JSON.stringify(payload, "\t") + "\n")
	print("bench_icons_td_engine: wrote %s" % _out_path)


func _fail(message: String) -> void:
	printerr("bench_icons_td_engine: %s" % message)
	quit(1)
