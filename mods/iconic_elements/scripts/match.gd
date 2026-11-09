extends RefCounted
## Godot presentation/transport adapter. Original card rules and random state live in upstream Rust.
const Metrics = preload("res://shared/util/runtime_work_metrics.gd")
const Backend = preload("res://mods/iconic_elements/scripts/backend.gd")
const Presentation = preload("res://mods/iconic_elements/scripts/card_adapter.gd")
const Customization = preload("res://mods/iconic_elements/scripts/card_customization.gd")
const Recovery = preload("res://mods/iconic_elements/scripts/match_recovery.gd")
signal recovery_changed
var _recovery_setup: Dictionary = {}
var _recovery_journal: Array[Dictionary] = []
var _recovery_initial_digest := ""
var _recovery_error := ""
var _recovery_bytes := 0
var _recovery_replaying := false
var cards: Dictionary = {}
var players: Array = []
var turn := 0
## Immutable side selected by the opening toss. Unlike `turn`, this never changes after start and is
## safe to serialize for late-joining presentation/history consumers.
var opening_side := -1
var winner := -1
var phase := "play"
var log: Array[String] = []
var log_offset := 0
## Only explicitly public card-name spans enter this sidecar. Cloaked actions retain plain text.
var log_refs: Dictionary = {}
var revision := 0
var level_id := 1
var turn_number := 1
var match_id := ""
var started_at_ticks_msec := 0
var events: Array[Dictionary] = []
var event_sequence := 0
var _event_unit_states: Dictionary = {}
var _event_revision := -1
var timer_seconds := -1.0
var timer_duration := 0.0
var error := ""
var state_hash: int = 0
var _backend: RefCounted
var _damage_forecast_revision := -1
var _damage_forecasts: Dictionary = {}

func start(catalogue: Dictionary, decks: Array, marks: Array, seed_value: int = 2027, starting_side: int = -1, starting_pets: Array = []) -> bool:
	if decks.size() != 2 or marks.size() != 2:
		return false
	if not starting_pets.is_empty() and starting_pets.size() != 2:
		error = "Oracle pets must identify both player sides."
		return false
	var codes: Array = []
	for side in 2:
		if not marks[side] is int or marks[side] < 0 or marks[side] > 12 or not decks[side] is Array or decks[side].size() < 7 or decks[side].size() > 128:
			return false
		var deck: Array[int] = []
		for id: Variant in decks[side]:
			if not id is String or not catalogue.has(id) or not catalogue[id].has("code"):
				error = "Only original card definitions can enter the validation ruleset."
				return false
			deck.append(int(catalogue[id].code))
		codes.append(deck)
	var pet_codes: Array[int] = [0, 0]
	if not starting_pets.is_empty():
		for side in 2:
			var id: Variant = starting_pets[side]
			if id == null or str(id).is_empty():
				continue
			if not id is String or not catalogue.has(id) or str(catalogue[id].get("kind", "")) != "creature" or not catalogue[id].has("code"):
				error = "Oracle pets must be original creature cards."
				return false
			pet_codes[side] = int(catalogue[id].code)
	_backend = Backend.new()
	var command := {"cmd": "start", "decks": codes, "marks": marks, "seed": seed_value & 0xffffffff, "overrides": Customization.native_overrides(catalogue)}
	if not starting_pets.is_empty():
		command["pets"] = pet_codes
	if starting_side in [0, 1]:
		command["starting_side"] = starting_side
	var response: Dictionary = _backend.request(command)
	if not response.get("ok", false):
		error = str(response.get("error", "Unable to start Original rules."))
		return false
	_recovery_setup = {"decks": decks.duplicate(true), "marks": marks.duplicate(), "seed": seed_value & 0xffffffff,
		"starting_side": starting_side if starting_side in [0, 1] else -1, "pets": starting_pets.duplicate(), "customizations": {}}
	for id: String in catalogue:
		var changes: Dictionary = catalogue[id].get("mod_override", {})
		if not changes.is_empty(): _recovery_setup.customizations[id] = changes.duplicate(true)
	_recovery_journal.clear()
	_recovery_error = ""
	_recovery_bytes = 0
	_recovery_initial_digest = Recovery.digest(response)
	remove_meta("iconic_elements_sandbox_used")
	cards = catalogue.duplicate(true)
	players.clear()
	log.clear()
	log_refs.clear()
	log_offset = 0
	events.clear()
	event_sequence = 0
	_damage_forecast_revision = -1
	_damage_forecasts.clear()
	match_id = Crypto.new().generate_random_bytes(16).hex_encode()
	started_at_ticks_msec = Time.get_ticks_msec()
	timer_seconds = -1.0
	timer_duration = 0.0
	level_id = 1
	error = ""
	_adopt_state(response.get("state", {}))
	opening_side = turn
	for side in 2:
		players[side]["portrait_card_id"] = str(Presentation.deck_portrait_id(cards, decks[side]))
	log.append("Original Elements match started.")
	if not _recovery_replaying: recovery_changed.emit()
	return players.size() == 2

func configure_level(level: Dictionary) -> void:
	if _backend == null or players.size() != 2:
		return
	var command := {"cmd": "configure", "side": 1,
		"hp": int(level.get("hp", 100)), "mark_power": int(level.get("mark_power", 1)),
		"draw_power": int(level.get("draw_power", 1)), "deck_power": int(level.get("deck_power", 1)),
		"low_hand_draw": bool(level.get("low_hand_draw", false))}
	var response: Dictionary = _backend.request(command)
	if response.get("ok", false):
		_adopt_state(response.state)
		level_id = int(level.get("id", 1))
		players[1].name = str(level.get("opponent_name", level.get("name", "Opponent")))
		players[1]["deck_name"] = str(level.get("deck_name", players[1].name))
		_record_recovery(command, response)
		if not _recovery_replaying: recovery_changed.emit()
	else:
		error = str(response.get("error", "Unable to configure Original challenge."))

