## Current authored-card behavior checks. Card descriptions and parameters define the
## fixtures; this suite does not impose a one-stat limit or freeze the card roster.
extends Node

var _failures: int = 0

const REQUIRED_SECTIONS: Array[String] = ["stance behaviors", "named cards", "authored area actions", "Imperial Decree", "storm", "fire"]
var _completed: Array[String] = []


func _ready() -> void:
	await get_tree().process_frame
	_check_stance_behaviors()
	_check_named_cards()
	_check_authored_area_actions()
	_check_imperial_decree()
	_check_storm()
	_check_fire()
	for section: String in REQUIRED_SECTIONS:
		if section not in _completed:
			_failures += 1
			print("  FAIL section '%s' did not run to completion" % section)
	print("\n%d checks failed" % _failures)
	print("RESULT: %s" % ("FAIL" if _failures > 0 else "PASS"))
	get_tree().quit(1 if _failures > 0 else 0)


func _ok(label: String, condition: bool, detail: String = "") -> void:
	if condition:
		print("  ok   %s" % label)
	else:
		_failures += 1
		print("  FAIL %s%s" % [label, ("  <- " + detail) if detail != "" else ""])


func _spawn(card_id: StringName) -> TCGCardInstance:
	var def: CardDefinition = CardDatabase.get_card(card_id)
	if def == null:
		return null
	var inst: TCGCardInstance = TCGCardInstance.create_from_definition(def, true)
	inst.creature_state = Constants.CreatureState.AWAKE
	return inst


## Royal Guard and Gem & Zozo explicitly promise two attacks per turn. Check actual
## action allowance and committed attacks, not the number of stat fields used to author them.
func _check_stance_behaviors() -> void:
	for card_id: StringName in [&"il_royal_guard", &"il_gem_and_zozo"]:
		var attacker: TCGCardInstance = _spawn(card_id)
		_ok("%s resolves" % card_id, attacker != null)
		if attacker == null: continue
		attacker.switch_stance(Constants.Stance.ATTACK)
		attacker.prepare_for_combat()
		var target := _plain_target()
		var manager := _turn_fixture()
		manager.board_state.place_creature(attacker, Constants.BoardRow.FRONT, 0, true)
		manager.board_state.place_creature(target, Constants.BoardRow.FRONT, 0, false)
		_ok("%s Twin Strike grants two actions" % card_id, attacker.combat_turns_remaining == 2)
		var before: int = target.current_hp
		_ok("%s first Twin Strike action commits" % card_id, manager.apply_remote_attack(attacker, Constants.Stance.ATTACK, target))
		_ok("%s second Twin Strike action commits" % card_id, manager.apply_remote_attack(attacker, Constants.Stance.ATTACK, target))
		_ok("%s rejects a third action" % card_id, not manager.apply_remote_attack(attacker, Constants.Stance.ATTACK, target))
		_ok("%s Twin Strike hits twice at printed damage" % card_id,
			target.current_hp == before - attacker.definition.attack * 2)
		attacker.switch_stance(Constants.Stance.DEFENSE)
		_ok("%s attack speed is stance-scoped" % card_id, attacker.get_effective_speed() == 1)
		manager.free()
	_completed.append("stance behaviors")

func _plain_target(attack_type: Constants.AttackType = Constants.AttackType.RANGED) -> TCGCardInstance:
	var definition := CardDefinition.new()
	definition.hp = 40
	definition.attack = 6
	definition.defense = 0
	definition.attack_ability = CardAbility.new()
	definition.attack_ability.attack_type = attack_type
	definition.attack_ability.element = Constants.ElementType.MAGIC
	var target := TCGCardInstance.create_from_definition(definition, false)
	target.creature_state = Constants.CreatureState.AWAKE
	target.switch_stance(Constants.Stance.ATTACK)
	return target

func _combat_fixture(attacker: TCGCardInstance, target: TCGCardInstance) -> TCGMatchManager:
	var manager := TCGMatchManager.new()
	manager.board_state = TCGBoardState.new()
	manager.board_state.match_rng.seed = 20481
	manager.board_state.place_creature(attacker, Constants.BoardRow.FRONT, 0, attacker.controller_is_player)
	manager.board_state.place_creature(target, Constants.BoardRow.FRONT, 0, target.controller_is_player)
	return manager


