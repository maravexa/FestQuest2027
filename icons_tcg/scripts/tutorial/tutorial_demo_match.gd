## A private match for a tutorial diagram. It never joins a session or writes a profile.
## Starting positions are authored; every subsequent gameplay action uses TCGMatchManager.
extends RefCounted

var manager: TCGMatchManager
var cards: Dictionary = {}
var events: Array[Dictionary] = []
var errors: Array[String] = []
var _addresses: Dictionary = {}

func setup(scenario: Dictionary) -> void:
	close()
	var deck := DeckDefinition.new()
	for i: int in 20:
		deck.card_ids.append(&"il_legion_recruit")
	manager = TCGMatchManager.new()
	manager.setup_match(deck, deck, AIPersonality.new(), [], true, 1729, true)
	manager.player_goes_first = bool(scenario.get("side", true))
	manager.start_match()
	manager.active_spawn_points = int(scenario.get("points", 12))
	manager.spawn_point_banks[true] = int(scenario.get("player_bank", 0))
	manager.board_state.player_hand.clear()
	manager.board_state.opponent_hand.clear()
	manager.board_state.opponent_hp = int(scenario.get("face_hp", 20))
	manager.board_state.opponent_max_hp = int(scenario.get("face_max_hp", scenario.get("face_hp", 20)))
	manager.board_state.match_rng.seed = int(scenario.get("seed", 1729))
	for group: String in ["ally", "enemy", "ally_back", "enemy_back"]:
		for entry: Dictionary in scenario.get(group, []):
			var side: bool = group.begins_with("ally")
			var row: Constants.BoardRow = Constants.BoardRow.BACK if group.ends_with("back") else Constants.BoardRow.FRONT
			var card := _new_card(entry["card"], side)
			if card == null:
				continue
			if (card.definition.card_class == Constants.CardClass.ICON) != (row == Constants.BoardRow.BACK):
				errors.append("Card in wrong row: " + str(entry["card"]))
			card.creature_state = Constants.CreatureState.AWAKE
			card.turns_until_active = 0
			card.switch_stance(int(entry.get("stance", Constants.Stance.DEFENSE)) as Constants.Stance)
			for gear_id: String in entry.get("gear", []):
				card.equip_gear(_new_card(gear_id, side))
			if entry.has("hp"):
				card.current_hp = mini(int(entry["hp"]), card.max_hp)
			if entry.has("shield"):
				card.current_shield = mini(int(entry["shield"]), card.get_effective_shield())
			card.add_overheal(int(entry.get("overheal", 0)))
			for element: Variant in entry.get("stacks", {}):
				card.apply_element_stack(int(element) as Constants.ElementType, int(entry["stacks"][element]))
			manager.board_state.place_creature(card, row, int(entry["slot"]), side)
			card.prepare_for_combat()
	for side: bool in [true, false]:
		for id: String in scenario.get("ally_graveyard" if side else "enemy_graveyard", []):
			manager.board_state.get_graveyard(side).append(_new_card(id, side))
	manager.board_state.refresh_all_auras()
	sync_cards()
	manager.attack_resolved.connect(_record_attack)
	manager.splash_resolved.connect(_record_splash)
	manager.direct_damage_dealt.connect(_record_direct)

func close() -> void:
	if is_instance_valid(manager):
		manager.free()
	manager = null
	cards.clear()
	_addresses.clear()
	events.clear()
	errors.clear()

func _new_card(id: String, side: bool) -> TCGCardInstance:
	var definition: CardDefinition = CardDatabase.get_card(StringName(id))
	if definition == null:
		errors.append("Missing tutorial card: " + id)
		return null
	return TCGCardInstance.create_from_definition(definition, side)

func sync_cards() -> void:
	cards.clear()
	for side: bool in [true, false]:
		for card: TCGCardInstance in manager.board_state.get_all_creatures(side):
			var pos: Dictionary = manager.board_state.find_card_position(card)
			var back: bool = pos["row"] == Constants.BoardRow.BACK
			var prefix: String = ("c" if back else "a") if side else ("b" if back else "e")
			var address: String = prefix + str(pos["slot"])
			cards[address] = card
			_addresses[card] = address

func execute(step: Dictionary) -> bool:
	events.clear()
	var op: String = str(step.get("do", ""))
	var at: String = str(step.get("at", ""))
	var actor: TCGCardInstance = cards.get(str(step.get("from", "")))
	var target: TCGCardInstance = cards.get(str(step.get("to", at)))
	var ok: bool = false
	match op:
		"attack":
			ok = actor != null and manager.apply_remote_attack(actor, actor.stance, target)
		"direct":
			ok = actor != null and not manager.apply_remote_direct_attack(actor).is_empty()
		"stance":
			ok = target != null and manager.apply_remote_stance(target, int(step["stance"]) as Constants.Stance)
		"spawn", "equip", "cast":
			var hand: Array[TCGCardInstance] = manager.board_state.get_hand(manager.is_player_turn)
			var card := _new_card(str(step["card"]), manager.is_player_turn)
			if card != null:
				hand.append(card)
				var index: int = hand.size() - 1
				if op == "spawn":
					ok = manager.apply_remote_spawn(index, int(at.substr(1)))
				elif op == "equip":
					ok = manager.apply_remote_equip(index, target)
				else:
					ok = manager.apply_remote_special(index, target)
		"end_turn":
			ok = manager.apply_remote_end_play()
		"round":
			ok = manager.apply_remote_end_play() and manager.apply_remote_end_play()
		"recycle":
			var source: bool = bool(step.get("source", true))
			var chosen: TCGCardInstance
			for card: TCGCardInstance in manager.board_state.get_graveyard(source):
				if card.definition.id == StringName(step.get("card", "")):
					chosen = card
			manager._waiting_for_player_combat = true
			ok = actor != null and chosen != null and manager.request_recycle_gear(actor, actor.stance, source, chosen)
	if not ok:
		errors.append("Rejected tutorial action: " + str(step))
	manager.board_state.refresh_all_auras()
	sync_cards()
	return ok

func _record_attack(attacker: TCGCardInstance, target: TCGCardInstance, result: Dictionary) -> void:
	var damage: int = int(result.get("shield_absorbed", 0)) + int(result.get("hp_lost", 0))
	var healed: int = int(result.get("healed", 0))
	var text: String = "DODGE" if result.get("dodged", false) else ("+%d HP" % healed if healed > 0 else "-%d" % damage)
	if result.get("immune", false):
		text = "IMMUNE"
	elif healed == 0 and attacker.get_active_element() == Constants.ElementType.HEAL and not target.is_undead():
		text = "+0 HP"
	if int(result.get("resisted", 0)) > 0:
		text += " · RESIST"
	events.append({"from": _addresses.get(attacker, ""), "to": _addresses.get(target, ""),
		"damage": damage, "text": text, "element": attacker.get_active_element(),
		"attack_type": attacker.get_active_attack_type(), "result": result.duplicate(true)})

func _record_splash(attacker: TCGCardInstance, _primary: TCGCardInstance, target: TCGCardInstance, result: Dictionary) -> void:
	_record_attack(attacker, target, result)

func _record_direct(attacker: TCGCardInstance, target_is_player: bool, damage: int, element: Constants.ElementType) -> void:
	events.append({"from": _addresses.get(attacker, ""), "to": "aface" if target_is_player else "eface",
		"damage": damage, "text": "-%d" % damage, "element": element, "attack_type": attacker.get_active_attack_type()})