func _adopt_state(state: Dictionary) -> void:
	var names: Array = players.map(func(p: Dictionary) -> String: return str(p.get("name", "Player")))
	var portraits: Array = players.map(func(p: Dictionary) -> String: return str(p.get("portrait_card_id", "")))
	var active_spells: Array = players.map(func(p: Dictionary) -> Array: return p.get("active_spells", []).duplicate(true))
	var graveyards: Array = players.map(func(p: Dictionary) -> Array: return p.get("graveyard", []).duplicate(true))
	var deck_names: Array = players.map(func(p: Dictionary) -> String: return str(p.get("deck_name", "")))
	players.clear()
	turn = int(state.get("turn", 0))
	winner = int(state.get("winner", -1))
	phase = str(state.get("phase", "play"))
	revision = int(state.get("revision", revision))
	turn_number = int(state.get("turn_number", 1))
	state_hash = int(state.get("hash", 0))
	for raw: Dictionary in state.get("players", []):
		var side := players.size()
		var player: Dictionary = raw.duplicate(true)
		player.name = names[side] if side < names.size() else "Player %d" % (side + 1)
		player["portrait_card_id"] = portraits[side] if side < portraits.size() else ""
		player["graveyard"] = graveyards[side] if side < graveyards.size() else []
		player["active_spells"] = active_spells[side] if side < active_spells.size() else []
		var sosa_turns := int(raw.get("status", {}).get("sosa", 0))
		if sosa_turns == 0:
			player.graveyard.append_array(player.active_spells)
			player.active_spells = []
		else:
			for spell: Dictionary in player.active_spells:
				spell["status"] = {"sosa": sosa_turns}
		player["deck_name"] = deck_names[side] if side < deck_names.size() else ""
		player["mark_power"] = int(raw.get("mark_power", 1))
		player["draw_power"] = int(raw.get("draw_power", 1))
		player["max_hp"] = int(raw.get("max_hp", 100))
		player["hp"] = int(raw.get("hp", 100))
		player["poison"] = int(raw.get("poison", raw.get("status", {}).get("poison", 0)))
		player["mark"] = int(raw.get("mark", 0))
		player["quanta"] = {}
		for element in range(1, 13):
			player.quanta[element] = int(raw.get("quanta", {}).get(str(element), raw.get("quanta", {}).get(element, 0)))
		player["hand"] = []
		player["hand_uids"] = []
		player["hand_cards"] = []
		for item: Dictionary in raw.get("hand", []):
			var unit := _normalize_unit(item)
			player.hand.append(unit.id)
			player.hand_uids.append(unit.uid)
			player.hand_cards.append(unit)
		player["deck"] = []
		for item: Dictionary in raw.get("deck", []):
			player.deck.append(_card_id(int(item.get("code", 0))))
		player["hand_count"] = player.hand.size()
		player["deck_count"] = player.deck.size()
		player["creatures"] = []
		for unit: Dictionary in raw.get("creatures", []):
			var creature := _normalize_unit(unit)
			creature["kind"] = "creature"
			player.creatures.append(creature)
		player["pillars"] = []
		for unit: Dictionary in raw.get("permanents", []):
			var permanent := _normalize_unit(unit)
			permanent["kind"] = str(unit.get("runtime_kind", permanent.kind))
			player.pillars.append(permanent)
		player.erase("permanents")
		for zone: String in ["weapon", "shield"]:
			player[zone] = _normalize_unit(raw[zone]) if not raw.get(zone, {}).is_empty() else {}
			if not player[zone].is_empty():
				player[zone]["kind"] = zone
		player["cloaked"] = bool(raw.get("cloaked", false))
		player["precognition"] = bool(raw.get("precognition", false)) or "precognition" in raw.get("flags", [])
		players.append(player)

func _normalize_unit(raw: Dictionary) -> Dictionary:
	var id := _card_id(int(raw.get("code", 0)))
	var unit: Dictionary = cards.get(id, {}).duplicate(true)
	unit.merge(raw, true)
	unit["id"] = id
	unit["uid"] = int(raw.get("uid", -1))
	for key: String in ["cost", "cost_element", "cast_cost", "cast_element", "attack", "hp", "max_hp", "block", "poison", "frozen", "delayed", "charges", "slot"]:
		unit[key] = int(unit.get(key, 0))
	unit["used"] = not bool(raw.get("can_activate", false))
	unit["can_activate"] = bool(raw.get("can_activate", false))
	unit["can_play"] = unit.can_activate
	unit["requires_target"] = bool(raw.get("requires_target", false))
	var targets: Array[int] = []
	for target: Variant in raw.get("targets", raw.get("legal_targets", [])):
		targets.append(int(target))
	unit["legal_targets"] = targets
	unit.erase("targets")
	unit["description"] = str(raw.get("text", unit.get("description", "")))
	unit["skill_text"] = unit.description
	return unit

static func _card_id(code: int) -> String:
	return "etg_v_%d" % code

func hand_card(side: int, index: int) -> Dictionary:
	if side < 0 or side >= players.size() or index < 0 or index >= players[side].hand_cards.size():
		return {}
	return players[side].hand_cards[index]

func find_unit(side: int, uid: int) -> Dictionary:
	if side < 0 or side >= players.size():
		return {}
	return _find_in_player(players[side], uid)

## Resolves either side's automatic attacks from the live board on a native clone. Results are
## cached per side and authoritative revision, so both HP bars can repaint continuously without
## simulating combat every frame.
func damage_forecast(attacker_side: int = -1) -> Dictionary:
	if attacker_side not in [0, 1]:
		attacker_side = turn
	if _damage_forecast_revision != revision:
		_damage_forecast_revision = revision
		_damage_forecasts.clear()
	var key := str(attacker_side)
	if _damage_forecasts.has(key):
		return _damage_forecasts[key].duplicate(true)
	if _backend == null or winner >= 0:
		return {}
	var response: Dictionary = _backend.request({"cmd": "forecast", "side": attacker_side})
	if not response.get("ok", false):
		return {}
	_damage_forecasts[key] = response.duplicate(true)
	return _damage_forecasts[key].duplicate(true)

static func _find_in_player(player: Dictionary, uid: int) -> Dictionary:
	for zone: String in ["creatures", "pillars", "hand_cards"]:
		for unit: Dictionary in player.get(zone, []):
			if int(unit.get("uid", -2)) == uid:
				return unit
	for zone: String in ["weapon", "shield"]:
		if int(player.get(zone, {}).get("uid", -2)) == uid:
			return player[zone]
	return {}

func can_target(side: int, source_uid: int, target_side: int, target_uid: int) -> bool:
	if target_side < 0 or target_side > 1:
		return false
	var source := find_unit(side, source_uid)
	return not source.is_empty() and (target_side + 1 if target_uid == -1 else target_uid) in source.get("legal_targets", [])

func action_unavailable_reason(side: int, uid: int) -> String:
	# Explain the native availability flag using its exported status. This never grants legality.
	if players.size() != 2:
		return "The match has not started."
	if winner >= 0:
		return "The match is over."
	if side not in [0, 1]:
		return "Spectators cannot play cards or use abilities."
	if side != turn:
		return "It is not your turn."
	if phase != "play":
		return "Cards and abilities are unavailable in this phase."
	var card := find_unit(side, uid)
	if card.is_empty() or bool(card.get("hidden", false)):
		return "This card is no longer available."
	if bool(card.get("can_activate", false)):
		return ""
	if bool(card.get("capacity_blocked", false)):
		return "No creature slot is available for this action."
	var in_hand: bool = uid in players[side].get("hand_uids", [])
	var status: Dictionary = card.get("status", {})
	if in_hand:
		if int(players[side].get("status", {}).get("casts", 0)) == 0:
			return "Silenced: you cannot play cards this turn."
	else:
		if not Presentation.has_cast(card):
			return "This card has no activated ability."
		var frozen := int(card.get("frozen", status.get("frozen", 0)))
		if frozen > 0:
			return "Frozen for %d more turn%s." % [frozen, "" if frozen == 1 else "s"]
		var delayed := int(card.get("delayed", status.get("delayed", 0)))
		if delayed > 0:
			return "Delayed for %d more turn%s." % [delayed, "" if delayed == 1 else "s"]
		if int(status.get("casts", 0)) == 0:
			return "No activations remaining this turn."
	var cost := int(card.get("cost" if in_hand else "cast_cost", 0))
	var element := int(card.get("cost_element" if in_hand else "cast_element", 0))
	var quanta: Dictionary = players[side].get("quanta", {})
	var available := int(quanta.get(element, quanta.get(str(element), 0)))
	if element == 0:
		available = 0
		for amount: Variant in quanta.values():
			available += int(amount)
	if cost > available:
		var name: String = "Chroma" if element == 0 else Presentation.Catalog.ELEMENTS[clampi(element, 0, 12)]
		return "Insufficient %s quanta: need %d, have %d." % [name, cost, available]
	return "This action is unavailable under the card's current rules."

