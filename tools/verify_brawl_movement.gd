extends RefCounted
## Real CharacterBody3D contacts at the production 60 Hz step; no direct successful-tech calls.
const DT := 1.0 / 60.0
var checks := 0
var failures := 0
var host: Node
var world: Node3D
var stage: IBStage
var fighter: IBFighter
class FixtureFighter extends IBFighter:
	var fixture_foe: IBFighter
	func _foe(): return fixture_foe
class Intent extends IBFighterAI:
	func decide(_me, _foe, _stage, _enabled, _delta) -> void: pass

func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error("Brawl movement: " + label)

func fixture(definition: IBStageDef, position: Vector3) -> void:
	if is_instance_valid(world):
		world.queue_free()
		await host.get_tree().physics_frame
	world = Node3D.new()
	host.add_child(world)
	stage = IBStage.new()
	world.add_child(stage)
	stage.build(definition)
	var card := CardDefinition.new()
	card.id = &"movement_fixture"
	card.hp = 10
	card.attack = 5
	card.defense = 5
	fighter = FixtureFighter.new()
	world.add_child(fighter)
	fighter.setup(card, false, null, stage)
	fighter.set_physics_process(false)
	fighter.input = Intent.new()
	fighter.global_position = position
	fighter._ledge_regrab_cd = 100.0
	await host.get_tree().physics_frame

func step(ticks := 1) -> void:
	for i: int in ticks:
		await host.get_tree().physics_frame
		fighter._physics_process(DT)
		fighter.input._clear_edges()

func soft_stage() -> IBStageDef:
	var definition := IBStageDef.new()
	definition.platforms = [Vector4(0, -0.5, 12, 0.5), Vector4(0, 3.5, 5, 0.5), Vector4(0, 1.5, 5, 0.5)]
	definition.pass_through = [false, true, true]
	return definition

