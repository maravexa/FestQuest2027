## Independent gameplay examples for the five tutorial lessons. Demo animation is not the oracle.
extends Node

var failures: int = 0
var completed: Array[String] = []
var exercised_hints: Dictionary = {}

func check(label: String, ok: bool) -> void:
	for word: String in label.split(" "):
		if word.begins_with("t") and word.contains("_"):
			exercised_hints[word] = true
	print(("PASS " if ok else "FAIL ") + label)
	if not ok:
		failures += 1

func _ready() -> void:
	await get_tree().process_frame
	var root_path := OS.get_environment("TCG_CONTRACT_USER_ROOT")
	if root_path.is_empty() or not OS.get_user_data_dir().begins_with(root_path + "/"):
		check("isolated user data is required", false)
		get_tree().quit(1)
		return
	_basics()
	_elements()
	_speed_and_spacing()
	_control()
	_shadow()
	for level: Dictionary in TutorialLevels.LEVELS:
		for hint: Dictionary in level["hints"]:
			check("engine assertions cover hint " + str(hint.id), exercised_hints.has(str(hint.id)))
	for section: String in ["basics", "elements", "speed", "control", "shadow"]:
		check("completed " + section, completed.has(section))
	print("TCG TUTORIAL CONTRACTS: %s (%d failures; %d/5 sections)" % ["PASS" if failures == 0 else "FAIL", failures, completed.size()])
	get_tree().quit(0 if failures == 0 else 1)

func manager(reset_fixture: bool = true) -> TCGMatchManager:
	var deck := DeckDefinition.new()
	for i: int in 20:
		deck.card_ids.append(&"il_legion_recruit")
	var mm := TCGMatchManager.new()
	mm.setup_match(deck, deck, AIPersonality.new(), [], true, 271828, true)
	mm.player_goes_first = true
	mm.start_match()
	if reset_fixture:
		mm.board_state.player_hand.clear()
		mm.active_spawn_points = 30
	return mm

func body(side: bool, hp: int = 20, shield: int = 0, attack: int = 4,
		speed: int = 1, element: int = Constants.ElementType.PHYSICAL,
		type: int = Constants.AttackType.RANGED) -> TCGCardInstance:
	var d := CardDefinition.new()
	d.id = &"tutorial_contract_body"
	d.hp = hp
	d.defense = shield
	d.attack = attack
	d.speed = speed
	d.attack_ability = CardAbility.new()
	d.attack_ability.attack_type = type as Constants.AttackType
	d.attack_ability.element = element as Constants.ElementType
	d.defense_ability = d.attack_ability.duplicate(true)
	var c := TCGCardInstance.create_from_definition(d, side)
	c.creature_state = Constants.CreatureState.AWAKE
	c.prepare_for_combat()
	return c

func authored(id: StringName, side: bool) -> TCGCardInstance:
	return TCGCardInstance.create_from_definition(CardDatabase.get_card(id), side)

func keyword_body(side: bool, keyword: StringName, slot: String = "passive_ability",
		value: int = 1, element: int = Constants.ElementType.PHYSICAL) -> TCGCardInstance:
	# Finish the fixture definition before instantiation; instances cache printed keywords.
	var definition: CardDefinition = body(side).definition
	var ability := CardAbility.new()
	ability.keyword = keyword
	ability.keyword_value = value
	ability.element = element as Constants.ElementType
	definition.set(slot, ability)
	var creature := TCGCardInstance.create_from_definition(definition, side)
	creature.creature_state = Constants.CreatureState.AWAKE
	creature.prepare_for_combat()
	return creature

func place(mm: TCGMatchManager, c: TCGCardInstance, slot: int, row: Constants.BoardRow = Constants.BoardRow.FRONT) -> void:
	mm.board_state.place_creature(c, row, slot, c.controller_is_player)

func cast(mm: TCGMatchManager, id: StringName, target: TCGCardInstance = null, aux: Variant = null) -> bool:
	mm.board_state.player_hand.clear()
	mm.board_state.player_hand.append(authored(id, true))
	return mm.apply_remote_special(0, target, aux)

