extends Node
## Host-authoritative alternate engine. RPC node lives at /root/IconicElementsBridge.
## Client requests never include a trusted seat, state, card definition or random seed.
const NODE_NAME: StringName = &"IconicElementsBridge"
const RULESET = {"id": "iconic_elements", "name": "Iconic Elements", "version": Constants.BUILD_VERSION + ".presentation7"}
const CLOCK_SYNC_INTERVAL: float = 0.25
const STANDARD_TURN_SECONDS: float = MultiplayerBattleViewController.MP_TURN_SECONDS
const DeckRules = preload("res://mods/iconic_elements/scripts/deck_rules.gd")
const Customization = preload("res://mods/iconic_elements/scripts/card_customization.gd")
const CatalogScript = preload("res://mods/iconic_elements/scripts/catalog.gd")
const MatchScript = preload("res://mods/iconic_elements/scripts/match.gd")
signal state_changed
signal action_rejected(reason: String)
signal sync_failed(reason: String)
signal presentation_released

var session: MultiplayerSession
var catalog: RefCounted
var engine: RefCounted
var local_side: int = -1
var error: String = ""
var _opponent_id: int = 0
var _sent_catalog: Dictionary = {}
var _last_request: Dictionary = {}
var _allowed_ids: Dictionary = {}
var _clock_turn: int = -1
var _clock_sync_elapsed: float = 0.0
var _received_initial_view: bool = false
var _local_presenting := false
var _peer_presenting := false
var _remote_presenting := false

func presentation_finished(revision: int) -> void:
	if revision != engine.revision:
		return
	if session.role == MultiplayerSession.Role.HOST:
		_local_presenting = false
		_release_presentations_if_ready()
	elif session.role == MultiplayerSession.Role.PLAYER and multiplayer.has_multiplayer_peer():
		_rpc_presentation_finished.rpc_id(1, revision)

@rpc("any_peer", "call_remote", "reliable")
func _rpc_presentation_finished(revision: int) -> void:
	if session.role == MultiplayerSession.Role.HOST and multiplayer.get_remote_sender_id() == _opponent_id and revision == engine.revision:
		_peer_presenting = false
		_release_presentations_if_ready()

func _release_presentations_if_ready() -> void:
	if _local_presenting or _peer_presenting:
		return
	for peer: int in session.get_viewer_peer_ids():
		if _sent_catalog.has(peer):
			_rpc_presentation_released.rpc_id(peer, engine.revision, engine.timer_seconds)
	presentation_released.emit()

@rpc("authority", "call_remote", "reliable")
func _rpc_presentation_released(revision: int, seconds: float) -> void:
	if revision == engine.revision:
		_remote_presenting = false
		engine.timer_seconds = seconds
		presentation_released.emit()

func presentation_pending() -> bool:
	return _local_presenting or _peer_presenting or _remote_presenting

func configure(p_session: MultiplayerSession, p_catalog: RefCounted, config: Dictionary) -> bool:
	session = p_session
	catalog = p_catalog
	engine = _new_engine()
	_build_allowed_ids()
	_opponent_id = int(config.get("client_peer_id", 0))
	if not MultiplayerSession.BuildIdentity.same_mod({"mod": ruleset_identity()}, config):
		error = "The server is not running the matching IconicElements ruleset."
		return false
	if session.role == MultiplayerSession.Role.HOST:
		if not valid_definitions(catalog.cards):
			error = "IconicElements now requires the pinned Original card catalogue. Return to the menu and reload the mod."
			return false
		local_side = 0
		var decks: Array = [config.get("host_deck_ids", []), config.get("client_deck_ids", [])]
		var marks: Array = [int(config.get("host_guild", 6)), int(config.get("client_guild", 6))]
		for side in 2:
			if not valid_deck(decks[side], marks[side]):
				error = "Player %d has an invalid IconicElements loadout. Return to the mod menu and choose a starter deck." % (side + 1)
				return false
		if not engine.start(catalog.cards, decks, marks, int(config.get("seed", 2027))):
			error = str(engine.error)
			return false
		engine.players[0]["name"] = str(config.get("host_name", "Host"))
		engine.players[1]["name"] = str(config.get("client_name", "Opponent"))
		for side: int in range(2):
			var portrait := str(config.get("host_pic" if side == 0 else "client_pic", ""))
			for id: String in decks[side]:
				if not portrait.is_empty() and id == portrait:
					engine.players[side]["portrait_card_id"] = portrait
					break
		var rules: Dictionary = config.get("match_rules", {})
		var requested: Variant = config.get("turn_timer_seconds", rules.get("turn_timer_seconds", STANDARD_TURN_SECONDS))
		engine.timer_duration = clampf(float(requested), 0.0, 3600.0) if (requested is int or requested is float) and is_finite(float(requested)) else STANDARD_TURN_SECONDS
		_reset_turn_clock()
	else:
		local_side = 1 if session.role == MultiplayerSession.Role.PLAYER else -1
	return true