func legal_play(side: int, index: int, target_side: int = -1, uid: int = -1) -> bool:
	if players.size() != 2 or winner >= 0 or side != turn or side not in [0, 1]:
		return false
	var card := hand_card(side, index)
	if card.is_empty() or not card.get("can_play", false):
		return false
	return not card.get("requires_target", false) or can_target(side, int(card.uid), target_side, uid)

func play(side: int, index: int, target_side: int = -1, uid: int = -1) -> bool:
	if not legal_play(side, index, target_side, uid):
		var card := hand_card(side, index)
		error = action_unavailable_reason(side, int(card.get("uid", -1)))
		if error.is_empty():
			error = "Choose a valid target for this card."
		return false
	var source := hand_card(side, index)
	var target := target_side + 1 if uid == -1 and target_side >= 0 else maxi(0, uid)
	return _commit({"cmd": "action", "type": "cast", "side": side, "source_uid": int(source.uid), "target_uid": target})

func activate(side: int, source_uid: int, target_side: int = -1, target_uid: int = -1) -> bool:
	if side not in [0, 1] or turn != side or winner >= 0:
		error = action_unavailable_reason(side, source_uid)
		return false
	var source := find_unit(side, source_uid)
	if source.is_empty() or not source.get("can_activate", false):
		error = action_unavailable_reason(side, source_uid)
		return false
	if source.get("requires_target", false) and not can_target(side, source_uid, target_side, target_uid):
		error = "Choose a valid target for this ability."
		return false
	var target := target_side + 1 if target_uid == -1 and target_side >= 0 else maxi(0, target_uid)
	return _commit({"cmd": "action", "type": "cast", "side": side, "source_uid": source_uid, "target_uid": target})

func end_turn(side: int, discard_index: int = -1) -> bool:
	if side not in [0, 1] or players.size() != 2 or winner >= 0 or turn != side:
		error = action_unavailable_reason(side, -1)
		return false
	var uid := 0
	if players[side].hand.size() >= 8:
		if discard_index < 0 or discard_index >= players[side].hand.size():
			error = "Your hand is full. Choose one hand card to discard and end the turn."
			return false
		uid = int(players[side].hand_uids[discard_index])
	return _commit({"cmd": "action", "type": "end_turn", "side": side, "discard_uid": uid})

func concede(side: int) -> bool:
	return side in [0, 1] and winner < 0 and _commit({"cmd": "action", "type": "concede", "side": side})

func disconnect_side(side: int) -> bool:
	# Session forfeits use upstream death processing; normal resignations retain its turn timing.
	return side in [0, 1] and winner < 0 and _commit({"cmd": "disconnect", "side": side})

## Applies a developer sandbox mutation to the authoritative native game. This intentionally does
## not pass through player-action validation or action history; every later rules query and AI turn
## still reads the mutated native state. Once touched, the match remains ineligible for rewards.
func sandbox_edit(change: Dictionary) -> bool:
	if _backend == null:
		error = "The Original engine is not available."
		return false
	var command := change.duplicate(true)
	command["cmd"] = "sandbox"
	var response: Dictionary = _backend.request(command)
	if not response.get("ok", false):
		error = str(response.get("error", "Sandbox edit rejected."))
		return false
	_adopt_state(response.get("state", {}))
	set_meta("iconic_elements_sandbox_used", true)
	_record_recovery(command, response)
	if not _recovery_replaying: recovery_changed.emit()
	error = ""
	return true

func apply_action(side: int, action: Dictionary) -> bool:
	error = ""
	if players.size() != 2 or side not in [0, 1] or winner >= 0:
		error = action_unavailable_reason(side, -1)
		return false
	for key: String in ["index", "target_side", "target_uid", "source_uid", "discard_index"]:
		if action.has(key) and not action[key] is int:
			error = "The action contains an invalid card or target reference."
			return false
	match action.get("type", ""):
		"play": return play(side, action.get("index", -1), action.get("target_side", -1), action.get("target_uid", -1))
		"activate": return activate(side, action.get("source_uid", -1), action.get("target_side", -1), action.get("target_uid", -1))
		"end_turn": return end_turn(side, action.get("discard_index", -1))
		"concede": return concede(side)
	error = "Unknown match action."
	return false

const Diagnostics = preload("res://mods/iconic_elements/scripts/presentation_diagnostics.gd")

func _commit(command: Dictionary) -> bool:
	if _backend == null or winner >= 0:
		return false
	var commit_started := Time.get_ticks_usec()
	var previous_players: Array = players.duplicate(true)
	_event_unit_states.clear()
	for player: Dictionary in previous_players:
		for zone: String in ["creatures", "pillars"]:
			for unit: Dictionary in player.get(zone, []): _event_unit_states[int(unit.uid)] = unit.duplicate(true)
		for zone: String in ["weapon", "shield"]:
			var unit: Dictionary = player.get(zone, {})
			if not unit.is_empty(): _event_unit_states[int(unit.uid)] = unit.duplicate(true)
	var previous_turn := turn
	var previous_event_sequence := event_sequence
	Diagnostics.record("command_start", {"match": match_id, "revision": revision, "command": command})
	var response: Dictionary = _backend.request(command)
	Diagnostics.record("command_return", {"match": match_id, "revision": revision, "ok": response.get("ok", false), "elapsed_us": Time.get_ticks_usec() - commit_started})
	if not response.get("ok", false):
		error = str(response.get("error", "Action rejected."))
		Metrics.record(&"elements.commit", Time.get_ticks_usec() - commit_started, {"accepted": false})
		return false
	_adopt_state(response.get("state", {}))
	_record_move(response, command, previous_players, previous_turn)
	var blocks_input := _move_blocks_input(response, command)
	for event: Dictionary in events:
		if int(event.get("id", 0)) > previous_event_sequence:
			event["blocks_input"] = blocks_input
	_record_recovery(command, response)
	if not _recovery_replaying: recovery_changed.emit()
	Metrics.record(&"elements.commit", Time.get_ticks_usec() - commit_started, {"accepted": true})
	error = ""
	return true


func _move_blocks_input(response: Dictionary, command: Dictionary) -> bool:
	# Manual casts may overlap their cosmetic tails. Turn resolution, forfeits and
	# disconnects remain barriers because they can expose the next side or results.
	var kind := str(command.get("type", ""))
	var state: Dictionary = response.get("state", {})
	var move: Variant = response.get("last_move", state.get("last_move", {}))
	if move is Dictionary:
		kind = str(move.get("type", kind))
	elif move is Array and not move.is_empty():
		kind = {0: "end_turn", 1: "cast", 6: "concede"}.get(int(move[0]), kind)
	return kind in ["end_turn", "concede"] or str(command.get("cmd", "")) == "disconnect"

