extends Node
## Launched as separate host/client OS processes by run_network_checks.py.
const Catalog = preload("res://mods/iconic_elements/scripts/catalog.gd")
const Bridge = preload("res://mods/iconic_elements/scripts/network_bridge.gd")
var session: MultiplayerSession
var bridge: Node
var catalog: RefCounted
var role_name: String = ""
var scenario: String = "duel"
var failures: int = 0
var rejections: int = 0
var disconnected: bool = false
var config_seen: Dictionary = {}
var _done: bool = false
var sync_failures: int = 0
var forbidden_id: String = ""
var view_count: int = 0
var peer_connections: int = 0
var peer_departures: int = 0

func _ready() -> void:
	run.call_deferred()

func check(value: bool, description: String) -> void:
	print(("PASS: " if value else "FAIL: ") + description)
	if not value:
		failures += 1

func wait_for(predicate: Callable, seconds: float = 8.0) -> bool:
	var deadline: int = Time.get_ticks_msec() + int(seconds * 1000.0)
	while Time.get_ticks_msec() < deadline:
		if predicate.call():
			return true
		await get_tree().create_timer(0.02).timeout
	check(false, "Timed out waiting for network state")
	return false

func run() -> void:
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--ie-role="):
			role_name = arg.trim_prefix("--ie-role=")
		if arg.begins_with("--ie-case="):
			scenario = arg.trim_prefix("--ie-case=")
	catalog = Catalog.new()
	for source: CardDefinition in CardDatabase.get_all_cards():
		if source.season == Constants.Season.S27:
			forbidden_id = str(source.id)
			break
	if scenario == "custom_cards" and role_name == "host":
		catalog.customizations["etg_v_1600"] = {"element": 7, "art_source_id": "mg_special_thunderstorm"}
	if scenario == "ability_events" and role_name == "host":
		catalog.customizations["etg_v_1307"] = {"cost": 0, "attack": 0, "hp": 10, "cast_cost": 0}
		catalog.customizations["etg_v_1603"] = {"cost": 0, "attack": 0, "hp": 1}
	catalog.rebuild(CardDatabase.get_all_cards())
	var deck: Array = []
	for i in 30:
		deck.append(("etg_v_1603" if role_name == "host" else "etg_v_1307") if scenario == "ability_events" and i < 6 else "etg_v_1600")
	session = MultiplayerSession.new()
	session.name = MultiplayerSession.SESSION_NODE_NAME
	session.mod_identity = Bridge.RULESET.duplicate(true)
	if role_name == "host" and scenario == "reverse_mismatch":
		session.mod_identity = {}
	if role_name != "host" and scenario == "mismatch":
		session.mod_identity = {}
	if role_name != "host" and scenario == "wrong_version":
		session.mod_identity["version"] = "old-rules"
	get_tree().root.add_child(session)
	multiplayer.peer_connected.connect(func(_id: int) -> void: peer_connections += 1)
	multiplayer.peer_disconnected.connect(func(_id: int) -> void: peer_departures += 1)
	session.match_starting.connect(_start_match)
	session.connection_failed.connect(func(reason: String) -> void:
		check(reason.contains("Different game rules"), "mismatch rejected with ruleset explanation")
		rejections += 1)
	session.server_disconnected.connect(func() -> void: disconnected = true)
	if role_name == "host":
		check(session.host_game("IconicElements test", "Host", deck, 6) == OK, "host binds ENet")
		session.discovery.stop()
		print("ICONIC_ELEMENTS_HOST_READY")
		if scenario in ["mismatch", "wrong_version", "reverse_mismatch"]:
			await wait_for(func() -> bool: return peer_connections > 0)
			await wait_for(func() -> bool: return peer_departures > 0)
			check(session.lobby_roster.size() == 1, "incompatible client never obtains a role")
		else:
			if await wait_for(func() -> bool: return session.has_player_slot_filled()):
				check(session.lobby_roster[1].get("mod", {}) == Bridge.RULESET, "real handshake carries mod identity")
				session.start_match()
				if scenario in ["forbidden_payload", "forbidden_snapshot"]:
					await wait_for(func() -> bool: return not bridge._sent_catalog.is_empty())
					await get_tree().create_timer(0.2).timeout
					var bad: Dictionary = bridge.engine.wire_catalog()
					var definition: Dictionary = bad.etg_v_1600.duplicate(true)
					definition["id"] = forbidden_id
					definition["source_season"] = int(Constants.Season.S27)
					bad[forbidden_id] = definition
					var snapshot: Dictionary = bridge.engine.view_for_side(1)
					if scenario == "forbidden_snapshot":
						snapshot.players[1].hand[0] = forbidden_id
						bad = {}
					bridge._rpc_sync.rpc_id(int(config_seen.client_peer_id), bad, snapshot)
				if scenario == "host_disconnect":
					await get_tree().create_timer(0.6).timeout
					session.leave()
				else:
					await wait_for(func() -> bool: return is_instance_valid(bridge) and bridge.engine.winner == 0)
					var terminal: int = bridge.engine.revision
					await get_tree().create_timer(0.4).timeout
					bridge._process(120.0)
					check(bridge.engine.revision == terminal and bridge.engine.winner == 0, "disconnect and clock ticks preserve first terminal result")
					check(bridge.engine.timer_seconds < 0.0, "terminal clock is hidden and no longer active")
					if scenario == "duel":
						check(terminal == 5, "only validated and current-revision actions mutate host")
					elif scenario == "disconnect":
						check("out" in bridge.engine.players[1].flags, "seated disconnect uses upstream player death")
	else:
		check(session.join_game("127.0.0.1", role_name == "spectator", "Guest", deck, 6, "", Constants.BUILD_VERSION, true) == OK, "guest connects with ENet")
		if scenario in ["mismatch", "wrong_version", "reverse_mismatch"]:
			await wait_for(func() -> bool: return rejections == 1)
			check(session.role == MultiplayerSession.Role.NONE, "rejected peer leaves cleanly")
		else:
			if await wait_for(func() -> bool: return is_instance_valid(bridge) and bridge.engine.players.size() == 2):
				check(not config_seen.has("seed") and not config_seen.has("host_deck_ids") and not config_seen.has("client_deck_ids"), "match launch does not expose deck lists or shuffle seed")
				check(bridge.engine.players[0].hand.all(func(id: String) -> bool: return id.is_empty()), "opponent hand hidden over ENet")
				if role_name == "spectator":
					check(bridge.engine.players[1].hand.all(func(id: String) -> bool: return id.is_empty()), "spectator sees neither hand")
				else:
					check(bridge.engine.players[1].hand.all(func(id: String) -> bool: return not id.is_empty()), "guest sees its own hand")
				for player: Dictionary in bridge.engine.players:
					check(player.deck.all(func(id: String) -> bool: return id.is_empty()), "deck order hidden over ENet")
				check(catalog.cards.etg_v_1600.cost == 0, "wire catalogue retains the original printed cost")
				check(load("res://mods/iconic_elements/scripts/card_adapter.gd").card_art(catalog.cards.etg_v_1600) is Texture2D, "original identity resolves bundled card art")
				check(bridge.engine.match_id.length() == 32, "match identity reaches guests and spectators")
				if scenario != "timer":
					check(bridge.engine.timer_duration == 60.0, "mod uses the standard sixty-second LAN turn timer")
				if scenario == "spectator":
					if role_name == "spectator":
						if not await wait_for(func() -> bool: return bridge.engine.events.size() == 3 and bridge.engine.event_sequence == 3):
							finish()
							return
						var history: Array = bridge.engine.events
						check(history.size() == 3 and history[0].type == "play" and history[0].side == 0
							and history[1].type == "quanta" and history[1].side == 0
							and history[1].uid == -1 and history[1].element == 6 and history[1].amount == 1
							and history[2].type == "quanta" and history[2].side == 0
							and history[2].uid > 0 and history[2].element == 6 and history[2].amount == 1
							and bridge.engine.event_sequence == 3,
							"late spectator receives bounded play, Mark, and pillar history")
						var battle_script: GDScript = load("res://mods/iconic_elements/scripts/battle_view.gd")
						var view: Control = battle_script.new()
						view.configure(catalog, bridge.engine, -1, true)
						add_child(view)
						check(view._last_event_id == bridge.engine.event_sequence and view._floating_quanta.is_empty(), "late spectator initializes watermark without replaying flashes")
						view.refresh()
						check(view._last_event_id == bridge.engine.event_sequence and view._floating_quanta.is_empty(), "repeated view refresh does not replay historical quanta")
						view.queue_free()
						var before: int = bridge.engine.revision
						bridge._rpc_action.rpc_id(1, {"type": "concede"}, before)
						await get_tree().create_timer(0.2).timeout
						check(bridge.engine.revision == before and bridge.engine.winner == -1, "spectator cannot submit player actions")
					else:
						await wait_for(func() -> bool: return session.lobby_roster.size() == 3)
						await wait_for(func() -> bool: return session.lobby_roster.size() == 2)
						check(bridge.engine.winner == -1, "spectator departure does not decide match")
						bridge.submit_action({"type": "concede"})
						await wait_for(func() -> bool: return bridge.engine.winner == 0)
				elif scenario == "custom_cards":
					check(catalog.cards.etg_v_1600.element == 7 and bridge.engine.hand_card(1, 0).element == 7, "host card edit reaches guest catalogue and native instances")
					check(catalog.cards.etg_v_1600.art_source_id == "mg_special_thunderstorm", "host selected artwork reaches guest")
					bridge.submit_action({"type": "play", "index": 0})
					await wait_for(func() -> bool: return bridge.engine.revision == 2)
					check(bridge.engine.players[1].pillars[0].element == 7, "edited card plays through authoritative native engine")
					# Distinct human actions respect the host's 25ms burst bound.
					await get_tree().create_timer(0.04).timeout
					bridge.submit_action({"type": "concede"})
					await wait_for(func() -> bool: return bridge.engine.winner == 0)
				elif scenario == "events":
					await _exercise_events()
				elif scenario == "ability_events":
					await _exercise_ability_events()
				elif scenario == "timer":
					await _exercise_timer()
				elif scenario == "presentation":
					await _exercise_presentation()
				elif scenario in ["forbidden_payload", "forbidden_snapshot"]:
					await wait_for(func() -> bool: return sync_failures == 1)
					check(not catalog.cards.has(forbidden_id) and not bridge.engine.cards.has(forbidden_id), "forbidden host card never enters guest catalogue")
					check(not bridge.engine.players[1].hand.has(forbidden_id), "forbidden snapshot card never enters guest hand")
					check(session.role == MultiplayerSession.Role.NONE, "forbidden card payload closes connection")
				elif scenario == "duel":
					await _exercise_duel()
				elif scenario == "disconnect":
					session.leave()
				elif scenario == "host_disconnect":
					await wait_for(func() -> bool: return disconnected)
					check(bridge.engine.winner == -1, "host disappearance does not invent a winner")
	finish()