func ruleset_identity() -> Dictionary:
	return RULESET.duplicate(true)

func _new_engine() -> RefCounted:
	return MatchScript.new()

func valid_deck(deck: Variant, mark: int) -> bool:
	if not deck is Array or deck.size() < 30 or deck.size() > 60 or mark < 1 or mark > 12:
		return false
	for id: Variant in deck:
		if not id is String or not catalog.cards.has(id) or not _allowed_ids.has(id):
			return false
	return DeckRules.validate_cards(catalog.cards, deck).is_empty()

func _ready() -> void:
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	if session.role != MultiplayerSession.Role.HOST:
		_rpc_request_view.rpc_id(1)

func submit_action(action: Dictionary) -> void:
	if session == null or not multiplayer.has_multiplayer_peer():
		return
	if session.role == MultiplayerSession.Role.HOST:
		if not _commit(0, action):
			action_rejected.emit(engine.error if not engine.error.is_empty() else "That action is no longer legal. Choose a valid card or target.")
	elif session.role == MultiplayerSession.Role.PLAYER:
		_rpc_action.rpc_id(1, action, engine.revision)

func _commit(side: int, action: Dictionary, timed_out: bool = false) -> bool:
	if presentation_pending():
		engine.error = "Wait for the current action to finish."
		return false
	if not engine.apply_action(side, action):
		return false
	_local_presenting = true
	_peer_presenting = _sent_catalog.has(_opponent_id)
	if timed_out:
		engine.log.append("%s's turn timer expired." % str(engine.players[side].name))
	_update_clock_after_action()
	broadcast()
	state_changed.emit()
	return true

func broadcast() -> void:
	if session.role != MultiplayerSession.Role.HOST:
		return
	for id: int in session.get_viewer_peer_ids():
		# A peer requests its first snapshot after mounting this exact RPC path. Sending before
		# that handshake can race scene construction, especially on slower devices.
		if _sent_catalog.has(id):
			_send_view(id)

func _send_view(id: int) -> void:
	var side: int = 1 if id == _opponent_id and session.role_of(id) == MultiplayerSession.Role.PLAYER else -1
	var definitions: Dictionary = {} if _sent_catalog.has(id) else engine.wire_catalog()
	_sent_catalog[id] = true
	var snapshot: Dictionary = engine.view_for_side(side)
	snapshot["presentation_pending"] = presentation_pending()
	_rpc_sync.rpc_id(id, definitions, snapshot)

@rpc("any_peer", "call_remote", "reliable")
func _rpc_request_view() -> void:
	if session.role != MultiplayerSession.Role.HOST:
		return
	var sender: int = multiplayer.get_remote_sender_id()
	if not session.get_viewer_peer_ids().has(sender):
		return
	_send_view(sender)