func _record_move(response: Dictionary, command: Dictionary, previous: Array, previous_turn: int) -> void:
	var state: Dictionary = response.get("state", {})
	var move: Variant = response.get("last_move", state.get("last_move", {}))
	var kind := str(command.get("type", ""))
	var side := int(command.get("side", previous_turn))
	var source_uid := int(command.get("source_uid", 0))
	var target_uid := int(command.get("target_uid", -1))
	if move is Dictionary:
		kind = str(move.get("type", kind))
		side = int(move.get("side", side))
		source_uid = int(move.get("source_uid", source_uid))
		target_uid = int(move.get("target_uid", target_uid))
	elif move is Array and move.size() >= 3:
		kind = {0: "end_turn", 1: "cast", 6: "concede"}.get(int(move[0]), "")
		source_uid = int(move[1])
	var played: Dictionary = {}
	if kind == "cast" and side in [0, 1]:
		for unit: Dictionary in previous[side].hand_cards:
			if int(unit.uid) == source_uid:
				played = unit
				break
		if not played.is_empty():
			# Upstream play history checks visibility before applying the move.
			var hidden: bool = bool(previous[side].get("cloaked", false))
			if hidden:
				log.append("%s plays a card under cloak." % players[side].name)
			else:
				_append_action_log("%s plays " % players[side].name, played, target_uid, previous)
			_emit_event({"type": "play", "side": side, "source_uid": source_uid,
				"card_id": str(played.id), "private": hidden,
				"equipment_before": previous[side].get(str(played.get("kind", "")), {}).duplicate(true) if str(played.get("kind", "")) in ["weapon", "shield"] else {},
				"equipment_after": players[side].get(str(played.get("kind", "")), {}).duplicate(true) if str(played.get("kind", "")) in ["weapon", "shield"] else {}})
			if str(played.get("kind", "")) == "spell":
				if Presentation._has_skill(played, "sosa") and int(players[side].get("status", {}).get("sosa", 0)) > 0:
					var active := played.duplicate(true)
					active["status"] = {"sosa": int(players[side].status.sosa)}
					players[side].active_spells.append(active)
				else:
					_add_to_graveyard(side, played)
		else:
			var source := _find_in_player(previous[side], source_uid)
			var hidden_ability := bool(previous[side].get("cloaked", false))
			if hidden_ability:
				log.append("%s uses an ability under cloak." % players[side].name)
			else:
				_append_action_log("%s uses " % players[side].name, source, target_uid, previous)
			if target_uid <= 0:
				_emit_event({"type": "ability_used", "side": side, "source_uid": source_uid,
					"source_card_id": str(source.get("id", "")), "private": hidden_ability})
	elif kind == "end_turn" and side in [0, 1] and source_uid > 0:
		var discarded := _find_in_player(previous[side], source_uid)
		if not discarded.is_empty():
			_add_to_graveyard(side, discarded)
	elif kind == "concede":
		log.append("%s concedes." % players[side].name)
	elif turn != previous_turn:
		log.append("%s's turn." % players[turn].name)
	_record_observations(state.get("observations", []), previous)
	if not state.get("observations", []).any(func(e: Dictionary) -> bool: return str(e.get("type", "")) == "aura_changed"):
		_record_aura_av(previous)
	_record_derived_contributors(previous)
	# Untargeted growth-style activations have no native target observation. Surface
	# their real before/after stat change as a self-targeted presentation only.
	if kind == "cast" and target_uid <= 0 and played.is_empty() and side in [0, 1]:
		var before_source := _find_in_player(previous[side], source_uid)
		var after_source := find_unit(side, source_uid)
		if _unit_gained_stats(before_source, after_source):
			_emit_event({"type": "ability_target", "side": side,
				"source_side": side, "target_side": side, "source_uid": source_uid,
				"target_uid": source_uid, "source_kind": str(after_source.get("kind", "creature")),
				"target_kind": str(after_source.get("kind", "creature")),
				"source_card_id": str(after_source.get("id", "")), "damage": 0,
				"element": int(after_source.get("element", 0)),
				"presentation_id": "%d:buff" % revision})
	# New creature UIDs from a cast are summons, excluding the played creature itself
	# and native death replacements, which already own their impact boundary.
	if kind == "cast" and side in [0, 1]:
		var source := played if not played.is_empty() else _find_in_player(previous[side], source_uid)
		var replaced: Dictionary = {}
		for observation: Dictionary in state.get("observations", []):
			if str(observation.get("type", "")) == "replace":
				replaced[int(observation.get("uid", -1))] = true
		for owner in 2:
			for creature: Dictionary in players[owner].get("creatures", []):
				var uid := int(creature.get("uid", -1))
				if uid == source_uid or replaced.has(uid) or not _find_in_player(previous[0], uid).is_empty() or not _find_in_player(previous[1], uid).is_empty():
					continue
				var viewers: Array[int] = []
				for viewer: int in [-1, 0, 1]:
					if not _identity_hidden(owner, previous) or viewer == owner:
						viewers.append(viewer)
				_emit_event({"type": "summon", "side": owner, "target_uid": uid, "unit_after": creature.duplicate(true),
					"element": int(source.get("element", 0)),
					"presentation_id": "%d:summon" % revision, "visible_to": viewers})
	if winner >= 0:
		log.append("%s wins." % players[winner].name)

## Boundary-level remaster cues, not a claim about original cross-clip timing.
func _record_aura_av(previous: Array) -> void:
	for side: int in [0, 1]:
		var before: Dictionary = {}
		var after: Dictionary = {}
		for card: Dictionary in previous[side].get("pillars", []):
			if str(card.get("name", "")) in ["Nightfall", "Eclipse"]:
				before[int(card.uid)] = card
		for card: Dictionary in players[side].get("pillars", []):
			if str(card.get("name", "")) in ["Nightfall", "Eclipse"]:
				after[int(card.uid)] = card
		for uid: int in before.keys() + after.keys():
			if before.has(uid) == after.has(uid):
				continue
			var source: Dictionary = after.get(uid, before.get(uid, {}))
			_emit_event({"type": "semantic_av", "semantic": "aura_added" if after.has(uid) else "aura_removed",
				"side": side, "target_side": side, "target_uid": side + 1, "target_kind": "player",
				"source_card_id": str(source.get("id", "")), "source_side": side, "source_uid": uid,
				"presentation_id": "%d:aura-boundary" % revision,
				"visible_to": [side] if _identity_hidden(side, previous) else [-1, 0, 1]})

func _unit_gained_stats(before: Dictionary, after: Dictionary) -> bool:
	if before.is_empty() or after.is_empty():
		return false
	return int(after.get("attack", 0)) > int(before.get("attack", 0)) \
		or int(after.get("max_hp", after.get("hp", 0))) > int(before.get("max_hp", before.get("hp", 0)))

