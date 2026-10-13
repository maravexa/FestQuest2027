extends Node
## Real browser -> lobby -> alternate battle route in each ENet process.
const Controller = preload("res://mods/iconic_elements/scripts/multiplayer_controller.gd")
const Catalog = preload("res://mods/iconic_elements/scripts/catalog.gd")
const Bridge = preload("res://mods/iconic_elements/scripts/network_bridge.gd")
var failures: int = 0
var role_name: String = "host"
var controller: Control
var closed: bool = false
var balance_before: int = 0

func _ready() -> void:
	run.call_deferred()

func check(value: bool, description: String) -> void:
	print(("PASS: " if value else "FAIL: ") + description)
	if not value:
		failures += 1

func wait_for(predicate: Callable) -> bool:
	var deadline: int = Time.get_ticks_msec() + 10000
	while Time.get_ticks_msec() < deadline:
		if predicate.call():
			return true
		await get_tree().create_timer(0.02).timeout
	check(false, "Timed out waiting for production UI")
	return false

func run() -> void:
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--ie-role="):
			role_name = arg.trim_prefix("--ie-role=")
	var catalog := Catalog.new()
	catalog.rebuild(CardDatabase.get_all_cards())
	controller = Controller.new()
	controller.configure(catalog, 6, catalog.starter_deck(6))
	controller.deck_identity = {"name": "Chosen Resource Portrait", "portrait_card_id": "etg_v_1600"}
	controller.closed.connect(func() -> void: closed = true)
	add_child(controller)
	await get_tree().process_frame
	await get_tree().process_frame
	balance_before = CurrencyMgr.get_doubloons_raw()
	check(controller.browser != null, "production mod opens shared LAN browser")
	check(controller.browser._player_pic() == catalog.source_art_id("etg_v_1600"), "selected non-creature portrait is retained in the LAN loadout")
	if controller.browser == null:
		_finish()
		return
	var display_deck := controller.session.mod_loadout.display_deck as DeckDefinition
	display_deck.profile_card_id = &"etg_v_9999"
	check(controller.browser._player_pic() == str(display_deck.card_ids[0]),
		"an out-of-deck Original portrait is rejected in favor of the submitted deck")
	display_deck.profile_card_id = &"etg_v_1600"
	check(controller.browser.get_children().any(func(child: Node) -> bool: return child is ProfileBar), "LAN browser reuses profile bar")
	var mod_row: String = controller.browser._format_row({"name": "Mod Host", "mod": Bridge.RULESET})
	check(mod_row.contains("MOD: Iconic Elements"), "server list displays optional mod name")
	check(not controller.browser._format_row({"name": "Standard Host"}).contains("MOD:"), "standard server row omits mod tag")
	if role_name == "host":
		controller.browser._host_btn.pressed.emit()
		controller.session.discovery.stop()
		check(controller.session.local_deck_ids() == catalog.starter_deck(6) and controller.session.local_deck_ids().has("etg_v_1600"), "portrait donors preserve actual original resource cards in wire deck")
		check(controller.lobby != null and not controller.lobby._rules_btn.visible and not controller.lobby._tournament_btn.visible,
			"mod lobby uses alternate rules and excludes standard tournament controls")
		var lobby_art := controller.lobby._deck_btn.get_child(0) as TextureRect
		check(not controller.lobby._deck_btn.disabled and lobby_art != null and lobby_art.texture != null,
			"mod lobby keeps the shared deck portrait and picker enabled")
		controller.lobby._deck_btn.pressed.emit()
		await get_tree().process_frame
		check(controller.lobby._deck_popup is SavedDeckPickerPopup
			and not controller.lobby._deck_popup._grid._entries.is_empty(),
			"mod lobby deck square opens the shared saved-deck picker")
		controller.lobby._deck_popup.dismissed.emit()
		await get_tree().process_frame
		print("ICONIC_ELEMENTS_HOST_READY")
		if await wait_for(func() -> bool: return controller.session.has_player_slot_filled()):
			controller.lobby._start_btn.pressed.emit()
			if await wait_for(func() -> bool: return is_instance_valid(controller.battle)):
				check(controller.battle.get_script().resource_path == "res://mods/iconic_elements/scripts/battle_view.gd", "host launches IconicElements battle view")
				check(controller.bridge.engine.players.all(func(player: Dictionary) -> bool: return player.portrait_card_id == catalog.source_art_id("etg_v_1600")), "host and guest retain the selected deck portrait in authoritative views")
				controller.battle._process(0.0)
				if controller.bridge.engine.turn == 0:
					check(controller.battle._support._player_timer_frame.visible, "host uses the shared active-side timer corner")
					if await wait_for(_actions_ready):
						controller.battle.action_requested.emit({"type": "end_turn"})
				else:
					check(controller.bridge.engine.players[1].hand.size() == 7, "random guest opening preserves first-player hand")
				await wait_for(func() -> bool: return controller.bridge.engine.winner == 0)
				await get_tree().create_timer(0.4).timeout
	else:
		controller.browser._connect_to_server({"address": "127.0.0.1", "name": "IconicElements test", "build_info": true,
			"build_version": Constants.BUILD_VERSION, "mod": Bridge.RULESET}, false)
		if await wait_for(func() -> bool: return is_instance_valid(controller.battle)):
			check(controller.battle.get_script().resource_path == "res://mods/iconic_elements/scripts/battle_view.gd", "guest launches IconicElements battle view")
			await wait_for(func() -> bool: return controller.bridge.engine.turn == 1 and _actions_ready())
			check(controller.bridge.engine.players.all(func(player: Dictionary) -> bool: return player.portrait_card_id == catalog.source_art_id("etg_v_1600")), "guest receives both selected deck portraits")
			controller.battle._process(0.0)
			check(controller.battle._support._player_timer_frame.visible, "guest uses the shared active-side timer corner")
			check(controller.bridge.engine.players[0].hand.all(func(id: String) -> bool: return id.is_empty()), "guest battle receives hidden opponent hand")
			controller.battle._combat_log.toggle_expanded()
			var authoritative_log: Array = controller.bridge.engine.log.duplicate()
			var rejected: Array = [false, false, 0]
			controller.bridge.action_rejected.connect(func(_reason: String) -> void:
				rejected[0] = true
				rejected[1] = controller.bridge.engine.log == authoritative_log
				rejected[2] = Time.get_ticks_msec())
			controller.bridge.submit_action({"type": "play", "index": 999})
			await wait_for(func() -> bool: return bool(rejected[0]))
			check(bool(rejected[1]), "rejected action hint does not alter authoritative log cursor")
			# Invalid requests share the bridge's 25 ms ingress limiter. Wait for both
			# presentation readiness and that bounded cooldown before the real action.
			if await wait_for(func() -> bool:
				return _actions_ready() and Time.get_ticks_msec() >= int(rejected[2]) + 30):
				controller.battle.action_requested.emit({"type": "concede"})
			await wait_for(func() -> bool: return controller.bridge.engine.winner == 0)
	if await wait_for(func() -> bool: return is_instance_valid(controller.post_game)):
		check(controller.post_game.visible and controller.post_game is PostGameController, "terminal match opens shared postgame review")
		check(not controller.battle.visible and controller.battle.process_mode == Node.PROCESS_MODE_DISABLED, "terminal match stops battle UI processing")
		if role_name == "client":
			check(controller.battle._combat_log._log_text.get_parsed_text().contains("concedes."), "host log line after rejection remains visible in combat log")
		var result_id: int = controller.post_game.get_instance_id()
		controller._on_state_changed()
		controller._on_state_changed()
		await get_tree().process_frame
		check(controller.post_game.get_instance_id() == result_id, "repeated terminal state cannot remount results")
		var settled: Dictionary = controller._reward_flow.settle()
		check(settled.doubloons == 0 and settled.spins == 0 and CurrencyMgr.get_doubloons_raw() == balance_before, "PVP postgame preserves zero-currency and zero-spin policy")
		controller.post_game.back_requested.emit()
	else:
		controller._finish()
	check(closed, "postgame exit returns control to mod menu")
	controller.queue_free()
	await get_tree().process_frame
	await get_tree().process_frame
	check(get_tree().root.get_node_or_null("MpSession") == null, "exit releases shared session root")
	check(get_tree().root.get_node_or_null("IconicElementsBridge") == null, "exit releases mod bridge root")
	check(not multiplayer.has_multiplayer_peer(), "exit closes network peer")
	_finish()

func _finish() -> void:
	print("ICONIC_ELEMENTS_NETWORK ui_flow %s: %s" % [role_name, "PASS" if failures == 0 else "FAIL"])
	AudioMgr.request_quit(0 if failures == 0 else 1)


func _actions_ready() -> bool:
	return is_instance_valid(controller) and is_instance_valid(controller.bridge) \
		and is_instance_valid(controller.battle) \
		and not controller.bridge.presentation_pending() \
		and not controller.battle.is_presenting_actions()
