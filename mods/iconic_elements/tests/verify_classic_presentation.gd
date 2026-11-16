extends Node
## Layout and input integration on real Original state; stress snapshots exercise presentation only.
const Catalog = preload("res://mods/iconic_elements/scripts/catalog.gd")
const Match = preload("res://mods/iconic_elements/scripts/match.gd")
const Battle = preload("res://mods/iconic_elements/scripts/battle_view.gd")
const AV = preload("res://mods/iconic_elements/scripts/semantic_av.gd")
const Adapter = preload("res://mods/iconic_elements/scripts/card_adapter.gd")
const ProfileGuard = preload("res://mods/iconic_elements/tests/test_profile_guard.gd")
var failures := 0
var checks := 0
var catalog = Catalog.new()
var capture_dir := ""

func _ready() -> void:
	if not ProfileGuard.require_isolated("Classic Elements UI"):
		AudioMgr.request_quit(2)
		return
	run.call_deferred()

func check(value: bool, label: String) -> void:
	checks += 1
	if not value:
		failures += 1
		push_error("Classic Elements UI: " + label)

## Visual fixtures explicitly drain art between cases. Production causal waits
## intentionally release before cosmetic tails, asserted separately below.
func await_cosmetics(battle: Control) -> void:
	await battle.wait_for_presentations()
	var started := Time.get_ticks_msec()
	while battle._combat_effects_active() and Time.get_ticks_msec() - started < 10000:
		await get_tree().process_frame
	check(not battle._combat_effects_active(), "bounded cosmetic cleanup")

func click_control(control: Control) -> void:
	var motion := InputEventMouseMotion.new()
	motion.position = control.get_global_rect().get_center()
	get_viewport().push_input(motion, true)
	var click := InputEventMouseButton.new()
	click.position = motion.position
	click.global_position = click.position
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	get_viewport().push_input(click, true)
	click = click.duplicate()
	click.pressed = false
	get_viewport().push_input(click, true)

func press_enter(echo: bool = false) -> void:
	var event := InputEventKey.new()
	event.keycode = KEY_ENTER
	event.physical_keycode = KEY_ENTER
	event.pressed = true
	event.echo = echo
	get_viewport().push_input(event, true)
	event = event.duplicate()
	event.pressed = false
	get_viewport().push_input(event, true)

func press_space(echo: bool = false) -> void:
	var event := InputEventKey.new()
	event.keycode = KEY_SPACE
	event.physical_keycode = KEY_SPACE
	event.pressed = true
	event.echo = echo
	get_viewport().push_input(event, true)
	event = event.duplicate()
	event.pressed = false
	get_viewport().push_input(event, true)

func press_tab() -> void:
	var event := InputEventKey.new()
	event.keycode = KEY_TAB
	event.physical_keycode = KEY_TAB
	event.pressed = true
	get_viewport().push_input(event, true)
	event = event.duplicate()
	event.pressed = false
	get_viewport().push_input(event, true)

func stage_rect(battle: Control, control: Control) -> Rect2:
	var global := control.get_global_rect()
	return Rect2(battle._stage.get_global_transform().affine_inverse() * global.position, global.size / battle._stage.scale)

func repeated(id: String, count: int) -> Array:
	var cards: Array = []
	cards.resize(count)
	cards.fill(id)
	return cards

func control_ids(root: Node) -> Array[int]:
	var result: Array[int] = []
	for child: Node in root.get_children():
		if child is Control:
			result.append(child.get_instance_id())
		result.append_array(control_ids(child))
	result.sort()
	return result

func verify_retained_controls(battle: Control) -> void:
	var before := control_ids(battle._content)
	var hand: Control = battle._hands[0].get_card_control(0)
	var creature: Control = battle._unit_controls[1000]
	var scroll: Control = battle._permanent_scrolls[0]
	hand.grab_focus()
	var started := Time.get_ticks_usec()
	for index in 20:
		battle.refresh()
	var elapsed := Time.get_ticks_usec() - started
	check(control_ids(battle._content) == before, "twenty unchanged refreshes retain every board Control instance")
	check(battle._hands[0].get_card_control(0) == hand and battle._unit_controls[1000] == creature and battle._permanent_scrolls[0] == scroll, "hand UID, creature UID and scroll host stay stable")
	check(get_viewport().gui_get_focus_owner() == hand, "refresh retains keyboard focus")
	hand.release_focus()
	print("ELEMENTS RECONCILIATION: %d controls retained across 20 refreshes; %d us total" % [before.size(), elapsed])
	var card: Dictionary = creature.data.duplicate(true)
	card.hp = int(card.get("hp", 1)) + 2
	card.poison = 3
	card.flags = ["immaterial", "airborne", "nocturnal"]
	creature.configure(card, true)
	creature.refresh_presentation()
	check(creature._status_pips.has("poison") and creature._status_pips.poison.count == 3, "retained creature refreshes changed status data")
	for entry: Array in [["immaterial", 10], ["airborne", 9], ["nocturnal", 11]]:
		var pip = creature._status_pips[entry[0]]
		check(pip._orb.visible and pip._orb.texture == Adapter.pip_texture(entry[1]) and creature._stat_band.get_rect().encloses(pip.get_rect()), "%s uses its quanta orb inside the bottom stats bar" % entry[0])
	card.hidden = true
	creature.configure(card, true)
	creature.refresh_presentation()
	check(creature._art.texture == null and creature._title.text.is_empty() and creature._ability.text.is_empty() and not creature._status_pips.poison.visible, "retained control clears all formerly public details when hidden")
	battle.refresh()