@rpc("any_peer", "call_remote", "reliable")
func _rpc_action(action: Dictionary, expected_revision: int) -> void:
	if session.role != MultiplayerSession.Role.HOST:
		return
	var sender: int = multiplayer.get_remote_sender_id()
	if sender != _opponent_id or session.role_of(sender) != MultiplayerSession.Role.PLAYER:
		return
	if action.size() > 8 or var_to_bytes(action).size() > 1024:
		return
	if expected_revision != engine.revision:
		_rpc_rejected.rpc_id(sender, "The board changed. Your view has been refreshed; choose your action again.")
		_send_view(sender)
		return
	# Bound bursts independently of legality; an accepted turn must always be engine-validated.
	var now: int = Time.get_ticks_msec()
	var last: int = int(_last_request.get(sender, -100))
	if now - last < 25:
		return
	_last_request[sender] = now
	if not _commit(1, action):
		_rpc_rejected.rpc_id(sender, engine.error if not engine.error.is_empty() else "That action is no longer legal. Choose a valid card or target.")
		_send_view(sender)

@rpc("authority", "call_remote", "reliable")
func _rpc_sync(definitions: Dictionary, snapshot: Dictionary) -> void:
	if session.role == MultiplayerSession.Role.HOST:
		return
	if not definitions.is_empty() and not valid_definitions(definitions):
		_reject_sync("The host sent unsupported cards. Original card rules must match the pinned catalogue; temporary art must use eligible S25/S26 Icons cards.")
		return
	var incoming: Dictionary = catalog.cards if definitions.is_empty() else definitions
	if (not _received_initial_view and definitions.is_empty()) or not valid_snapshot_cards(snapshot, incoming):
		_reject_sync("The host sent an incompatible card view. No unsupported card data was installed.")
		return
	if not definitions.is_empty():
		# Original gameplay definitions must match the pinned catalogue. Art donors are separate
		# eligible core IDs; no Resource objects, paths or user override writes are transported.
		var old_cards: Dictionary = catalog.cards
		catalog.cards = definitions.duplicate(true)
		for id: String in catalog.cards:
			catalog.cards[id]["art"] = (old_cards.get(id, {}) as Dictionary).get("art")
		engine.cards = catalog.cards.duplicate(true)
	_remote_presenting = bool(snapshot.get("presentation_pending", false))
	engine.receive_view(snapshot)
	_received_initial_view = true
	state_changed.emit()

@rpc("authority", "call_remote", "reliable")
func _rpc_rejected(reason: String) -> void:
	action_rejected.emit(reason)

func _on_peer_disconnected(id: int) -> void:
	_sent_catalog.erase(id)
	_last_request.erase(id)
	if session.role == MultiplayerSession.Role.HOST and id == _opponent_id and engine.winner < 0:
		_peer_presenting = false
		if engine.disconnect_side(1):
			_update_clock_after_action()
			engine.log.append("Opponent disconnected.")
			broadcast()
			state_changed.emit()


func _build_allowed_ids() -> void:
	_allowed_ids = CatalogScript.new().original_definitions()


func valid_definitions(definitions: Dictionary) -> bool:
	if definitions.size() != _allowed_ids.size():
		return false
	for id: Variant in definitions:
		if not id is String or not _allowed_ids.has(id) or not definitions[id] is Dictionary:
			return false
		var definition: Dictionary = definitions[id]
		var original: Dictionary = _allowed_ids[id]
		var changes: Variant = definition.get("mod_override", {})
		if not changes is Dictionary:
			return false
		# Legacy/local artwork donors are presentation data and never enter native
		# rule comparison. Persisted editors still reject these retired keys.
		var rule_changes: Dictionary = changes.duplicate(true)
		rule_changes.erase("art_source_id")
		rule_changes.erase("art_file")
		if not Customization.valid(rule_changes):
			return false
		var expected: Dictionary = original.duplicate(true)
		Customization.apply(expected, rule_changes)
		for key: String in ["id", "code", "name", "element", "kind", "cost", "cost_element", "attack", "hp", "block", "cast_cost", "cast_element", "tracer_particle_id", "impact_particle_id", "sound_effect_id", "upgraded", "skills_raw", "status_raw", "skills", "status", "flags"]:
			if definition.get(key) != expected.get(key):
				return false
	return true


func _reject_sync(reason: String) -> void:
	error = reason
	sync_failed.emit(reason)
	session.leave()