func _turn_fixture() -> TCGMatchManager:
	var deck := DeckDefinition.new()
	for i: int in 20:
		deck.card_ids.append(&"il_legion_recruit")
	var manager := TCGMatchManager.new()
	manager.setup_match(deck, deck, AIPersonality.new(), [], true, 20481, true)
	manager.player_goes_first = true
	manager.start_match()
	manager.board_state.player_hand.clear()
	manager.active_spawn_points = 30
	return manager

func _siren(living_type: Constants.LivingType = Constants.LivingType.LIVING) -> TCGCardInstance:
	var definition := CardDefinition.new()
	definition.hp = 10
	definition.defense = 0
	definition.faction = Constants.GuildFaction.PAINTED_SIRENS
	definition.living_type = living_type
	return TCGCardInstance.create_from_definition(definition, true)

func _check_authored_area_actions() -> void:
	const Actions = preload("res://icons_tcg/scripts/effects/authored_creature_actions.gd")
	for stance: Constants.Stance in [Constants.Stance.ATTACK, Constants.Stance.DEFENSE]:
		var manager := _turn_fixture()
		var medic := _spawn(&"s26_ps_luminous_medic")
		medic.switch_stance(stance)
		medic.prepare_for_combat()
		var board := manager.board_state
		board.place_creature(medic, Constants.BoardRow.FRONT, 1, true)
		var left := _siren()
		var right := _siren()
		var distant := _siren()
		var other_row := _siren()
		for ally: TCGCardInstance in [left, right, distant, other_row]:
			ally.current_hp = 4
		board.place_creature(left, Constants.BoardRow.FRONT, 0, true)
		board.place_creature(right, Constants.BoardRow.FRONT, 2, true)
		board.place_creature(distant, Constants.BoardRow.FRONT, 4, true)
		board.place_creature(other_row, Constants.BoardRow.BACK, 1, true)
		var eligible := board.get_valid_targets(medic, true)
		_ok("Medic scope includes exactly two same-row adjacent Sirens", eligible.size() == 2 and left in eligible and right in eligible)
		_ok("Medic UI and AI use eligible allies", Actions.friendly_heal_targets(medic, board) == eligible and manager._best_heal_ally(medic) in eligible)
		_ok("Medic rejects self, distant ally and other row without spending action", not manager.apply_remote_attack(medic, stance, medic) and not manager.apply_remote_attack(medic, stance, distant) and not manager.apply_remote_attack(medic, stance, other_row) and medic.combat_turns_remaining == 1)
		var amount: int = 1 if stance == Constants.Stance.ATTACK else 2
		var rng_before: int = board.match_rng.state
		var preview: AttackPreview = manager.preview_attack(medic, left)
		_ok("Medic stance preview promises printed heal without mutation", preview.is_heal and preview.damage == amount and left.current_hp == 4 and board.match_rng.state == rng_before)
		_ok("Medic action commits once", manager.apply_remote_attack(medic, stance, left) and medic.combat_turns_remaining == 0)
		_ok("Medic heals both adjacent Sirens by printed stance amount", left.current_hp == 4 + amount and right.current_hp == 4 + amount and distant.current_hp == 4 and other_row.current_hp == 4)
		_ok("Medic cannot repeat exhausted action", not manager.apply_remote_attack(medic, stance, right))
		manager.free()

	# Ordinary HEAL restrictions still apply to each recipient, including types and caps.
	for kind: String in ["fire", "sanguine", "mech", "undead", "other faction"]:
		var manager := _turn_fixture()
		var medic := _spawn(&"s26_ps_luminous_medic")
		medic.prepare_for_combat()
		manager.board_state.place_creature(medic, Constants.BoardRow.FRONT, 0, true)
		var ally := _siren(Constants.LivingType.MECH if kind == "mech" else Constants.LivingType.UNDEAD if kind == "undead" else Constants.LivingType.LIVING)
		ally.current_hp = 4
		if kind == "fire":
			ally.apply_element_stack(Constants.ElementType.FIRE, 1)
			ally.reset_heal_suppression()
		elif kind == "sanguine":
			ally.apply_element_stack(Constants.ElementType.SANGUINE, 5)
		elif kind == "other faction":
			ally.definition.faction = Constants.GuildFaction.IMPERIAL_LEGION
		manager.board_state.place_creature(ally, Constants.BoardRow.FRONT, 1, true)
		var expected: int = 5 if kind in ["fire", "sanguine"] else 1 if kind == "undead" else 4
		var preview: AttackPreview = manager.preview_attack(medic, ally)
		var accepted: bool = manager.apply_remote_attack(medic, Constants.Stance.DEFENSE, ally)
		_ok("Medic %s contract commits and previews actual HP change" % kind, accepted == (kind != "other faction") and ally.current_hp == expected and int(preview.damage) == absi(expected - 4), "accepted=%s hp=%d expected=%d preview=%d" % [accepted, ally.current_hp, expected, preview.damage])
		manager.free()

	var manager := _turn_fixture()
	var equipped_medic := _spawn(&"s26_ps_luminous_medic")
	equipped_medic.equip_gear(_spawn(&"mg_flame_staff"))
	equipped_medic.prepare_for_combat()
	var enemy := _plain_target()
	manager.board_state.place_creature(equipped_medic, Constants.BoardRow.FRONT, 0, true)
	manager.board_state.place_creature(enemy, Constants.BoardRow.FRONT, 0, false)
	_ok("Medic elemental weapon switches requested ATK action to normal enemy damage", manager.apply_remote_attack(equipped_medic, Constants.Stance.ATTACK, enemy) and enemy.current_hp == 35 and equipped_medic.get_active_element() == Constants.ElementType.FIRE)
	manager.free()
	manager = _turn_fixture()
	var idle_medic := _spawn(&"s26_ps_luminous_medic")
	idle_medic.prepare_for_combat()
	manager.board_state.place_creature(idle_medic, Constants.BoardRow.FRONT, 0, true)
	var face_before: int = manager.board_state.opponent_hp
	idle_medic.current_hp = 1
	_ok("Medic turn availability does not invent an injured self-heal", TurnActionAvailability.combat_action_count(manager.board_state, true) == 0)
	var face: Dictionary = manager.request_resolve_single_direct_attack(idle_medic)
	_ok("Medic area action cannot become manual face damage", face.damage == 0 and manager.board_state.opponent_hp == face_before and idle_medic.combat_turns_remaining == 1)
	face = manager.apply_remote_direct_attack(idle_medic)
	_ok("Medic area action cannot become remote face damage", face.damage == 0 and manager.board_state.opponent_hp == face_before and idle_medic.combat_turns_remaining == 1)
	manager.free()
	manager = _turn_fixture()
	idle_medic = _spawn(&"s26_ps_luminous_medic")
	idle_medic.owner_is_player = false
	idle_medic.controller_is_player = false
	idle_medic.prepare_for_combat()
	manager.board_state.place_creature(idle_medic, Constants.BoardRow.FRONT, 0, false)
	manager.ai_action_delay = 0.0
	face_before = manager.board_state.player_hp
	var attackers: Array[TCGCardInstance] = [idle_medic]
	manager._run_ai_combat(attackers)
	_ok("Medic AI holds with no adjacent beneficiary instead of attacking face", manager.board_state.player_hp == face_before)
	manager.free()
	manager = _turn_fixture()
	equipped_medic = _spawn(&"s26_ps_luminous_medic")
	equipped_medic.controller_is_player = false
	equipped_medic.owner_is_player = false
	equipped_medic.equip_gear(_spawn(&"mg_flame_staff"))
	equipped_medic.prepare_for_combat()
	var friendly_siren := _siren()
	friendly_siren.controller_is_player = false
	friendly_siren.owner_is_player = false
	friendly_siren.current_hp = 4
	enemy = _plain_target()
	enemy.controller_is_player = true
	enemy.owner_is_player = true
	manager.board_state.place_creature(equipped_medic, Constants.BoardRow.FRONT, 0, false)
	manager.board_state.place_creature(friendly_siren, Constants.BoardRow.FRONT, 1, false)
	manager.board_state.place_creature(enemy, Constants.BoardRow.FRONT, 0, true)
	manager.ai_action_delay = 0.0
	attackers = [equipped_medic]
	var hit_pools: Array[int] = []
	manager.attack_resolved.connect(func(_a: TCGCardInstance, t: TCGCardInstance, _result: Dictionary) -> void:
		hit_pools.append(t.current_hp if t == enemy else -1))
	manager.is_player_turn = false
	manager._run_ai_combat(attackers)
	# Capture the actual strike: AI ends its turn, then the enemy's Fire upkeep can tick.
	_ok("Medic AI strikes the enemy exactly once after weapon changes action scope", hit_pools == [35] and friendly_siren.current_hp == 4)
	manager.free()
	manager = _turn_fixture()
	var rachel := _spawn(&"cb_executive_rachel")
	manager.board_state.player_hand.append(rachel)
	var enemy_top: TCGCardInstance = manager.board_state.opponent_deck.back()
	var deck_count: int = manager.board_state.opponent_deck.size()
	_ok("Rachel on play reveals enemy top card in default defense stance", manager.apply_remote_spawn(0, 0) and manager.board_state.get_revealed_enemy_deck_top(true) == enemy_top)
	_ok("Rachel reveal leaves enemy deck intact", manager.board_state.opponent_deck.size() == deck_count and manager.board_state.opponent_deck.back() == enemy_top)
	manager.free()
	_completed.append("authored area actions")

