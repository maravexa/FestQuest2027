extends Node

var failures: int = 0

class ScorePawn extends Node:
	var is_player: bool = false

class ScoreWorld extends RefCounted:
	var pawns: Array = []
	func all_pawns() -> Array: return pawns

func _ready() -> void:
	for path: String in ["res://icon_arena/scripts/ui/ia_match_controller.gd", "res://icon_brawl/scripts/ui/ib_match_controller.gd", "res://shared/util/mini_game_renderer_settings.gd", "res://icon_arena/scripts/ui/ia_help_menu.gd", "res://icon_brawl/scripts/ui/ib_help_menu.gd"]:
		_check(load(path) != null, "Runtime parses: " + path)
	var player := ScorePawn.new()
	player.is_player = true
	var foe := ScorePawn.new()
	var world := ScoreWorld.new()
	world.pawns = [player, foe]
	var mode := IAModeDeathmatch.new()
	mode.setup(world, null)
	for i: int in mode.KILL_TARGET: mode.on_kill(player, foe)
	_check(mode.is_over() and mode.result(), "Kill target ends in victory")
	mode.on_kill(foe, player)
	_check(mode.result(), "Terminal result stays frozen")
	mode.setup(world, null)
	mode.tick(mode.TIME_LIMIT)
	_check(mode.is_over() and not mode.result(), "Scoreless timeout is a loss")
	mode.setup(world, null)
	mode.on_kill(player, foe)
	mode.tick(mode.TIME_LIMIT)
	_check(mode.result(), "Timeout score leader wins")
	mode.setup(world, null)
	mode.on_kill(player, foe)
	mode.on_kill(foe, player)
	mode.tick(mode.TIME_LIMIT)
	_check(not mode.result(), "Ties do not grant victory")
	var arena_world := IAWorld.new()
	add_child(arena_world)
	arena_world.build(IAMapLibrary.default_map(), null, [null], IAModeDeathmatch.new())
	_check(not arena_world.dummies.is_empty(), "Deathmatch creates opponents without optional models")
	var start: Vector3 = arena_world.dummies[0].global_position
	for i: int in 8: await get_tree().physics_frame
	_check(arena_world.dummies[0].global_position.distance_squared_to(start) > 0.0001, "Opponents have active locomotion")
	arena_world._schedule_respawn(arena_world.player_pawn)
	arena_world.process_mode = Node.PROCESS_MODE_DISABLED
	var pending: float = arena_world._respawns[arena_world.player_pawn]
	for i: int in 3: await get_tree().physics_frame
	_check(is_equal_approx(arena_world._respawns[arena_world.player_pawn], pending), "Pause freezes respawn countdown")
	var settings: Dictionary = MiniGameSettings._video[&"arena"]
	var previous: Dictionary = settings.duplicate(true)
	settings[&"shadow_quality"] = 0
	settings[&"object_shadows"] = false
	settings[&"antialiasing"] = 2
	var renderer: Node = load("res://shared/util/mini_game_renderer_settings.gd").attach(arena_world, get_viewport(), &"arena")
	_check(get_viewport().msaa_3d == Viewport.MSAA_2X, "Renderer applies per-game AA")
	var sun: DirectionalLight3D = arena_world.get_child(0)
	_check(not sun.shadow_enabled, "Renderer applies shadow Off")
	var dynamic := MeshInstance3D.new()
	arena_world.add_child(dynamic)
	_check(dynamic.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF, "Dynamic geometry inherits object shadow settings")
	settings.merge(previous, true)
	var terminal := {"count": 0, "won": false}
	arena_world.match_ended.connect(func(won: bool) -> void:
		terminal.count += 1
		terminal.won = won)
	for i: int in IAModeDeathmatch.KILL_TARGET: arena_world.report_kill(arena_world.player_pawn, arena_world.dummies[0])
	arena_world._physics_process(0.01)
	arena_world._physics_process(0.01)
	_check(terminal.count == 1 and terminal.won and arena_world._respawns.is_empty(), "World emits one terminal result and cancels respawns")
	arena_world.queue_free()
	var controls: Control = load("res://shared/ui/gameplay_touch_controls.gd").new()
	add_child(controls)
	controls.setup([&"brawl_move_left", &"brawl_move_right", &"brawl_jump", &"brawl_drop"], {&"brawl_jump": "Jump", &"brawl_shield": "Shield"})
	controls.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
	controls.size = Vector2(800, 600)
	controls._update_region(0, Vector2(124, 348))
	controls._update_region(1, Vector2.ZERO)
	controls._update_region(2, Vector2.ZERO)
	_check(Input.is_action_pressed(&"brawl_jump") and Input.is_action_pressed(&"brawl_shield"), "Touch can jump and hold shield independently")
	controls._release_region(1)
	_check(Input.is_action_pressed(&"brawl_jump"), "Releasing duplicate jump button preserves joystick owner")
	controls.reset()
	_check(not Input.is_action_pressed(&"brawl_jump") and not Input.is_action_pressed(&"brawl_shield"), "Touch reset releases held actions")
	var input := IBPlayerInput.new()
	Input.action_press(&"brawl_dodge")
	Input.action_press(&"brawl_grab")
	input.poll()
	_check(input.dodge_pressed and input.grab_pressed, "Namespaced dodge and grab feed fighter intent")
	input.reset()
	input.poll()
	_check(not input.dodge_pressed and not input.grab_pressed, "Resume does not retrigger held edges")
	Input.action_release(&"brawl_dodge")
	Input.action_release(&"brawl_grab")
	var move := IBAttackDef.new()
	move.id = &"test_move"
	move.startup = NAN
	_check(not IBMoveLibrary.register_card_move(&"fixture", move), "Move registration rejects nonfinite values")
	move.startup = 0.07
	_check(IBMoveLibrary.register_card_move(&"fixture", move), "Valid card move registers")
	move.startup = 9.0
	_check(is_equal_approx(IBMoveLibrary.get_move(0, &"fixture").startup, 0.07), "Provider mutation cannot change registered move")
	IBMoveLibrary.unregister_card_moves(&"fixture")
	var arena := IAMatchController.new()
	var brawl := IBMatchController.new()
	var results := {"arena": 0, "brawl": 0}
	arena.match_finished.connect(func(_id, _won): results.arena += 1)
	brawl.match_finished.connect(func(_id, _won): results.brawl += 1)
	arena._emit_finished(true)
	arena._emit_finished(false)
	brawl._emit_finished(true)
	brawl._emit_finished(false)
	_check(results.arena == 1 and results.brawl == 1, "Terminal callbacks settle at most once")
	arena.free()
	brawl.free()
	player.free()
	foe.free()
	controls.queue_free()
	print("ARENA BRAWL RUNTIME: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	get_tree().quit(0 if failures == 0 else 1)

func _check(condition: bool, label: String) -> void:
	if not condition:
		failures += 1
		push_error(label)