func _record_derived_contributors(previous: Array) -> void:
	for owner in 2:
		var units: Array = players[owner].get("creatures", []).duplicate()
		var shield: Dictionary = players[owner].get("shield", {})
		if not shield.is_empty():
			units.append(shield)
		for unit: Dictionary in units:
			var contributors: Array = unit.get("contributors", [])
			var old := _find_in_player(previous[owner], int(unit.uid))
			if contributors == old.get("contributors", []):
				continue
			_emit_event({"type": "semantic_av", "semantic": "derived_stat_changed", "side": owner, "target_side": owner,
				"target_uid": int(unit.uid), "target_kind": str(unit.kind),
				"state_after": {"hp": int(unit.hp), "max_hp": int(unit.max_hp), "attack": int(unit.attack), "block": int(unit.get("block", 0))},
				"presentation_id": "%d:derived:%d" % [revision, int(unit.uid)], "private": _identity_hidden(owner, previous)})
			for uid: Variant in contributors:
				_emit_event({"type": "contributor", "side": owner, "source_side": owner, "target_side": owner,
					"source_uid": int(uid), "target_uid": int(unit.uid), "source_kind": "creature", "target_kind": str(unit.kind),
					"element": int(unit.element), "damage": 0, "presentation_id": "%d:derived:%d" % [revision, int(unit.uid)],
					"private": _identity_hidden(owner, previous)})


func _identity_hidden(side: int, previous: Array) -> bool:
	return side in [0, 1] and (bool(previous[side].get("cloaked", false)) or bool(players[side].get("cloaked", false)))

var _observation_sequence := -1