func valid_snapshot_cards(snapshot: Dictionary, definitions: Dictionary) -> bool:
	var players: Variant = snapshot.get("players")
	if not players is Array or players.size() != 2:
		return false
	for player: Variant in players:
		if not player is Dictionary or not player.get("hand") is Array or not player.get("deck") is Array:
			return false
		var portrait: Variant = player.get("portrait_card_id", "")
		if not portrait is String or (not portrait.is_empty() and not _allowed_ids.has(portrait)):
			return false
		for id: Variant in player.hand:
			if not id is String or (not id.is_empty() and (not _allowed_ids.has(id) or not definitions.has(id))):
				return false
		for id: Variant in player.deck:
			if not id is String or not id.is_empty():
				return false
		for zone: String in ["creatures", "pillars", "hand_cards"]:
			if not player.get(zone) is Array:
				return false
			for unit: Variant in player[zone]:
				if zone == "hand_cards" and unit is Dictionary and unit.get("hidden", false):
					if not _valid_hidden_back(unit):
						return false
					continue
				if not _valid_view_unit(unit, definitions):
					return false
		for zone: String in ["weapon", "shield"]:
			if not player.get(zone) is Dictionary:
				return false
			if not player[zone].is_empty() and not _valid_view_unit(player[zone], definitions):
				return false
	var events: Variant = snapshot.get("events", [])
	if not events is Array or events.size() > 8192:
		return false
	for event: Variant in events:
		if not event is Dictionary:
			return false
		if event.has("private") or event.has("visible_to") or event.has("source_cloaked") or event.has("target_cloaked"):
			return false
		if event.has("presentation_id") and (not event.presentation_id is String or event.presentation_id.length() > 64):
			return false
		if event.has("ability_name") and (not event.ability_name is String \
				or event.ability_name.length() > 64 or "\n" in event.ability_name or "\r" in event.ability_name):
			return false
		if event.has("source_card_id"):
			var source_card_id: Variant = event.source_card_id
			if not source_card_id is String or (not source_card_id.is_empty() \
					and (not _allowed_ids.has(source_card_id) or not definitions.has(source_card_id))):
				return false
		if event.get("type", "") == "attack_target" and not event.get("hidden", false):
			if str(event.get("outcome", "hit")) not in ["hit", "block", "dodge"]:
				return false
			for role: String in ["source", "target"]:
				if event.has(role+"_hidden") and not event[role+"_hidden"] is bool: return false
				var masked: bool = event.get(role+"_hidden", false)
				if masked:
					if event.get(role+"_uid") != -1 or event.get(role+"_slot") != -1 or event.has(role+"_card_id"): return false
					if not _bounded_event_integer(event.get(role+"_side"), 0, 1) or event.get(role+"_kind") not in ["creature", "weapon", "shield", "permanent", "pillar"]: return false
					if role == "source":
						if event.get("element") != 0 or event.has("source_frozen_after") or event.has("source_delayed_after"): return false
					else:
						for key: String in ["state_after", "hp_after", "max_hp", "target_charges_after"]:
							if event.has(key): return false
				elif not _bounded_event_integer(event.get(role+"_uid"), 1, 32767): return false
			if not _bounded_event_integer(event.get("damage"), -1000000, 1000000): return false
			if not bool(event.get("source_hidden", false)):
				for field: String in ["source_frozen_after", "source_delayed_after"]:
					if not _bounded_event_integer(event.get(field), 0, 32767): return false
		if event.get("type", "") in ["death", "remove"] and not event.get("hidden", false):
			if not _bounded_event_integer(event.get("target_uid"), 1, 32767) or not _bounded_event_integer(event.get("side"), 0, 1):
				return false
		if event.get("type", "") == "replace" and not event.get("hidden", false):
			if not _bounded_event_integer(event.get("source_uid"), 1, 32767) \
					or not _bounded_event_integer(event.get("target_uid"), 1, 32767) \
					or not _bounded_event_integer(event.get("side"), 0, 1):
				return false
		if event.get("type", "") == "ability_target":
			if event.get("hidden", false):
				if event.size() != 4 or not event.has("id") or not event.has("side"):
					return false
				continue
			for field: String in ["source_uid", "target_uid"]:
				if not _bounded_event_integer(event.get(field), 1, 32767):
					return false
			for field: String in ["source_side", "target_side", "side"]:
				if not _bounded_event_integer(event.get(field), 0, 1):
					return false
			for field: String in ["element", "source_element", "cast_element"]:
				if not _bounded_event_integer(event.get(field), 0, 12):
					return false
			var source_kind := str(event.get("source_kind", ""))
			var target_kind := str(event.get("target_kind", ""))
			var kinds := ["player", "creature", "weapon", "shield", "permanent", "pillar", "spell"]
			if event.side != event.source_side or source_kind not in kinds or target_kind not in kinds or not _bounded_event_integer(event.get("cast_cost"), 0, 75) or not _bounded_event_integer(event.get("damage"), 0, 1000000):
				return false
			if source_kind == "player" and int(event.source_uid) != int(event.source_side) + 1 or target_kind == "player" and int(event.target_uid) != int(event.target_side) + 1:
				return false
			var expected_element: int = int(event.cast_element) if int(event.cast_cost) > 0 else int(event.source_element)
			if int(event.element) != expected_element:
				return false
		if event.get("type", "") == "health_change" and not event.get("hidden", false):
			if not _bounded_event_integer(event.get("side"), 0, 1) or event.side != event.get("target_side") or not _bounded_event_integer(event.get("target_uid"), 1, 32767) or not _bounded_event_integer(event.get("amount"), -1000000, 1000000):
				return false
			if event.has("attack_after") and not _bounded_event_integer(event.attack_after, -1000000, 1000000):
				return false
			if str(event.get("target_kind", "")) not in ["player", "creature"]:
				return false
			if event.target_kind == "player" and int(event.target_uid) != int(event.target_side) + 1:
				return false
		if event.get("type", "") == "play":
			if event.get("hidden", false) and not event.has("card_id"):
				continue
			var id: Variant = event.get("card_id")
			if not id is String or not _allowed_ids.has(id) or not definitions.has(id) \
					or event.has("source_uid") and not _bounded_event_integer(event.source_uid, 1, 32767):
				return false
	return _valid_log_references(snapshot, definitions)

