extends Node
## Real GUI input checks: inspection must coexist with native play and public targeting.
const Catalog = preload("res://mods/iconic_elements/scripts/catalog.gd")
const Match = preload("res://mods/iconic_elements/scripts/match.gd")
const Battle = preload("res://mods/iconic_elements/scripts/battle_view.gd")
const Square = preload("res://mods/iconic_elements/scripts/card_view.gd")
const StatusPip = preload("res://mods/iconic_elements/scripts/status_pip.gd")
const Adapter = preload("res://mods/iconic_elements/scripts/card_adapter.gd")
var checks := 0
var failures := 0
var capture_dir := ""

func _ready() -> void:
	var isolated := OS.get_environment("TCG_CONTRACT_USER_ROOT")
	if isolated.is_empty() or not OS.get_user_data_dir().begins_with(isolated + "/"):
		push_error("Elements card interactions require an isolated TCG_CONTRACT_USER_ROOT.")
		get_tree().quit(2)
		return
	run.call_deferred()

func check(value: bool, message: String) -> void:
	checks += 1
	if not value:
		failures += 1
		push_error("Elements card interaction: " + message)

func frames() -> void:
	for index in 5:
		await get_tree().process_frame

func click_at(point: Vector2, button: MouseButton = MOUSE_BUTTON_LEFT) -> void:
	var motion := InputEventMouseMotion.new()
	motion.position = point
	get_viewport().push_input(motion, true)
	var event := InputEventMouseButton.new()
	event.position = point
	event.global_position = point
	event.button_index = button
	event.pressed = true
	get_viewport().push_input(event, true)
	event = event.duplicate()
	event.pressed = false
	get_viewport().push_input(event, true)

func click_card(card: Control, button: MouseButton = MOUSE_BUTTON_LEFT) -> void:
	click_at(card.get_global_rect().position + Vector2(12, 7), button)

func touch_event(card: Control, pressed: bool, index: int = 0, point := Vector2.INF) -> InputEventScreenTouch:
	var event := InputEventScreenTouch.new()
	event.index = index
	event.position = card.get_global_rect().get_center() if point == Vector2.INF else point
	event.pressed = pressed
	return event

func capture(name: String) -> void:
	if capture_dir.is_empty() or DisplayServer.get_name() == "headless":
		return
	await frames()
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(capture_dir.path_join(name + ".png"))

func mount(catalog, engine) -> Control:
	var battle := Battle.new()
	battle.configure(catalog, engine, 0, true)
	add_child(battle)
	return battle

func verify_health_order(battle: Control, engine: RefCounted) -> void:
	var history := Match.new()
	for index in 300:
		history._emit_event({"type": "health_change", "side": 0})
	check(history.events.size() == 300, "a large atomic volley is never truncated halfway through")
	history.revision += 1
	history._emit_event({"type": "health_change", "side": 0})
	check(history.events.size() == 129 and history.event_sequence == 301, "history is bounded between actions with monotonic event IDs")
	var speed := MiniGameSettings.video_index(&"tcg", &"animation_speed")
	MiniGameSettings.set_video(&"tcg", &"animation_speed", 1)
	var previous: Array = engine.players.duplicate(true)
	previous[1].hp = 2
	previous[0].weapon = {"uid": 9901, "kind": "weapon", "element": 6}
	battle._presented_player_hp[1] = 2
	engine.players[1].hp = 1
	engine._record_observations([
		{"type": "heal", "cause": "poison", "side": 1, "uid": 2, "amount": 2, "hp_after": 4},
		{"type": "damage", "cause": "attack", "source_side": 0, "source_uid": 9901,
			"side": 1, "uid": 2, "amount": 3, "hp_after": 1},
	], previous)
	battle.refresh()
	check(not battle._my_turn(), "healing and damage lock input before deferred layout processes them")
	var hp_steps: Array[int] = []
	while battle.is_presenting_actions():
		var hp: int = battle._presented_player_hp[1]
		if hp_steps.is_empty() or hp_steps.back() != hp:
			hp_steps.append(hp)
		await get_tree().process_frame
	check(hp_steps == [2, 4, 1], "Purify precedes damage on screen without a false lethal dip or final healing jump (got %s)" % [hp_steps])
	check(battle._my_turn(), "ordered health presentation releases input after its last event")
	MiniGameSettings.set_video(&"tcg", &"animation_speed", speed)