func _start_match(config: Dictionary) -> void:
	config_seen = config
	if role_name == "host":
		# Deterministic native coin toss for ordered transport scenarios; UI case exercises random production.
		config["seed"] = 12
	if scenario == "timer" and role_name == "host":
		config["turn_timer_seconds"] = 2.0
	bridge = Bridge.new()
	bridge.name = Bridge.NODE_NAME
	check(bridge.configure(session, catalog, config), "bridge creates mod engine")
	bridge.action_rejected.connect(func(_reason: String) -> void: rejections += 1)
	bridge.sync_failed.connect(func(_reason: String) -> void: sync_failures += 1)
	check(bridge.valid_definitions(catalog.cards), "matching original source definitions accepted")
	var rejected: Dictionary = catalog.cards.duplicate(true)
	# Original identity is the bundled ID/code pair; donor seasons are not rules metadata.
	rejected.etg_v_1600["code"] = 1601
	check(not bridge.valid_definitions(rejected), "mismatched Original source code rejected")
	rejected = catalog.cards.duplicate(true)
	rejected.etg_v_1600.cost = 99
	check(not bridge.valid_definitions(rejected), "changed original card cost rejected")
	if not forbidden_id.is_empty():
		var disguised: Dictionary = catalog.cards.etg_v_1600.duplicate(true)
		disguised["id"] = forbidden_id
		disguised["source_season"] = int(Constants.Season.S25)
		rejected = {forbidden_id: disguised}
		check(not bridge.valid_definitions(rejected), "S27 source identity rejected even with disguised season")
	bridge.state_changed.connect(func() -> void:
		view_count += 1
		# Transport-only fixtures have no renderer; acknowledge this revision.
		if scenario != "presentation" or role_name == "host":
			bridge.presentation_finished(bridge.engine.revision)
		if role_name == "host" and bridge.engine.winner < 0 and bridge.engine.turn == 0 and bridge.engine.players[1].get("resigned", false):
			_submit_after_presentation({"type": "end_turn", "discard_index": 0 if bridge.engine.players[0].hand.size() >= 8 else -1})
		if scenario == "duel" and role_name == "host" and bridge.engine.revision == 3 and bridge.engine.turn == 0:
			_submit_after_presentation({"type": "end_turn", "discard_index": 0})
		if scenario == "ability_events" and role_name == "host" and bridge.engine.revision == 4 and bridge.engine.turn == 0:
			_submit_after_presentation({"type": "end_turn", "discard_index": 0 if bridge.engine.players[0].hand.size() >= 8 else -1}))
	get_tree().root.add_child(bridge)
	if role_name == "host":
		if scenario == "spectator":
			_prepare_spectator_history.call_deferred()
		else:
			if scenario == "ability_events":
				var opening_index: int = bridge.engine.players[0].hand.find("etg_v_1603")
				check(opening_index >= 0, "legal six-copy ability deck draws a creature")
				bridge.submit_action({"type": "play", "index": opening_index})
			bridge.submit_action({"type": "end_turn"})
	elif scenario == "spectator" and role_name == "client":
		_prepare_spectator_history.call_deferred()