func cycle(mm: TCGMatchManager) -> void:
	mm.apply_remote_end_play()
	mm.apply_remote_end_play()

func _basics() -> void:
	var mm := manager(false)
	check("t1_welcome seven opening cards, three SP and skipped first draw", mm.board_state.player_hand.size() == 7 and mm.active_spawn_points == 3 and mm.board_state.player_deck.size() == 13)
	check("t1_welcome Common elite Minion spends two SP", mm.apply_remote_spawn(0, 0) and mm.active_spawn_points == 1)
	mm.apply_remote_end_play()
	check("t1_welcome full hand sends automatic draw to graveyard", mm.board_state.opponent_hand.size() == 7 and mm.board_state.opponent_deck.size() == 12 and mm.board_state.opponent_graveyard.size() == 1)
	mm.apply_remote_end_play()
	check("t1_welcome one saved SP plus three new SP; one card drawn", mm.active_spawn_points == 4 and mm.board_state.player_hand.size() == 7 and mm.board_state.player_deck.size() == 12)
	mm.free()
	mm = manager()
	mm.board_state.player_hand.append(authored(&"il_legion_recruit", true))
	check("t1_welcome spawn pays two SP and enters front asleep", mm.apply_remote_spawn(0, 0)
		and mm.active_spawn_points == 28 and not mm.board_state.player_front_row[0].can_attack())
	var recruit: TCGCardInstance = mm.board_state.player_front_row[0]
	check("t1_face spawn-protected sleeping Minion does not screen its owner", not mm.board_state.has_face_blocker(true))
	cycle(mm)
	check("t1_attack next owner turn wakes creature", recruit.can_attack())
	var enemy := body(false)
	place(mm, enemy, 0)
	var attack_before: int = recruit.combat_turns_remaining
	check("t1_attack real attack accepts awake creature", mm.apply_remote_attack(recruit, Constants.Stance.ATTACK, enemy))
	check("t1_attack one attack spends one action", recruit.combat_turns_remaining == attack_before - 1)
	var defended := body(true, 20, 4)
	place(mm, defended, 1)
	defended.current_shield = 0
	defended.switch_stance(Constants.Stance.ATTACK)
	defended.switch_stance(Constants.Stance.DEFENSE)
	check("t1_stance without a SHD modifier leaves empty shield unchanged", defended.current_shield == 0)
	cycle(mm)
	check("t1_stance Standard DEF upkeep restores shield to its cap", defended.current_shield == 4)
	mm.board_state.player_hand.append(authored(&"il_imperial_armor", true))
	check("t1_gear armor equips through manager", mm.apply_remote_equip(mm.board_state.player_hand.size() - 1, defended))
	check("t1_gear Imperial Armor adds two SHD and no max HP", defended.get_effective_shield() == 6 and defended.max_hp == 20)
	var first_armor: TCGCardInstance = defended.equipped_armor
	for id: StringName in [&"il_imperial_sword", &"il_imperial_shield", &"il_amulet_of_the_empress", &"il_imperial_armor"]:
		mm.board_state.player_hand.append(authored(id, true))
		check("t1_gear independent slot equips " + str(id), mm.apply_remote_equip(mm.board_state.player_hand.size() - 1, defended))
	check("t1_gear same-slot replacement discards old armor only", mm.board_state.player_graveyard.has(first_armor) and defended.equipped_weapon != null and defended.equipped_shield_gear != null and defended.equipped_amulet != null and defended.equipped_armor != first_armor)
	defended.current_hp = 10
	mm.board_state.player_hand.append(authored(&"il_health_potion", true))
	check("t1_potion health potion equips beside armor", mm.apply_remote_equip(mm.board_state.player_hand.size() - 1, defended))
	check("t1_potion heals two on equip", defended.current_hp == 12 and defended.equipped_armor != null)
	cycle(mm)
	check("t1_potion heals two at next owner boundary", defended.current_hp == 14)
	cycle(mm)
	check("t1_potion expires without a third heal", defended.equipped_consumable == null and defended.current_hp == 14)
	mm.free()
	mm = manager()
	var potion_drinker := body(true, 4)
	potion_drinker.current_hp = 1
	place(mm, potion_drinker, 0)
	mm.board_state.player_hand.append(authored(&"il_health_potion", true))
	check("t1_potion first two HP restore missing health", mm.apply_remote_equip(0, potion_drinker) and potion_drinker.current_hp == 3)
	cycle(mm)
	check("t1_potion second pulse overflows without increasing maximum", potion_drinker.current_hp == 5 and potion_drinker.max_hp == 4 and potion_drinker.overheal == 1)
	mm.free()
	mm = manager()
	var icon := authored(&"il_royal_captain_tony", true)
	mm.board_state.player_hand.append(icon)
	check("t1_welcome Icons spawn in back row", mm.apply_remote_spawn(0, 0) and mm.board_state.player_back_row[0] == icon)
	mm.free()
	mm = manager()
	mm.board_state.player_hand.append(authored(&"tf_deer_herd", true))
	check("t1_welcome HASTE creature is awake on play", mm.apply_remote_spawn(0, 0) and mm.board_state.player_front_row[0].can_attack())
	mm.free()
	mm = manager()
	var finisher := body(true, 20, 0, 20)
	place(mm, finisher, 0)
	mm.board_state.opponent_hp = TutorialLevels.AI_HP
	var face: Dictionary = mm.request_resolve_single_direct_attack(finisher)
	mm._check_hp_death()
	check("t1_face twenty damage defeats twenty-HP trainer", face.damage == 20 and mm.match_state == TCGMatchManager.MatchState.VICTORY)
	mm.free()
	completed.append("basics")