func verify_blocking_turn_snapshot(catalog: RefCounted, deck: Array) -> void:
	var engine := Match.new()
	check(engine.start(catalog.cards, [deck, deck], [6, 6], 91, 1),
		"blocking-turn fixture starts on the opponent")
	check(engine.sandbox_edit({"operation": "spawn", "side": 0, "zone": "creature",
		"slot": 0, "code": 1101}), "blocking-turn fixture spawns an activatable creature")
	var uid := int(engine.players[0].creatures[0].uid)
	check(engine.sandbox_edit({"operation": "edit_card", "uid": uid, "cast_cost": 0,
		"casts": 1}), "blocking-turn fixture readies the creature")
	var battle := mount(catalog, engine)
	battle.refresh()
	await battle.wait_for_presentations()
	await frames()
	var old_hand_count: int = battle._hands[0].card_count()
	check(engine.end_turn(1), "real native opponent end-turn commits")
	check(engine.turn == 0 and engine.players[0].hand_cards.size() > old_hand_count,
		"native end-turn has already advanced and drawn the local card")
	battle.refresh()
	check(battle._blocking_sequence_active and battle._hands[0].card_count() == old_hand_count,
		"blocking presentation retains the complete pre-turn hand")
	var removed_uid := int(engine.players[0].hand_uids[0])
	engine.players[0].hand_uids.remove_at(0)
	engine.players[0].hand.remove_at(0)
	engine.players[0].hand_cards.remove_at(0)
	engine.players[0].hand_count = engine.players[0].hand_uids.size()
	battle.refresh()
	var shown_uids: Array = battle._hands[0]._data.map(func(card: Dictionary) -> int:
		return int(card.get("uid", -1)))
	check(battle._hands[0].card_count() == old_hand_count - 1 and removed_uid not in shown_uids,
		"a committed hand removal reconciles immediately while the next draw remains retained")
	check(not battle._ability_is_ready(uid) and battle._end_button.disabled,
		"ability glow and controls remain unavailable behind the same presentation gate")
	await battle.wait_for_presentations()
	check(battle._hands[0].card_count() == engine.players[0].hand_cards.size()
		and battle._ability_is_ready(uid) and not battle._end_button.disabled,
		"draw, readiness, and controls release together after the causal sequence")
	battle.queue_free()
	await frames()