## Seed 12 is this fixture's verified host opener. Wait for the guest's presentation acknowledgement
## between actions, then expose a marker so the runner joins after all three public events exist.
func _prepare_spectator_history() -> void:
	if role_name == "host":
		check(bridge.engine.turn == 0 and bridge.engine.revision == 0,
			"spectator fixture seed gives the host the opening turn")
		if not await wait_for(func() -> bool: return not bridge.presentation_pending()):
			return
		bridge.submit_action({"type": "play", "index": 0})
		if not await wait_for(func() -> bool: return bridge.engine.events.size() >= 1):
			return
		if not await wait_for(func() -> bool: return not bridge.presentation_pending()):
			return
		bridge.submit_action({"type": "end_turn"})
	var ready: bool = await wait_for(func() -> bool:
		return bridge.engine.events.size() == 3 and bridge.engine.event_sequence == 3)
	if role_name == "client" and ready:
		print("ICONIC_ELEMENTS_SPECTATOR_HISTORY_READY")

func _exercise_duel() -> void:
	check(bridge.engine.turn == 1 and bridge.engine.revision == 1, "guest receives authoritative opening turn")
	bridge.submit_action({"type": "play", "index": 999})
	await wait_for(func() -> bool: return rejections == 1)
	check(bridge.engine.revision == 1, "invalid action rejected without mutation")
	await get_tree().create_timer(0.06).timeout
	bridge.submit_action({"type": "play", "index": 0})
	await wait_for(func() -> bool: return bridge.engine.revision == 2)
	check(bridge.engine.players[1].hand.size() == 7, "guest legal play removes exactly one card after opening draw")
	await get_tree().create_timer(0.06).timeout
	bridge._rpc_action.rpc_id(1, {"type": "play", "index": 0}, 1)
	await wait_for(func() -> bool: return rejections == 2)
	check(bridge.engine.revision == 2 and bridge.engine.players[1].hand.size() == 7, "stale replay cannot play shifted hand index")
	await get_tree().create_timer(0.06).timeout
	bridge.submit_action({"type": "end_turn"})
	await wait_for(func() -> bool: return bridge.engine.revision == 4)
	check(bridge.engine.turn == 1, "both seats advance through authoritative turns")
	await get_tree().create_timer(0.06).timeout
	bridge.submit_action({"type": "concede"})
	await wait_for(func() -> bool: return bridge.engine.winner == 0)
	check(bridge.engine.revision == 5, "guest concession propagated as terminal result")