func _elements() -> void:
	var mm := manager()
	for element: Constants.ElementType in [Constants.ElementType.FIRE, Constants.ElementType.FROST, Constants.ElementType.STORM]:
		var caster := body(true, 10, 0, 1, 1, element, Constants.AttackType.RANGED)
		var victim := body(false, 10)
		caster.definition.defense_ability.use_proc_standard = false
		caster.definition.defense_ability.elemental_chance = 100
		mm._resolve_attack(caster, victim)
		check("t2_intro same ranged attack type applies its own authored element=%d" % element, caster.get_active_attack_type() == Constants.AttackType.RANGED and victim.current_hp == 9 and victim.element_stacks.get(element, 0) == 1)
	var fire := body(false, 20, 2)
	var frost := body(false, 20, 0, 1, 3)
	var storm := body(false, 20, 4)
	place(mm, fire, 0)
	place(mm, frost, 1)
	place(mm, storm, 2)
	fire.apply_element_stack(Constants.ElementType.FIRE, 3)
	frost.apply_element_stack(Constants.ElementType.FROST, 2)
	storm.apply_element_stack(Constants.ElementType.STORM, 3)
	check("t2_frost two pips reduce three SPD to one before upkeep", frost.get_effective_speed() == 1)
	mm.apply_remote_end_play()
	check("t2_fire tick uses shields before HP and then decays", fire.current_hp == 19 and fire.element_stacks[Constants.ElementType.FIRE] == 2)
	check("t2_frost two-pip upkeep guarantees freeze", frost.is_frozen and not frost.can_attack())
	check("t2_storm taxes DEF recharge rate without lowering SHD cap", storm.current_shield == 4 and storm.current_hp == 20)
	fire.current_hp = 10
	check("t2_fire two remaining pips block first two total healing", fire.heal_up_to_max(3) == 1 and fire.heal_up_to_max(3) == 3)
	mm.free()

	mm = manager()
	var heal := body(true, 20, 0, 2, 1, Constants.ElementType.HEAL)
	place(mm, heal, 0)
	var living := body(false, 10)
	living.current_hp = 9
	place(mm, living, 0)
	mm._resolve_attack(heal, living)
	check("t2_heal ordinary Living heal stops at max HP", living.current_hp == 10 and living.max_hp == 10)
	var undead := body(false, 10, 2)
	undead.definition.living_type = Constants.LivingType.UNDEAD
	place(mm, undead, 1)
	mm._resolve_attack(heal, undead)
	check("t2_resist t5_undead HEAL two becomes three damage through shields", undead.current_shield == 0 and undead.current_hp == 9)
	var mech := body(false, 10)
	mech.definition.living_type = Constants.LivingType.MECH
	mech.current_hp = 4
	place(mm, mech, 2)
	mm._resolve_attack(heal, mech)
	check("t2_resist Mech ordinary HEAL has no effect", mech.current_hp == 4)
	check("t2_heal explicit overheal preserves maximum", living.add_overheal(2) == 2 and living.current_hp == 12 and living.max_hp == 10)
	living.add_overshield(2)
	living.take_damage(3)
	check("t2_heal damage spends overshield then overheal", living.current_shield == 0 and living.overshield == 0 and living.current_hp == 11 and living.overheal == 1)
	var poison := body(true, 20, 0, 4, 1, Constants.ElementType.POISON)
	place(mm, poison, 1)
	mm._resolve_attack(poison, undead)
	undead.apply_element_stack(Constants.ElementType.POISON, 2)
	check("t2_resist Undead resists direct Poison but rejects Poison stacks", undead.current_hp == 7 and not undead.element_stacks.has(Constants.ElementType.POISON))
	mm.free()
	mm = manager()
	var healer := body(true, 10, 0, 2, 3, Constants.ElementType.HEAL)
	healer.switch_stance(Constants.Stance.ATTACK)
	var wounded := body(true, 10)
	wounded.current_hp = 1
	place(mm, healer, 0)
	place(mm, wounded, 1)
	check("t2_heal first healing action spends one of three actions", mm.apply_remote_attack(healer, Constants.Stance.ATTACK, wounded) and healer.combat_turns_remaining == 2 and wounded.current_hp == 3)
	check("t2_heal healer can perform all three allowed actions", mm.apply_remote_attack(healer, Constants.Stance.ATTACK, wounded) and mm.apply_remote_attack(healer, Constants.Stance.ATTACK, wounded) and healer.combat_turns_remaining == 0 and wounded.current_hp == 7)
	mm.free()
	mm = manager()
	var cleanser := authored(&"mg_spellweaver_jess", true)
	cleanser.creature_state = Constants.CreatureState.AWAKE
	cleanser.switch_stance(Constants.Stance.DEFENSE)
	cleanser.prepare_for_combat()
	var afflicted := body(true)
	afflicted.apply_element_stack(Constants.ElementType.FIRE, 3)
	place(mm, cleanser, 0)
	place(mm, afflicted, 1)
	var allowance: int = cleanser.get_effective_speed()
	check("t2_heal Cleanse utility spends exactly one action", mm.apply_remote_attack(cleanser, Constants.Stance.DEFENSE, afflicted) and cleanser.combat_turns_remaining == allowance - 1 and afflicted.element_stacks.get(Constants.ElementType.FIRE, 0) < 3)
	mm.free()
	completed.append("elements")