func _check_imperial_decree() -> void:
	var manager := _turn_fixture()
	var rachel := _spawn(&"cb_executive_rachel")
	rachel.switch_stance(Constants.Stance.ATTACK)
	rachel.prepare_for_combat()
	manager.board_state.place_creature(rachel, Constants.BoardRow.BACK, 0, true)
	var living := _siren()
	var undead := _siren(Constants.LivingType.UNDEAD)
	var mech := _siren(Constants.LivingType.MECH)
	var allies: Array[TCGCardInstance] = [living, undead, mech]
	for i: int in allies.size():
		manager.board_state.place_creature(allies[i], Constants.BoardRow.FRONT, i, true)
	var enemy := _plain_target()
	enemy.apply_dodge_buff(0.3, 1)
	manager.board_state.place_creature(enemy, Constants.BoardRow.FRONT, 0, false)
	manager.board_state.refresh_all_auras()
	_ok("Decree is not a stance aura before attacking", living.get_effective_shield() == 0 and undead.get_effective_shield() == 0 and mech.get_effective_shield() == 0)
	var rng_before: int = manager.board_state.match_rng.state
	manager.preview_attack(rachel, enemy)
	_ok("Decree attack preview grants no real buffs and consumes no RNG", living.buffs.is_empty() and manager.board_state.match_rng.state == rng_before)
	var self_shield: int = rachel.get_effective_shield()
	# Buff ids consume the match stream before dodge. Select an independent first-hit miss.
	var probe := RandomNumberGenerator.new()
	for seed_value: int in 100:
		probe.seed = seed_value
		for _i: int in allies.size(): probe.randi()
		if probe.randf() < 0.3:
			manager.board_state.match_rng.seed = seed_value
			break
	var misses: Array[bool] = []
	manager.attack_resolved.connect(func(_a: TCGCardInstance, _t: TCGCardInstance, result: Dictionary) -> void:
		misses.append(bool(result.get("dodged", false))))
	_ok("Decree fires even when its committed attack is dodged", manager.apply_remote_attack(rachel, Constants.Stance.ATTACK, enemy) and misses == [true] and enemy.current_hp == 40)
	for ally: TCGCardInstance in allies:
		_ok("Decree grants +1 defense across living types %d" % ally.get_effective_living_type(), ally.current_defense == 1 and ally.current_shield == 1 and ally.buffs.size() == 1 and ally.buffs[0].turns_remaining == 1)
	_ok("Decree follows INSPIRE self-exclusion", rachel.buffs.is_empty() and rachel.get_effective_shield() == self_shield)
	var precise_duration: bool = false
	for effect: Dictionary in ActiveEffectCollector.collect(living, manager.board_state, true):
		if str(effect.source) == "Imperial Decree":
			precise_duration = str(effect.detail).contains("until end of turn")
	_ok("Decree active effect states the exact expiry boundary", precise_duration)
	rachel.switch_stance(Constants.Stance.DEFENSE)
	manager.board_state.mark_auras_dirty()
	manager.board_state.refresh_all_auras()
	_ok("Decree persists after source stance changes", living.current_defense == 1)
	rachel.current_hp = 0
	manager._handle_creature_death(rachel)
	_ok("Decree persists after source removal", living.current_defense == 1)
	var later := _siren()
	manager.board_state.place_creature(later, Constants.BoardRow.FRONT, 3, true)
	_ok("Decree applies to current allies, not later arrivals", later.current_defense == 0 and later.buffs.is_empty())
	_ok("Decree turn can end normally", manager.apply_remote_end_play())
	for ally: TCGCardInstance in allies:
		_ok("Decree expires at immediate END for living type %d" % ally.get_effective_living_type(), ally.current_defense == 0 and ally.current_shield == 0 and ally.buffs.is_empty())
	manager.free()

	manager = _turn_fixture()
	rachel = _spawn(&"cb_executive_rachel")
	rachel.prepare_for_combat()
	living = _siren()
	enemy = _plain_target()
	manager.board_state.place_creature(rachel, Constants.BoardRow.BACK, 0, true)
	manager.board_state.place_creature(living, Constants.BoardRow.FRONT, 0, true)
	manager.board_state.place_creature(enemy, Constants.BoardRow.FRONT, 0, false)
	_ok("Rachel DEF action does not grant Decree", manager.apply_remote_attack(rachel, Constants.Stance.DEFENSE, enemy) and living.buffs.is_empty())
	manager.free()
	manager = _turn_fixture()
	rachel = _spawn(&"cb_executive_rachel")
	rachel.switch_stance(Constants.Stance.ATTACK)
	rachel.current_speed = 2
	rachel.prepare_for_combat()
	living = _siren()
	manager.board_state.place_creature(rachel, Constants.BoardRow.BACK, 0, true)
	manager.board_state.place_creature(living, Constants.BoardRow.FRONT, 0, true)
	manager.request_resolve_single_direct_attack(rachel)
	_ok("Decree also triggers on a committed face attack", living.current_defense == 1 and living.buffs.size() == 1)
	manager.request_resolve_single_direct_attack(rachel)
	_ok("Decree grants stack once per committed action", living.current_defense == 2 and living.buffs.size() == 2 and rachel.combat_turns_remaining == 0)
	manager.apply_remote_end_play()
	_ok("All stacked Decree grants expire at the same END", living.current_defense == 0 and living.buffs.is_empty())
	manager.free()
	_completed.append("Imperial Decree")

