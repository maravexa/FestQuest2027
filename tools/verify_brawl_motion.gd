extends RefCounted

const Motion = preload("res://icon_brawl/scripts/render/ib_combat_motion.gd")
const Catalog = preload("res://icon_brawl/data/ib_fighter_catalog.gd")
var failures := 0
var checks := 0


func run(host: Node) -> int:
	var ids: Array[StringName] = [&"tf_slippin_cyd", &"il_empress_rachel", &"mg_arch_mage_mara"]
	for id: StringName in ids:
		CardCollectionMgr.add_card(id, "verification")
	IconBrawlSaveManager.set_deck(ids)
	var view := IBMatchController.new()
	host.add_child(view)
	view.setup({"training": true, "stage_id": &"ib_flatform", "fighter_id": ids[0], "opponent_id": ids[1]})
	var player := view._fighters[0]
	var foe := view._fighters[1]
	var floor_y := view._stage.main_floor_top().y
	await _frames(host, 30)
	_check(player.is_on_floor(), "Training starts from a real grounded fighter")
	for fighter: IBFighter in [player, foe]:
		_check_library(fighter)
	var move := Catalog.resolve(Catalog.create(str(player.definition.id), "heavy"), "0:2:0")
	player._start_swing(move, IBFighter.AttackDir.SIDE, 0.0)
	_check(player.net_pose == Motion.attack(&"breaker", false) and player.live_hitbox.is_empty(), "Breaker telegraph follows actual startup")
	player._update_attack_state(move.startup + 0.01)
	_check(player.net_pose == Motion.attack(&"breaker", true) and not player.live_hitbox.is_empty(), "First live hitbox cuts to the contact animation")
	player._end_attack()

	# Both travel heights use the real keyboard intent path, not fixture impulses.
	var short := await _jump_height(host, player, floor_y, 2)
	await _frames(host, 34)
	var full := await _jump_height(host, player, floor_y, 11)
	_check(full > short + 1.1 and short > 0.5, "Tap Jump is visibly shorter than holding Jump")
	await _frames(host, 32)
	player.global_position.x = -9.0
	Input.action_press(&"brawl_move_right")
	await _frames(host, 12)
	Input.action_press(&"brawl_attack_weak")
	await _frames(host, 2)
	Input.action_release(&"brawl_attack_weak")
	Input.action_release(&"brawl_move_right")
	_check(player._current_move != null and player._current_move.id == &"ib_dash_attack", "Running weak resolves to the default dash strike")
	player._end_attack()
	player.global_position.y = floor_y + 1.2
	player.velocity = Vector3(0.0, -8.0, 0.0)
	await _frames(host, 2)
	player._start_swing(Catalog.resolve(Catalog.create(str(player.definition.id)), "1:1:2"), IBFighter.AttackDir.DOWN, 0.0)
	var contacted := false
	for _i: int in 12:
		await host.get_tree().physics_frame
		if player.is_on_floor():
			contacted = true
			break
	_check(contacted and player._attack_state == IBFighter.AttackState.RECOVERY and player.live_hitbox.is_empty(), "Landing cancels an aerial into committed landing recovery")
	await _frames(host, 18)

	Input.action_press(&"brawl_shield")
	await _frames(host, 2)
	var shield := player.shield_points()
	_check(player.take_hit(5.0, Vector3.RIGHT) == IBFighter.HitResult.TIMED_GUARD, "Fresh held shield uses the timed guard")
	_check(player.shield_points() == shield and player.damage_model.damage_percent == 0.0, "Timed guard spends no shield or health")
	_check(player.take_hit(1.0, Vector3.RIGHT) == IBFighter.HitResult.BLOCKED, "The same guard only grants one timed contact")
	Input.action_release(&"brawl_shield")
	await _frames(host, 20)
	player._grab_ledge(Vector3(-12.0, floor_y, 0.0), -1)
	Input.action_press(&"brawl_dodge")
	await _frames(host, 2)
	Input.action_release(&"brawl_dodge")
	_check(not player.is_on_ledge() and player._dodge_kind == IBFighter.DodgeKind.ROLL and player._dodge_dir > 0.0, "Ledge Dodge rolls toward the stage")
	player._end_dodge()
	foe.damage_model.reset()
	player._set_facing(1)
	player._begin_grab(IBFighter.AttackDir.AIR_BACK)
	player.on_grab_connect(foe)
	player.throw_held(IBFighter.AttackDir.AIR_BACK)
	_check(foe.velocity.x < 0.0 and foe.damage_model.damage_percent > 0.0, "Back throw preserves front catch and launches backward")
	player._hitstop_time = 0.0
	player._end_grab()
	player.global_position = Vector3(0, floor_y + 4.0, 0)
	await _frames(host, 2)
	Input.action_press(&"brawl_aim_up")
	Input.action_press(&"brawl_dodge")
	await _frames(host, 2)
	_check(player._air_dodge_used and player.velocity.y > 3.0, "Directional air dodge reads vertical aim · y=%s used=%s floor=%s action=%s input=%s" % [player.velocity.y, player._air_dodge_used, player.is_on_floor(), player._buffered_action, player.input.up_held])
	Input.action_release(&"brawl_aim_up")
	Input.action_release(&"brawl_dodge")
	view._show_pause_menu()
	await _frames(host, 3)
	var frozen := player.global_position
	await _frames(host, 2)
	_check(player.global_position.is_equal_approx(frozen), "Training pause freezes the actual world")
	view._step_training_frame()
	await _frames(host, 3)
	_check(view._training_steps == 1 and not player.global_position.is_equal_approx(frozen), "Training steps one live simulation tick")
	var stepped := player.global_position
	await _frames(host, 3)
	_check(player.global_position.is_equal_approx(stepped), "Training step returns to a frozen world")
	view._set_dummy_drill(IBFighterAI.Drill.GUARD)
	foe._hitstop_time = 0.0
	foe._hitstun_time = 0.0
	view._step_training_frame()
	await _frames(host, 3)
	_check(foe.is_shielding(), "Dummy guard runs on a frame step")
	view.queue_free()
	await host.get_tree().process_frame

	await _check_local_versus(host, ids[0], ids[2])
	print("BRAWL MOTION AND PRACTICE: %d checks; %d failures" % [checks, failures])
	return failures