func _submit_after_presentation(action: Dictionary) -> void:
	await get_tree().process_frame
	await wait_for(func() -> bool: return not bridge.presentation_pending())
	bridge.submit_action(action)

func _exercise_presentation() -> void:
	# Finish the initial snapshot, then hold the next action as a slow renderer.
	bridge.presentation_finished(bridge.engine.revision)
	await wait_for(func() -> bool: return not bridge.presentation_pending())
	bridge.submit_action({"type": "play", "index": 0})
	await wait_for(func() -> bool: return bridge.engine.revision == 2)
	check(bridge.presentation_pending(), "host holds the next action for a slow seated presenter")
	var seconds: float = bridge.engine.timer_seconds
	await get_tree().create_timer(0.4).timeout
	check(is_equal_approx(bridge.engine.timer_seconds, seconds), "presentation time does not consume the turn clock")
	bridge.submit_action({"type": "end_turn"})
	await wait_for(func() -> bool: return rejections == 1)
	check(bridge.engine.revision == 2, "host rejects actions before presentation completion")
	bridge.presentation_finished(1)
	await get_tree().create_timer(0.1).timeout
	check(bridge.presentation_pending(), "stale completion cannot release a newer action")
	bridge.presentation_finished(bridge.engine.revision)
	await wait_for(func() -> bool: return not bridge.presentation_pending())
	bridge.submit_action({"type": "concede"})
	await wait_for(func() -> bool: return bridge.engine.winner == 0)