func run() -> void:
	for argument: String in OS.get_cmdline_user_args():
		if argument.begins_with("--ie-capture="):
			capture_dir = argument.trim_prefix("--ie-capture=")
	ProfileMgr.create_profile("Elements Card Interaction", "res://icons_tcg/data/test/test_player_deck.tres")
	var catalog := Catalog.new()
	catalog.rebuild(CardDatabase.get_all_cards())
	var deck: Array = []
	deck.resize(40)
	deck.fill("etg_v_1600")
	var engine := Match.new()
	check(engine.start(catalog.cards, [deck, catalog.starter_deck(7)], [6, 7], 27, 0), "native match starts")
	var battle := mount(catalog, engine)
	var actions: Array = []
	battle.action_requested.connect(func(action: Dictionary) -> void:
		actions.append(action.duplicate())
		check(engine.apply_action(0, action), "click action retains native legality")
		battle.refresh())
	await battle.wait_for_presentations()
	await frames()
	check(battle._my_turn(), "local input begins enabled when no action presentation is pending")
	battle._blocking_sequence_active = true
	check(not battle._my_turn(), "automatic attack presentation locks card and turn input")
	battle._blocking_sequence_active = false
	battle._pending_combat_events.append({"type": "ability_target", "blocks_input": false})
	check(battle._my_turn(), "manual ability presentation does not lock later card or field input")
	battle._pending_combat_events.clear()
	await verify_health_order(battle, engine)
	click_card(battle._hands[0].get_card_control(0))
	await frames()
	check(actions.size() == 1 and actions[0].type == "play" and engine.players[0].pillars.size() == 1, "left hand click still plays exactly one card")
	check(not battle._preview.is_preview_visible(), "desktop play clicks do not also open an inspection card")
	battle.refresh()
	await frames()
	check(not battle._preview.is_preview_visible(), "unrelated board refresh does not create an inspection card")
	var count := actions.size()
	click_card(battle._hands[0].get_card_control(0), MOUSE_BUTTON_RIGHT)
	await frames()
	check(actions.size() == count and not battle._preview.is_preview_visible(), "desktop secondary click does not replace hover inspection")
	click_card(battle._hands[1].get_card_control(0))
	await frames()
	check(not battle._preview.is_preview_visible() and actions.size() == count, "unknown opponent hand cannot open details or submit an action")
	battle.queue_free()
	await frames()
	await verify_blocking_turn_snapshot(catalog, deck)
	# Public snapshots exercise status layout and target flow independently of native state mutation.
	var snapshot: Dictionary = engine.view_for_side(0)
	for side in 2:
		var card: Dictionary = catalog.cards.etg_v_1603.duplicate(true)
		card.merge({"uid": 9001 + side, "slot": 0, "poison": 3 + side, "frozen": 2 + side,
			"delayed": 1, "adrenaline": 1, "lives": 1, "status": {"neuro": 2},
			"flags": ["burrowed", "immaterial"], "can_activate": false,
			"requires_target": false, "legal_targets": []}, true)
		snapshot.players[side].creatures = [card]
		snapshot.players[side].poison = 5 + side
	var spell: Dictionary = catalog.cards.etg_v_1608.duplicate(true)
	spell.merge({"uid": 9100, "can_play": true, "can_activate": true, "requires_target": true, "legal_targets": [9002]}, true)
	snapshot.players[0].hand_cards[0] = spell
	snapshot.players[0].hand[0] = spell.id
	snapshot.players[0].hand_uids[0] = spell.uid
	var view := Match.new()
	view.cards = catalog.cards
	view.receive_view(snapshot)
	battle = mount(catalog, view)
	actions.clear()
	battle.action_requested.connect(func(action: Dictionary) -> void: actions.append(action.duplicate()))
	await battle.wait_for_presentations()
	await frames()
	for side in 2:
		var square = battle._unit_controls[9001 + side]
		var poison = square._status_pips.poison
		var frozen = square._status_pips.frozen
		check(poison.count == 3 + side and poison._count_label.text == str(3 + side) and frozen.count == 2 + side and frozen._count_label.text == str(2 + side), "status circles contain exact poison and freeze counts")
		check(poison.palette()[0] == Adapter.element_color(2) and frozen.palette()[0] == Adapter.element_color(7), "poison follows purple death palette and freeze follows water palette")
		check(poison.size.x >= 12 and frozen.size.x >= 12 and poison.mouse_filter == Control.MOUSE_FILTER_IGNORE, "dense status pips remain readable and preserve card input")
		check(not poison.get_rect().intersects(frozen.get_rect()) and square._stat_band.get_rect().encloses(poison.get_rect()) and square._stat_band.get_rect().encloses(frozen.get_rect()), "status circles stay separate inside the stats band")
		check(square._status_pips.has("adrenaline") and square._status_pips.has("lives")
			and square._status_pips.has("immaterial") and square._status_pips.has("neuro"),
			"adrenaline, immortal lives, Neurotoxin and immaterial receive colored pips")
		check(square._status_pips.neuro.count == 2, "Neurotoxin pip retains its stack count")
		check(square._status_pips.neuro.palette()[0].to_html(false) == "f2cc4d",
			"Neurotoxin pip uses the yellow palette")
		check(square._status_pips.adrenaline.palette()[0].to_html(false) == "62d26f",
			"Adrenaline pip uses the green palette")
		check(square._state_overlays.has("burrowed") and square._state_overlays.burrowed.visible
			and square._state_overlays.has("frozen") and square._state_overlays.frozen.visible,
			"burrow and freeze receive giant shape-coded card-art overlays")
		check(not square._status_pips.has("delayed") and not square._status.text.contains("Delayed") and square._state_overlays.delayed.visible, "delay uses only its large overlay")
		check(Adapter.state_overlay_shape("delayed") == "triangle" and square._state_overlays.frozen.size.x >= square.size.x * 0.85, "freeze and delay use large triangles")
		check(square._state_overlays.frozen._label.text == str(2 + side),
			"freeze triangle centers the turn count without an F prefix")
		check(square._state_overlays.frozen.z_index > square._title.z_index
			and square._state_overlays.delayed.z_index > square._stats.z_index,
			"freeze and delay layer above card names, stats and badges")
		var identity_pips: Array[Node] = battle._identities[side].find_children("*", "", true, false).filter(func(node: Node) -> bool: return node.get_script() == StatusPip)
		check(identity_pips.size() == 1 and identity_pips[0].count == 5 + side, "player identity reuses exact poison-count pip")
		check(identity_pips.size() == 1 and identity_pips[0].size.x >= 30 and identity_pips[0].size.x <= 48 and identity_pips[0].size.y == identity_pips[0].size.x, "portrait pip stays a corner-sized overlay instead of filling its parent container")
	await capture("status-pips")
	var touch_target: Control = battle._unit_controls[9002]
	var touch_point := touch_target.get_global_rect().get_center()
	var touch_down := touch_event(touch_target, true, 4, touch_point)
	touch_target._gui_input(touch_down)
	await frames()
	var touch_preview_rect: Rect2 = battle._preview.get_preview_rect()
	check(battle._preview.is_preview_visible()
		and (touch_preview_rect.end.x <= touch_point.x or touch_preview_rect.position.x >= touch_point.x),
		"touch-down opens a side-floating transient detail without covering the pressed point")
	var second_touch := touch_event(touch_target, true, 5, touch_point)
	touch_target._gui_input(second_touch)
	touch_target._gui_input(touch_event(touch_target, false, 5, touch_point))
	check(battle._preview.is_preview_visible(), "an unrelated second finger cannot retire the active touch preview")
	touch_target._gui_input(touch_event(touch_target, false, 4, touch_point))
	await frames()
	check(not battle._preview.is_preview_visible(), "touch release immediately retires transient detail")
	touch_target._gui_input(touch_event(touch_target, true, 8, touch_point))
	var drag_off := InputEventScreenDrag.new()
	drag_off.index = 8
	drag_off.position = Vector2(-20, -20)
	touch_target._gui_input(drag_off)
	check(not battle._preview.is_preview_visible() and touch_target._active_touch_index < 0,
		"dragging off a card cancels its transient touch detail")
	MiniGameSettings.set_video(&"tcg", &"hover_info", false)
	touch_target._gui_input(touch_event(touch_target, true, 6, touch_point))
	await frames()
	check(not battle._preview.is_preview_visible(), "touch peek respects the shared Card Hover Info setting")
	touch_target._gui_input(touch_event(touch_target, false, 6, touch_point))
	MiniGameSettings.set_video(&"tcg", &"hover_info", true)
	battle._show_hover_preview(battle._unit_controls[9002].data, battle._unit_controls[9002].get_global_rect().get_center())
	await frames()
	var hovered_presentation: Variant = battle._preview._creature_panel.get_presentation()
	check(battle._preview.is_preview_visible() and hovered_presentation != null
		and battle._preview._creature_panel._current_card == null
		and int(hovered_presentation.payload.get("uid", -1)) == 9002
		and not battle._preview._creature_panel._atk_ability_text.text.is_empty() and actions.is_empty(),
		"hover shows the visible opponent card's complete detail without activating it or constructing gameplay state")
	await capture("clicked-card-preview")
	click_card(battle._hands[0].get_card_control(0))
	await frames()
	check(battle._pending_hand == 0 and not battle._preview.is_preview_visible(), "desktop target selection does not create an inspection card")
	var target: Control = battle._unit_controls[9002]
	touch_point = target.get_global_rect().get_center()
	target._gui_input(touch_event(target, true, 7, touch_point))
	await frames()
	check(battle._preview.is_preview_visible(), "a held legal target remains inspectable while choosing a spell target")
	target._gui_input(touch_event(target, false, 7, touch_point))
	check(not battle._preview.is_preview_visible() and battle._pending_hand == 0,
		"releasing a target clears only its transient detail before the gameplay action")
	target.pressed.emit()
	await frames()
	check(actions.size() == 1 and actions[0].type == "play" and int(actions[0].target_uid) == 9002, "touch target release submits exactly one correct action")
	check(not battle._preview.is_preview_visible(), "submitting a target clears the transient hover inspection")
	snapshot.players[0].creatures[0].merge({"frozen": 0, "delayed": 0, "can_activate": true}, true)
	view.receive_view(snapshot)
	battle.refresh()
	await frames()
	battle._preview.hide_preview()
	click_card(battle._unit_controls[9001])
	await frames()
	check(actions.size() == 2 and actions.back().type == "activate" and actions.back().source_uid == 9001 and not battle._preview.is_preview_visible(), "available field ability still activates exactly once without opening details")
	battle._show_hover_preview(battle._unit_controls[9001].data, battle._unit_controls[9001].get_global_rect().get_center())
	await frames()
	var escape := InputEventKey.new()
	escape.pressed = true
	escape.keycode = KEY_ESCAPE
	var exits: Array[int] = []
	battle.exit_requested.connect(func() -> void: exits.append(1))
	battle._combat_log.exit_requested.emit()
	check(exits.is_empty() and battle._pause_overlay != null and is_instance_valid(battle._pause_overlay), "match-bar X opens the shared pause menu without immediately exiting")
	battle._pause_overlay._on_resume()
	await frames()
	get_viewport().push_input(escape, true)
	check(not battle._preview.is_preview_visible(), "Escape dismisses details before other menu actions")
	var exit_escape := InputEventKey.new()
	exit_escape.pressed = true
	exit_escape.keycode = KEY_ESCAPE
	battle._input(exit_escape)
	check(exits.is_empty() and battle._pause_overlay != null and is_instance_valid(battle._pause_overlay), "Escape opens the shared pause menu after dismissing details")
	battle._pause_overlay.quit_requested.emit()
	check(exits.size() == 1, "shared pause Quit reaches the match exit route")
	var hidden: Dictionary = catalog.cards.etg_v_1603.duplicate(true)
	hidden.merge({"hidden": true, "poison": 99, "frozen": 88, "delayed": 7}, true)
	var back := Square.new()
	back.configure(hidden)
	back.size = Vector2(117, 117)
	add_child(back)
	back.pressed.emit()
	check(back._status_pips.is_empty() and back._status.text.is_empty(), "hidden faces expose neither status nor count data")
	battle._preview.show_elements_card(hidden, Vector2.ZERO)
	check(not battle._preview.is_preview_visible(), "preview API rejects hidden cards independently of tile input")
	var pip := StatusPip.new()
	pip.configure("poison", -2)
	add_child(pip)
	check(pip._count_label.text == "+2" and pip.palette()[0] == Adapter.element_color(7) and pip.tooltip_text == "Healing +2 per turn", "negative native poison is presented as blue per-turn healing")
	var trait_card := {"flags": ["airborne", "immaterial"]}
	var trait_lines := Adapter.status_lines_bbcode(trait_card)
	check(trait_lines.size() == 2 and trait_lines.any(func(line: String) -> bool: return "Air.png" in line)
		and trait_lines.any(func(line: String) -> bool: return "Time.png" in line),
		"detail status descriptions prefix the same trait badges used by card squares")
	check("[color=#82cfff]0[/color] [color=#77dd83]-1[/color]" in Adapter.stats_bbcode(catalog.cards.etg_v_1605),
		"Fire Shield shows zero block and green one-damage retaliation")
	pip.configure("poison", 0)
	check(not pip.visible, "zero status removes the badge")
	pip.queue_free()
	back.queue_free()
	battle.queue_free()
	await frames()
	print("ICONIC ELEMENTS CARD INTERACTIONS: %s (%d checks; %d failures)" % ["PASS" if failures == 0 else "FAIL", checks, failures])
	AudioMgr.request_quit(0 if failures == 0 else 1)