# ---------------------------------------------------------------------------
# 2. Current authored abilities
# ---------------------------------------------------------------------------

func _check_named_cards() -> void:
	print("\n-- current authored Arty abilities --")
	var arty: TCGCardInstance = _spawn(&"tf_beast_herder_arty")
	_ok("Beast Herder Arty resolves", arty != null)
	if arty != null:
		arty.switch_stance(Constants.Stance.ATTACK)
		arty.prepare_for_combat()
		_ok("Adrenaline grants +2 SPD and 30% dodge", arty.get_effective_speed() == 3 and is_equal_approx(arty.get_dodge_chance(), 0.3))
		_ok("Arty has no authored stun", arty.get_stun_chance() == 0.0)
		var victim := _plain_target()
		var manager := _combat_fixture(arty, victim)
		manager._resolve_attack(arty, victim)
		_ok("Arty's committed attack does not invent a stun", victim.lost_turn_count == 0)
		arty.switch_stance(Constants.Stance.DEFENSE)
		_ok("Scrap Ward grants +2 SHD; Adrenaline ends", arty.get_effective_shield() == 4 and arty.get_effective_speed() == 1 and arty.get_dodge_chance() == 0.0)
		arty.current_shield = 0
		var before: int = arty.current_hp
		manager._resolve_attack(victim, arty)
		_ok("Scrap Ward leaves actual ranged damage unchanged", arty.current_hp == before - 6)
		manager.free()
		arty = _spawn(&"tf_beast_herder_arty")
		arty.current_shield = 0
		var melee := _plain_target(Constants.AttackType.MELEE)
		manager = _combat_fixture(arty, melee)
		before = arty.current_hp
		manager._resolve_attack(melee, arty)
		_ok("Scrap Ward does not resist actual melee damage", arty.current_hp == before - 6)
		manager.free()

	# The pirates' REGENERATE amount survived the move off damage_modifier.
	for pirate: StringName in [&"sl_pirate_frankie", &"sl_pirate_hudson"]:
		var inst: TCGCardInstance = _spawn(pirate)
		if inst == null:
			continue
		inst.stance = Constants.Stance.DEFENSE
		var regen: CardAbility = TCGUpkeepResolver.find_active_regenerate_ability(inst)
		_ok("%s: still regenerates 1 HP a turn" % pirate,
			regen != null and TCGUpkeepResolver.regenerate_amount(regen) == 1,
			"regen %d" % (TCGUpkeepResolver.regenerate_amount(regen) if regen != null else -1))
	_completed.append("named cards")