func _exercise_events() -> void:
	var match_id: String = bridge.engine.match_id
	bridge.submit_action({"type": "play", "index": 0})
	await wait_for(func() -> bool: return bridge.engine.revision == 2)
	var play_events: Array = bridge.engine.events.filter(func(event: Dictionary) -> bool: return event.type == "play")
	check(play_events.size() == 1, "accepted card play broadcasts public preview event")
	var pillar_uid: int = bridge.engine.players[1].pillars[0].uid
	check(not play_events.is_empty() and play_events[0].card_id == "etg_v_1600"
		and play_events[0].side == 1 and play_events[0].source_uid == pillar_uid,
		"public play event identifies the played card, side and runtime source")
	bridge.presentation_finished(bridge.engine.revision)
	await wait_for(func() -> bool: return not bridge.presentation_pending())
	bridge.submit_action({"type": "end_turn"})
	await wait_for(func() -> bool: return bridge.engine.revision == 3)
	var quanta_events: Array = bridge.engine.events.filter(func(event: Dictionary) -> bool:
		return event.type == "quanta" and int(event.amount) > 0 and event.id > play_events[0].id)
	var pillar_events: Array = quanta_events.filter(func(event: Dictionary) -> bool: return event.uid == pillar_uid)
	check(quanta_events.size() == 2, "Mark and pillar income broadcast quanta events")
	check(pillar_events.size() == 1 and pillar_events[0].amount == 1, "quanta event targets the exact generating pillar")
	check(not play_events.is_empty() and not quanta_events.is_empty() and quanta_events[0].id > play_events[0].id
		and bridge.engine.event_sequence == bridge.engine.events.back().id, "event IDs increase and match public watermark")
	var received: Array = bridge.engine.events.duplicate(true)
	var before: int = view_count
	bridge._rpc_request_view.rpc_id(1)
	await wait_for(func() -> bool: return view_count > before)
	check(bridge.engine.events == received and bridge.engine.event_sequence == received.back().id, "repeated snapshot retains IDs without creating replay events")
	check(bridge.engine.match_id == match_id, "same match keeps identity across events and repeat snapshots")
	await wait_for(func() -> bool: return not bridge.presentation_pending())
	bridge.submit_action({"type": "concede"})
	await wait_for(func() -> bool: return bridge.engine.winner == 0)