func verify_transient_presenters(battle: Control, view: RefCounted) -> void:
	await await_cosmetics(battle)
	const Timing = preload("res://mods/iconic_elements/scripts/presentation_timing.gd")
	check(battle._death_particle_preset != null
		and battle._death_particle_preset._texture_cache != null,
		"permanent destruction warms its smoke texture before the first impact")
	var unordered_turn: Array[Dictionary] = [
		{"type": "quanta", "uid": -1, "presentation_id": "42:mark", "blocks_input": true},
		{"type": "quanta", "uid": 2000, "presentation_id": "42:resources", "blocks_input": true},
		{"type": "attack_target", "source_uid": 1000, "presentation_id": "42:1", "blocks_input": true},
		{"type": "health_change", "target_uid": 1100, "presentation_id": "42:1", "blocks_input": true},
	]
	var ordered_turn: Array[Dictionary] = battle._presentation_ordered_events(unordered_turn)
	check(ordered_turn.map(func(event: Dictionary) -> String: return str(event.type)) \
			== ["quanta", "quanta", "attack_target", "health_change"]
		and int(ordered_turn[0].uid) == -1 and int(ordered_turn[1].uid) == 2000,
		"presentation retains authoritative resource and attack order without a resource tail")
	var pendulum := preload("res://mods/iconic_elements/scripts/card_view.gd").new()
	pendulum.size = Vector2(110, 110)
	var pendulum_card := {"kind": "pillar", "element": 6, "presentation_mark": 7,
		"skills": {"ownattack": "v_pend"}, "flags": []}
	pendulum.configure(pendulum_card)
	add_child(pendulum)
	check(pendulum._generation_orb.visible and pendulum._generation_orb.texture == Adapter.pip_texture(6),
		"pendulum badge starts with its own next generated element")
	pendulum.data["flags"] = ["pendstate"]
	pendulum.refresh_presentation()
	check(pendulum._generation_orb.texture == Adapter.pip_texture(7)
		and pendulum._generation_orb.position.x < pendulum.size.x / 2
		and pendulum._generation_orb.position.y > pendulum.size.y / 2,
		"pendulum badge switches to the owner's Mark at bottom left")
	pendulum.queue_free()
	var acceleration_tile: Control = battle._unit_controls[1000]
	acceleration_tile.data["attack"] = 3
	acceleration_tile.data["hp"] = 10
	acceleration_tile.refresh_presentation()
	var acceleration_impact: Array[Dictionary] = [{"type": "health_change", "target_side": 0,
		"target_uid": 1000, "target_kind": "creature", "amount": -1,
		"hp_after": 9, "attack_after": 5}]
	battle._present_arrived_events(acceleration_impact)
	check(int(acceleration_tile.data.attack) == 5 and int(acceleration_tile.data.hp) == 9
		and acceleration_tile._stats.text == Adapter.stats_bbcode(acceleration_tile.data),
		"Acceleration applies its intermediate ATK gain and HP loss in one impact refresh")
	battle._presented_unit_hp.erase(1000)
	battle.refresh()
	# Resource payment retains the pre-impact field, but the played card is itself an observed
	# source and must enter that retained pose in the same refresh as the hand click. A second
	# rapid play must also enter a pose which was already retained for the first card's effects.
	var displaced_second: Dictionary = view.players[0].creatures.pop_back()
	var displaced_first: Dictionary = view.players[0].creatures.pop_back()
	battle.refresh()
	var spawned: Dictionary = view.cards.etg_v_1603.duplicate(true)
	spawned.merge({"uid": 9900, "slot": int(displaced_first.slot), "can_activate": false,
		"legal_targets": []}, true)
	view.players[0].creatures.append(spawned)
	view._emit_event({"type": "play", "side": 0, "source_uid": 9900,
		"card_id": str(spawned.id), "blocks_input": false})
	view._emit_event({"type": "quanta", "side": 0, "uid": 1, "element": 6,
		"amount": -1, "presentation_id": "spawn", "blocks_input": false})
	battle.refresh()
	check(battle._unit_controls.has(9900) and battle._unit_controls[9900].visible,
		"a creature appears on the field in the same refresh as its play and quanta payment")
	# Consume the first action's events while leaving its retained presentation pose active.
	battle._process_settled_events(battle._refresh_generation)
	var spawned_second: Dictionary = view.cards.etg_v_1603.duplicate(true)
	spawned_second.merge({"uid": 9901, "slot": int(displaced_second.slot), "can_activate": false,
		"legal_targets": []}, true)
	view.players[0].creatures.append(spawned_second)
	view._emit_event({"type": "play", "side": 0, "source_uid": 9901,
		"card_id": str(spawned_second.id), "blocks_input": false})
	view._emit_event({"type": "quanta", "side": 0, "uid": 1, "element": 6,
		"amount": -1, "presentation_id": "spawn_second", "blocks_input": false})
	battle.refresh()
	check(battle._unit_controls.has(9901) and battle._unit_controls[9901].visible,
		"a second rapid creature play enters an already retained board pose immediately")
	await await_cosmetics(battle)
	view.players[0].creatures.pop_back()
	view.players[0].creatures.pop_back()
	view.players[0].creatures.append(displaced_first)
	view.players[0].creatures.append(displaced_second)
	battle.refresh()
	var old_speed := MatchAnimation.speed_index()
	var effect := {"type": "attack_target", "side": 0, "source_side": 0, "target_side": 1,
		"source_uid": 1000, "target_uid": 1100, "source_kind": "creature", "target_kind": "creature", "damage": 8, "element": 7}
	var impact_sound: StringName = &"elements_private/34" if AV.private_enabled() else &"attack_physical"
	for level in [0, 1, 2]:
		MiniGameSettings.set_video(&"tcg", &"animation_speed", level)
		var trace: Dictionary = battle._combat_event_with_positions(effect.duplicate())
		trace.presentation_id = "test:%d" % level
		var hp_after: int = 8 - level
		var health: Dictionary = battle._combat_event_with_positions({"type": "health_change", "side": 1, "target_side": 1,
			"target_uid": 1100, "target_kind": "creature", "amount": -8, "hp_after": 2,
			"presentation_id": trace.presentation_id})
		health.hp_after = hp_after
		AudioMgr._last_played_ms.erase(impact_sound)
		var beat: Array[Dictionary] = [trace, health]
		battle._present_combat_beat(beat)
		check(battle.is_presenting_actions(), "active causal beat locks input")
		check(battle._ability_tracers._arrows.size() == 1 and battle._floating_health.is_empty(),
			"tracer travels before damage text at every speed")
		check(not AudioMgr._last_played_ms.has(impact_sound) and battle._unit_controls[1100].data.hp != hp_after,
			"impact sound and native health wait for tracer arrival")
		if not battle._ability_tracers._arrows.is_empty():
			var arrow: Dictionary = battle._ability_tracers._arrows[0]
			check(is_equal_approx(arrow.total_lifetime, 2.0 * Timing.TRACER_DURATION_SCALE * Timing.DURATION_SCALES[level]),
				"all three Elements speeds scale tracer lifetime")
			check(arrow.color_override == Adapter.element_text_color(7), "native element colors the tracer")
			battle._ability_tracers._process(arrow.travel_time + 0.001)
		check(battle._floating_health.size() == 2 and battle._floating_health.any(func(label: Label) -> bool:
				return label.text == "8") and AudioMgr._last_played_ms.has(impact_sound)
			and battle._unit_controls[1100].data.hp == hp_after,
			"source outcome, target damage, sound and HP update together at arrival")
		check(is_equal_approx(Timing.step_delay(), Timing.STEP_SECONDS[level]), "Elements cadence uses 0.50, 0.25 and 0.05 second delays")
		await get_tree().create_timer(Timing.step_delay() + 0.02).timeout
		check(not battle.is_presenting_actions() and battle._combat_effects_active(), "causal completion releases input while the final tracer tail continues")
		await await_cosmetics(battle)
		check(battle._ability_tracers._arrows.is_empty() and battle._floating_health.is_empty(), "completion includes all combat effects")
	MiniGameSettings.set_video(&"tcg", &"animation_speed", 0)
	# A dying target supplies the queued tracer endpoint, then disappears in the same beat that
	# poison consumes its final HP rather than lingering through the effect tail.
	var removed: Dictionary = view.players[1].creatures.pop_front()
	var old_center: Vector2 = battle._unit_controls[1100].get_global_rect().get_center()
	effect.presentation_id = "death"
	view._emit_event(effect.duplicate())
	view._emit_event({"type": "health_change", "side": 1, "target_side": 1,
		"target_uid": 1100, "target_kind": "creature", "amount": -2, "hp_after": 0,
		"cause": "poison", "presentation_id": "death"})
	view._emit_event({"type": "death", "side": 1, "target_uid": 1100, "presentation_id": "death"})
	battle.refresh()
	for frame in 4:
		await get_tree().process_frame
	check(battle._unit_controls.has(1100) and battle._unit_controls[1100].visible,
		"lethal target remains visible while its tracer travels")
	check(battle._ability_tracers._arrows.size() == 1 and battle._ability_tracers._arrows[0].to_pos.is_equal_approx(
		battle._ability_tracers.get_global_transform().affine_inverse() * old_center), "lethal tracer retains its target position")
	battle._ability_tracers._process(1.0)
	check(not battle._unit_controls[1100].visible and not battle._death_effects.is_empty(),
		"lethal impact removes the retained creature through the common smoke puff")
	await await_cosmetics(battle)
	check(not battle._unit_controls.has(1100), "completed action reconciles native removal")
	view.players[1].creatures.push_front(removed)
	battle.refresh()
	await get_tree().process_frame
	# Deflagration's target remains available as the tracer endpoint, then its grouped permanent
	# control must disappear at impact rather than waiting for the effect tail to reconcile.
	var destroyed_permanent: Dictionary = view.players[1].pillars.pop_front()
	var permanent_uid := int(destroyed_permanent.uid)
	var permanent_tile: Control = battle._unit_controls[permanent_uid]
	view._emit_event({"type": "ability_target", "side": 0, "source_side": 0, "target_side": 1,
		"source_uid": 9902, "target_uid": permanent_uid, "source_kind": "spell",
		"target_kind": "permanent", "damage": 0, "element": 6, "presentation_id": "deflagration"})
	view._emit_event({"type": "death", "side": 1, "target_uid": permanent_uid,
		"presentation_id": "deflagration"})
	battle.refresh()
	for frame in 4:
		await get_tree().process_frame
	check(permanent_tile.visible and not battle._ability_tracers._arrows.is_empty(),
		"Deflagration retains its permanent target while the tracer travels")
	battle._ability_tracers._process(1.0)
	check(not permanent_tile.visible and not battle._unit_controls.has(permanent_uid),
		"Deflagration removes its permanent at tracer impact")
	await await_cosmetics(battle)
	view.players[1].pillars.push_front(destroyed_permanent)
	battle.refresh()
	await get_tree().process_frame
	# A death replacement is a distinct native instance but shares the death impact.
	# The new face must occupy the slot before the smoke/tracer tail completes.
	var phoenix: Dictionary = view.players[1].creatures[0]
	var ash: Dictionary = view.cards.etg_v_1613.duplicate(true)
	ash.merge({"uid": 9905, "slot": int(phoenix.slot), "can_activate": false,
		"legal_targets": []}, true)
	view.players[1].creatures[0] = ash
	view._emit_event({"type": "attack_target", "side": 0, "source_side": 0, "target_side": 1,
		"source_uid": 1000, "target_uid": int(phoenix.uid), "source_kind": "creature",
		"target_kind": "creature", "damage": 3, "element": 6, "presentation_id": "phoenix"})
	view._emit_event({"type": "death", "side": 1, "target_uid": int(phoenix.uid),
		"presentation_id": "phoenix"})
	view._emit_event({"type": "replace", "side": 1, "source_uid": int(phoenix.uid),
		"target_uid": int(ash.uid), "presentation_id": "phoenix"})
	battle.refresh()
	for frame in 4:
		await get_tree().process_frame
	check(battle._unit_controls.has(int(phoenix.uid)) and not battle._unit_controls.has(int(ash.uid)),
		"Phoenix remains the tracer endpoint before its lethal impact")
	battle._ability_tracers._process(1.0)
	check(battle._unit_controls.has(int(ash.uid)) and battle._unit_controls[int(ash.uid)].visible
		and not battle._unit_controls.has(int(phoenix.uid)),
		"Ash replaces Phoenix in the same impact callback without an empty field frame")
	await await_cosmetics(battle)
	view.players[1].creatures[0] = phoenix
	battle.refresh()
	await get_tree().process_frame
	# Ice Shield and Procrastination mutate the attacker during the shield trigger,
	# before the native attack observation. Reconcile that source at tracer arrival.
	var attacker: Dictionary = view.players[0].creatures[0].duplicate(true)
	view.players[0].creatures[0]["frozen"] = 2
	view.players[0].creatures[0]["delayed"] = 1
	var reactive_shield_uid := int(view.players[1].shield.uid)
	view._emit_event({"type": "attack_target", "side": 0, "source_side": 0, "target_side": 1,
		"source_uid": int(attacker.uid), "target_uid": reactive_shield_uid,
		"source_kind": "creature", "target_kind": "shield", "damage": 0,
		"element": int(attacker.element), "source_frozen_after": 3, "source_delayed_after": 2,
		"presentation_id": "reactive_status"})
	battle.refresh()
	for frame in 4:
		await get_tree().process_frame
	var attacker_tile: Control = battle._unit_controls[int(attacker.uid)]
	check(not attacker_tile._state_overlays.has("frozen") and not attacker_tile._state_overlays.has("delayed"),
		"reactive shield status waits while the attack tracer travels")
	battle._ability_tracers._process(1.0)
	check(not attacker_tile._state_overlays.has("frozen") and not attacker_tile._state_overlays.has("delayed")
		and battle._ability_tracers._arrows.any(func(arrow: Dictionary) -> bool:
			return int(arrow.attack_type) == Constants.AttackType.RANGED and not arrow.offset.is_zero_approx()),
		"shield Freeze and Delay launch an offset ranged return tracer before changing the attacker")
	battle._ability_tracers._process(1.0)
	check(attacker_tile._state_overlays.frozen.visible and attacker_tile._state_overlays.delayed.visible
		and int(attacker_tile.data.frozen) == 3 and int(attacker_tile.data.delayed) == 2,
		"Freeze and Delay overlays apply when the shield return tracer reaches the attacker")
	await await_cosmetics(battle)
	var charge_shield: Control = battle._unit_controls[reactive_shield_uid]
	charge_shield.data["charges"] = 4
	charge_shield.refresh_presentation()
	for expected_charges: int in [3, 2]:
		var charge_impact := {"type": "attack_target", "side": 0, "source_side": 0,
			"target_side": 1, "source_uid": int(attacker.uid), "target_uid": reactive_shield_uid,
			"source_kind": "creature", "target_kind": "shield", "damage": 0,
			"target_charges_after": expected_charges, "presentation_id": "charge_%d" % expected_charges}
		var charge_group: Array[Dictionary] = [charge_impact]
		battle._present_trace_arrival(charge_group, charge_group)
		check(int(charge_shield.data.charges) == expected_charges
			and charge_shield._stats.text.begins_with("[color=white]%dx | [/color]" % expected_charges),
			"charge shields repaint count %d at that attack's impact" % expected_charges)
	view.players[0].creatures[0] = attacker
	battle.refresh()
	await get_tree().process_frame
	# Skull Shield kills/replaces its attacker inside the same native group. The
	# replacement must not enter the retained snapshot before that attack is shown.
	var original_attacker: Dictionary = view.players[0].creatures[0]
	var skeleton: Dictionary = view.cards.etg_v_1206.duplicate(true)
	skeleton.merge({"uid": 9000, "slot": int(original_attacker.slot), "can_activate": false, "legal_targets": []}, true)
	view.players[0].creatures[0] = skeleton
	var old_fire := int(view.players[0].quanta.get(6, view.players[0].quanta.get("6", 0)))
	view.players[0].quanta[6] = old_fire + 3
	var shield_uid := int(view.players[1].shield.uid)
	view._emit_event({"type": "attack_target", "side": 0, "source_side": 0, "target_side": 1,
		"source_uid": int(original_attacker.uid), "target_uid": shield_uid, "source_kind": "creature",
		"target_kind": "shield", "damage": 0, "element": int(original_attacker.element), "presentation_id": "skull"})
	view._emit_event({"type": "death", "side": 0, "target_uid": int(original_attacker.uid), "presentation_id": "skull"})
	view._emit_event({"type": "quanta", "side": 0, "uid": int(original_attacker.uid), "element": 6, "amount": 3})
	battle.refresh()
	check(battle._unit_controls.has(int(original_attacker.uid)) and not battle._unit_controls.has(9000),
		"Skull Shield retains the attacking creature instead of exposing its Skeleton replacement early")
	check(int(battle._display_player(0).quanta.get(6, 0)) == old_fire,
		"quanta and next-turn state remain on the presented snapshot during combat")
	for frame in 4:
		await get_tree().process_frame
	check(not battle._ability_tracers._arrows.is_empty(), "Skull Shield attack tracer starts while the original attacker is retained")
	await await_cosmetics(battle)
	check(battle._unit_controls.has(9000) and not battle._unit_controls.has(int(original_attacker.uid)),
		"Skeleton replacement reconciles after the attack presentation")
	view.players[0].creatures[0] = original_attacker
	battle.refresh()
	await get_tree().process_frame
	var retaliation_attack: Dictionary = battle._combat_event_with_positions({"type": "attack_target",
		"source_side": 0, "target_side": 1, "source_uid": 1000, "target_uid": 1100,
		"source_kind": "creature", "target_kind": "creature", "damage": 3, "element": 4})
	var retaliation_hit: Dictionary = battle._combat_event_with_positions({"type": "health_change",
		"source_side": 0, "target_side": 1, "source_uid": 1000, "target_uid": 1100,
		"target_kind": "creature", "amount": -3, "hp_after": 4, "cause": "attack"})
	var return_hit: Dictionary = battle._combat_event_with_positions({"type": "health_change",
		"source_side": 1, "target_side": 0, "source_uid": 1100, "target_uid": 1000,
		"source_kind": "creature", "target_kind": "creature", "amount": -2, "hp_after": 0,
		"cause": "ability", "element": 4})
	var return_death: Dictionary = battle._combat_event_with_positions({"type": "death",
		"side": 0, "target_uid": 1000})
	var retaliation_group: Array[Dictionary] = [retaliation_attack, retaliation_hit, return_hit, return_death]
	battle._present_combat_beat(retaliation_group)
	battle._ability_tracers._process(1.0)
	check(battle._floating_health.size() == 2 and battle._ability_tracers._arrows.size() >= 2
		and battle._ability_tracers._arrows.any(func(arrow: Dictionary) -> bool:
			return int(arrow.attack_type) == Constants.AttackType.MELEE and not arrow.offset.is_zero_approx())
		and battle._unit_controls[1000].visible,
		"attack arrival applies target impact and launches retaliation before attacker death")
	battle._ability_tracers._process(1.0)
	check(not battle._unit_controls[1000].visible and not battle._death_effects.is_empty(),
		"retaliation arrival applies return damage and smoke death without an internal pacing delay")
	await await_cosmetics(battle)
	battle.refresh()
	await get_tree().process_frame
	var dodge := effect.duplicate()
	dodge.damage = 0
	dodge.outcome = "dodge"
	AudioMgr._last_played_ms.erase(&"elements_private/34")
	AudioMgr._last_played_ms.erase(&"attack_miss")
	AudioMgr._last_played_ms.erase(&"attack_physical")
	battle._show_ability_tracer(battle._combat_event_with_positions(dodge))
	if not battle._ability_tracers._arrows.is_empty():
		battle._ability_tracers._process(1.0)
	check(AudioMgr._last_played_ms.has(&"attack_miss") == not AV.private_enabled()
		and not AudioMgr._last_played_ms.has(&"attack_physical") and not AudioMgr._last_played_ms.has(&"elements_private/34"),
		"dodge preserves private original silence or public fallback miss, without a hit cue")
	check(battle._floating_health[0].text == "MISS", "dodge displays MISS")
	await await_cosmetics(battle)
	var landed := effect.duplicate()
	landed.damage = 5
	landed.outcome = "hit"
	battle._show_ability_tracer(battle._combat_event_with_positions(landed))
	if not battle._ability_tracers._arrows.is_empty():
		battle._ability_tracers._process(1.0)
	check(battle._floating_health[0].text == "5", "attacking creature displays actual post-reduction damage")
	await await_cosmetics(battle)
	var blocked := effect.duplicate()
	blocked.damage = 0
	blocked.outcome = "hit"
	blocked.target_kind = "shield"
	battle._show_ability_tracer(battle._combat_event_with_positions(blocked))
	battle._ability_tracers._process(1.0)
	check(battle._floating_health[0].text == "MISS", "full shield blocks display MISS on the attacking creature")
	await await_cosmetics(battle)
	var creature: Control = battle._unit_controls[1000]
	var saved: Dictionary = creature.data.duplicate(true)
	var current: Dictionary = view.find_unit(0, 1000)
	var saved_current := current.duplicate(true)
	creature.data["skills"] = {"cast": "v_poison 1"}
	creature.data["abilities"] = [{"event": "Cast", "names": ["Poison"]}]
	creature.data["cast_cost"] = 2
	creature.refresh_presentation()
	current["skills"] = {}
	current["abilities"] = []
	current["poison"] = int(creature.data.get("poison", 0)) + 2
	battle._apply_presented_unit_state(0, 1000, [], current.duplicate(true))
	check(creature._ability.text.is_empty() and not creature._ability.visible,
		"stripping native abilities clears the entire retained caption including its cost")
	check(not battle._ability_tracers.is_idle(), "gained poison starts a target-local debuff animation")
	current.clear()
	current.merge(saved_current, true)
	creature.configure(saved, true)
	creature.refresh_presentation()
	await await_cosmetics(battle)
	var nondamage := effect.duplicate()
	nondamage.type = "ability_target"
	nondamage.damage = 0
	battle._show_ability_tracer(battle._combat_event_with_positions(nondamage))
	check(battle._ability_tracers._arrows.size() == 1, "non-damaging abilities remain visible at every speed")
	await await_cosmetics(battle)
	var self_buff := nondamage.duplicate()
	self_buff.target_uid = self_buff.source_uid
	self_buff.target_side = self_buff.source_side
	self_buff.blocks_input = false
	var buff_arrival := {"count": 0}
	battle._show_ability_tracer(battle._combat_event_with_positions(self_buff),
		func() -> void: buff_arrival.count += 1)
	var buff_arrow: Dictionary = battle._ability_tracers._arrows[0]
	check(buff_arrow.suppress_tracer and buff_arrow.impact_preset != null
		and str(buff_arrow.impact_preset.preset_id) == "common_buff_rise"
		and buff_arrow.impact_preset.base_color == Adapter.element_text_color(int(self_buff.element)),
		"self-buffs use the common buff rise impact tinted to elemental quanta color")
	check(buff_arrival.count == 1 and is_zero_approx(float(buff_arrow.travel_time)),
		"self-buff impact and stat reconciliation do not wait on an invisible tracer")
	battle._blocking_sequence_active = false
	check(battle._my_turn(), "manual animation tails leave the active player actionable")
	await await_cosmetics(battle)
	var fan_source: Vector2 = battle._identities[0].get_global_rect().get_center()
	var fan_group: Array[Dictionary] = [
		{"type": "health_change", "cause": "ability", "amount": -3, "source_side": 0,
			"target_uid": 1100, "target_kind": "creature", "source_position": fan_source,
			"target_position": battle._unit_controls[1100].get_global_rect().get_center(), "element": 6},
		{"type": "health_change", "cause": "ability", "amount": -3, "source_side": 0,
			"target_uid": 2, "target_kind": "player", "source_position": fan_source,
			"target_position": battle._identities[1].get_global_rect().get_center(), "element": 6},
	]
	battle._present_combat_beat(fan_group)
	check(battle._ability_tracers._arrows.size() == 2 and battle._floating_health.is_empty(),
		"AOE ability damage fans simultaneous tracers before showing damage")
	battle._ability_tracers._process(1.0)
	check(battle._floating_health.size() == 2, "AOE damage text appears when the fan-out tracers arrive")
	await await_cosmetics(battle)
	var split_native_groups: Array[Dictionary] = []
	for index in fan_group.size():
		var split_event := fan_group[index].duplicate(true)
		split_event.presentation_id = "fanout:%d" % (index + 1)
		split_event.hp_after = 1
		split_native_groups.append(split_event)
		battle._pending_combat_events.append(split_event)
	battle._drain_combat_events()
	for frame in 4:
		await get_tree().process_frame
	check(battle._ability_tracers._arrows.size() == 1,
		"distinct native causal groups retain ordered arrivals rather than merging recursive effects")
	await await_cosmetics(battle)
	view._emit_event({"type": "play", "side": 0, "card_id": "etg_v_1603"})
	view._emit_event({"type": "play", "side": 1, "card_id": "etg_v_1701"})
	battle.refresh()
	for frame in 4:
		await get_tree().process_frame
	var flash: Control = battle._support._opponent_flash_stack.back()
	check(flash.size == battle._hands[0].get_card_control(0).size, "opponent flash matches hand card size")
	check(flash.get_child(0).get_script() == preload("res://mods/iconic_elements/scripts/card_view.gd"), "flash uses the same card face")
	battle._support.flash_card(false, Adapter.make_instance(view.cards.etg_v_1502))
	check(battle._support._opponent_flash_stack.size() == 2 and battle._support._opponent_flash_stack[1].position.y == Timing.HAND_STEP,
		"opponent plays retain fixed title spacing")
	check(battle._support._player_card_flash_slot == null, "own plays do not cover the hand")
	# Inspection refreshes while the mouse stays on a retained creature.
	var tile = battle._unit_controls[1100]
	tile._hovered = true
	tile.data = tile.data.duplicate(true)
	tile.data.description = "Current equipped ability."
	tile.refresh_presentation()
	check(battle._preview._creature_panel._atk_ability_text.text.contains("Current equipped ability."), "hover refreshes live instance ability text")
	tile._hovered = false
	battle._preview.hide_preview()
	await capture("opponent-flash-and-ability-tracer")
	MiniGameSettings.set_video(&"tcg", &"animation_speed", old_speed)