func _record_observations(observations: Array, previous: Array) -> void:
	for observation: Dictionary in observations:
		_observation_sequence = int(observation.get("sequence", -1))
		if observation.get("type") == "ability_resolved":
			var event := observation.duplicate(true)
			event.erase("state_after")
			event.erase("unit_after")
			event["source_card_id"] = _card_id(int(observation.get("source_code", 0)))
			event["target_uid"] = int(observation.uid)
			event["target_side"] = int(observation.side)
			event["side"] = int(observation.source_side)
			event["visible_to"] = [int(observation.source_side)] if _identity_hidden(int(observation.source_side), previous) else [-1, 0, 1]
			_emit_event(event)
		elif observation.get("type") == "state_changed":
			var side := int(observation.get("side", -1))
			if side not in [0, 1] or not observation.get("unit_after") is Dictionary:
				continue
			var unit := _normalize_unit(observation.unit_after)
			_emit_event({"type": "state_changed", "side": side, "target_side": side,
				"target_uid": int(unit.uid), "unit_after": unit,
				"presentation_id": str(observation.get("presentation_id", "")),
				"visible_to": [side] if _identity_hidden(side, previous) else [-1, 0, 1]})
		elif observation.get("type") == "contributor":
			var owner := int(observation.get("source_side", -1))
			if owner not in [0, 1]:
				continue
			var card: Dictionary = cards.get(_card_id(int(observation.get("source_code", 0))), {})
			var forward := str(observation.get("contribution_direction", "")) == "source_to_recipient"
			var contribution_viewers: Array[int] = []
			for viewer in [-1, 0, 1]:
				if (not _identity_hidden(owner, previous) or viewer == owner) and (not _identity_hidden(int(observation.side), previous) or viewer == int(observation.side)):
					contribution_viewers.append(viewer)
			_emit_event({"type": "contributor", "side": owner, "source_side": owner if forward else int(observation.side),
				"target_side": int(observation.side) if forward else owner, "source_uid": int(observation.source_uid) if forward else int(observation.uid), "target_uid": int(observation.uid) if forward else int(observation.source_uid),
				"element": int(card.get("element", 0)), "damage": 0, "source_kind": str(card.get("kind", "permanent")) if forward else "creature", "target_kind": "creature" if forward else str(card.get("kind", "permanent")),
				"source_slot": int(observation.get("source_slot" if forward else "target_slot", -1)), "target_slot": int(observation.get("target_slot" if forward else "source_slot", -1)),
				"presentation_id": str(observation.presentation_id), "visible_to": contribution_viewers,
				"state_after": observation.get("state_after", {}) if forward else {}})
		elif observation.get("type") == "quanta":
			var owner := int(observation.get("side", -1))
			if owner not in [0, 1]:
				continue
			var event := observation.duplicate(true)
			var source_uid := int(observation.get("source_uid", -1))
			event["uid"] = -1 if source_uid in [1, 2] and str(observation.get("ability_name", "")).is_empty() and int(observation.get("amount", 0)) >= 0 else source_uid
			event["private"] = _identity_hidden(owner, previous)
			_emit_event(event)
		elif observation.get("type") in ["poison_applied", "neuro_applied", "cure", "status_changed", "effect_trigger", "aura_changed", "copy_appeared"]:
			var target_side := int(observation.get("side", -1))
			if target_side not in [0, 1]:
				continue
			var event := observation.duplicate(true)
			event["semantic"] = str(observation.get("semantic", "")) if observation.type in ["effect_trigger", "status_changed"] else str(observation.type)
			if observation.type == "effect_trigger":
				event.erase("state_after")
				event["visual_only"] = true
			event["type"] = "semantic_av"
			event["target_side"] = target_side
			event["target_uid"] = int(observation.uid)
			event["target_kind"] = "player" if int(observation.uid) in [1, 2] else "creature"
			if observation.type == "copy_appeared":
				event["semantic"] = "parallel_copy"
				event.erase("state_after")
			if observation.type == "aura_changed":
				event["semantic"] = "aura_added" if int(observation.amount) > 0 else "aura_removed"
				event["target_kind"] = "permanent"
				event.erase("state_after")
			event["source_card_id"] = _card_id(int(observation.get("source_code", 0)))
			if _identity_hidden(int(event.get("source_side", -1)), previous):
				event["source_uid"] = -1
				event["source_code"] = 0
				event["source_card_id"] = ""
			var viewers: Array[int] = []
			for viewer: int in [-1, 0, 1]:
				if not _identity_hidden(target_side, previous) or viewer == target_side:
					viewers.append(viewer)
			event["visible_to"] = viewers
			_emit_event(event)
		elif observation.get("type") == "attack":
			var source_side := int(observation.get("source_side", -1))
			var target_side := int(observation.get("side", -1))
			if source_side not in [0, 1] or target_side not in [0, 1]:
				continue
			var source_uid := int(observation.get("source_uid", -1))
			var source := _find_in_player(previous[source_side], source_uid)
			if source.is_empty():
				# An earlier effect in this action may have summoned the attacker; it
				# need not exist in either the pre-action or final visible board.
				source = cards.get(_card_id(int(observation.get("source_code", 0))), {})
			var source_kind := "player" if source_uid in [1, 2] else str(source.get("kind", ""))
			if source_kind not in ["player", "creature", "weapon", "shield", "permanent", "pillar"]:
				continue
			var target_uid := int(observation.get("uid", -1))
			var target := _find_in_player(previous[target_side], target_uid)
			var event := {
				"type": "attack_target", "side": source_side,
				"presentation_id": str(observation.get("presentation_id", "")),
				"presentation_parent_id": str(observation.get("presentation_parent_id", "")),
				"presentation_depth": int(observation.get("presentation_depth", 0)),
				"state_after": observation.get("state_after", {}),
				"source_slot": int(observation.get("source_slot", -1)), "target_slot": int(observation.get("target_slot", -1)),
				"outcome": str(observation.get("outcome", "hit")),
				"source_side": source_side, "target_side": target_side,
				"source_uid": source_uid, "target_uid": target_uid,
				"source_card_id": str(source.get("id", "")),
				"source_kind": source_kind, "target_kind": "player" if target_uid in [1, 2] else str(target.get("kind", "creature")),
				"damage": int(observation.get("amount", 0)), "element": int(source.get("element", 0)),
				"shield_absorbed": str(target.get("kind", "")) == "shield" and int(observation.get("amount", 0)) == 0 and (str(observation.get("outcome", "")) == "block" or (str(observation.get("outcome", "")) == "dodge" and preload("res://mods/iconic_elements/scripts/card_adapter.gd")._has_skill(target, "evade100"))),
				"source_frozen_after": int(observation.get("source_frozen_after", 0)),
				"source_delayed_after": int(observation.get("source_delayed_after", 0)),
				"target_charges_after": int(observation.get("target_charges_after", 0)),
			}
			if observation.has("hp_after"):
				event["hp_after"] = int(observation.hp_after)
				event["max_hp"] = int(observation.get("max_hp", 100))
			event["source_cloaked"] = _identity_hidden(source_side, previous)
			event["target_cloaked"] = _identity_hidden(target_side, previous)
			event["visible_to"] = [-1, 0, 1]
			_emit_event(event)
		elif observation.get("type") == "ability_target":
			var event := observation.duplicate(true)
			var source_side := int(event.source_side)
			var target_side := int(event.target_side)
			event.side = source_side
			var source := _find_in_player(previous[source_side], int(event.get("source_uid", -1))) \
				if source_side in [0, 1] else {}
			if source.is_empty():
				source = cards.get(_card_id(int(event.get("source_code", 0))), {})
			event["source_card_id"] = str(source.get("id", ""))
			var viewers: Array[int] = []
			for viewer: int in [-1, 0, 1]:
				if (_identity_hidden(source_side, previous) and viewer != source_side) or (_identity_hidden(target_side, previous) and viewer != target_side):
					continue
				viewers.append(viewer)
			event["visible_to"] = viewers
			_emit_event(event)
		elif observation.get("type") == "ability_effect":
			var source_side := int(observation.get("source_side", -1))
			var target_side := int(observation.get("side", -1))
			if source_side not in [0, 1] or target_side not in [0, 1]:
				continue
			var source_uid := int(observation.get("source_uid", -1))
			var target_uid := int(observation.get("uid", -1))
			var source := _find_in_player(previous[source_side], source_uid)
			if source.is_empty():
				source = cards.get(_card_id(int(observation.get("source_code", 0))), {})
			var target := _find_in_player(previous[target_side], target_uid)
			var viewers: Array[int] = []
			for viewer: int in [-1, 0, 1]:
				if (_identity_hidden(source_side, previous) and viewer != source_side) \
						or (_identity_hidden(target_side, previous) and viewer != target_side):
					continue
				viewers.append(viewer)
			_emit_event({"type": "ability_name", "side": source_side,
				"source_side": source_side, "target_side": target_side,
				"source_uid": source_uid, "target_uid": target_uid,
				"source_card_id": str(source.get("id", "")),
				"source_kind": str(source.get("kind", "creature")),
				"target_kind": "player" if target_uid in [1, 2] else str(target.get("kind", "creature")),
				"element": int(source.get("element", 0)),
				"ability_name": str(observation.get("ability_name", "")),
				"presentation_id": str(observation.get("presentation_id", "")),
				"presentation_parent_id": str(observation.get("presentation_parent_id", "")),
				"presentation_depth": int(observation.get("presentation_depth", 0)),
				"state_after": observation.get("state_after", {}),
				"source_slot": int(observation.get("source_slot", -1)), "target_slot": int(observation.get("target_slot", -1)),
				"visible_to": viewers})
		elif observation.get("type") in ["heal", "damage"]:
			var target_side := int(observation.get("side", -1))
			if target_side not in [0, 1]:
				continue
			var target_uid := int(observation.get("uid", -1))
			var target := _find_in_player(previous[target_side], target_uid)
			var source_uid := int(observation.get("source_uid", -1))
			var source_side := int(observation.get("source_side", -1))
			var source: Dictionary = _find_in_player(previous[source_side], source_uid) if source_side in [0, 1] else {}
			if source.is_empty():
				source = cards.get(_card_id(int(observation.get("source_code", 0))), {})
			var event := {
				"type": "health_change", "side": target_side, "target_side": target_side,
				"presentation_id": str(observation.get("presentation_id", "")),
				"presentation_parent_id": str(observation.get("presentation_parent_id", "")),
				"presentation_depth": int(observation.get("presentation_depth", 0)),
				"state_after": observation.get("state_after", {}),
				"source_slot": int(observation.get("source_slot", -1)), "target_slot": int(observation.get("target_slot", -1)),
				"source_uid": source_uid, "source_side": source_side,
				"source_card_id": str(source.get("id", "")),
				"source_kind": "player" if source_uid in [1, 2] else str(source.get("kind", "")),
				"element": int(source.get("element", 0)),
				"target_uid": target_uid,
				"target_kind": "player" if target_uid in [1, 2] else str(target.get("kind", "creature")),
				"amount": int(observation.get("amount", 0)) * (1 if observation.type == "heal" else -1),
				"cause": str(observation.get("cause", "effect")),
				"ability_name": str(observation.get("ability_name", "")),
			}
			if observation.has("hp_after"):
				event["hp_after"] = int(observation.hp_after)
				event["max_hp"] = int(observation.get("max_hp", 100))
			if observation.has("attack_after"):
				event["attack_after"] = int(observation.attack_after)
			var viewers: Array[int] = []
			for viewer: int in [-1, 0, 1]:
				if str(event.get("target_kind", "")) == "player" or not _identity_hidden(target_side, previous) or viewer == target_side:
					viewers.append(viewer)
			if _identity_hidden(int(event.get("source_side", -1)), previous):
				# Health can be public while its source remains cloaked.
				event["source_uid"] = -1
				event["source_card_id"] = ""
			event["visible_to"] = viewers
			_emit_event(event)
		elif observation.get("type") in ["death", "remove"]:
			var dead_side := int(observation.get("side", -1))
			if dead_side in [0, 1]:
				var viewers: Array[int] = []
				for viewer: int in [-1, 0, 1]:
					if not _identity_hidden(dead_side, previous) or viewer == dead_side:
						viewers.append(viewer)
				_emit_event({"type": str(observation.type), "side": dead_side, "target_uid": int(observation.get("uid", -1)),
					"source_uid": int(observation.get("source_uid", -1)),
					"source_side": int(observation.get("source_side", -1)),
					"source_card_id": _card_id(int(observation.get("source_code", 0))),
					"element": int(cards.get(_card_id(int(observation.get("source_code", 0))), {}).get("element", 0)),
					"cause": str(observation.get("cause", "effect")),
					"ability_name": str(observation.get("ability_name", "")),
					"presentation_id": str(observation.get("presentation_id", "")),
					"presentation_parent_id": str(observation.get("presentation_parent_id", "")),
					"presentation_depth": int(observation.get("presentation_depth", 0)),
				"state_after": observation.get("state_after", {}),
				"source_slot": int(observation.get("source_slot", -1)), "target_slot": int(observation.get("target_slot", -1)), "visible_to": viewers})
				if observation.get("type") == "death":
					var dead := _find_in_player(previous[dead_side], int(observation.get("uid", -1)))
					if dead.is_empty():
						dead = cards.get(_card_id(int(observation.get("code", 0))), {})
					_add_to_graveyard(dead_side, dead)
			if observation.get("type") == "death":
				_append_death_log(observation, previous)
		elif observation.get("type") == "replace":
			var side := int(observation.get("side", -1))
			var replacement_uid := int(observation.get("uid", -1))
			if side in [0, 1] and replacement_uid > 0:
				var viewers: Array[int] = []
				for viewer: int in [-1, 0, 1]:
					if not _identity_hidden(side, previous) or viewer == side:
						viewers.append(viewer)
				_emit_event({"type": "replace", "side": side,
					"source_uid": int(observation.get("source_uid", -1)),
					"target_uid": replacement_uid,
					"unit_after": _normalize_unit(observation.unit_after) if observation.get("unit_after") is Dictionary else {},
					"presentation_id": str(observation.get("presentation_id", "")),
					"presentation_parent_id": str(observation.get("presentation_parent_id", "")),
					"presentation_depth": int(observation.get("presentation_depth", 0)),
				"state_after": observation.get("state_after", {}),
				"source_slot": int(observation.get("source_slot", -1)), "target_slot": int(observation.get("target_slot", -1)),
					"visible_to": viewers})

	_observation_sequence = -1