func _bounded_event_integer(value: Variant, minimum: int, maximum: int) -> bool:
	return (value is int or value is float) and is_finite(float(value)) and float(value) == floorf(float(value)) and value >= minimum and value <= maximum

func _valid_log_references(snapshot: Dictionary, definitions: Dictionary) -> bool:
	var references: Variant = snapshot.get("log_refs", {})
	var lines: Variant = snapshot.get("log", [])
	if not references is Dictionary or not lines is Array or references.size() > 80:
		return false
	var offset := int(snapshot.get("log_offset", 0))
	for index: Variant in references:
		if not index is int or index < offset or index >= offset + lines.size() or not references[index] is Array or references[index].is_empty() or references[index].size() > 2:
			return false
		var line: Variant = lines[index - offset]
		if not line is String:
			return false
		var death_line: bool = line.contains(" dies from ")
		for ref_index: int in references[index].size():
			var reference: Variant = references[index][ref_index]
			if not reference is Dictionary or reference.size() != 3 or not reference.get("key") is String or not definitions.has(reference.key) or not _allowed_ids.has(reference.key) or not reference.get("start") is int or not reference.get("length") is int:
				return false
			var label: String = definitions[reference.key].name
			if reference.start < 0 or reference.length != label.length() or line.substr(reference.start, reference.length) != label:
				return false
			if death_line:
				continue
			if ref_index == 0:
				var source_prefix: String = line.substr(0, reference.start)
				var matched := false
				for player: Dictionary in snapshot.players:
					if source_prefix in [str(player.get("name", "")) + " plays ", str(player.get("name", "")) + " uses "]:
						matched = true
				if not matched:
					return false
			elif reference.start < 4 or line.substr(reference.start - 4, 4) != " on ":
				return false
		if death_line and not _valid_death_references(line, references[index], definitions):
			return false
	return true