func _exercise_ability_events() -> void:
	var opening_index: int = bridge.engine.players[1].hand.find("etg_v_1307")
	check(opening_index >= 0, "guest legal six-copy ability deck draws a creature")
	bridge.submit_action({"type": "play", "index": opening_index})
	await wait_for(func() -> bool: return bridge.engine.revision == 3)
	await get_tree().create_timer(0.06).timeout
	bridge.submit_action({"type": "end_turn"})
	await wait_for(func() -> bool: return bridge.engine.revision == 5)
	var source: int = bridge.engine.players[1].creatures[0].uid
	var target: int = bridge.engine.players[0].creatures[0].uid
	await get_tree().create_timer(0.06).timeout
	bridge.submit_action({"type": "activate", "source_uid": source, "target_side": 0, "target_uid": target})
	await wait_for(func() -> bool: return bridge.engine.revision == 6)
	var events: Array = bridge.engine.events.filter(func(event: Dictionary) -> bool: return event.type == "ability_target")
	check(events.size() == 1 and events[0].source_uid == source and events[0].target_uid == target and events[0].element == 3, "native ability target and free-cost element survive actual ENet")
	check(bridge.engine.log.has("Fire Spirit dies from Otyugh's Devour."), "authoritative named creature death cause reaches guest log")
	check(bridge.engine.players[0].creatures.is_empty(), "guest sees exact native death result")
	var before: int = view_count
	bridge._rpc_request_view.rpc_id(1)
	await wait_for(func() -> bool: return view_count > before)
	check(bridge.engine.events.filter(func(event: Dictionary) -> bool: return event.type == "ability_target").size() == 1, "repeated snapshot keeps a single authoritative activation event")
	await get_tree().create_timer(0.06).timeout
	bridge.submit_action({"type": "concede"})
	await wait_for(func() -> bool: return bridge.engine.winner == 0)

func _exercise_timer() -> void:
	check(bridge.engine.timer_duration == 2.0 and bridge.engine.timer_seconds > 0.0, "guest receives host's turn clock")
	var before_revision: int = bridge.engine.revision
	var before_hand: Array = bridge.engine.players[1].hand.duplicate()
	check(before_hand.size() == 8, "timer fixture begins with full hand")
	bridge.engine.timer_seconds = 0.0
	bridge._process(5.0)
	check(bridge.engine.revision == before_revision and bridge.engine.turn == 1, "guest clock reaching zero cannot expire the turn")
	await wait_for(func() -> bool: return bridge.engine.timer_seconds > 0.0 or bridge.engine.revision > before_revision)
	check(bridge.engine.revision == before_revision, "clock-only correction does not mutate board revision")
	await wait_for(func() -> bool: return bridge.engine.revision == before_revision + 1)
	check(bridge.engine.turn == 0, "host timeout advances the active guest's turn once")
	check(bridge.engine.players[1].hand == before_hand.slice(1), "timeout deterministically discards full-hand index zero")
	check(bridge.engine.timer_seconds > 1.0, "next turn starts with a fresh authoritative clock")
	var timeout_revision: int = bridge.engine.revision
	await get_tree().create_timer(0.3).timeout
	check(bridge.engine.revision == timeout_revision, "expired prior clock does not expire the next turn")
	bridge.submit_action({"type": "concede"})
	await wait_for(func() -> bool: return bridge.engine.winner == 0)
	check(bridge.engine.timer_seconds < 0.0, "guest terminal snapshot stops turn clock")


func finish() -> void:
	if _done:
		return
	_done = true
	if is_instance_valid(bridge):
		bridge.queue_free()
	if is_instance_valid(session):
		session.leave()
		session.queue_free()
	print("ICONIC_ELEMENTS_NETWORK %s %s: %s" % [scenario, role_name, "PASS" if failures == 0 else "FAIL"])
	get_tree().quit(0 if failures == 0 else 1)