func _add_to_graveyard(side: int, card: Dictionary) -> void:
	if side not in [0, 1] or card.is_empty():
		return
	if not players[side].has("graveyard"):
		players[side]["graveyard"] = []
	players[side].graveyard.append(card.duplicate(true))

func _append_death_log(death: Dictionary, previous: Array) -> void:
	var side := int(death.get("side", -1))
	var source_side := int(death.get("source_side", -1))
	var victim_id := _card_id(int(death.get("code", 0)))
	var source_id := _card_id(int(death.get("source_code", 0)))
	var victim: Dictionary = cards.get(victim_id, {}) if not _identity_hidden(side, previous) else {}
	var source: Dictionary = cards.get(source_id, {}) if not _identity_hidden(source_side, previous) else {}
	var victim_name := str(victim.get("name", "A cloaked creature" if _identity_hidden(side, previous) else "A creature"))
	var cause := str(death.get("cause", "effect"))
	var message := victim_name + " dies"
	var refs: Array = []
	if not victim.is_empty():
		refs.append({"start": 0, "length": victim_name.length(), "key": victim_id})
	if cause == "poison":
		message += " from poison"
	elif not source.is_empty():
		message += " from "
		var source_name := str(source.name)
		refs.append({"start": message.length(), "length": source_name.length(), "key": source_id})
		var ability_name := str(death.get("ability_name", ""))
		if ability_name.is_empty():
			ability_name = "ability"
		message += source_name + ("'s attack" if cause == "attack" else "'s " + ability_name)
	elif cause == "attack":
		message += " from an attack"
	elif cause == "ability":
		message += " from an ability"
	else:
		message += " from a game effect"
	var index := log_offset + log.size()
	log.append(message + ".")
	if not refs.is_empty():
		log_refs[index] = refs

func _append_card_log(prefix: String, card: Dictionary) -> void:
	var label := str(card.get("name", "an ability"))
	var index := log_offset + log.size()
	log.append(prefix + label + ".")
	if not str(card.get("id", "")).is_empty():
		log_refs[index] = [{"start": prefix.length(), "length": label.length(), "key": str(card.id)}]

func _append_action_log(prefix: String, card: Dictionary, target_uid: int, previous: Array) -> void:
	var label := str(card.get("name", "an ability"))
	var ability := Presentation.ability_caption(card)
	var action_label := label if ability.is_empty() else "%s — %s" % [label, ability]
	var target := _log_target(target_uid, previous)
	var suffix := ""
	if not target.is_empty():
		suffix = " on " + str(target.label)
	var index := log_offset + log.size()
	log.append(prefix + action_label + suffix + ".")
	var refs: Array = []
	if not str(card.get("id", "")).is_empty():
		refs.append({"start": prefix.length(), "length": label.length(), "key": str(card.id)})
	if not target.is_empty() and not str(target.get("id", "")).is_empty():
		refs.append({"start": prefix.length() + action_label.length() + 4, "length": str(target.label).length(), "key": str(target.id)})
	if not refs.is_empty():
		log_refs[index] = refs

func _log_target(target_uid: int, previous: Array) -> Dictionary:
	if target_uid < 0:
		return {}
	# Original encodes player targets as one-based seats.
	if target_uid in [1, 2]:
		return {"label": "%s" % str(previous[target_uid - 1].get("name", "Player %d" % target_uid))}
	for player: Dictionary in previous:
		var unit := _find_in_player(player, target_uid)
		if not unit.is_empty():
			# A cloaked target cannot contribute a name or an illustrated reference.
			return {} if bool(player.get("cloaked", false)) else {"label": str(unit.get("name", "target")), "id": str(unit.get("id", ""))}
	return {}

func log_card_references(global_index: int) -> Array:
	return log_refs.get(global_index, []).duplicate(true)

func ai_step(side: int = -1) -> bool:
	if side < 0:
		side = turn
	return side == turn and winner < 0 and _commit({"cmd": "ai", "side": side})

func ai_turn() -> void:
	for i in 256:
		if turn != 1 or winner >= 0:
			return
		if not ai_step(1):
			end_turn(1, 0 if players[1].hand.size() >= 8 else -1)
			return
	# A bounded UI batch yields even if an unusually long resource sequence is legal.
	if turn == 1 and winner < 0:
		end_turn(1, 0 if players[1].hand.size() >= 8 else -1)

func _emit_event(event: Dictionary) -> void:
	if _observation_sequence >= 0:
		event["observation_sequence"] = _observation_sequence
	var uid := int(event.get("target_uid", event.get("uid", -1)))
	if event.get("unit_after") is Dictionary:
		event["unit_before"] = _event_unit_states.get(int(event.get("source_uid", uid)) if str(event.get("type", "")) == "replace" else uid, {}).duplicate(true)
		_event_unit_states[uid] = event.unit_after.duplicate(true)
	elif event.get("state_after") is Dictionary and str(event.get("type", "")) != "quanta" and _event_unit_states.has(uid):
		_event_unit_states[uid].merge(event.state_after, true)
	# Prune between actions, never through the middle of a large attack volley.
	if _event_revision != revision:
		_event_revision = revision
		if events.size() > 128:
			events.assign(events.slice(-128))
	event_sequence += 1
	event["id"] = event_sequence
	events.append(event)

func visible_player(side: int, viewer: int) -> Dictionary:
	if side not in [0, 1] or players.size() != 2:
		return {}
	var player: Dictionary = players[side].duplicate(true)
	var owns := viewer == side
	var sees_hand: bool = owns or viewer in [0, 1] and bool(players[viewer].get("precognition", false)) and not player.get("cloaked", false)
	if not sees_hand:
		player.hand.fill("")
		var backs: Array = []
		for uid: Variant in player.get("hand_uids", []):
			backs.append({"id": "", "uid": int(uid), "hidden": true, "kind": "spell", "name": "Hidden card"})
		player.hand_cards = backs
	if not owns and player.get("cloaked", false):
		player.active_spells = []
		player.creatures = []
		player.weapon = {}
		player.shield = {}
		player.pillars = player.pillars.filter(func(unit: Dictionary) -> bool: return "cloak" in unit.get("flags", []))
	# Raw adapter aliases are private. All public card identities come from these filtered zones.
	for key: String in ["hand_codes", "deck_codes", "hand_instances", "deck_instances"]:
		player.erase(key)
	return player