func _speed_and_spacing() -> void:
	var mm := manager()
	var poisoned := body(false, 20, 4)
	place(mm, poisoned, 0)
	poisoned.apply_element_stack(Constants.ElementType.POISON, 2)
	mm.apply_remote_end_play()
	check("t3_poison tick bypasses intact shield", poisoned.current_hp == 18 and poisoned.current_shield == 4)
	mm.free()
	mm = manager()
	var burrow := authored(&"tf_scraphopper", true)
	burrow.creature_state = Constants.CreatureState.AWAKE
	place(mm, burrow, 0)
	burrow.prepare_for_combat()
	check("t3_burrow braced carrier cannot be targeted or attack", not burrow.can_be_targeted_by(false) and not burrow.can_attack())
	check("t3_burrow surfacing enables attacks and enemy targets", mm.apply_remote_stance(burrow, Constants.Stance.ATTACK) and burrow.can_attack() and burrow.can_be_targeted_by(false))
	var herd := authored(&"tf_deer_herd", true)
	place(mm, herd, 1)
	herd.prepare_for_combat()
	var hp: int = herd.current_hp
	cycle(mm)
	check("t3_herd unspent turn grants one HP without increasing maximum", herd.current_hp == hp + 1 and herd.max_hp == hp)
	herd.switch_stance(Constants.Stance.ATTACK)
	check("t3_herd health adds speed to one-action baseline rather than HP-sized damage", herd.get_effective_speed() == herd.current_hp + 1 and herd.get_effective_attack() == 1)
	var target := body(false, 30)
	place(mm, target, 0)
	herd.prepare_for_combat()
	check("t3_speed first herd swing", mm.apply_remote_attack(herd, Constants.Stance.ATTACK, target))
	check("t3_speed second herd swing in same turn", mm.apply_remote_attack(herd, Constants.Stance.ATTACK, target) and target.current_hp == 28)
	herd.switch_stance(Constants.Stance.DEFENSE)
	var after_hit: int = herd.current_hp
	cycle(mm)
	check("t3_herd any spent action prevents Multiply payout", herd.current_hp == after_hit)
	mm.free()

	mm = manager()
	var melee := body(true, 20, 0, 3, 1, Constants.ElementType.PHYSICAL, Constants.AttackType.MELEE)
	place(mm, melee, 0)
	var ward := authored(&"tf_armored_wolf", false)
	place(mm, ward, 0)
	mm._resolve_attack(melee, ward)
	check("t3_counter authored Wolf adds one Poison pip with no immediate damage", melee.current_hp == 20 and melee.element_stacks.get(Constants.ElementType.POISON, 0) == 1)
	mm.board_state.player_hand.append(authored(&"il_imperial_bow", true))
	check("t3_weapon bow equips and changes attack type", mm.apply_remote_equip(0, melee) and melee.get_active_attack_type() == Constants.AttackType.RANGED)
	var safe_hp: int = melee.current_hp
	mm._resolve_attack(melee, ward)
	check("t3_weapon ranged attack avoids new ward pips and preserves existing Poison", melee.current_hp == safe_hp and melee.element_stacks.get(Constants.ElementType.POISON, 0) == 1)
	cycle(mm)
	check("t3_counter Wolf Poison hurts at attacker owner upkeep", melee.current_hp == safe_hp - 1)
	mm.free()
	for type: Constants.AttackType in [Constants.AttackType.MELEE, Constants.AttackType.RANGED, Constants.AttackType.SPELL]:
		mm = manager()
		var attacker := body(true, 20, 0, 1, 1, Constants.ElementType.MAGIC, type)
		var guard := authored(&"il_royal_guard", false)
		place(mm, attacker, 0)
		place(mm, guard, 0)
		mm._resolve_attack(attacker, guard)
		check("t3_counter surviving Royal Guard counters melee only type=%d" % type, attacker.current_hp == (16 if type == Constants.AttackType.MELEE else 20))
		mm.free()
	mm = manager()
	mm.free()

	for gap: bool in [false, true]:
		mm = manager()
		var slider := body(true, 20, 0, 7)
		slider.grant_keyword(&"MOMENTUM")
		place(mm, slider, 0)
		var first := body(false, 3)
		var second := body(false, 3)
		place(mm, first, 0 if gap else 2)
		place(mm, second, 0, Constants.BoardRow.BACK)
		mm._resolve_attack(slider, first)
		check("t3_momentum t3_spacing gap=%s controls straight-back follow-through" % gap, not first.is_alive() and (second.current_hp == 3 if gap else not second.is_alive()))
		mm.free()
	mm = manager()
	var slider := authored(&"tf_sliding_christian", true)
	place(mm, slider, 0, Constants.BoardRow.BACK)
	cycle(mm)
	check("t3_momentum Slider defense upkeep grants two overheal", slider.current_hp == 7 and slider.max_hp == 5)
	slider.switch_stance(Constants.Stance.ATTACK)
	check("t3_momentum Slider at seven HP deals base one plus one plus floor(7/2)", slider.get_effective_attack() == 5)
	var mama := authored(&"tf_mama_trash_cat", true)
	place(mm, mama, 1)
	mama.switch_stance(Constants.Stance.ATTACK)
	var before: int = mama.get_effective_speed()
	mm._handle_creature_death(slider)
	check("t3_speed Mama gains one speed per other ally death", mama.get_effective_speed() == before + 1)
	cycle(mm)
	check("t3_speed Mama's vengeance expires after one turn", mama.get_effective_speed() == before)
	mm.free()
	completed.append("speed")

