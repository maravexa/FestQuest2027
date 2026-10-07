extends Node
## Layout and input integration on real Original state; stress snapshots exercise presentation only.
const Catalog = preload("res://mods/iconic_elements/scripts/catalog.gd")
const Match = preload("res://mods/iconic_elements/scripts/match.gd")
const Battle = preload("res://mods/iconic_elements/scripts/battle_view.gd")
const Adapter = preload("res://mods/iconic_elements/scripts/card_adapter.gd")
var failures := 0
var checks := 0
var catalog = Catalog.new()
var capture_dir := ""

func _ready() -> void:
	run.call_deferred()

func check(value: bool, label: String) -> void:
	checks += 1
	if not value:
		failures += 1
		push_error("Classic Elements UI: " + label)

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
	creature.configure(card, true)
	creature.refresh_presentation()
	check(creature._status_pips.has("poison") and creature._status_pips.poison.count == 3, "retained creature refreshes changed status data")
	card.hidden = true
	creature.configure(card, true)
	creature.refresh_presentation()
	check(creature._art.texture == null and creature._title.text.is_empty() and creature._ability.text.is_empty() and not creature._status_pips.poison.visible, "retained control clears all formerly public details when hidden")
	battle.refresh()

func verify_transient_presenters(battle: Control, view: RefCounted) -> void:
	MiniGameSettings.set_video(&"tcg", &"animation_speed", 2)
	battle._ability_tracers.clear_all()
	view._emit_event({"type": "play", "side": 0, "card_id": "etg_v_1603"})
	view._emit_event({"type": "play", "side": 1, "card_id": "etg_v_1701"})
	var effect := {"type": "ability_target", "side": 0, "source_side": 0, "target_side": 1,
		"source_uid": 1000, "target_uid": 1100, "source_kind": "creature", "target_kind": "creature", "damage": 8, "element": 7}
	view._emit_event(effect.duplicate())
	var hidden := effect.duplicate()
	hidden.visible_to = [1]
	view._emit_event(hidden)
	var nondamage := effect.duplicate()
	nondamage.damage = 0
	view._emit_event(nondamage)
	battle.refresh()
	for index in 3:
		await get_tree().process_frame
	check(battle._support._player_card_flash_slot == null and battle._support._flash_cards.get(true) == null, "own plays never allocate a flash over player cards")
	var flash: Control = battle._support._flash_cards.get(false)
	check(is_instance_valid(flash) and battle._support._opp_card_flash_slot.position == Vector2(14, 8), "opponent play flashes in top-left deck area")
	check(is_instance_valid(flash) and flash.get_child_count() == 1 and flash.get_child(0).get_script() == preload("res://mods/iconic_elements/scripts/card_view.gd"), "shared flash lifecycle constructs only mod content")
	check(battle._ability_tracers._arrows.size() == 2, "visible targeted interactions trace even when they do not deal damage")
	if battle._ability_tracers._arrows.size() >= 1:
		var tracer: Dictionary = battle._ability_tracers._arrows[0]
		check(tracer.damage == 3 and tracer.attack_type == Constants.AttackType.MELEE and tracer.color_override == Adapter.element_text_color(7), "ability tracer uses uniform damage-three melee width and supplied cost-element color")
		check(tracer.total_lifetime == AttackArrowsOverlay.TOTAL_LIFETIME * 2.0, "slow speed scales shared tracer lifetime")
		tracer.age = tracer.travel_time
	await capture("opponent-flash-and-ability-tracer")
	var removed_target: Dictionary = view.players[1].creatures.pop_front()
	var old_target_center: Vector2 = battle._unit_controls[1100].get_global_rect().get_center()
	view._emit_event(effect.duplicate())
	battle.refresh()
	for index in 3:
		await get_tree().process_frame
	check(not battle._unit_controls.has(1100) and battle._ability_tracers._arrows.size() == 3, "ability tracer survives removal of its formerly public target")
	if battle._ability_tracers._arrows.size() == 3:
		check(battle._ability_tracers._arrows.back().to_pos.is_equal_approx(battle._ability_tracers.get_global_transform().affine_inverse() * old_target_center), "removed target uses its prior public board position")
	view.players[1].creatures.push_front(removed_target)
	battle.refresh()
	for _frame in 2:
		await get_tree().process_frame
	var endpoints := [
		{"type": "ability_target", "source_side": 0, "target_side": 1, "source_uid": 3000, "target_uid": 1100, "source_kind": "spell", "target_kind": "creature", "damage": 0, "element": 7},
		{"type": "ability_target", "source_side": 0, "target_side": 1, "source_uid": 3000, "target_uid": 2, "source_kind": "spell", "target_kind": "player", "damage": 5, "element": 7},
		{"type": "attack_target", "source_side": 0, "target_side": 1, "source_uid": 4001, "target_uid": 2, "source_kind": "weapon", "target_kind": "player", "damage": 4, "element": 6},
		{"type": "attack_target", "source_side": 0, "target_side": 1, "source_uid": 4001, "target_uid": 1100, "source_kind": "weapon", "target_kind": "creature", "damage": 4, "element": 6},
	]
	var before_endpoints: int = battle._ability_tracers._arrows.size()
	for endpoint: Dictionary in endpoints:
		battle._show_ability_tracer(battle._combat_event_with_positions(endpoint))
	check(battle._ability_tracers._arrows.size() == before_endpoints + 4, "player-square and weapon interactions trace to both creatures and player squares")
	battle._show_health_change(battle._combat_event_with_positions({"target_side": 1, "target_uid": 2, "target_kind": "player", "amount": 2}))
	check(battle._floating_health.size() == 1 and battle._floating_health[0].text == "+2" and battle._floating_health[0].get_theme_color("font_color") == Color("65e58d"), "per-turn healing flashes green +2 over its recipient")
	MiniGameSettings.set_video(&"tcg", &"animation_speed", 0)
	battle._ability_tracers.clear_all()
	battle._show_ability_tracer(effect)
	battle._support.flash_card(false, Adapter.make_instance(view.cards.etg_v_1701))
	check(battle._ability_tracers._arrows.is_empty() and battle._support._flash_cards.get(false) == null, "Instant suppresses ability tracers and card flashes")
	MiniGameSettings.set_video(&"tcg", &"animation_speed", 1)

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
	var portrait: String = engine.players[1].portrait_card_id
	var deck_portrait := Adapter.deck_portrait_id(catalog.cards, catalog.starter_deck(7))
	check(portrait == str(deck_portrait), "opponent portrait comes from shared deck portrait selection")
	var battle := mount(engine, 0)
	var submitted: Array = []
	battle.action_requested.connect(func(action: Dictionary) -> void:
		submitted.append(action.duplicate())
		check(engine.apply_action(0, action), "visible hand/end input resolves through native legality")
		battle.refresh())
	await get_tree().process_frame
	await get_tree().process_frame
	check(battle._combat_log is CombatLogController, "shared top bar remains")
	check(battle._combat_log.left_action == battle._end_button and battle._end_button.get_global_rect().position.x < 12, "END action occupies the top-left of the shared bar")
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
	click_control(battle._combat_log._speed_btn)
	await get_tree().process_frame
	check(MiniGameSettings.video_index(&"tcg", &"animation_speed") == posmod(speed_before - 1, 3), "speed button cycles slow, medium and fast presentation pacing")
	MiniGameSettings.set_video(&"tcg", &"animation_speed", speed_before)
	check(battle._combat_log._toggle_btn.get_global_rect().position.x > battle._end_button.get_global_rect().end.x, "centered combat log remains clear of END")
	check(battle._identities[0] is IdentitySquare and battle._identities[1] is IdentitySquare, "both identities reuse shared squares")
	check(battle._identities[0]._profile_source == ProfileMgr.get_picture_source_texture(ProfileMgr.get_profile_picture()), "player identity uses selected profile picture")
	check(battle._identities[1]._profile_source == Adapter.detail_art(engine.cards[portrait]), "opponent identity uses deck artwork")
	check(battle._identities[0].position.y > battle._content.get_node("Quanta0").position.y and battle._identities[0].position.x < 200, "player portrait below left quanta")
	check(battle._identities[1].position.y < battle._content.get_node("Quanta1").position.y and battle._identities[1].position.x > 1300, "opponent portrait above right quanta")
	check(battle._hands[0].position.x > 1360 and battle._hands[0].position.y > 420 and battle._hands[1].position.x < 200 and battle._hands[1].position.y < 20, "hands occupy opposite corners")
	check(is_equal_approx(battle._content.get_node("HandSection0").size.x / battle._content.get_node("Quanta0").size.x, 0.75), "hand width is three quarters of the identity and quanta columns")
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
	check(hover_rect.position.x <= 9 or hover_rect.end.x >= get_viewport().get_visible_rect().size.x - 9, "hover details pin to a screen edge instead of covering the targeting field")
	battle._preview.hide_preview()
	check(battle._unit_controls[source_uid]._ability.position.y >= battle._unit_controls[source_uid].size.y, "ability floats below the square")
	click_control(battle._end_button)
	check(battle._hands[0].visible and battle._hands[1].visible and battle._end_button.disabled, "hands persist throughout opponent turn")
	check(engine.players[1].portrait_card_id == portrait and engine.view_for_side(1).players[1].portrait_card_id == portrait, "portrait metadata survives native actions and public views")
	await get_tree().process_frame
	await get_tree().process_frame
	check(battle._floating_quanta.size() == 1, "pillar still produces one resource flash")
	var opponent_revision: int = engine.revision
	press_enter()
	check(engine.revision == opponent_revision, "Enter cannot act during the opponent turn")
	engine.end_turn(1, 0)
	battle.refresh()
	var before_keyboard: int = engine.revision
	var input := LineEdit.new()
	battle.add_child(input)
	input.grab_focus()
	press_enter()
	check(engine.revision == before_keyboard, "Enter in a focused text field never ends the turn")
	input.release_focus()
	input.queue_free()
	var popup := StyledConfirmDialog.new()
	popup.setup("INPUT TEST", "", "CLOSE", "CANCEL")
	battle.add_child(popup)
	popup.popup()
	await get_tree().process_frame
	press_enter()
	check(engine.revision == before_keyboard, "Enter in a modal never leaks through to END TURN")
	popup.queue_free()
	await get_tree().process_frame
	var sibling_popup := StyledConfirmDialog.new()
	sibling_popup.setup("PVP STATUS", "", "CLOSE", "CANCEL")
	add_child(sibling_popup)
	sibling_popup.popup()
	await get_tree().process_frame
	press_enter()
	check(engine.revision == before_keyboard, "Enter cannot end the turn behind a parent-owned PVP modal")
	sibling_popup.queue_free()
	await get_tree().process_frame
	battle._hands[0].get_card_control(0).grab_focus()
	press_enter(true)
	check(engine.revision == before_keyboard, "held Enter does not repeat the turn action")
	press_enter()
	check(engine.turn == 1 and submitted.back().type == "end_turn", "Enter routes END TURN even when a hand card owns keyboard focus")
	engine.end_turn(1, 0)
	battle.refresh()
	check(engine.players[0].hand.size() == 8, "native draw reaches full hand")
	var revision: int = engine.revision
	click_control(battle._end_button)
	check(engine.revision == revision and battle._discard_mode and battle._end_button.text == "DISCARD", "full-hand END requests discard without consuming turn")
	check(battle._end_button.get_global_rect().position.x < 12, "DISCARD stays in the top-left after its label changes")
	click_control(battle._end_button)
	check(engine.revision == revision and battle._discard_mode, "clicking centered DISCARD keeps the native turn pending until a card is chosen")
	press_enter()
	check(engine.revision == revision and battle._discard_mode, "Enter on DISCARD still requires choosing a hand card")
	battle._hands[0].get_card_control(3).pressed.emit()
	check(engine.turn == 1 and submitted.back().discard_index == 3, "vertical hand selects the correct required discard")
	battle.queue_free()
	await get_tree().process_frame
	var spectator = Match.new()
	spectator.cards = engine.cards
	spectator.receive_view(engine.view_for_side(-1))
	battle = mount(spectator, -1)
	await get_tree().process_frame
	check(battle._end_button.disabled and battle._hands[0].get_card_control(0).data.hidden and battle._hands[1].get_card_control(0).data.hidden, "spectator corner hands remain opaque and noninteractive")
	battle.queue_free()
	await get_tree().process_frame
	var mirror = Match.new()
	mirror.cards = engine.cards
	mirror.receive_view(engine.view_for_side(1))
	battle = mount(mirror, 1)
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
	await get_tree().process_frame
	await get_tree().process_frame
	for tile: Control in battle._unit_controls.values():
		check(is_equal_approx(tile.size.x, tile.size.y), "dense field and permanent cards remain square")
		check(is_equal_approx(tile.size.x, 105), "field, permanent and equipment squares retain the compact classic scale")
	for side in 2:
		check(battle._content.get_node_or_null("FloodedSlot%d_5" % side) == null and battle._content.get_node_or_null("FloodedSlot%d_6" % side) != null, "Flooding begins after the settled centre-six boundary")
		for section: String in ["Creatures", "Permanents", "Equipment", "HandSection", "Quanta", "IdentitySection"]:
			var panel: Panel = battle._content.get_node(section + str(side))
			var style: StyleBoxFlat = panel.get_theme_stylebox("panel")
			check(style.border_width_left > 0 and is_equal_approx(style.border_color.r, style.border_color.g) and is_equal_approx(style.border_color.g, style.border_color.b) and style.bg_color.a > 0 and style.bg_color.a < 1, "logical section has one translucent gray frame: " + section)
		var mark: Control = battle._content.get_node("Mark%d" % side)
		var weapon: Control = battle._unit_controls[4001 + side * 10]
		var shield: Control = battle._unit_controls[4002 + side * 10]
		check(is_equal_approx(mark.position.y, weapon.position.y) and is_equal_approx(mark.position.y, shield.position.y) and weapon.position.x < shield.position.x and shield.position.x < mark.position.x, "weapon, shield and rightmost mark share one horizontal row")
		var permanent: Control = battle._unit_controls[2000 + side * 100]
		var equipment: Control = battle._content.get_node("Equipment%d" % side)
		check(is_equal_approx(weapon.get_global_rect().get_center().y, equipment.get_global_rect().get_center().y), "weapon, shield and mark squares are vertically centered in their support panel")
		var field: Panel = battle._content.get_node("Creatures%d" % side)
		var rows: Dictionary = {}
		var direct_cards := true
		var reserved_corners_free := true
		var ability_lifts_clear := true
		var reserved: Array = [18, 26] if side == 0 else [0, 8]
		for index in 23:
			var tile: Control = battle._unit_controls[1000 + side * 100 + index]
			rows[tile.position.y] = true
			for child: Node in battle._content.get_children():
				if child is Panel and child != field and not child.name.begins_with("FloodedSlot") and child.get_rect().encloses(tile.get_rect()):
					direct_cards = false
			for corner: int in reserved:
				reserved_corners_free = reserved_corners_free and not tile.get_rect().intersects(battle._creature_grid_cell(side, corner))
			var ability_rect := Rect2(tile.position + tile._ability.position, tile._ability.size)
			tile.mouse_entered.emit()
			ability_lifts_clear = ability_lifts_clear and tile.z_index == 5 and field.get_rect().encloses(ability_rect)
			tile.mouse_exited.emit()
		check(rows.size() == 3 and direct_cards, "all 23 creatures occupy three rows directly on their field without duplicate square containers")
		check(reserved_corners_free, "expanded cards leave multiplayer timer and card-flash corners free")
		check(ability_lifts_clear, "hover lifts complete stats and ability captions above neighboring creature layers")
		var first_cell: Rect2 = battle._creature_cell(side, 0)
		check(first_cell.get_center().distance_to(field.get_rect().get_center()) < 24, "the first creature spawns in the middle of the centre line")
		for safe_slot in 6:
			check(is_equal_approx(battle._creature_cell(side, safe_slot).position.y, first_cell.position.y), "settled Flooding-safe creature slots remain on the centre line")
	var sections: Array[Control] = []
	for side in 2:
		for section: String in ["Creatures", "Permanents", "Equipment", "HandSection", "Quanta", "IdentitySection"]:
			sections.append(battle._content.get_node(section + str(side)))
	for index: int in sections.size():
		for other: Control in sections.slice(index + 1):
			check(not sections[index].get_rect().intersects(other.get_rect()), "logical section borders never overlap: %s and %s" % [sections[index].name, other.name])
	check(battle._content.get_node("Creatures0").position.x == 300 and battle._content.get_node("Creatures0").get_rect().end.x == 1360 and battle._content.get_node("Creatures1").position.x == 230 and battle._content.get_node("Creatures1").get_rect().end.x == 1290, "mirrored creature fields occupy only the clear space between side panels")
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
	check(notation.count("[img=14x14]") == 3 and notation.contains("/6.svg") and notation.contains("/7.svg") and not notation.contains("Fire") and not notation.contains("2:6"), "full rule costs use one colored circle per quanta")
	var stats := Adapter.stats_bbcode({"kind": "creature", "attack": -2, "hp": 7})
	check(stats.contains("-2") and stats.contains("7") and stats.contains(" | ") and stats.contains("#ff7777") and stats.contains("#77dd83"), "signed ATK and HP retain separate colors and a white divider")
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
	for uid: int in targets:
		var tile: Control = battle._unit_controls[uid]
		if uid >= 2000 and uid < 3000:
			continue
		for other_uid: int in targets:
			if uid != other_uid and not (other_uid >= 2000 and other_uid < 3000):
				bounds_clear = bounds_clear and not stage_rect(battle, battle._unit_controls[other_uid]).has_point(stage_rect(battle, tile).get_center())
		for side in 2:
			for corner: int in ([18, 26] if side == 0 else [0, 8]):
				bounds_clear = bounds_clear and not battle._creature_grid_cell(side, corner).has_point(stage_rect(battle, tile).get_center())
	check(bounds_clear, "all creature and equipment click centers remain clear across the layered rows and reserved corners")
	battle._permanent_scrolls[0].scroll_horizontal = 375
	await get_tree().process_frame
	var permanent_offset: int = battle._permanent_scrolls[0].scroll_horizontal
	verify_retained_controls(battle)
	battle.refresh()
	await get_tree().process_frame
	await get_tree().process_frame
	check(permanent_offset > 0 and battle._permanent_scrolls[0].scroll_horizontal == permanent_offset, "permanent scroll survives a board refresh")
	# Presentation events arrive together with the refreshed view. Only the source
	# currently visible through the restored scroll window may produce a flash.
	view._emit_event({"type": "quanta", "side": 0, "uid": 2000, "element": 1, "amount": 3})
	view._emit_event({"type": "quanta", "side": 0, "uid": 2004, "element": 5, "amount": 4})
	view._emit_event({"type": "quanta", "side": 0, "uid": 2015, "element": 4, "amount": 5})
	battle.refresh()
	battle.refresh()
	for _frame: int in 3:
		await get_tree().process_frame
	check(battle._floating_quanta.size() == 1 and battle._floating_quanta[0].text == "+4", "offscreen permanent events do not flash across neighboring sections after refresh: %s" % str(battle._floating_quanta.map(func(label: Label) -> String: return label.text)))
	if not battle._floating_quanta.is_empty():
		var flash: Label = battle._floating_quanta[0]
		var clip: Control = flash.get_parent().get_parent()
		var source: Control = battle._unit_controls[2004]
		var scroll: ScrollContainer = battle._permanent_scrolls[0]
		var visible_window := scroll.get_global_rect()
		visible_window.size.y -= scroll.get_h_scroll_bar().size.y * battle._stage.scale.y
		check(clip == battle._permanent_effects[0] and clip.clip_contents and clip.get_global_rect().is_equal_approx(visible_window), "permanent animation remains clipped to its actual content viewport above the scrollbar")
		check(is_equal_approx(flash.get_global_rect().get_center().x, source.get_global_rect().get_center().x), "flash uses the source position after deferred scroll restoration")
		var before_x := flash.get_global_rect().position.x
		battle._permanent_scrolls[0].scroll_horizontal += 125
		check(is_equal_approx(flash.get_global_rect().position.x, before_x - 125 * battle._stage.scale.x), "an active resource flash follows horizontal scrolling within its clip")
		battle.refresh()
		for _frame: int in 3:
			await get_tree().process_frame
		check(battle._floating_quanta.size() == 1, "refresh neither loses an active resource flash nor replays its event")
	for uid: int in targets:
		battle._hands[0].get_card_control(0).pressed.emit()
		await get_tree().process_frame
		var tile: Control = battle._unit_controls[uid]
		if uid >= 2000 and uid < 3000:
			var scroll: ScrollContainer = battle._permanent_scrolls[0 if uid < 2100 else 1]
			scroll.ensure_control_visible(tile)
			await get_tree().process_frame
			check(scroll.get_global_rect().has_point(tile.get_global_rect().get_center()), "horizontal scrolling exposes permanent target %d" % uid)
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