func wire_catalog() -> Dictionary:
	var result: Dictionary = _wire_value(cards)
	# Uploaded art is local profile data. Gameplay settings cross the LAN, while
	# device-local paths never do, so peers retain only bundled mod artwork.
	for card: Dictionary in result.values():
		card.erase("art_path")
		card.erase("art_file")
		var changes: Variant = card.get("mod_override", {})
		if changes is Dictionary:
			changes.erase("art_file")
	return result

func visible_events(viewer: int) -> Array:
	var result: Array = []
	for event: Dictionary in events:
		var visible: Dictionary = event.duplicate(true)
		if (visible.get("private", false) and int(visible.get("side", -1)) != viewer) or (visible.has("visible_to") and viewer not in visible.visible_to):
			visible = {"id": event.id, "type": event.type, "side": event.side, "hidden": true}
		if str(visible.get("type", "")) == "attack_target" and not bool(visible.get("hidden", false)):
			visible = _public_attack(visible, viewer)
		visible.erase("private")
		visible.erase("visible_to")
		result.append(visible)
	return result

func _public_attack(event: Dictionary, viewer: int) -> Dictionary:
	for role: String in ["source", "target"]:
		var hidden: bool = bool(event.get(role + "_cloaked", false)) and int(event.get(role + "_side", -1)) != viewer and str(event.get(role + "_kind", "")) != "player"
		event[role + "_hidden"] = hidden
		if hidden:
			event[role + "_uid"] = -1
			event[role + "_slot"] = -1
			event.erase(role + "_card_id")
			if role == "source":
				event["element"] = 0
				event.erase("source_frozen_after")
				event.erase("source_delayed_after")
			else:
				for key: String in ["state_after", "hp_after", "max_hp", "target_charges_after"]: event.erase(key)
		event.erase(role + "_cloaked")
	return event

func view_for_side(side: int) -> Dictionary:
	var visible_players: Array = []
	for index in players.size():
		var player := visible_player(index, side)
		player.deck.fill("")
		visible_players.append(_wire_value(player))
	var first_log := log_offset + maxi(0, log.size() - 80)
	var public_refs: Dictionary = {}
	for index: int in log_refs:
		if index >= first_log and index < log_offset + log.size():
			public_refs[index] = log_refs[index].duplicate(true)
	var forecasts: Dictionary = {}
	for attacker_side: int in [0, 1]:
		# A forecast must not bypass Cloak's existing identity privacy.
		if not bool(players[attacker_side].get("cloaked", false)) or side == attacker_side:
			forecasts[str(attacker_side)] = damage_forecast(attacker_side)
	return {"players": visible_players, "turn": turn, "opening_side": opening_side,
		"winner": winner, "phase": phase,
		"log": log.slice(maxi(0, log.size() - 80)), "log_offset": log_offset + maxi(0, log.size() - 80),
		"log_refs": public_refs,
		"revision": revision, "turn_number": turn_number, "level_id": level_id, "match_id": match_id,
		"events": _wire_value(visible_events(side)), "event_sequence": event_sequence,
		"damage_forecasts": _wire_value(forecasts),
		"timer_seconds": timer_seconds, "timer_duration": timer_duration}

func receive_view(snapshot: Dictionary) -> void:
	# A remote display never becomes an authoritative recovery source.
	_recovery_setup.clear()
	_recovery_journal.clear()
	players = snapshot.get("players", []).duplicate(true)
	turn = int(snapshot.get("turn", 0))
	opening_side = int(snapshot.get("opening_side", opening_side if opening_side in [0, 1] else turn))
	winner = int(snapshot.get("winner", -1))
	phase = str(snapshot.get("phase", "play"))
	revision = int(snapshot.get("revision", 0))
	_damage_forecast_revision = revision
	_damage_forecasts = snapshot.get("damage_forecasts", {}).duplicate(true)
	# Compatibility with the brief single-active-side forecast snapshot.
	var legacy_forecast: Dictionary = snapshot.get("damage_forecast", {})
	if not legacy_forecast.is_empty():
		_damage_forecasts[str(int(legacy_forecast.get("attacker", turn)))] = legacy_forecast.duplicate(true)
	turn_number = int(snapshot.get("turn_number", 1))
	level_id = int(snapshot.get("level_id", 1))
	match_id = str(snapshot.get("match_id", ""))
	events.assign(snapshot.get("events", []).duplicate(true))
	event_sequence = int(snapshot.get("event_sequence", 0))
	timer_seconds = float(snapshot.get("timer_seconds", -1.0))
	timer_duration = float(snapshot.get("timer_duration", 0.0))
	log.assign(snapshot.get("log", []))
	log_offset = int(snapshot.get("log_offset", 0))
	log_refs = snapshot.get("log_refs", {}).duplicate(true)

func _wire_value(value: Variant) -> Variant:
	if value is Dictionary:
		var result: Dictionary = {}
		for key: Variant in value:
			if not value[key] is Object:
				result[key] = _wire_value(value[key])
		return result
	if value is Array:
		var result: Array = []
		for item: Variant in value:
			result.append(_wire_value(item))
		return result
	return null if value is Object else value

func _record_recovery(command: Dictionary, response: Dictionary) -> void:
	if not _recovery_error.is_empty(): return
	if _recovery_journal.size() >= Recovery.MAX_COMMANDS:
		_recovery_error = "Recovery command limit reached; the previous save is retained."
		return
	var resolved: Dictionary = Recovery.resolved(command, response)
	if resolved.is_empty():
		_recovery_error = "This native action cannot be recovered by this adapter version."
		return
	var bytes: int = JSON.stringify(resolved).length() + 128
	if not Recovery.bounded(resolved) or bytes > 65536 or _recovery_bytes + bytes > Recovery.MAX_BYTES / 2:
		_recovery_error = "Recovery command size limit reached; the previous save is retained."
		return
	_recovery_bytes += bytes
	_recovery_journal.append({"command": resolved, "digest": Recovery.digest(response)})

func export_recovery_header(include_base: bool = true) -> Dictionary:
	return Recovery.export_header(self, include_base)

func export_recovery_commands(first: int, count: int) -> Dictionary:
	return Recovery.export_commands(self, first, count)

func export_recovery() -> Dictionary:
	return Recovery.export_match(self)

func restore_recovery(payload: Dictionary) -> Dictionary:
	return Recovery.restore_match(self, payload)

func restore_recovery_async(payload: Dictionary, guard: Callable = Callable()) -> Dictionary:
	return await Recovery.restore_match_async(self, payload, guard)

## Missing export fingerprints disable durable recovery, never ordinary match play.
func recovery_capability() -> Dictionary:
	var backend: RefCounted = _backend if _backend != null else Backend.new()
	if not backend.is_available(): return Recovery.failure(backend.error)
	if Recovery.identity(backend).is_empty():
		return Recovery.failure("Durable recovery is unavailable in this build. Existing saved matches are preserved.")
	return {"ok": true}