func _control() -> void:
	var mm := manager()
	var middle := body(false, 20, 0, 5, 3)
	var adjacent := body(false)
	var distant := body(false)
	place(mm, middle, 1)
	place(mm, adjacent, 0)
	place(mm, distant, 4)
	check("t4_specials Ring Toss is cast and leaves hand for graveyard", cast(mm, &"bc_special_ring_toss", middle) and mm.board_state.player_graveyard.back().definition.id == &"bc_special_ring_toss")
	check("t4_specials splash hits target and occupied neighbour, not remote square", middle.current_hp == 17 and adjacent.current_hp == 17 and distant.current_hp == 20)
	check("t4_stun one stun leaves two actions of three", middle.lost_turn_count == 1 and middle.get_effective_speed() == 2 and adjacent.lost_turn_count == 0)
	middle.apply_element_stack(Constants.ElementType.HEX, 2)
	check("t4_hex two pips subtract two DMG", middle.get_effective_attack() == 3)
	check("t4_stun Tangled Silks adds two stun", cast(mm, &"bc_special_tangled_silks", distant) and distant.lost_turn_count == 2)
	check("t4_stun Lullaby adds three stun", cast(mm, &"bc_special_lullaby", adjacent) and adjacent.lost_turn_count == 3)
	check("t2_frost t4_specials Blizzard installs future whole-side pulses", cast(mm, &"mg_special_blizzard") and middle.current_hp == 17 and adjacent.current_hp == 17 and distant.current_hp == 20 and mm.board_state.environments[false].get("id", "") == "mg_special_blizzard")
	mm._resolve_environment_upkeep(false)
	check("t2_frost first Blizzard upkeep reaches enemies across gaps", middle.current_hp == 16 and adjacent.current_hp == 16 and distant.current_hp == 19)
	check("t2_frost each Blizzard pulse applies one frost pip", middle.element_stacks.get(Constants.ElementType.FROST, 0) == 1)
	mm.board_state.finish_environment_upkeep(false)
	for unit: TCGCardInstance in [middle, adjacent, distant]: EffectElements.decay_all_stacks(unit)
	mm._resolve_environment_upkeep(false)
	check("t2_frost second Blizzard pulse preserves total damage and renews one pip", middle.current_hp == 15 and adjacent.current_hp == 15 and distant.current_hp == 18 and middle.element_stacks.get(Constants.ElementType.FROST, 0) == 1)
	mm.free()
	mm = manager()
	var singer := authored(&"bc_minstrel_austin", true)
	singer.creature_state = Constants.CreatureState.AWAKE
	singer.prepare_for_combat()
	var ally := body(true)
	place(mm, singer, 0)
	place(mm, ally, 2)
	mm.apply_remote_stance(singer, Constants.Stance.ATTACK)
	mm.board_state.refresh_all_auras()
	check("t4_aura attack-stance singer raises ally damage", ally.get_effective_attack() == 5)
	mm.apply_remote_stance(singer, Constants.Stance.DEFENSE)
	mm.board_state.refresh_all_auras()
	check("t4_aura switching singer off removes bonus", ally.get_effective_attack() == 4)
	check("t4_aura defense singer supplies one shield instead", ally.get_effective_shield() == 1)
	mm.apply_remote_stance(singer, Constants.Stance.ATTACK)
	mm._handle_creature_death(singer)
	mm.board_state.refresh_all_auras()
	check("t4_aura source removal removes bonus", ally.get_effective_attack() == 4)
	check("t4_specials War Drums buffs own side without a creature target", cast(mm, &"bc_special_war_drums") and ally.get_effective_attack() == 5 and ally.get_effective_max_hp() == 21 and ally.get_effective_shield() == 1)
	completed.append("control")
	mm.free()

