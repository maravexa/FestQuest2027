extends Node
const Metrics = preload("res://shared/util/runtime_work_metrics.gd")
const Manager = preload("res://icons_tcg/scripts/tcg_match_manager.gd")
var failures := 0
var yielded := false
func check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		push_error(label)
func fixture() -> TDEngine:
	var map := TDMapDef.new()
	map.cols = 12
	map.rows = 8
	map.base_hp = 9999
	map.start_essence = 5000
	for x: int in 12: map.path.append(Vector2i(x, 3))
	map.waves = [{"count": 12, "interval": 0.1, "reward": 7, "speed": 1.0}]
	var engine := TDEngine.new()
	engine.setup(map, [], 1729)
	engine.set_layout(Vector2(1200, 800))
	engine.start_next_wave()
	return engine
func signature(engine: TDEngine) -> Array:
	var state: Array = [engine.base_hp, engine.essence, engine.game_over, engine.get_run_summary()]
	for enemy: TDEnemy in engine.enemies: state.append([enemy.inst.current_hp, enemy.position, enemy.get_meta("spawn_wave")])
	return state
func _ready() -> void:
	Metrics.reset()
	Metrics.enabled = false
	Metrics.record(&"disabled", 10)
	check(Metrics.snapshot().is_empty(), "Metrics disabled in ordinary gameplay")
	Metrics.enabled = true
	for index: int in 300: Metrics.record(&"bounded", index, {"last": index})
	var sample := Metrics.snapshot(&"bounded")
	check(sample.count == 300 and sample.sample_count == 256 and sample.max_us == 299 and sample.p95_us >= sample.p50_us, "Bounded percentiles keep total measurements")
	var full := fixture()
	var sliced := fixture()
	sliced.simulation_budget_us = 1
	sliced.max_steps_per_update = 3
	full.update(1.0)
	sliced.update(1.0)
	check(sliced._time_carry > 0.9, "Budget retains pending simulation time")
	var rounds := 0
	while sliced._time_carry + 0.0000001 >= TDEngine.FIXED_STEP and rounds < 100:
		sliced.update(0.0000000001)
		rounds += 1
	check(signature(full) == signature(sliced), "Budgeted fixed steps preserve RNG, order, rewards and enemy state")
	check(Metrics.snapshot(&"td.update").count > 1, "Real engine records update work")
	var director := TDWaveDirector.new()
	check(director._build_spawn_queue({"groups": [{"count": 801}]}).is_empty(), "Direct expansion rejects oversized wave")
	check(director._build_spawn_queue({"groups": [{"count": 800}]}).size() == 800, "Direct expansion accepts bounded wave")
	director.setup([{"groups": [], "count": 0, "reward": 0}])
	check(not director.start_next().is_empty() and director.wave_index == 0 and director.spawn_done(), "Trusted empty precursor remains compatible")
	director.setup([{"groups": [{"count": 801}]}])
	check(director.start_next().is_empty() and director.wave_index == -1 and not director.is_active(), "Invalid direct wave leaves director unchanged")
	var manager := Manager.new()
	add_child(manager)
	manager.ai_action_delay = 0
	manager.ai_frame_budget_us = 1
	await manager._await_ai_frame_budget()
	manager._ai_budget_started = Time.get_ticks_usec() - 100
	get_tree().process_frame.connect(func(): yielded = true, CONNECT_ONE_SHOT)
	await manager._await_ai_frame_budget()
	check(yielded, "Instant AI yields between actions when budget expires")
	manager.ai_frame_budget_us = 0
	var before := Engine.get_process_frames()
	await manager._await_ai_frame_budget()
	check(Engine.get_process_frames() == before, "Headless sync scheduling remains available")
	manager.queue_free()
	Metrics.enabled = false
	print("RUNTIME WORK BUDGET: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	get_tree().quit(0 if failures == 0 else 1)