func run(parent: Node) -> int:
	host = parent
	var flat := IBStageLibrary.get_stage(&"ib_flatform")
	var crucible := IBStageLibrary.get_stage(&"ib_crucible")
	check(flat.id == &"ib_flatform" and flat.platform_count() == 1, "Flatform is a selectable single floor")
	check(crucible.id == &"ib_crucible" and crucible.platform_count() == 5, "Crucible is floor, two walls, two overhangs")
	check(crucible.platforms[3].x + crucible.platforms[3].z == -2 and crucible.platforms[4].x - crucible.platforms[4].z == 2, "Four-unit center opening")
	var sky := IBStageLibrary.get_stage(&"ib_skybridge")
	check(sky.platforms[3].y == 7 and sky.pass_through[3], "Saved Skybridge keeps its distinct upper one-way platform")
	await fixture(soft_stage(), Vector3(0, 4.02, 0))
	var soft := stage.platform_rect(1)
	check(is_equal_approx(soft.w * 2, 1.0 / 3.0) and is_equal_approx(soft.y + soft.w, 4.0), "One-third slab preserves top")
	var mesh := stage.platform_bodies[1].get_child(1) as MeshInstance3D
	var collider := stage.platform_bodies[1].get_child(0) as CollisionShape3D
	check(mesh.mesh.size.is_equal_approx(collider.shape.size), "Visual and physical slab agree")
	await step(4)
	check(fighter.is_on_floor() and fighter._movement.support_index(fighter) == 1, "One-way catches descent from above")
	fighter.input.down_held = true
	fighter.input.down_pressed = true
	await step(8)
	check(fighter.is_on_floor() and fighter.global_position.y > 3.9, "Crouch stays supported while Down is held")
	fighter.input.down_held = false
	await step(1)
	check(fighter._movement.dropped_platform == 1 and fighter.velocity.y < 0, "A short Down tap drops through exactly its own support")
	await step(30)
	check(fighter.is_on_floor() and absf(fighter.global_position.y - 2) < 0.05, "The same tap still catches the lower slab")
	check(fighter._movement.dropped_platform == -1, "Drop exception retires after clearance")
	fighter.input.down_pressed = true
	fighter.input.down_held = true
	await step(20)
	fighter.input.down_held = false
	await step(1)
	check(fighter.is_on_floor(), "Releasing a held crouch preserves the one-way floor")
	fighter.input.down_pressed = true
	fighter.input.down_held = true
	await step(1)
	fighter.clear_buffered_input()
	fighter.input.down_held = false
	await step(1)
	check(fighter.is_on_floor(), "Reset invalidates an uncompleted tap")
	await fixture(flat, Vector3(0, 0.02, 0))
	await step(3)
	for i: int in 2:
		fighter.input.down_pressed = true
		await step(3)
	check(fighter.is_on_floor() and fighter._movement.dropped_platform == -1, "A Down tap never disables solid ground")
	await fixture(soft_stage(), Vector3(0, 2.2, 0))
	fighter.velocity.y = 5.0 # Head above the upper slab, feet below; apex must not catch its underside.
	await step(30)
	check(fighter.global_position.y < 3.0, "Apex below one-way does not catch side or underside")
	await fixture(soft_stage(), Vector3(0, 8, 0))
	fighter.velocity.y = -45
	fighter.input.down_held = true
	await step(10)
	check(fighter.is_on_floor() and absf(fighter.global_position.y - 4) < 0.05, "Terminal fast fall still catches one-way top")
	await fixture(flat, Vector3(0, 0.25, 0))
	fighter._launch(Vector3.DOWN, 12)
	fighter.input.shield_pressed = true
	await step(3)
	check(fighter._movement.tech_count == 1 and fighter.is_invulnerable(), "Fresh floor impact after launch techs")
	await step(5)
	fighter.input.shield_pressed = true
	await step(1)
	check(fighter._movement.tech_count == 1, "Resting contact cannot tech again")
	await fixture(flat, Vector3(0, 0.25, 0))
	fighter._launch(Vector3.DOWN, 12)
	fighter._hitstun_time = 0.5
	fighter.input.shield_pressed = true
	await step(3)
	check(fighter._movement.tech_count == 0 and fighter._hitstun_time > 0.4, "Tech cannot shorten hit-stun")
	await fixture(flat, Vector3(0, 0.25, 0))
	fighter._launch(Vector3.DOWN, 12)
	fighter._shieldstun_time = 0.4
	fighter.input.shield_pressed = true
	await step(3)
	check(fighter._movement.tech_count == 0 and fighter._shieldstun_time > 0.3, "Tech cannot shorten shield-stun")
	await fixture(flat, Vector3(0, 0.02, 0))
	fighter._launch(Vector3.DOWN, 1)
	fighter.input.shield_pressed = true
	await step(1)
	check(fighter._movement.tech_count == 0, "Low-speed contact is not an impact tech")
	await fixture(flat, Vector3(0, 0.25, 0))
	fighter.velocity.y = -12
	fighter.input.shield_pressed = true
	await step(3)
	check(fighter._movement.tech_count == 0, "Ordinary unlaunched fall cannot tech")
	await fixture(flat, Vector3(0, 8, 0))
	fighter._launch(Vector3.DOWN, 12)
	fighter.input.shield_pressed = true
	await step(30)
	check(fighter._movement.tech_count == 0, "Expired tech buffer cannot catch a later landing")
	await fixture(crucible, Vector3(11.3, 3, 0))
	fighter._launch(Vector3.RIGHT, 20)
	fighter.input.shield_pressed = true
	fighter.input.horizontal_pressed = -1
	fighter.input.move_x = -1
	fighter.input.jump_pressed = true
	fighter._jumps_left = 1
	fighter._air_dodge_used = true
	fighter._recovery_used = true
	await step(2)
	check(fighter._movement.tech_count == 1 and fighter._movement.wall_jump_count == 1, "Wall tech chains into away jump on contact")
	check(fighter.velocity.x < 0 and fighter.velocity.y > 10, "Wall jump pushes up and away")
	check(fighter._jumps_left == 1 and fighter._air_dodge_used and fighter._recovery_used, "Wall recovery never refills airborne resources")
	check(fighter._movement.launched, "Wall chain retains launch recovery episode")
	for i: int in 12:
		fighter.input.horizontal_pressed = -1
		await step(1)
	check(fighter._movement.wall_jump_count == 1, "Even repeated away edges cannot reuse wall grace after jumping")
	# Re-enter the wall after genuine separation; a fresh Shield edge can tech again.
	fighter.global_position = Vector3(11.3, 4, 0)
	fighter.velocity = Vector3(20, 0, 0)
	fighter.input.move_x = 0
	fighter.input.shield_pressed = true
	await step(2)
	check(fighter._movement.tech_count == 2, "Distinct later wall impact can be teched in the chain")
	await fixture(crucible, Vector3(11.3, 3, 0))
	fighter.velocity.x = 20
	fighter.input.horizontal_pressed = -1
	fighter.input.move_x = -1
	await step(2)
	check(fighter._movement.wall_jump_count == 1 and fighter._movement.tech_count == 0, "Unlaunched wall jump works without Space or Jump")
	await fixture(crucible, Vector3(11.3, 3, 0))
	fighter.velocity.x = 20
	fighter._hitstun_time = 0.5
	fighter.input.horizontal_pressed = -1
	fighter.input.move_x = -1
	await step(2)
	check(fighter._movement.wall_jump_count == 0, "Cannot wall-jump during hit-stun")
	await fixture(crucible, Vector3(6, 7.9, 0))
	fighter._launch(Vector3.UP, 25)
	fighter.input.shield_pressed = true
	await step(2)
	check(fighter._movement.tech_count == 1 and fighter.velocity.y <= 0, "Solid ceiling impact tech arrests launch")
	await fixture(crucible, Vector3(1, 13, 0))
	await step(60)
	check(fighter.is_on_floor() and fighter.global_position.y < 0.1, "Respawn offset clears Crucible opening to floor")
	check(stage.ledge_points().size() == 4, "Crucible exposes both outer roof edges and both opening edges, without duplicates")
	for point: Dictionary in stage.ledge_points():
		check(point.pos.y >= 10.9, "Crucible has no internal floor/wall ledges")
	# Player input polling, including a complete press/release during hit-stop.
	await fixture(flat, Vector3(0, 0.25, 0))
	fighter.is_player = true
	fighter.input = IBPlayerInput.new()
	fighter.input.reset()
	fighter._launch(Vector3.DOWN, 12)
	fighter.apply_hitstop(0.1)
	Input.action_press(&"brawl_shield")
	await host.get_tree().physics_frame
	fighter._physics_process(DT)
	Input.action_release(&"brawl_shield")
	for i: int in 10:
		await host.get_tree().physics_frame
		fighter._physics_process(DT)
	check(fighter._movement.tech_count == 1, "Short Shield tap during hit-stop survives until impact")
	var intent := IBPlayerInput.new()
	for action: StringName in [&"brawl_drop", &"brawl_move_left", &"brawl_move_right", &"brawl_shield"]: Input.action_release(action)
	intent.reset()
	intent._sample_recovery_axes(0.54, 0.54)
	check(not intent.down_pressed and intent.horizontal_pressed == 0, "Subthreshold analog noise creates no gesture")
	intent._sample_recovery_axes(0.6, 0.6)
	check(intent.down_pressed and intent.horizontal_pressed == 1, "Deliberate analog excursion produces edges")
	intent._sample_recovery_axes(0.3, 0.3)
	intent._sample_recovery_axes(0.6, 0.6)
	check(not intent.down_pressed and intent.horizontal_pressed == 0, "Hysteresis prevents noisy repeats")
	intent._sample_recovery_axes(0.2, 0.2)
	intent._sample_recovery_axes(0.6, -0.6)
	check(intent.down_pressed and intent.horizontal_pressed == -1, "Neutral release rearms gestures")
	Input.action_press(&"brawl_drop")
	Input.action_press(&"brawl_shield")
	Input.action_press(&"brawl_move_left")
	intent.reset(); intent.poll()
	check(not intent.down_pressed and not intent.shield_pressed and intent.horizontal_pressed == 0, "Reset suppresses held recovery edges")
	for action: StringName in [&"brawl_drop", &"brawl_move_left", &"brawl_shield"]: Input.action_release(action)
	intent.poll()
	Input.action_press(&"brawl_shield"); intent.poll()
	check(intent.shield_pressed, "Fresh Shield press rearms after release")
	Input.action_release(&"brawl_shield")
	fighter._movement.tech_time = 0.1
	fighter._movement.away_time = 0.1
	fighter.clear_buffered_input()
	check(fighter._movement.tech_time == 0 and fighter._movement.away_time == 0 and fighter._movement.dropped_platform == -1, "Lifecycle clears all recovery buffers and exceptions")
	fighter.respawn()
	check(not fighter._movement.launched, "Respawn ends launch episode")
	await fixture(crucible, Vector3(11.55, 3, 0))
	fighter.input.move_x = 1
	await step(2)
	fighter.input.move_x = -1
	await step(2)
	fighter.input.horizontal_pressed = -1
	await step(1)
	check(fighter._movement.wall_jump_count == 1, "Fresh away within contact grace wall-jumps")
	await fixture(crucible, Vector3(11.55, 3, 0))
	fighter.input.move_x = 1
	await step(2)
	fighter.input.move_x = -1
	await step(9)
	fighter.input.horizontal_pressed = -1
	await step(1)
	check(fighter._movement.wall_jump_count == 0, "Expired wall grace cannot jump from open air")
	await fixture(crucible, Vector3(11.3, 7.9, 0))
	fighter._launch(Vector3(20, 25, 0), Vector2(20,25).length())
	fighter.input.shield_pressed = true
	await step(2)
	check(fighter._movement.tech_count == 1, "Corner resolves at most one impact tech")
	await fixture(flat, Vector3(0, 3, 0))
	var opponent := IBFighter.new()
	world.add_child(opponent)
	opponent.setup(fighter.definition, false, null, stage)
	opponent.set_physics_process(false)
	opponent.global_position = Vector3(1.3, 3, 0)
	await host.get_tree().physics_frame
	fighter._launch(Vector3.RIGHT, 20)
	fighter.input.shield_pressed = true
	fighter.input.horizontal_pressed = -1
	await step(4)
	check(fighter._movement.tech_count == 0 and fighter._movement.wall_jump_count == 0, "Opponent collision is not a recovery surface")
	await fixture(crucible, Vector3(11.3, 3, 0))
	var ai := IBFighterAI.new()
	ai.set_difficulty(4)
	fighter._launch(Vector3.RIGHT, 20)
	fighter._hitstun_time = 0.5
	ai.decide(fighter, fighter, stage, true, DT)
	check(not ai.shield_pressed and not ai.dodge_pressed, "AI does not auto-tech or dodge while stunned")
	fighter._hitstun_time = 0
	ai.decide(fighter, fighter, stage, true, DT)
	check(ai.shield_pressed, "AI deliberately anticipates a post-stun wall impact")
	ai.decide(fighter, fighter, stage, true, DT)
	check(not ai.shield_pressed, "AI tech attempts respect cooldown")
	ai.reset()
	ai.decide(fighter, fighter, stage, false, DT)
	check(not ai.shield_pressed and ai.horizontal_pressed == 0 and not ai.down_pressed, "Disabled/reset AI emits no recovery gestures")
	await fixture(soft_stage(), Vector3(0, 4.02, 0))
	await step(3)
	var target := IBFighter.new()
	world.add_child(target)
	target.setup(fighter.definition, false, null, stage)
	target.set_physics_process(false)
	target.global_position = Vector3(2, 0, 0)
	fighter.set("fixture_foe", target)
	fighter.input = IBFighterAI.new()
	fighter.input.set_difficulty(4)
	await step(30)
	check(fighter.global_position.y < 3.0, "Actual AI physics drops through a slab toward a lower foe")
	await fixture(crucible, Vector3(6, 11.02, 0))
	await step(3)
	target = IBFighter.new()
	world.add_child(target)
	target.setup(fighter.definition, false, null, stage)
	target.set_physics_process(false)
	target.global_position = Vector3(6, 0, 0)
	fighter.set("fixture_foe", target)
	fighter.input = IBFighterAI.new()
	fighter.input.set_difficulty(4)
	fighter._ledge_regrab_cd = 0.0
	await step(120)
	check(fighter.global_position.y < 8.0 and not fighter.is_on_ledge(), "AI exits Crucible roof through its opening without regrabbing")
	# Actual touch ownership routes through the same input sampler, with no added buttons.
	var touch = load("res://icon_brawl/scripts/input/ib_touch_controls.gd").new()
	host.add_child(touch)
	touch.setup([], {})
	touch.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
	touch.size = Vector2(960, 540)
	touch.visible = true
	var region: Rect2 = touch._regions[0].rect
	var center: Vector2 = region.get_center() * touch.size
	var down: Vector2 = center + Vector2(0, region.size.y * touch.size.y * 0.45)
	var shield_region: Rect2 = touch._regions[5].rect
	var shield_point: Vector2 = shield_region.get_center() * touch.size
	intent.reset()
	var first := InputEventScreenTouch.new()
	first.index = 31; first.position = down; first.pressed = true
	touch._input(first); intent.poll()
	check(intent.down_pressed and intent.down_held, "Touch Down produces deliberate gesture edge")
	var second := InputEventScreenTouch.new()
	second.index = 32; second.position = shield_point; second.pressed = true
	touch._input(second); intent.poll()
	check(intent.shield_pressed and intent.down_held, "Independent second finger techs while holding direction")
	second.pressed = false; touch._input(second); intent.poll()
	check(not intent.shield_held and intent.down_held, "Releasing Shield preserves movement ownership")
	var drag := InputEventScreenDrag.new()
	drag.index = 31; drag.position = center
	touch._input(drag); intent.poll()
	drag.position = down; touch._input(drag); intent.poll()
	check(intent.down_pressed, "Returning touch through center rearms Down")
	first.pressed = false; first.canceled = true; touch._input(first); intent.poll()
	check(not intent.down_held, "Canceled movement finger releases Down")
	first.pressed = true; first.canceled = false; touch._input(first)
	second.pressed = true; touch._input(second)
	touch.reset(); intent.reset(); intent.poll()
	check(not intent.down_held and not intent.shield_pressed and touch._fingers.is_empty(), "Touch reset clears owners and recovery edges")
	touch.queue_free()
	await host.get_tree().process_frame
	# Synthetic controller events verify the registered axis/button routes, not device latency.
	var pad := InputEventJoypadMotion.new()
	pad.device = 0; pad.axis = JOY_AXIS_LEFT_Y; pad.axis_value = 0.9
	Input.parse_input_event(pad.duplicate()); Input.flush_buffered_events()
	await host.get_tree().process_frame
	intent.poll()
	check(intent.down_pressed, "Controller Down uses deliberate gesture threshold")
	pad.axis_value = 0; Input.parse_input_event(pad.duplicate()); Input.flush_buffered_events()
	await host.get_tree().process_frame
	intent.poll()
	pad.axis_value = 0.9; Input.parse_input_event(pad.duplicate()); Input.flush_buffered_events()
	await host.get_tree().process_frame
	intent.poll()
	check(intent.down_pressed, "Controller return-to-neutral rearms Down")
	pad.axis_value = 0; Input.parse_input_event(pad.duplicate())
	var shoulder := InputEventJoypadButton.new()
	shoulder.device = 0; shoulder.button_index = JOY_BUTTON_RIGHT_SHOULDER; shoulder.pressed = true
	Input.parse_input_event(shoulder.duplicate()); Input.flush_buffered_events()
	await host.get_tree().process_frame
	intent.poll()
	check(intent.shield_pressed, "Controller right shoulder supplies tech edge")
	shoulder.pressed = false; Input.parse_input_event(shoulder.duplicate())
	world.queue_free()
	await host.get_tree().physics_frame
	print("BRAWL MOVEMENT: %d checks; %d failures" % [checks, failures])
	return failures