func _shadow() -> void:
	var mm := manager()
	var bleeding := body(false, 10, 4)
	place(mm, bleeding, 0)
	bleeding.apply_element_stack(Constants.ElementType.SANGUINE, 2)
	check("t5_sanguine two pips lock two HP without changing max", bleeding.current_hp == 8 and bleeding.max_hp == 10 and bleeding.heal_up_to_max(9) == 0)
	mm.apply_remote_end_play()
	check("t5_sanguine decay reopens healing but does not restore HP", bleeding.current_hp == 8 and bleeding.max_hp == 10 and bleeding.get_healing_ceiling() == 9)
	mm.free()
	mm = manager()
	var target := body(false, 20, 4)
	place(mm, target, 0)
	target.apply_element_stack(Constants.ElementType.SHRED, 2)
	check("t5_shred immediately removes two shield and lowers maximum", target.current_shield == 2 and target.get_effective_shield() == 2)
	check("t5_assassinate seven true damage leaves shield untouched", cast(mm, &"sl_special_assassinate", target) and target.current_hp == 13 and target.current_shield == 2)
	check("t5_blight card casts", cast(mm, &"sl_special_blight_spores"))
	check("t5_blight instant damage uses shield and adds poison", target.current_hp == 13 and target.current_shield == 1 and target.element_stacks.get(Constants.ElementType.POISON, 0) == 1)
	mm.spawn_point_banks[false] = 4
	mm.apply_remote_end_play()
	check("t5_blight next refresh adds two to existing four-SP bank", mm.active_spawn_points == 6)
	mm.free()
	mm = manager()
	var victim := body(false)
	place(mm, victim, 0)
	var sword := authored(&"il_imperial_sword", false)
	victim.equip_gear(sword)
	check("t5_loot Steal takes equipped piece and stuns", cast(mm, &"sl_special_steal", victim) and victim.equipped_weapon == null and mm.board_state.player_hand.has(sword) and victim.lost_turn_count == 1)
	var common := authored(&"il_legion_recruit", false)
	var odd := authored(&"il_royal_guard", false)
	mm.board_state.opponent_graveyard.append(common)
	mm.board_state.opponent_graveyard.append(odd)
	check("t5_necromancy accepts eligible Common choice", cast(mm, &"sl_special_necromancy", null, [common, odd]))
	check("t5_necromancy raises Common on caster side as Undead, leaves Odd", mm.board_state.player_front_row[0] == common and common.is_undead() and common.controller_is_player and mm.board_state.opponent_graveyard.has(odd))
	var local_common := authored(&"il_legion_recruit", true)
	mm.board_state.player_graveyard.append(local_common)
	mm.board_state.player_hand.clear()
	mm.board_state.player_hand.append(authored(&"sl_special_necromancy", true))
	check("t5_necromancy local request accepts an Array from own graveyard", mm.request_play_special(0, null, [local_common]) and mm.board_state.player_front_row[1] == local_common and local_common.is_undead())
	mm.free()
	mm = manager()
	var direct := body(true)
	direct.grant_keyword(&"DIRECT")
	place(mm, direct, 0)
	var front := body(false)
	var back := body(false)
	place(mm, front, 0)
	place(mm, back, 0, Constants.BoardRow.BACK)
	check("t5_direct reaches back creature behind front but cannot attack face", mm.board_state.get_valid_targets(direct, true).has(back) and mm.board_state.has_face_blocker(false))
	check("t5_direct manager accepts back target", mm.apply_remote_attack(direct, Constants.Stance.ATTACK, back) and back.current_hp == 16)
	mm.free()
	_shadow_keywords()
	completed.append("shadow")