# ---------------------------------------------------------------------------
# 3. STORM — plain damage, and recharge suppression as its ONLY shield-breaking feature
# ---------------------------------------------------------------------------

func _check_storm() -> void:
	print("\n-- storm: no damage affinity, only recharge suppression --")
	var c: TCGCardInstance = _spawn(&"il_royal_guard")
	if c == null:
		_ok("storm subject resolves", false)
		return
	c.stance = Constants.Stance.DEFENSE
	c.reset_shields()
	var shield: int = c.current_shield
	_ok("subject has a shield to break (%d)" % shield, shield >= 2)

	# THE TICK: plain damage. A 2-pip storm must remove exactly 2 shield, not 3.
	c.apply_element_stack(Constants.ElementType.STORM, 2)
	var before: int = c.current_shield
	EffectElements.resolve_element_ticks(c)
	var removed: int = before - c.current_shield
	_ok("a 2-pip storm tick removes exactly 2 shield (removed %d)" % removed, removed == 2,
		"a 1.5x shield affinity would have taken 3")

	# THE SUPPRESSION: still the whole shield-breaking identity.
	c.current_shield = 0
	_ok("2 pips hold the recharge 2 below full (%d of %d)"
			% [c.projected_shield(), c.get_effective_shield()],
		c.projected_shield() == maxi(c.get_effective_shield() - 2, 0))
	c.reset_shields()
	_ok("...and the reset honours it", c.current_shield == maxi(shield - 2, 0),
		"reset to %d" % c.current_shield)
	_completed.append("storm")