func _check_library(fighter: IBFighter) -> void:
	var animator := fighter._animator
	_check(animator != null, "Production %s rig has an animator" % fighter.definition.id)
	if animator == null:
		return
	var player := animator.get_player()
	_check(player.has_animation_library(Motion.LIBRARY), "The selected fighter rig loads the Brawl library")
	if not player.has_animation_library(Motion.LIBRARY):
		return
	var library := player.get_animation_library(Motion.LIBRARY)
	var missing: Array[StringName] = []
	for name: StringName in Motion.Choreography.ACTIONS:
		if not player.has_animation(Motion.action(name)): missing.append(name)
	for name: StringName in Motion.Choreography.ATTACKS:
		if not player.has_animation(Motion.attack(name, false)): missing.append(name)
	var skeleton := animator.get_skeleton()
	var root := player.get_node(player.root_node)
	_check(library.get_animation_list().size() == Motion.Choreography.ATTACKS.size() * 2 + Motion.Choreography.ACTIONS.size(), "Every authored attack cut and action resolves for %s · missing %s" % [fighter.definition.id, missing])
	for name: StringName in library.get_animation_list():
		var clip := library.get_animation(name)
		var valid := clip.get_track_count() > 4 and clip.length > 0.03
		for i: int in clip.get_track_count():
			var path := clip.track_get_path(i)
			valid = valid and root.get_node_or_null(NodePath(path.get_concatenated_names())) == skeleton
			valid = valid and skeleton.find_bone(path.get_subname(0)) >= 0
			valid = valid and path.get_subname(0) not in [&"root", &"Root", &"Body"]
		_check(valid, "Real in-place skeleton tracks for " + str(name))


func _check_local_versus(host: Node, id: StringName, other: StringName) -> void:
	var view := IBMatchController.new()
	host.add_child(view)
	view.setup({"local_pad": 0, "fighter_id": id, "opponent_id": other, "stage_id": &"ib_flatform", "stocks": 1})
	await _frames(host, 28)
	var p1 := view._fighters[0]
	var p2 := view._fighters[1]
	_check(p1.input.keyboard and p2.is_human_controlled() and not p2.input.keyboard and view._run.is_empty(), "Local seats are independent human inputs without progression")
	var x1 := p1.global_position.x
	var x2 := p2.global_position.x
	var key := InputEventKey.new()
	key.keycode = KEY_A
	key.pressed = true
	Input.parse_input_event(key)
	var stick := InputEventJoypadMotion.new()
	stick.device = 0
	stick.axis = JOY_AXIS_LEFT_X
	stick.axis_value = 0.9
	Input.parse_input_event(stick)
	Input.flush_buffered_events()
	await _frames(host, 10)
	_check(p1.global_position.x < x1 - 0.5 and p2.global_position.x > x2 + 0.5, "Keyboard and controller move both seats without cross-talk")
	key = key.duplicate()
	key.pressed = false
	Input.parse_input_event(key)
	stick = stick.duplicate()
	stick.axis_value = 0.0
	Input.parse_input_event(stick)
	Input.flush_buffered_events()
	view._on_pad_connection(0, false)
	_check(view._pause_overlay != null and p2.input.device < 0, "Controller disconnect pauses Local Versus and unassigns its seat")
	view._pause_overlay._on_resume()
	await host.get_tree().process_frame
	_check(is_instance_valid(view._pause_overlay) and view._vp.process_mode == Node.PROCESS_MODE_DISABLED, "Back cannot dismiss the reconnect pause")
	view._on_pad_connection(0, true)
	_check(p2.input.device == 0 and not view._pause_overlay._resume_btn.disabled, "Controller reconnect restores seat and Resume")
	view._resume_from_pause()
	p2.global_position.y = view.stage_def.blast_min.y - 1.0
	await _frames(host, 3)
	_check(view._end_overlay != null and view._versus_winner == 0, "Local Versus settles a winner through normal stocks")
	view.queue_free()
	await host.get_tree().process_frame


func _jump_height(host: Node, fighter: IBFighter, floor_y: float, hold: int) -> float:
	Input.action_press(&"brawl_jump")
	await _frames(host, hold)
	Input.action_release(&"brawl_jump")
	var height := fighter.global_position.y
	for _i: int in 28:
		await host.get_tree().physics_frame
		height = maxf(height, fighter.global_position.y)
	return height - floor_y


func _frames(host: Node, count: int) -> void:
	for _i: int in count:
		await host.get_tree().physics_frame


func _check(value: bool, label: String) -> void:
	checks += 1
	if not value:
		failures += 1
		push_error(label)