func _valid_death_references(line: String, references: Array, definitions: Dictionary) -> bool:
	var first: Dictionary = references[0]
	var victim: String = str(definitions[first.key].name) if first.start == 0 else ("A cloaked creature" if line.begins_with("A cloaked creature") else "A creature")
	var prefix := victim + " dies from "
	var source_index := 1 if first.start == 0 else 0
	if source_index == references.size():
		return line in [prefix + "poison.", prefix + "an attack.", prefix + "an ability.", prefix + "a game effect."]
	var source: Dictionary = references[source_index]
	if source_index + 1 != references.size() or source.start != prefix.length():
		return false
	var source_name: String = definitions[source.key].name
	var source_prefix := prefix + source_name + "'s "
	if not line.begins_with(source_prefix) or not line.ends_with("."):
		return false
	var cause := line.substr(source_prefix.length(), line.length() - source_prefix.length() - 1)
	return not cause.is_empty() and cause.length() <= 64 and cause.replace(" ", "").is_valid_identifier()


func _valid_hidden_back(unit: Dictionary) -> bool:
	return unit.size() == 5 and unit.get("id") == "" and unit.get("hidden") == true \
		and unit.get("uid") is int and unit.uid > 2 \
		and unit.get("kind") == "spell" and unit.get("name") == "Hidden card"


func _valid_view_unit(value: Variant, definitions: Dictionary) -> bool:
	if not value is Dictionary:
		return false
	var id: Variant = value.get("id")
	if not id is String or not _allowed_ids.has(id) or not definitions.has(id):
		return false
	return int(value.get("code", -1)) == int(_allowed_ids[id].code)


func _reset_turn_clock() -> void:
	_clock_turn = engine.turn_number
	_clock_sync_elapsed = 0.0
	engine.timer_seconds = engine.timer_duration if engine.timer_duration > 0.0 and engine.winner < 0 else -1.0


func _update_clock_after_action() -> void:
	if engine.winner >= 0:
		engine.timer_seconds = -1.0
	elif _clock_turn != engine.turn_number:
		_reset_turn_clock()


func _process(delta: float) -> void:
	if presentation_pending():
		return
	if session == null or engine == null or engine.players.size() != 2 or engine.winner >= 0 or engine.timer_duration <= 0.0:
		return
	if session.role != MultiplayerSession.Role.HOST:
		# Interpolate the display between authenticated host corrections. A guest never expires
		# a turn locally, even after the displayed clock reaches zero during network delay.
		if _received_initial_view and session.role in [MultiplayerSession.Role.PLAYER, MultiplayerSession.Role.SPECTATOR]:
			engine.timer_seconds = maxf(0.0, engine.timer_seconds - delta)
		return
	if not multiplayer.has_multiplayer_peer():
		return
	engine.timer_seconds = maxf(0.0, engine.timer_seconds - delta)
	if engine.timer_seconds <= 0.0:
		var side: int = engine.turn
		# Full hands require a discard. The oldest visible hand position is deterministic and
		# engine-validated, so both human seats time out through the same legal end-turn path.
		var discard: int = 0 if engine.players[side].hand.size() >= 8 else -1
		if _commit(side, {"type": "end_turn", "discard_index": discard}, true):
			return
		# A rejected timeout is never retried every frame; the engine/result remains authoritative.
		engine.timer_seconds = -1.0
		engine.timer_duration = 0.0
		return
	_clock_sync_elapsed += delta
	if _clock_sync_elapsed >= CLOCK_SYNC_INTERVAL:
		_clock_sync_elapsed = 0.0
		for id: int in session.get_viewer_peer_ids():
			if _sent_catalog.has(id):
				_rpc_clock.rpc_id(id, engine.timer_seconds, engine.timer_duration, engine.turn_number, engine.revision)


@rpc("authority", "call_remote", "unreliable_ordered")
func _rpc_clock(seconds: float, duration: float, turn_number: int, revision: int) -> void:
	if session.role == MultiplayerSession.Role.HOST or not _received_initial_view:
		return
	# Clock packets cannot replace a board revision or apply a correction from a previous turn.
	if turn_number != engine.turn_number or revision != engine.revision or engine.winner >= 0:
		return
	if not is_finite(seconds) or not is_finite(duration):
		return
	engine.timer_duration = clampf(duration, 0.0, 3600.0)
	engine.timer_seconds = clampf(seconds, 0.0, engine.timer_duration)