func mount(engine: RefCounted, side: int) -> Control:
	var battle := Battle.new()
	battle.configure(catalog, engine, side, true)
	add_child(battle)
	return battle

func capture(suffix: String) -> void:
	if capture_dir.is_empty() or DisplayServer.get_name() == "headless":
		return
	for i in 10:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(capture_dir.path_join(suffix + ".png"))

func run() -> void:
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--ie-capture="):
			capture_dir = arg.trim_prefix("--ie-capture=")
	catalog.rebuild(CardDatabase.get_all_cards())
	ProfileMgr.create_profile("Classic Elementalist", "res://icons_tcg/data/test/test_player_deck.tres")
	ProfileMgr.set_profile_picture(&"mg_fire_mage_mik")
	var engine = Match.new()
	check(engine.start(catalog.cards, [repeated("etg_v_1600", 40), catalog.starter_deck(7)], [6, 7], 27, 0), "native fixture starts")
	check(not engine._move_blocks_input({"last_move": {"type": "cast"}}, {"type": "cast"})
		and engine._move_blocks_input({"last_move": {"type": "end_turn"}}, {"type": "end_turn"}),
		"manual casts are nonblocking while end-turn resolution remains an input barrier")
	var portrait: String = engine.players[1].portrait_card_id
	var deck_portrait := Adapter.deck_portrait_id(catalog.cards, catalog.starter_deck(7))
	check(portrait == str(deck_portrait), "opponent portrait comes from shared deck portrait selection")
	var battle := mount(engine, 0)
	check(battle._coin_flip_presenting, "opening toss blocks actions until its winner is shown")
	await get_tree().process_frame
	var coin_banner: Control = battle.find_child("CoinFlipBanner", true, false)
	check(coin_banner != null and is_equal_approx(coin_banner.anchor_top, 1.0 / 3.0)
		and is_equal_approx(coin_banner.anchor_bottom, 2.0 / 3.0),
		"opening toss uses the translucent horizontal middle-third banner")
	check(CoinFlipOverlay.SPIN_DURATION == 2.0 and CoinFlipOverlay.RESULT_DURATION == 1.0,
		"opening toss spends two seconds spinning and one second on its result")
	var coin_overlay := coin_banner.get_parent() as CoinFlipOverlay if coin_banner != null else null
	check(coin_overlay != null and coin_overlay.face_textures == [
		Constants.get_living_type_icon(Constants.LivingType.LIVING),
		Constants.get_living_type_icon(Constants.LivingType.UNDEAD),
	] and coin_overlay._face_icon.visible,
		"Elements coin faces use the Icons TCG Living and Undead icons")
	var submitted: Array = []
	battle.action_requested.connect(func(action: Dictionary) -> void:
		submitted.append(action.duplicate())
		check(engine.apply_action(0, action), "visible hand/end input resolves through native legality")
		battle.refresh())
	await await_cosmetics(battle)
	await get_tree().process_frame
	check(battle._combat_log is CombatLogController, "shared top bar remains")
	check(battle._end_button.get_global_rect().position.x < 12 and battle._combat_log.get_global_rect().encloses(battle._end_button.get_global_rect()), "DONE action occupies the top-left of the shared bar")
	check(battle._end_button.text == "DONE (spacebar)", "active turn names the Spacebar shortcut on the DONE button")
	for control: Control in [battle._combat_log._toggle_btn, battle._combat_log._preview_label, battle._combat_log._speed_btn, battle._combat_log._sound_btn, battle._combat_log._exit_btn]:
		check(not control.get_global_rect().intersects(battle._end_button.get_global_rect()), "left END action leaves log and right-side controls uncovered")
	var log_group: Rect2 = battle._combat_log._toggle_btn.get_global_rect().merge(battle._combat_log._preview_label.get_global_rect())
	check(absf(log_group.get_center().x - get_viewport().get_visible_rect().get_center().x) < 32, "log toggle and summary occupy the center of the top bar")
	press_tab()
	check(battle._combat_log._is_expanded, "Tab opens the combat log before focus navigation consumes it")
	press_tab()
	check(not battle._combat_log._is_expanded, "Tab closes the combat log")
	await get_tree().create_timer(0.2).timeout
	var speed_before := MiniGameSettings.video_index(&"tcg", &"animation_speed")
	check(battle._combat_log._speed_btn._label.text == str({0: ">", 1: ">>", 2: ">>>"}[speed_before])
		and not battle._combat_log._speed_btn._label.text.contains("×"), "speed control uses the shared Icons TCG chevron presentation")
	click_control(battle._combat_log._speed_btn)
	await get_tree().process_frame
	check(MiniGameSettings.video_index(&"tcg", &"animation_speed") == posmod(speed_before + 1, 3), "speed button cycles Elements speeds 1, 2 and 3")
	MiniGameSettings.set_video(&"tcg", &"animation_speed", speed_before)
	check(battle._combat_log._toggle_btn.get_global_rect().position.x > battle._end_button.get_global_rect().end.x, "centered combat log remains clear of END")
	check(battle._identities[0] is IdentitySquare and battle._identities[1] is IdentitySquare, "both identities reuse shared squares")
	engine.players[1]["cloaked"] = true
	battle.refresh()
	await get_tree().process_frame
	await get_tree().process_frame
	var cloak_label := battle.find_child("CloakedLabel1", true, false) as Label
	var creature_fog := battle.find_child("CloakFog1Creatures", true, false) as Control
	var permanent_fog := battle.find_child("CloakFog1Permanents", true, false) as Control
	var fog_particles := creature_fog.get_node_or_null("DarknessFogParticles") as CPUParticles2D \
		if creature_fog != null else null
	check(cloak_label != null and cloak_label.text == "CLOAKED"
		and cloak_label.get_theme_font_size("font_size") == 66
		and cloak_label.get_theme_color("font_color") == Color.WHITE
		and cloak_label.get_theme_constant("outline_size") >= 10,
		"Cloak announces itself in oversized glowing white text")
	check(creature_fog != null and permanent_fog != null and fog_particles != null
		and fog_particles.emitting and not fog_particles.one_shot
		and fog_particles.emission_rect_extents.is_equal_approx(creature_fog.size * 0.5)
		and fog_particles.scale_amount_min >= 5.0
		and fog_particles.material.blend_mode == CanvasItemMaterial.BLEND_MODE_MIX,
		"Cloak fills both concealed field zones with persistent giant Darkness-particle fog")
	check(battle._tracer_source_occlusion({"source_side":1,"source_position":creature_fog.get_global_rect().get_center()}) == creature_fog.get_global_rect(),
		"damage tracer geometry hides the concealed origin until the Cloak zone edge")
	engine.players[1]["cloaked"] = false
	battle.refresh()
	await get_tree().process_frame
	engine.players[1]["deck_name"] = "Water Starter"
	battle.refresh()
	battle._identities[1].identity_clicked.emit(false)
	await get_tree().process_frame
	var profile_popup: StyledConfirmDialog = null
	for child: Node in battle.find_children("*", "StyledConfirmDialog", true, false):
		if child is StyledConfirmDialog:
			profile_popup = child
	var popup_texts: Array[String] = []
	if profile_popup != null:
		for node: Node in profile_popup.find_children("*", "Label", true, false):
			var label := node as Label
			popup_texts.append(label.text)
	check(profile_popup != null and "Water Starter" in popup_texts,
		"idle profile-square clicks open the full deck name popup")
	if profile_popup != null:
		profile_popup.canceled.emit()
	await get_tree().process_frame
	var attacker_side := int(engine.turn)
	var target_side := 1 - attacker_side
	var original_creatures: Array = engine.players[attacker_side].creatures.duplicate(true)
	var original_weapon: Dictionary = engine.players[attacker_side].weapon.duplicate(true)
	var original_return_creatures: Array = engine.players[target_side].creatures.duplicate(true)
	var original_return_weapon: Dictionary = engine.players[target_side].weapon.duplicate(true)
	engine.players[attacker_side]["creatures"] = [
		{"attack": 7, "frozen": 0, "delayed": 0},
		{"attack": 11, "frozen": 1, "delayed": 0},
		{"attack": 5, "frozen": 0, "delayed": 2},
	]
	engine.players[attacker_side]["weapon"] = {"attack": 3, "frozen": 0, "delayed": 0, "kind": "weapon"}
	check(battle._raw_incoming_creature_damage(target_side) == 10,
		"raw HP forecast sums every attack-ready creature and the equipped weapon")
	battle._identities[target_side].set_damage_preview(10, 6)
	check(battle._identities[target_side]._hp_damage_preview.visible
		and battle._identities[target_side]._hp_damage_preview.anchor_right > battle._identities[target_side]._hp_damage_preview.anchor_left,
		"incoming raw damage paints a yellow segment on the identity HP bar")
	check(battle._identities[target_side]._hp_actual_damage_preview.visible
		and battle._identities[target_side]._hp_actual_damage_preview.anchor_left
			> battle._identities[target_side]._hp_damage_preview.anchor_left
		and battle._identities[target_side]._hp_damage_preview.anchor_right
			== battle._identities[target_side]._hp_actual_damage_preview.anchor_left,
		"post-mitigation damage paints an adjacent orange segment after the prevented yellow portion")
	battle._identities[target_side].set_damage_preview(8, 8)
	check(not battle._identities[target_side]._hp_damage_preview.visible
		and battle._identities[target_side]._hp_actual_damage_preview.visible
		and battle._identities[target_side]._hp_actual_damage_preview.anchor_top == 0.0,
		"equal raw and delivered forecasts collapse to one full-height orange bar")
	var forecast_identity: IdentitySquare = battle._identities[target_side]
	for forecast_case: Array in [
		[100, 10, 6, true, true],
		[100, 8, 8, false, true],
		[100, 10, 0, true, false],
		[20, 30, 6, true, true],
		[20, 30, 25, false, true],
		[0, 10, 6, false, false],
		[100, 0, 0, false, false],
	]:
		forecast_identity.update_hp(forecast_case[0], 100)
		forecast_identity.set_damage_preview(forecast_case[1], forecast_case[2])
		var green := forecast_identity._hp_bar_fill.get_rect()
		var yellow := forecast_identity._hp_damage_preview.get_rect()
		var orange := forecast_identity._hp_actual_damage_preview.get_rect()
		check(is_equal_approx(green.position.y, yellow.position.y)
			and is_equal_approx(yellow.position.y, orange.position.y)
			and is_equal_approx(green.size.y, yellow.size.y)
			and is_equal_approx(yellow.size.y, orange.size.y)
			and is_equal_approx(green.end.x, yellow.position.x)
			and is_equal_approx(yellow.end.x, orange.position.x)
			and is_equal_approx(orange.end.x,
				forecast_identity._hp_bar_bg.size.x * float(forecast_case[0]) / 100.0)
			and forecast_identity._hp_damage_preview.visible == forecast_case[3]
			and forecast_identity._hp_actual_damage_preview.visible == forecast_case[4],
			"forecast stays contiguous and full-height at HP %d, raw %d, delivered %d" % forecast_case.slice(0, 3))
	forecast_identity.set_damage_preview(10)
	check(forecast_identity._hp_damage_preview.visible
		and not forecast_identity._hp_actual_damage_preview.visible,
		"raw-only consumers retain a full-height yellow forecast")
	battle._identities[target_side].update_hp(20, 100)
	check(battle._identities[target_side]._fill_style.bg_color.is_equal_approx(
		Color(IdentitySquare.HP_GREEN, IdentitySquare.HP_BAR_FILL_ALPHA)),
		"Iconic Elements identity HP remains green at low health so its yellow forecast stays distinct")
	engine.players[attacker_side]["creatures"] = [{"attack": 13, "frozen": 0, "delayed": 0}]
	engine.players[attacker_side]["weapon"] = {}
	engine.players[target_side]["creatures"] = [{"attack": 4, "frozen": 0, "delayed": 0}]
	engine.players[target_side]["weapon"] = {"attack": 2, "frozen": 0, "delayed": 0, "kind": "weapon"}
	battle._process(0.0)
	check(battle._identities[target_side]._preview_damage == 13
		and battle._identities[attacker_side]._preview_damage == 6,
		"both identity damage forecasts stay live regardless of which player has the active turn")
	battle._blocking_sequence_active = true
	engine.players[attacker_side]["creatures"] = []
	battle._process(0.0)
	check(battle._identities[target_side]._preview_damage == 13
		and battle._identities[attacker_side]._preview_damage == 6,
		"both identity damage forecasts remain visible throughout the automatic attack presentation")
	battle._blocking_sequence_active = false
	engine.players[attacker_side]["creatures"] = original_creatures
	engine.players[attacker_side]["weapon"] = original_weapon
	engine.players[target_side]["creatures"] = original_return_creatures
	engine.players[target_side]["weapon"] = original_return_weapon
	battle._process(0.0)
	battle.refresh()
	check(battle._identities[0]._profile_source == ProfileMgr.get_picture_source_texture(ProfileMgr.get_profile_picture()), "player identity uses selected profile picture")
	check(battle._identities[1]._profile_source == Adapter.detail_art(engine.cards[portrait]), "opponent identity uses deck artwork")
	check(battle._identities[0].position.y > battle._content.get_node("Quanta0").position.y and battle._identities[0].position.x < 200, "player portrait below left quanta")
	check(battle._identities[1].position.y < battle._content.get_node("Quanta1").position.y and battle._identities[1].position.x > 1300, "opponent portrait above right quanta")
	check(battle._identities[0].position.x == 12 and battle._identities[1].get_rect().end.x == 1588, "identity squares sit against their screen-edge side of each identity section")
	for side in 2:
		var deck: Control = battle._content.get_node("Deck%d" % side)
		var grave: Button = battle._widgets["graveyard:%d" % side]
		check(deck.size.y == grave.size.y and (deck.position.x > battle._identities[side].position.x) == (side == 0), "deck and graveyard split the space inward from each identity")
		check(grave.get_theme_font_size("font_size") == 42, "graveyard skull fills its utility card")
		for kind: String in ["weapon", "shield"]:
			var icon: TextureRect = battle._widgets["equipment_icon:%d:%s" % [side, kind]]
			check(icon.size == Vector2(90, 90), "empty %s slot scales with its expanded square without a text label" % kind)
	check(battle._widgets["quanta:0:7"].position.y > battle._widgets["quanta:0:1"].position.y, "second quanta column begins half a row below the first")
	var fire_amount := int(engine.players[0].quanta.get(6, 0))
	check(battle._widgets["quanta:0:6"].size == Vector2(40, 40)
		and is_equal_approx(battle._widgets["quanta:0:6"].get_rect().get_center().x,
			battle._widgets["quanta_meter:0:6"].position.x)
		and is_equal_approx(battle._widgets["quanta_meter:0:6"].progress, minf(1.0, float(fire_amount) / 75.0)),
		"quanta orbs stand taller than and bisect the cell edge while border progress uses the 75-quanta cap")
	var quanta_panel: Control = battle._content.get_node("Quanta0")
	check(quanta_panel.get_rect().encloses(battle._widgets["quanta:0:1"].get_rect())
		and battle._widgets["quanta_meter:0:1"].size == Vector2(100, 34),
		"compact padded quanta cells keep their enlarged orbs inside the panel")
	var completion_meter = battle._widgets["quanta_meter:0:1"]
	completion_meter.configure(74, Adapter.element_text_color(1))
	check(not completion_meter.completion_edge_visible(), "quanta progress leaves its right edge open below the 75-quanta cap")
	completion_meter.configure(75, Adapter.element_text_color(1))
	check(completion_meter.completion_edge_visible(), "quanta progress connects its right edge only at the 75-quanta cap")
	completion_meter.configure(int(engine.players[0].quanta.get(1, 0)), Adapter.element_text_color(1))
	var mark_frame: Control = battle._content.get_node("Mark0")
	var spell_trace: Dictionary = battle._combat_event_with_positions({"type": "ability_target",
		"source_side": 0, "target_side": 1, "source_uid": 3999, "target_uid": 2,
		"source_kind": "spell", "target_kind": "player", "damage": 3, "element": 6})
	check(spell_trace.get("source_position") is Vector2
		and (spell_trace.source_position as Vector2).is_equal_approx(mark_frame.get_global_rect().get_center()),
		"hand-spell tracers originate at the casting player's Mark square")
	mark_frame.mouse_entered.emit()
	await get_tree().process_frame
	var mark_presentation: Variant = battle._preview._creature_panel.get_presentation()
	check(battle._preview.is_preview_visible()
		and mark_presentation != null and mark_presentation.title == "Mark of Fire",
		"hovering the Mark square previews its matching Mark card")
	mark_frame.mouse_exited.emit()
	engine.players[0].graveyard = [engine.cards.etg_v_1502]
	battle.refresh()
	battle._open_graveyard(0)
	await get_tree().process_frame
	check(battle._graveyard_menu.visible and battle._graveyard_menu._card_browser != null and battle._graveyard_menu._card_browser._visible_cards.size() == 1, "graveyard button opens the reused filtered card browser")
	battle._close_graveyard()
	check(battle._hands[0].position.x > 1360 and battle._hands[0].position.y > 420 and battle._hands[1].position.x < 200 and battle._hands[1].position.y < 20, "hands occupy opposite corners")
	check(is_equal_approx(battle._content.get_node("HandSection0").size.x / battle._content.get_node("Quanta0").size.x, 212.0 / 282.0), "hand width retains the intended narrow edge column")
	check(battle.get_node_or_null("HandPopup") == null, "no sliding hand overlay obscures the board")
	for side in 2:
		check(battle._hands[side].card_count() == 7, "all opening hand cards remain represented")
		for index in 7:
			var tile: Button = battle._hands[side].get_card_control(index)
			check(is_equal_approx(tile.size.x, tile.size.y), "hand cards stay square")
			if side == 1:
				check(tile.data.get("hidden", false) and tile._art.texture == null and tile._cost.text.is_empty() and tile._ability.text.is_empty(), "unrevealed hand leaks no art, cost or ability")
	# Hit the exposed title of the first overlapped card through actual GUI input.
	var first_tile: Button = battle._hands[0].get_card_control(0)
	var second_tile: Button = battle._hands[0].get_card_control(1)
	var hand_probe := preload("res://mods/iconic_elements/scripts/vertical_hand.gd").new()
	hand_probe.size = battle._hands[0].size
	add_child(hand_probe)
	var cards: Array = []
	for index in 8:
		cards.append({"uid": 7000 + index, "name": "Layer test", "flags": ["airborne"], "delayed": 1})
	for count in [2, 3, 7, 8]:
		hand_probe.update_cards(cards.slice(0, count))
		check(is_equal_approx(hand_probe.get_card_control(1).position.y, 38.0), "hand spacing stays fixed at %d cards" % count)
		var lower = hand_probe.get_card_control(0)
		check(lower._status_pips.airborne.z_index == 0 and lower._state_overlays.delayed.z_index > lower._title.z_index,
			"delay stays above every decoration within its card square")
	hand_probe.queue_free()
	check(first_tile._cost.text.is_empty(), "zero-cost hand cards omit the cost")
	check(first_tile._title.get_theme_color("font_color") == Adapter.PLAYABLE_GOLD, "native playable hand titles are gold")
	var motion := InputEventMouseMotion.new()
	motion.position = first_tile.get_global_rect().position + Vector2(12, 7)
	get_viewport().push_input(motion, true)
	var click := InputEventMouseButton.new()
	click.position = motion.position
	click.global_position = click.position
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	get_viewport().push_input(click, true)
	click = click.duplicate()
	click.pressed = false
	get_viewport().push_input(click, true)
	await get_tree().process_frame
	check(submitted.size() == 1 and submitted[0].type == "play" and engine.players[0].pillars.size() == 1, "square hand click plays the matching original card")
	check(battle._hands[0].get_card_control(0) == second_tile, "playing a card retains the next hand UID while its current index shifts")
	check(not battle._preview.is_preview_visible(), "desktop card clicks stay dedicated to their gameplay action")
	if engine.players[0].pillars.is_empty():
		AudioMgr.request_quit(1)
		return
	var source_uid: int = engine.players[0].pillars[0].uid
	battle._show_hover_preview(battle._unit_controls[source_uid].data, battle._unit_controls[source_uid].get_global_rect().get_center())
	await get_tree().process_frame
	check(battle._preview.is_preview_visible() and not battle._preview._creature_panel._atk_ability_text.text.is_empty(), "hover opens the complete rules preview without consuming a board click")
	var hover_rect: Rect2 = battle._preview.get_preview_rect()
	var cursor := get_viewport().get_mouse_position()
	check(not hover_rect.has_point(cursor) and (hover_rect.position - cursor).length() >= 19.0,
		"hover details float beside the cursor without covering it")
	battle._preview.hide_preview()
	check(battle._unit_controls[source_uid]._ability.position.y > battle._unit_controls[source_uid].size.y,
		"field ability caption floats beneath its square")
	check(battle._unit_controls[source_uid]._ability.get_theme_stylebox("normal") is StyleBoxEmpty,
		"field ability caption has no translucent backing bar")
	click_control(battle._end_button)
	check(battle._hands[0].visible and battle._hands[1].visible and battle._end_button.disabled, "hands persist throughout opponent turn")
	check(engine.players[1].portrait_card_id == portrait and engine.view_for_side(1).players[1].portrait_card_id == portrait, "portrait metadata survives native actions and public views")
	await get_tree().process_frame
	await get_tree().process_frame
	var quanta_deadline := Time.get_ticks_msec() + 2000
	while battle._floating_quanta.size() < 2 and Time.get_ticks_msec() < quanta_deadline:
		await get_tree().process_frame
	check(battle._floating_quanta.size() == 2, "pillar and Mark each produce one resource flash")
	var opponent_revision: int = engine.revision
	press_space()
	check(engine.revision == opponent_revision, "Spacebar cannot act during the opponent turn")
	engine.end_turn(1, 0)
	battle.refresh()
	await await_cosmetics(battle)
	var before_keyboard: int = engine.revision
	var input := LineEdit.new()
	battle.add_child(input)
	input.grab_focus()
	press_space()
	check(engine.revision == before_keyboard, "Spacebar in a focused text field never ends the turn")
	input.release_focus()
	input.queue_free()
	var popup := StyledConfirmDialog.new()
	popup.setup("INPUT TEST", "", "CLOSE", "CANCEL")
	battle.add_child(popup)
	popup.popup()
	await get_tree().process_frame
	press_space()
	check(engine.revision == before_keyboard, "Spacebar in a modal never leaks through to DONE")
	popup.queue_free()
	await get_tree().process_frame
	var sibling_popup := StyledConfirmDialog.new()
	sibling_popup.setup("PVP STATUS", "", "CLOSE", "CANCEL")
	add_child(sibling_popup)
	sibling_popup.popup()
	await get_tree().process_frame
	press_space()
	check(engine.revision == before_keyboard, "Spacebar cannot end the turn behind a parent-owned PVP modal")
	sibling_popup.queue_free()
	await get_tree().process_frame
	battle._hands[0].get_card_control(0).grab_focus()
	press_space(true)
	check(engine.revision == before_keyboard, "held Spacebar does not repeat the turn action")
	press_space()
	check(engine.turn == 1 and submitted.back().type == "end_turn", "Spacebar routes DONE even when a hand card owns keyboard focus")
	engine.end_turn(1, 0)
	battle.refresh()
	await await_cosmetics(battle)
	check(engine.players[0].hand.size() == 8, "native draw reaches full hand")
	var revision: int = engine.revision
	click_control(battle._end_button)
	check(engine.revision == revision and battle._discard_mode and battle._end_button.text == "DISCARD", "full-hand END requests discard without consuming turn")
	check(battle._end_button.get_global_rect().position.x < 12, "DISCARD stays in the top-left after its label changes")
	click_control(battle._end_button)
	check(engine.revision == revision and battle._discard_mode, "clicking centered DISCARD keeps the native turn pending until a card is chosen")
	press_space()
	check(engine.revision == revision and battle._discard_mode, "Spacebar on DISCARD still requires choosing a hand card")
	battle._hands[0].get_card_control(3).pressed.emit()
	check(engine.turn == 1 and submitted.back().discard_index == 3, "vertical hand selects the correct required discard")
	battle.queue_free()
	await get_tree().process_frame
	var spectator = Match.new()
	spectator.cards = engine.cards
	spectator.receive_view(engine.view_for_side(-1))
	battle = mount(spectator, -1)
	await await_cosmetics(battle)
	await get_tree().process_frame
	check(battle._end_button.disabled and battle._hands[0].get_card_control(0).data.hidden and battle._hands[1].get_card_control(0).data.hidden, "spectator corner hands remain opaque and noninteractive")
	battle.queue_free()
	await get_tree().process_frame
	var mirror = Match.new()
	mirror.cards = engine.cards
	mirror.receive_view(engine.view_for_side(1))
	battle = mount(mirror, 1)
	await await_cosmetics(battle)
	await get_tree().process_frame
	check(battle._hands[1].position.x > 1360 and battle._hands[0].position.x < 200 and battle._identities[1].position.y > 600, "guest gets the same bottom-seat orientation")
	battle.queue_free()
	await get_tree().process_frame
	# A deliberately dense view tests geometry independently of combat and native slot creation.
	var view = Match.new()
	view.cards = catalog.cards
	var snapshot: Dictionary = engine.view_for_side(0)
	for side in 2:
		var creatures: Array = []
		var pool := ["etg_v_1601", "etg_v_1602", "etg_v_1603", "etg_v_1610"] if side == 0 else ["etg_v_1701", "etg_v_1702", "etg_v_1707", "etg_v_1709"]
		for index in 23:
			var card: Dictionary = catalog.cards[pool[index % pool.size()]].duplicate(true)
			card.merge({"uid": 1000 + side * 100 + index, "slot": index, "can_activate": false, "legal_targets": []}, true)
			creatures.append(card)
		snapshot.players[side].creatures = creatures
		var permanents: Array = []
		for index in 16:
			var card: Dictionary = catalog.cards["etg_v_%d" % (1100 + (index % 12) * 100)].duplicate(true)
			card.merge({"uid": 2000 + side * 100 + index, "slot": index, "charges": 2, "can_activate": false, "legal_targets": []}, true)
			permanents.append(card)
		snapshot.players[side].pillars = permanents
		for kind: String in ["weapon", "shield"]:
			var id := ("etg_v_1607" if side == 0 else "etg_v_1708") if kind == "weapon" else ("etg_v_1605" if side == 0 else "etg_v_1705")
			var card: Dictionary = catalog.cards[id].duplicate(true)
			card.merge({"uid": 4000 + side * 10 + (1 if kind == "weapon" else 2), "can_activate": false, "legal_targets": []}, true)
			snapshot.players[side][kind] = card
	for index in 8:
		var ids := ["etg_v_1608", "etg_v_1905", "etg_v_4106", "etg_v_1603", "etg_v_1702", "etg_v_1607", "etg_v_1605", "etg_v_1600"]
		var card: Dictionary = catalog.cards[ids[index]].duplicate(true)
		card.merge({"uid": 3000 + index, "can_play": true, "can_activate": false, "legal_targets": []}, true)
		if index >= snapshot.players[0].hand_cards.size():
			snapshot.players[0].hand_cards.append(card)
			snapshot.players[0].hand.append(card.id)
			snapshot.players[0].hand_uids.append(card.uid)
		else:
			snapshot.players[0].hand_cards[index] = card
			snapshot.players[0].hand[index] = card.id
			snapshot.players[0].hand_uids[index] = card.uid
	snapshot.turn = 0
	snapshot.timer_seconds = 47.0
	snapshot.timer_duration = 60.0
	for side in 2:
		snapshot.players[side].flooding_safe_slots = 6
	view.receive_view(snapshot)
	battle = mount(view, 0)
	await await_cosmetics(battle)
	await get_tree().process_frame
	await get_tree().process_frame
	for tile: Control in battle._unit_controls.values():
		check(is_equal_approx(tile.size.x, tile.size.y), "dense field and permanent cards remain square")
		if tile.data.has("presentation_group_uids"):
			check(is_equal_approx(tile.size.x, battle.PERMANENT_EDGE), "permanents use their expanded support scale")
	for side in 2:
		check(is_equal_approx(battle._unit_controls[1000 + side * 100].size.x, battle.CARD_EDGE), "creature squares are at least 25 percent larger")
		check(is_equal_approx(battle._unit_controls[4001 + side * 10].size.x, battle.SUPPORT_HEIGHT - 8.0), "equipment squares use the panel's maximum vertical fit")
	for side in 2:
		check(battle._content.get_node_or_null("FloodedSlot%d_5" % side) == null and battle._content.get_node_or_null("FloodedSlot%d_6" % side) != null, "Flooding begins after the settled centre-six boundary")
		for section: String in ["Creatures", "Permanents", "Equipment", "HandSection", "Quanta", "IdentitySection"]:
			var panel: Panel = battle._content.get_node(section + str(side))
			var style: StyleBoxFlat = panel.get_theme_stylebox("panel")
			check(style.border_width_left > 0 and is_equal_approx(style.border_color.r, style.border_color.g) and is_equal_approx(style.border_color.g, style.border_color.b) and style.bg_color.a > 0 and style.bg_color.a < 1, "logical section has one translucent gray frame: " + section)
		var mark: Control = battle._content.get_node("Mark%d" % side)
		var mark_art: TextureRect = battle._widgets["markpip:%d" % side]
		var weapon: Control = battle._unit_controls[4001 + side * 10]
		var shield: Control = battle._unit_controls[4002 + side * 10]
		check(is_equal_approx(mark.position.y, weapon.position.y) and is_equal_approx(mark.position.y, shield.position.y) and shield.position.x < weapon.position.x and weapon.position.x < mark.position.x, "shield, weapon and rightmost mark share one horizontal row")
		check(mark.clip_contents and mark_art.get_parent() == mark and mark_art.size.is_equal_approx(mark.size)
			and mark_art.texture == Adapter.mark_art(int(battle._display_player(side).mark)),
			"mark card uses the rectangular faction crop inside its equipment cell")
		check(not weapon._ability.visible and not shield._ability.visible, "weapon and shield captions remain fully inside their squares")
		var permanent: Control = battle._unit_controls[2000 + side * 100]
		var equipment: Control = battle._content.get_node("Equipment%d" % side)
		check(is_equal_approx(weapon.get_global_rect().get_center().y, equipment.get_global_rect().get_center().y), "weapon, shield and mark squares are vertically centered in their support panel")
		var field: Panel = battle._content.get_node("Creatures%d" % side)
		var rows: Dictionary = {}
		var direct_cards := true
		var reserved_corners_free := true
		var ability_lifts_clear := true
		var reserved: Array = [9, 17]
		for index in 23:
			var tile: Control = battle._unit_controls[1000 + side * 100 + index]
			rows[tile.position.y] = true
			for child: Node in battle._content.get_children():
				if child is Panel and child != field and not child.name.begins_with("FloodedSlot") and child.get_rect().encloses(tile.get_rect()):
					direct_cards = false
			for corner: int in reserved:
				reserved_corners_free = reserved_corners_free and not tile.get_rect().intersects(battle._creature_grid_cell(side, corner))
			tile.mouse_entered.emit()
			ability_lifts_clear = ability_lifts_clear and tile.z_index == 5 and tile._ability.visible
			tile.mouse_exited.emit()
			for other_index in index:
				var other: Control = battle._unit_controls[1000 + side * 100 + other_index]
				check(not tile.get_rect().intersects(other.get_rect()), "dense creature names, art and stats never overlap another card")
		check(rows.size() == 3 and direct_cards, "all 23 creatures occupy three rows directly on their field without duplicate square containers")
		check(reserved_corners_free, "staggered middle-row gaps leave multiplayer timer hosts free")
		check(ability_lifts_clear, "dense creatures retain visible external ability captions")
		var first_cell: Rect2 = battle._creature_cell(side, 0)
		var first_outer: Rect2 = battle._creature_cell(side, 7)
		var last_outer: Rect2 = battle._creature_cell(side, 15)
		check(is_equal_approx(first_cell.get_center().x, field.get_rect().get_center().x), "the first native creature slot starts at field center")
		check(is_equal_approx(battle._creature_cell(side, 1).position.x, first_cell.position.x - battle.CREATURE_STEP.x)
			and is_equal_approx(battle._creature_cell(side, 2).position.x, first_cell.position.x + battle.CREATURE_STEP.x), "early creature slots expand outward from center")
		check(is_equal_approx(absf(first_outer.position.x - first_cell.position.x), battle.CREATURE_STEP.x * 0.5), "eight-card outer rows retain their half-column stagger")
		check(absf(first_outer.position.y - first_cell.position.y) == battle.CREATURE_STEP.y and absf(last_outer.position.y - first_cell.position.y) == battle.CREATURE_STEP.y, "outer creature rows flank the center row")
		for slot in 23:
			var cell: Rect2 = battle._creature_cell(side, slot)
			check(field.get_rect().encloses(cell), "native creature slot %d remains inside its field" % slot)
		for safe_slot in 7:
			check(is_equal_approx(battle._creature_cell(side, safe_slot).position.y, first_cell.position.y), "Flooding-safe opening creature slots remain together on the center row")
		for index in 23:
			var tile: Control = battle._unit_controls[1000 + side * 100 + index]
			if not Adapter.ability_caption(tile.data).is_empty():
				check(not tile._ability.text.is_empty() and tile._ability.autowrap_mode == TextServer.AUTOWRAP_OFF,
					"creature ability cost and name remain together")
				check(tile._ability.position.y > tile.size.y,
					"enlarged creature ability captions float beneath their source square")
	var sections: Array[Control] = []
	for side in 2:
		for section: String in ["Creatures", "Permanents", "Equipment", "HandSection", "Quanta", "IdentitySection"]:
			sections.append(battle._content.get_node(section + str(side)))
	for index: int in sections.size():
		for other: Control in sections.slice(index + 1):
			check(not sections[index].get_rect().intersects(other.get_rect()), "logical section borders never overlap: %s and %s" % [sections[index].name, other.name])
	for side in 2:
		var permanents: Control = battle._content.get_node("Permanents%d" % side)
		var equipment: Control = battle._content.get_node("Equipment%d" % side)
		var quanta: Control = battle._content.get_node("Quanta%d" % side)
		var identity: Control = battle._content.get_node("IdentitySection%d" % side)
		check(is_equal_approx(equipment.position.x - permanents.get_rect().end.x, battle.PANEL_GAP), "support panels use the standard border gap")
		var vertical_gap := quanta.position.y - identity.get_rect().end.y if side == 1 else identity.position.y - quanta.get_rect().end.y
		check(is_equal_approx(vertical_gap, battle.PANEL_GAP), "identity and quanta panels use the standard border gap")
	check(is_equal_approx(battle._content.get_node("Creatures0").position.y - battle._content.get_node("Creatures1").get_rect().end.y, battle.PANEL_GAP), "opposing creature panels use the standard border gap")
	check(battle._content.get_node("Creatures0").position.x == battle.PLAYER_FIELD_X and battle._content.get_node("Creatures0").get_rect().end.x == 1372 and battle._content.get_node("Creatures1").position.x == battle.OPPONENT_FIELD_X and battle._content.get_node("Creatures1").get_rect().end.x == 1302, "mirrored creature fields occupy only the clear space between side panels")
	check(battle._unit_controls[2000] == battle._unit_controls[2012] and battle._unit_controls[2000]._stack_count.text == "×4", "identical permanents share one square and total stack counter")
	check(battle._unit_controls[2000]._stack_count.horizontal_alignment == HORIZONTAL_ALIGNMENT_RIGHT, "stack counter occupies the right corner")
	check(Adapter.element_color(11) == Color.BLACK and Adapter.pip_texture(11) != null, "darkness uses black with a gradient pip")
	check(battle._hands[0].get_card_control(7).position.y + battle._hands[0].get_card_control(7).size.y <= battle._hands[0].size.y + 1, "eight cards fill the vertical hand without leaving its section")
	check(battle._hands[0].size.y == battle._hands[1].size.y and battle._hands[0].size.y >= 390 and battle._end_button.get_global_rect().end.y < battle._hands[0].get_global_rect().position.y, "player hand uses its full-height panel with no reserved END button space")
	check(battle._support._player_timer_frame.visible, "shared turn timer is still visible in its corner")
	get_viewport().warp_mouse(Vector2(900, 10))
	motion = InputEventMouseMotion.new()
	motion.position = Vector2(900, 10)
	get_viewport().push_input(motion, true)
	var notation := Adapter.formatted_rules({"description": "Pay 2:6 then gain 1:7."})
	check(notation.count("[img=14x14]") == 3 and notation.contains("/Fire.png") and notation.contains("/Water.png") and not notation.contains("2:6"), "full rule costs use one colored circle per quanta")
	var buff_notation := Adapter.formatted_rules({"description": "Gain 2|0. Allies gain 2|2. 3/4 chance to strike; ⅓ chance to miss."})
	check(buff_notation.contains("[color=#ff7777]+2[/color][color=white]|[/color][color=#77dd83]+0[/color]")
		and buff_notation.count("[color=#ff7777]+2[/color]") == 2
		and buff_notation.contains("75% chance") and buff_notation.contains("33% chance")
		and not buff_notation.contains("Gain 2|0") and not buff_notation.contains("3/4 chance"),
		"rule buffs use signed colored ATK|HP notation and fractional chances use percentages")
	check(Adapter.state_pip_element("mutant") == 1, "mutant badge uses Entropy orb")
	check(Adapter.formatted_rules({"description": "Airborne immaterial mutant.\nGain airborne while attacking."}) == "Gain airborne while attacking.", "badge-only prose is removed while conditional rules remain")
	check(Adapter.formatted_rules({"description": "Traits: airborne, immaterial, mutant."}).is_empty(), "explicit trait metadata is not duplicated above badges")
	var parasite := Adapter.formatted_rules({"kind": "creature", "description": "1|1/1\n1 casts, nocturnal, poisonous.\n1:2 Poison target 1."})
	check(parasite.begins_with("[img=") and parasite.ends_with("Poison target 1.") and not parasite.contains("/1") and not parasite.contains("casts"), "live Parasite rules omit duplicate stats, activation counters and trait metadata")
	check(Adapter.formatted_rules({"kind": "shield", "description": "0\nDeal 1 damage to each attacking creature."}) == "Deal 1 damage to each attacking creature.", "shield rules retain quantified retaliation without a redundant block header")
	check(Adapter.cost_bbcode(catalog.cards.etg_v_1029) == "2", "Chroma Hammer shows its price without an orb")
	var stats := Adapter.stats_bbcode({"kind": "creature", "attack": -2, "hp": 7})
	check(stats.contains("-2") and stats.contains("7") and stats.contains("]|[") and not stats.contains(" | ") and stats.contains("#ff7777") and stats.contains("#77dd83"), "signed ATK and HP retain separate colors with no spacing around the divider")
	await capture("classic-dense")
	battle._combat_log.toggle_expanded()
	await capture("classic-log")
	battle._combat_log.toggle_expanded()
	# Every native permanent slot can carry a different card; no compacted stack may hide another target.
	var targets: Array[int] = []
	for side in 2:
		for index in 16:
			var code := 1100 + index * 100 if index < 12 else 3100 + (index - 12) * 100
			var card: Dictionary = catalog.cards["etg_v_%d" % code].duplicate(true)
			card.merge({"uid": 2000 + side * 100 + index, "slot": index, "charges": 1, "can_activate": false, "legal_targets": []}, true)
			snapshot.players[side].pillars[index] = card
			targets.append(int(card.uid))
		for card: Dictionary in snapshot.players[side].creatures:
			targets.append(int(card.uid))
		for kind: String in ["weapon", "shield"]:
			targets.append(int(snapshot.players[side][kind].uid))
	snapshot.players[0].hand_cards[0].legal_targets = targets
	snapshot.players[0].hand_cards[0].requires_target = true
	view.receive_view(snapshot)
	battle.refresh()
	await get_tree().process_frame
	var target_actions: Array = []
	battle.action_requested.connect(func(action: Dictionary) -> void: target_actions.append(action))
	var bounds_clear := true
	await await_cosmetics(battle)
	for uid: int in targets:
		var tile: Control = battle._unit_controls[uid]
		if uid >= 2000 and uid < 3000:
			continue
		for other_uid: int in targets:
			if uid != other_uid and not (other_uid >= 2000 and other_uid < 3000):
				bounds_clear = bounds_clear and not stage_rect(battle, battle._unit_controls[other_uid]).has_point(stage_rect(battle, tile).get_center())
		for side in 2:
			for corner: int in [9, 17]:
				bounds_clear = bounds_clear and not battle._creature_grid_cell(side, corner).has_point(stage_rect(battle, tile).get_center())
	check(bounds_clear, "all creature and equipment click centers remain clear across the layered rows and reserved corners")
	verify_retained_controls(battle)
	battle.refresh()
	await get_tree().process_frame
	await get_tree().process_frame
	for side in 2:
		var first: Control = battle._unit_controls[2000 + side * 100]
		var sixth: Control = battle._unit_controls[2005 + side * 100]
		var seventh: Control = battle._unit_controls[2006 + side * 100]
		check(not first.get_rect().intersects(sixth.get_rect()) and first.position.x == seventh.position.x,
			"permanents scatter across six clear positions before dense backfilling begins")
		check(battle._permanent_scrolls[side].scroll_horizontal == 0, "all sixteen permanent slots fit without horizontal scrolling")
	# Both rows retain source-local resource flashes across snapshot refreshes.
	view._emit_event({"type": "quanta", "side": 0, "uid": 2000, "element": 1, "amount": 3, "presentation_id": "resources"})
	view._emit_event({"type": "quanta", "side": 0, "uid": 2004, "element": 5, "amount": 4, "presentation_id": "resources"})
	view._emit_event({"type": "quanta", "side": 0, "uid": 2015, "element": 0, "amount": 5, "presentation_id": "resources"})
	view._emit_event({"type": "quanta", "side": 0, "uid": 2000, "element": 11, "amount": 1, "presentation_id": "resources"})
	battle.refresh()
	battle.refresh()
	for _frame: int in 3:
		await get_tree().process_frame
	var resource_deadline := Time.get_ticks_msec() + 2000
	while battle._floating_quanta.size() < 4 and Time.get_ticks_msec() < resource_deadline:
		await get_tree().process_frame
	check(battle._floating_quanta.size() == 4, "resource events from both permanent rows remain visible")
	check(battle._quanta_wipes.size() == 4, "each generating permanent emits a bottom-up colored particle wipe")
	var all_element_palettes_saturated := true
	for element in range(1, 13):
		var element_palette: Gradient = battle._quanta_particle_palette(element)
		var achromatic := Adapter.element_color(element).s <= 0.001
		for color: Color in element_palette.colors:
			all_element_palettes_saturated = all_element_palettes_saturated \
				and (color.s <= 0.001 if achromatic else color.s >= 0.999)
	check(all_element_palettes_saturated,
		"all twelve element particle palettes are fully saturated or intentionally achromatic")
	if not battle._quanta_wipes.is_empty():
		var particles: CPUParticles2D = battle._quanta_wipes[0]
		var spatial_ratio: float = particles.emission_rect_extents.y * 2.0 / 300.0
		var wipe_palette: Gradient = battle._quanta_wipes[0].color_initial_ramp
		var fully_saturated := true
		for color: Color in wipe_palette.colors:
			fully_saturated = fully_saturated and color.s >= 0.999
		check(wipe_palette != null and wipe_palette.colors.size() == 4
			and wipe_palette.colors[0].get_luminance() < wipe_palette.colors[2].get_luminance()
			and wipe_palette.colors[3] != Color.WHITE and particles.amount == 99
			and particles.emission_rect_extents.y > particles.emission_rect_extents.x
			and particles.gravity.is_equal_approx(Vector2(0, -25) * spatial_ratio)
			and is_equal_approx(particles.initial_velocity_min, 50.0 * spatial_ratio) and is_equal_approx(particles.initial_velocity_max, 70.0 * spatial_ratio)
			and is_equal_approx(particles.scale_amount_min, 0.45 * spatial_ratio) and particles.texture.get_width() == 16
			and is_equal_approx(particles.explosiveness, 0.3) and particles.color_ramp.colors[0].a == 0.0
			and is_equal_approx(particles.color_ramp.offsets[2], 0.51)
			and particles.material.blend_mode == CanvasItemMaterial.BLEND_MODE_ADD
			and is_equal_approx(particles.color.r, 0.77) and particles.color.a < 0.8
			and wipe_palette.colors[3].get_luminance() > wipe_palette.colors[1].get_luminance()
			and fully_saturated,
			"generation particles use card-relative smaller pixels and fully saturated element glow")
		var chroma_palette: Gradient = battle._quanta_wipes[2].color_initial_ramp
		check(chroma_palette.colors.size() == 7
			and chroma_palette.colors[1].r > chroma_palette.colors[1].g and chroma_palette.colors[1].r > chroma_palette.colors[1].b
			and chroma_palette.colors[3].g > chroma_palette.colors[3].r and chroma_palette.colors[3].g > chroma_palette.colors[3].b
			and chroma_palette.colors[4].b > chroma_palette.colors[4].r and chroma_palette.colors[4].b > chroma_palette.colors[4].g,
			"Quantum and Chroma generation distribute a visible rainbow instead of white Light-like sparks")
		check(battle._quanta_wipes[3].material.blend_mode == CanvasItemMaterial.BLEND_MODE_MIX,
			"Darkness generation uses its mapped Mix blend without additive glow")
	if not battle._floating_quanta.is_empty():
		var flash: Label = battle._floating_quanta[0]
		var clip: Control = flash.get_parent().get_parent()
		var source: Control = battle._unit_controls[2000]
		var scroll: ScrollContainer = battle._permanent_scrolls[0]
		var visible_window := scroll.get_global_rect()
		if scroll.get_h_scroll_bar().visible:
			visible_window.size.y -= scroll.get_h_scroll_bar().size.y * battle._stage.scale.y
		var clip_rect := clip.get_global_rect()
		check(clip == battle._permanent_effects[0] and clip.clip_contents
			and is_equal_approx(clip_rect.position.x, visible_window.position.x)
			and is_equal_approx(clip_rect.size.x, visible_window.size.x)
			and clip_rect.position.y < visible_window.position.y
			and is_equal_approx(clip_rect.end.y, visible_window.end.y),
			"permanent particles retain horizontal scrolling bounds but bleed above the panel until faded")
		check(is_equal_approx(flash.get_global_rect().get_center().x, source.get_global_rect().get_center().x), "flash uses the source position after deferred scroll restoration")
		battle.refresh()
		for _frame: int in 3:
			await get_tree().process_frame
		check(battle._floating_quanta.size() == 4, "refresh neither loses active resource flashes nor replays their events")
	await await_cosmetics(battle)
	var fire_pip: Control = battle._widgets["quanta:0:6"]
	battle._visible_players[0].quanta[6] = 10
	battle._show_quanta_change({"type": "quanta", "side": 0, "uid": 1,
		"element": 6, "amount": -3})
	check(not battle._floating_quanta_table.is_empty()
		and battle._floating_quanta_table.back().text.begins_with("-")
		and battle._floating_quanta.is_empty(),
		"quanta payment shows signed negative table text without a generation flash")
	check(fire_pip.element == 6 and fire_pip.texture == Adapter.pip_texture(6),
		"incremental quanta updates retain the table cell's element orb")
	check(battle._quanta_counts["0:6"].text == "7"
		and is_equal_approx(battle._widgets["quanta_meter:0:6"].progress, 7.0 / 75.0),
		"incremental quanta updates change the number and progress border together")
	await await_cosmetics(battle)
	for uid: int in targets:
		battle._hands[0].get_card_control(0).pressed.emit()
		await get_tree().process_frame
		var tile: Control = battle._unit_controls[uid]
		if uid >= 2000 and uid < 3000:
			var scroll: ScrollContainer = battle._permanent_scrolls[0 if uid < 2100 else 1]
			scroll.ensure_control_visible(tile)
			await get_tree().process_frame
			check(scroll.get_global_rect().encloses(tile.get_global_rect()), "both permanent rows expose complete target %d" % uid)
		var count := target_actions.size()
		motion = InputEventMouseMotion.new()
		motion.position = tile.get_global_rect().get_center()
		get_viewport().push_input(motion, true)
		click = InputEventMouseButton.new()
		click.position = motion.position
		click.global_position = click.position
		click.button_index = MOUSE_BUTTON_LEFT
		click.pressed = true
		get_viewport().push_input(click, true)
		click = click.duplicate()
		click.pressed = false
		get_viewport().push_input(click, true)
		check(target_actions.size() == count + 1 and int(target_actions.back().get("target_uid", -1)) == uid, "every dense field target remains reachable through actual GUI input: %d" % uid)
	battle._preview.hide_preview()
	battle.refresh()
	await capture("classic-capacity")
	await verify_transient_presenters(battle, view)
	battle.queue_free()
	await get_tree().process_frame
	battle = mount(view, 1)
	await await_cosmetics(battle)
	await get_tree().process_frame
	for side in 2:
		var rows: Dictionary = {}
		for index in 23:
			rows[battle._unit_controls[1000 + side * 100 + index].position.y] = true
		check(rows.size() == 3, "guest presentation also fills three creature rows")
	check(battle._unit_controls[1100].position.y > battle._unit_controls[1000].position.y and battle._hands[1].position.x > 1360, "guest keeps their three-row field and hand on the local bottom side")
	battle.queue_free()
	await get_tree().process_frame
	var detached := mount(view, 0)
	view._emit_event({"type": "quanta", "side": 0, "uid": 2004, "element": 5, "amount": 1})
	detached.refresh()
	remove_child(detached)
	await get_tree().process_frame
	await get_tree().process_frame
	check(detached._floating_quanta.is_empty(), "leaving the scene before layout settles does not animate on a detached board")
	detached.free()
	print("ICONIC ELEMENTS CLASSIC UI: %s (%d checks; 0 failures)" % ["PASS" if failures == 0 else "FAIL", checks] if failures == 0 else "ICONIC ELEMENTS CLASSIC UI: FAIL (%d checks; %d failures)" % [checks, failures])
	AudioMgr.request_quit(0 if failures == 0 else 1)