# ---------------------------------------------------------------------------
# 4. FIRE — plain damage, and heal suppression as its HP-side mirror
# ---------------------------------------------------------------------------

func _check_fire() -> void:
	print("\n-- fire: no damage affinity, heal suppression instead --")
	var c: TCGCardInstance = _spawn(&"il_royal_guard")
	if c == null:
		_ok("fire subject resolves", false)
		return
	c.current_shield = 0
	c.current_hp = c.max_hp

	# THE TICK: plain damage. A 2-pip burn on an unshielded body must take exactly 2 HP, not 3.
	c.apply_element_stack(Constants.ElementType.FIRE, 2)
	var before_hp: int = c.current_hp
	EffectElements.resolve_element_ticks(c)
	var lost: int = before_hp - c.current_hp
	_ok("a 2-pip burn tick takes exactly 2 HP (took %d)" % lost, lost == 2,
		"a 1.5x HP affinity would have taken 3")

	# THE SUPPRESSION: one HP of healing blocked per pip, spent from a per-turn budget. Given room to
	# work in, so the arithmetic under test is the suppression and not the cap.
	c.max_hp = 10
	c.current_hp = 1
	c.reset_heal_suppression()
	_ok("2 pips arm a 2 HP suppression budget", c.heal_suppression_remaining == 2,
		str(c.heal_suppression_remaining))
	var healed: int = c.heal_up_to_max(5)
	_ok("a 5 HP heal under 2 pips lands 3 (landed %d)" % healed, healed == 3)
	_ok("...and the budget is spent", c.heal_suppression_remaining == 0)
	var second: int = c.heal_up_to_max(2)
	_ok("a second heal the same turn is untaxed (%d)" % second, second == 2)

	# The budget is per TURN, not per heal: several small heals are blocked by the same total.
	c.current_hp = 1
	c.reset_heal_suppression()
	var trickle: int = 0
	for _i: int in 4:
		trickle += c.heal_up_to_max(1)
	_ok("four 1 HP heals under 2 pips land 2 in total (landed %d)" % trickle, trickle == 2)

	# ...which is exactly what the HP bar forecast promises.
	c.current_hp = 1
	c.reset_heal_suppression()
	var projected: int = TCGUpkeepResolver.project_upkeep_heal(null, true, c)
	_ok("no upkeep healing on this card, so nothing is forecast (%d)" % projected, projected == 0)
	_completed.append("fire")