func _shadow_keywords() -> void:
	var mm := manager()
	var skeleton := authored(&"sl_skeleton_warrior", false)
	var physical := body(true, 20, 0, 2)
	place(mm, skeleton, 0)
	place(mm, physical, 0)
	mm._resolve_attack(physical, skeleton)
	check("t5_undead Skeleton's authored defensive Bone Shield halves physical damage", skeleton.current_hp == 2 and skeleton.current_shield == 1)
	skeleton.apply_element_stack(Constants.ElementType.POISON, 2)
	skeleton.apply_element_stack(Constants.ElementType.SANGUINE, 2)
	check("t5_undead authored Undead rejects Poison and Sanguine pips", skeleton.element_stacks.is_empty())
	mm.free()
	mm = manager()
	var drain := keyword_body(true, &"LIFESTEAL", "passive_ability", 2)
	drain.current_hp = 19
	var shielded := body(false, 20, 8)
	place(mm, drain, 0)
	place(mm, shielded, 0)
	mm._resolve_attack(drain, shielded)
	check("t5_sanguine lifesteal triggers on shield damage and surplus becomes overheal", shielded.current_hp == 20 and shielded.current_shield == 4 and drain.current_hp == 21 and drain.max_hp == 20)
	mm.free()

	for keyword: StringName in [&"PICKPOCKET", &"DISABLE_GEAR", &"LOOT"]:
		mm = manager()
		var thief := keyword_body(true, keyword, "passive_ability", 1 if keyword == &"DISABLE_GEAR" else 100)
		var victim := body(false, 1 if keyword == &"LOOT" else 20)
		var gear := authored(&"il_imperial_sword", false)
		victim.equip_gear(gear)
		place(mm, thief, 0)
		place(mm, victim, 0)
		mm._resolve_attack(thief, victim)
		check("t5_loot %s resolves through real attack" % keyword, victim.equipped_weapon == null and (mm.board_state.opponent_graveyard.has(gear) if keyword == &"DISABLE_GEAR" else mm.board_state.player_hand.has(gear)))
		mm.free()

	mm = manager()
	var recycler := authored(&"sl_pirate_corsair", true)
	recycler.creature_state = Constants.CreatureState.AWAKE
	recycler.prepare_for_combat()
	place(mm, recycler, 0)
	var salvage := authored(&"il_imperial_sword", false)
	mm.board_state.opponent_graveyard.append(salvage)
	mm._waiting_for_player_combat = true
	check("t5_loot Recycle retrieves chosen graveyard gear and spends action", mm.request_recycle_gear(recycler, Constants.Stance.DEFENSE, false, salvage) and mm.board_state.player_hand.has(salvage) and not mm.board_state.opponent_graveyard.has(salvage) and recycler.combat_turns_remaining == 0)
	mm.free()

	mm = manager()
	var attacker := body(true, 20, 0, 4, 1, Constants.ElementType.POISON)
	var dodger := authored(&"sl_assassin_elite_zia", false)
	dodger.creature_state = Constants.CreatureState.AWAKE
	place(mm, attacker, 0)
	place(mm, dodger, 0)
	# Choose a deterministic first-roll dodge; no gameplay result is computed by the fixture.
	var probe := RandomNumberGenerator.new()
	for seed_value: int in 100:
		probe.seed = seed_value
		if probe.randf() < 0.3:
			mm.board_state.match_rng.seed = seed_value
			break
	check("t5_dodge accepted attack spends action but adds no damage or pips", mm.apply_remote_attack(attacker, Constants.Stance.ATTACK, dodger) and attacker.combat_turns_remaining == 0 and dodger.current_hp == 7 and dodger.element_stacks.is_empty())
	mm.free()
