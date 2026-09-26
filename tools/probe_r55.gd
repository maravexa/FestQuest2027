## probe_r55.gd — functional verification of the round-55 mechanics (2026-08-30).
##
## The balance sweep cannot see most of these (few copies, or edge behavior the AI never reaches),
## so per the audit's round-7 rule each is exercised DIRECTLY on a built match: the SP-bonus
## economy (Conscription / War Drums), Necromancy's Common-Minion front-rank fill, Steal's stun
## plus single-Gear theft, Soul Reaper's fixed heal, Minor Vampire's TURN_UNDEAD bite,
## Fog of War's shield buff, Grave Robbing's gear
## steal (both piles, exact picks, multi-fill, and the full-hand self-slot discount), Blood Ritual's SP payout, Regrowth's chosen
## raise, Health Potion overheal, the Stamina Potion mid-combat recommit, Multiply's unspent-turn
## banking, and a few authored data values.
##
## Three assertions were corrected on 2026-09-01 after they had drifted away from the shipped cards:
## Blood Ritual banks SP rather than dealing damage, Blizzard is authored at 2 frost pips, and the
## Novice Ward is a 50% MAGIC element resist rather than a 25% RESIST_SPELL. A probe that asserts a
## retired tuning fails forever and trains people to ignore it, so it tracks the data.
##
##   godot --headless --script tools/probe_r55.gd
##
## Exits non-zero on any failure. Follows the tools/tcg_sim compile rules: autoloads are fetched
## from the tree, engine classes loaded at run time, work done from _process() on frame 2.
extends SceneTree

const MATCH_MANAGER_PATH: String = "res://icons_tcg/scripts/tcg_match_manager.gd"
const RESOLVER_PATH: String = "res://icons_tcg/scripts/effects/special_resolver.gd"
const UPKEEP_PATH: String = "res://icons_tcg/scripts/match/tcg_upkeep_resolver.gd"
const INSTANCE_PATH: String = "res://icons_tcg/scripts/tcg_card_instance.gd"
const PLAY_SCORER_PATH: String = "res://icons_tcg/scripts/ai/ai_play_scorer.gd"
const CoreEnums := preload("res://autoloads/constants/core_enums.gd")
const TCGConst := preload("res://autoloads/constants/tcg_constants.gd")

var _frames: int = 0
var _fails: int = 0
var _card_db: Node = null
var _mm_script: GDScript = null
var _resolver: GDScript = null
var _upkeep: GDScript = null
var _inst_script: GDScript = null
var _play_scorer: GDScript = null


func _ck(label: String, ok: bool, detail: String = "") -> void:
	if ok:
		print("  PASS %s" % label)
	else:
		_fails += 1
		print("  FAIL %s%s" % [label, ("  [" + detail + "]") if detail != "" else ""])


func _process(_delta: float) -> bool:
	_frames += 1
	if _frames < 2:
		return false
	_run()
	return true


## A fresh match (both exotic decks) with the AI never driven — every probe hand-builds its state.
func _fresh_match() -> Node:
	var deck: Resource = load("res://shared/data/decks/exotic/mages_guild_elemental_storm.tres")
	var opp_deck: Resource = load("res://shared/data/decks/exotic/shadow_legion_dark_shadows.tres")
	var p: Resource = load("res://shared/types/ai_personality.gd").new()
	p.mode = 0
	p.difficulty_tier = 2
	var mm: Node = _mm_script.new()
	mm.ai_action_delay = 0.0
	mm.turn_time_limit = 0.0
	mm.setup_match(deck, opp_deck, p, [CoreEnums.Season.S25], false, 777, false)
	return mm


func _mk(id: StringName, is_player: bool) -> Variant:
	var def: Resource = _card_db.get_card(id)
	assert(def != null, "unknown card id %s" % id)
	return _inst_script.create_from_definition(def, is_player)


## Places a creature on the first empty slot of its class row and wakes it.
func _place(mm: Node, inst: Variant, is_player: bool) -> Variant:
	var row: int = TCGConst.BoardRow.BACK if inst.definition.card_class == TCGConst.CardClass.ICON \
		else TCGConst.BoardRow.FRONT
	var slot: int = mm.board_state.get_first_empty_slot(is_player, row)
	mm.board_state.place_creature(inst, row, slot, is_player)
	inst.creature_state = TCGConst.CreatureState.AWAKE
	inst.turns_until_active = 0
	return inst


func _run() -> void:
	_card_db = root.get_node_or_null("CardDatabase")
	if _card_db == null:
		printerr("probe_r55: CardDatabase autoload not found")
		quit(1)
		return
	_mm_script = load(MATCH_MANAGER_PATH)
	_resolver = load(RESOLVER_PATH)
	_upkeep = load(UPKEEP_PATH)
	_inst_script = load(INSTANCE_PATH)
	_play_scorer = load(PLAY_SCORER_PATH)

	print("--- probe_r55 ---")
	_probe_sp_bonus()
	_probe_necromancy_union()
	_probe_steal_and_soul_reaper()
	_probe_turn_undead_and_fog()
	_probe_grave_robbing()
	_probe_ai_gear_economy()
	_probe_blood_ritual_sp()
	_probe_regrowth_chosen()
	_probe_health_potion_overheal()
	_probe_stamina_recommit()
	_probe_multiply_banking()
	_probe_gourmet_special_tune()
	_probe_data_values()
	print("--- probe_r55 %s (%d failures) ---" % ["PASSED" if _fails == 0 else "FAILED", _fails])
	quit(0 if _fails == 0 else 1)


func _probe_sp_bonus() -> void:
	var mm: Node = _fresh_match()
	mm.is_player_turn = true
	mm.active_spawn_points = 4
	var conscription: Variant = _mk(&"il_special_conscription", true)
	var hand: Array = [conscription]
	var hand_typed: Array = mm.board_state.get_hand(true)
	hand_typed.clear()
	hand_typed.append(conscription)
	var res: Dictionary = mm._resolve_special_play(conscription, null, true, false, hand_typed, 0)
	_ck("conscription result carries sp bonus keys",
		int(res.get("ally_sp_bonus", 0)) == 1 and int(res.get("ally_sp_bonus_turns", 0)) == 3)
	# +1 granted, 1 spent on the cast: the current turn is free, then two +1 ticks remain.
	_ck("conscription is free this turn (4 -> 4)", mm.active_spawn_points == 4,
		"got %d" % mm.active_spawn_points)
	_ck("conscription queues two future +1 ticks",
		mm.sp_bonus_effects[true].size() == 1 \
		and int(mm.sp_bonus_effects[true][0].turns_remaining) == 2,
		str(mm.sp_bonus_effects[true]))
	# War Drums still queues its own +1 for the next refresh.
	var drums: Variant = _mk(&"bc_special_war_drums", true)
	hand_typed.append(drums)
	mm._resolve_special_play(drums, null, true, false, hand_typed, hand_typed.find(drums))
	_ck("war drums adds a second attributed effect", mm.sp_bonus_effects[true].size() == 2,
		str(mm.sp_bonus_effects[true]))
	# The next player refresh collects the queued bonus on top of the standard pool.
	mm.current_turn = 2  # past the opening-hand special case
	mm.is_player_turn = true
	mm._execute_draw_phase()
	var expected: int = TCGConst.SPAWN_POINTS_PER_TURN + 2
	_ck("next refresh stacks Conscription and War Drums", mm.active_spawn_points == expected,
		"got %d want %d" % [mm.active_spawn_points, expected])
	_ck("one Conscription tick remains", mm.sp_bonus_effects[true].size() == 1 \
		and int(mm.sp_bonus_effects[true][0].turns_remaining) == 1)
	mm.free()


func _probe_ai_gear_economy() -> void:
	var mm: Node = _fresh_match()
	var bonehunter: Variant = _place(mm, _mk(&"sl_bonehunter_squatch", false), false)
	var old_weapon: Variant = _mk(&"tf_broken_sword", false)
	bonehunter.equip_gear(old_weapon)
	var replacement: Variant = _mk(&"sl_pirate_cutlass", false)
	var rob: Variant = _mk(&"sl_special_grave_robbing", false)
	var grave_gear: Variant = _mk(&"tf_rusted_knives", true)
	mm.board_state.get_graveyard(true).append(grave_gear)
	var hand: Array = mm.board_state.get_hand(false)
	hand.clear()
	hand.append(rob)
	hand.append(replacement)
	var actions: Array = _play_scorer.score_play_actions(
		mm.board_state, hand, 4, 0, TCGConst.AIPersonalityMode.DEFENSIVE, 4, false)
	var replacement_found: bool = false
	for action: Dictionary in actions:
		if action.get("card") == replacement and action.get("target") == bonehunter \
				and action.get("replaces") == old_weapon:
			replacement_found = true
	_ck("AI considers replacing equipped gear on a shield-stacking anchor", replacement_found)
	_ck("AI schedules Grave Robbing after its other selected plays",
		not actions.is_empty() and actions[-1].get("card") == rob)
	mm.free()


func _probe_necromancy_union() -> void:
	var mm: Node = _fresh_match()
	# Leave exactly two front slots open and put one Common Minion in each graveyard. An Icon is
	# deliberately ineligible even though its printed value exceeds both minions.
	for i: int in 7:
		_place(mm, _mk(&"sl_pirate_grunt", true), true)
	var own_common: Variant = _mk(&"mg_novice_flame_mage", true)
	var enemy_common: Variant = _mk(&"sl_minor_vampire", false)
	var ineligible_icon: Variant = _mk(&"mg_arch_mage_mara", true)
	mm.board_state.get_graveyard(true).append(own_common)
	mm.board_state.get_graveyard(true).append(ineligible_icon)
	mm.board_state.get_graveyard(false).append(enemy_common)
	var necro: Variant = _mk(&"sl_special_necromancy", true)
	var res: Dictionary = _resolver.resolve_special(necro, null, mm.board_state, true)
	_ck("necromancy resolves as resurrect", String(res.get("special_effect", "")) == "resurrect",
		String(res.get("special_effect", "")))
	_ck("necromancy fills every open front-rank slot with Common Minions",
		res.get("targets_hit", []).size() == 2
		and mm.board_state.get_first_empty_slot(true, TCGConst.BoardRow.FRONT) < 0)
	_ck("necromancy draws Common Minions from both graveyards",
		not mm.board_state.get_graveyard(true).has(own_common)
		and not mm.board_state.get_graveyard(false).has(enemy_common))
	_ck("necromancy leaves non-Common/non-Minion cards in the graveyard",
		mm.board_state.get_graveyard(true).has(ineligible_icon))
	_ck("every necromancy body is UNDEAD on the caster's side",
		own_common.controller_is_player and enemy_common.controller_is_player
		and int(own_common.current_living_type) == int(CoreEnums.LivingType.UNDEAD)
		and int(enemy_common.current_living_type) == int(CoreEnums.LivingType.UNDEAD))
	mm.free()

	# The player-facing picker passes an exact ordered Array. With one slot and one pick, the chosen
	# enemy-pile body must rise while the other eligible Common Minion remains untouched.
	mm = _fresh_match()
	for i: int in 8:
		_place(mm, _mk(&"sl_pirate_grunt", true), true)
	own_common = _mk(&"mg_novice_flame_mage", true)
	enemy_common = _mk(&"sl_minor_vampire", false)
	mm.board_state.get_graveyard(true).append(own_common)
	mm.board_state.get_graveyard(false).append(enemy_common)
	necro = _mk(&"sl_special_necromancy", true)
	res = _resolver.resolve_special(necro, null, mm.board_state, true, [enemy_common])
	_ck("necromancy exact picker raises the requested instance only",
		res.get("targets_hit", []).size() == 1
		and not mm.board_state.get_graveyard(false).has(enemy_common)
		and mm.board_state.get_graveyard(true).has(own_common))
	mm.free()


func _probe_steal_and_soul_reaper() -> void:
	var mm: Node = _fresh_match()
	var victim: Variant = _place(mm, _mk(&"il_royal_guard", false), false)
	victim.equip_gear(_mk(&"il_imperial_sword", false))
	victim.equip_gear(_mk(&"il_imperial_shield", false))
	var steal: Variant = _mk(&"sl_special_steal", true)
	var result: Dictionary = _resolver.resolve_special(steal, victim, mm.board_state, true)
	var remaining_gear: int = int(victim.equipped_weapon != null) \
		+ int(victim.equipped_shield_gear != null) + int(victim.equipped_armor != null) \
		+ int(victim.equipped_amulet != null)
	_ck("Steal stuns its target for exactly one turn",
		victim.is_stunned and victim.lost_turn_count == 1)
	_ck("Steal takes exactly one equipped Gear",
		result.get("stolen_gear_names", []).size() == 1 and remaining_gear == 1)
	mm.free()

	# Shadow Assassin traded Soul Reaper for a passive Poison Blades trigger.
	mm = _fresh_match()
	var assassin: Variant = _place(mm, _mk(&"sl_shadow_assassin", true), true)
	var target: Variant = _place(mm, _mk(&"il_sellsword", false), false)
	target.current_shield = 0
	mm._resolve_attack(assassin, target)
	var assassin_passive: Resource = _card_db.get_card(&"sl_shadow_assassin").passive_ability
	_ck("Shadow Assassin authors passive POISON_BLADES",
		assassin_passive != null and assassin_passive.keyword == &"POISON_BLADES")
	_ck("Shadow Assassin's landed attack adds exactly 1 poison",
		int(target.element_stacks.get(CoreEnums.ElementType.POISON, 0)) == 1)
	mm.free()


func _probe_turn_undead_and_fog() -> void:
	var mm: Node = _fresh_match()
	var vampire: Variant = _place(mm, _mk(&"sl_minor_vampire", true), true)
	var living_target: Variant = _place(mm, _mk(&"il_vampire_hunter", false), false)
	vampire.stance = TCGConst.Stance.ATTACK
	mm._resolve_attack(vampire, living_target)
	_ck("Minor Vampire's landed ATK converts a living target to UNDEAD",
		living_target.is_alive()
		and living_target._living_type_overridden
		and int(living_target.get_effective_living_type()) == int(CoreEnums.LivingType.UNDEAD))
	mm.free()

	mm = _fresh_match()
	var ally: Variant = _place(mm, _mk(&"sl_pirate_grunt", true), true)
	var defense_before: int = ally.get_effective_shield()
	var fog: Variant = _mk(&"sl_special_fog_of_war", true)
	_resolver.resolve_special(fog, null, mm.board_state, true)
	_ck("Fog of War no longer modifies SHD",
		ally.get_effective_shield() == defense_before,
		"got %+d" % (ally.get_effective_shield() - defense_before))
	var fog_preview: Dictionary = _resolver.SPECIAL_PREVIEW.get(&"sl_special_fog_of_war", {})
	var preview_dodge: int = 0
	for buff: Dictionary in fog_preview.get("buffs", []):
		if String(buff.get("stat", "")) == "dodge":
			preview_dodge = int(buff.get("amount", 0))
	_ck("Fog of War preview reports +50% DODGE for 2 turns",
		preview_dodge == 50 and int(fog_preview.get("turns", 0)) == 2)
	mm.free()

func _probe_grave_robbing() -> void:
	var mm: Node = _fresh_match()
	var enemy_gear: Variant = _mk(&"sl_pirate_cutlass", false)
	var own_gear: Variant = _mk(&"tf_broken_sword", true)
	var unchosen: Variant = _mk(&"tf_rusted_knives", false)
	mm.board_state.get_graveyard(false).append(enemy_gear)
	mm.board_state.get_graveyard(false).append(unchosen)
	mm.board_state.get_graveyard(true).append(own_gear)
	var grave_view: Dictionary = mm.board_state.build_side_view(
		false, false, func(_card: Variant) -> int: return 919)
	_ck("LAN snapshots give graveyard cards selectable instance ids",
		int(grave_view.get("graveyard", [])[0].get("inst", 0)) == 919)
	var rob: Variant = _mk(&"sl_special_grave_robbing", true)
	var hand: Array = mm.board_state.get_hand(true)
	hand.clear()
	hand.append(_mk(&"mg_novice_flame_mage", true))
	hand.append(rob)
	var chosen_res: Dictionary = _resolver.resolve_special(
		rob, null, mm.board_state, true, [own_gear, enemy_gear])
	_ck("grave robbing accepts exact picks from both graveyards",
		hand.has(own_gear) and hand.has(enemy_gear))
	_ck("grave robbing leaves unchosen gear in its graveyard",
		mm.board_state.get_graveyard(false).has(unchosen))
	_ck("grave robbing reports every stolen piece",
		chosen_res.get("stolen_gear_names", []).size() == 2)
	_ck("stolen enemy gear is re-homed",
		enemy_gear.owner_is_player and enemy_gear.controller_is_player)
	mm.free()

	# Full hand INCLUDING the robbing card: its own slot must be discounted, so automatic AI
	# resolution still takes exactly one best card into the slot the cast is about to vacate.
	mm = _fresh_match()
	var gear: Variant = _mk(&"sl_pirate_cutlass", false)
	mm.board_state.get_graveyard(false).append(gear)
	rob = _mk(&"sl_special_grave_robbing", true)
	hand = mm.board_state.get_hand(true)
	hand.clear()
	for i: int in range(TCGConst.MAX_HAND_SIZE - 1):
		hand.append(_mk(&"mg_novice_flame_mage", true))
	hand.append(rob)
	var res: Dictionary = _resolver.resolve_special(rob, null, mm.board_state, true)
	_ck("automatic grave robbing fills the cast card's hand slot",
		String(res.get("special_effect", "")) == "grave_rob_gear", String(res.get("special_effect", "")))
	_ck("stolen gear landed in the caster's hand, re-homed",
		hand.has(gear) and gear.owner_is_player and gear.controller_is_player)
	_ck("enemy graveyard no longer holds it", not mm.board_state.get_graveyard(false).has(gear))
	_ck("steal is reported for the stats ledger",
		res.get("stolen_gear_names", []) == [gear.definition.card_name])
	mm.free()

	# With two post-cast slots and three available pieces, automatic resolution fills exactly those
	# slots and leaves one card behind rather than stopping after the old single-card behavior.
	mm = _fresh_match()
	rob = _mk(&"sl_special_grave_robbing", true)
	hand = mm.board_state.get_hand(true)
	hand.clear()
	for i: int in range(TCGConst.MAX_HAND_SIZE - 2):
		hand.append(_mk(&"mg_novice_flame_mage", true))
	hand.append(rob)
	for gear_id: StringName in [&"sl_pirate_cutlass", &"tf_broken_sword", &"tf_rusted_knives"]:
		mm.board_state.get_graveyard(false).append(_mk(gear_id, false))
	res = _resolver.resolve_special(rob, null, mm.board_state, true)
	_ck("automatic grave robbing keeps stealing until hand capacity",
		res.get("stolen_gear_names", []).size() == 2 \
			and hand.size() - (1 if hand.has(rob) else 0) == TCGConst.MAX_HAND_SIZE,
		"stole %d, hand %d" % [res.get("stolen_gear_names", []).size(), hand.size()])
	_ck("grave robbing does not overfill the hand",
		mm.board_state.get_graveyard(false).size() == 1)
	mm.free()


## Blood Ritual pays SP, not damage. It used to sacrifice an ally and deal that ally's HP as TRUE DMG
## to a chosen enemy, so this probe asserted the aux enemy pick. The card now banks the sacrificed
## HP as SP for the current turn and takes no enemy target at all, so the enemy board must be left
## untouched — that is the half most worth guarding, since a stray damage path would be invisible in
## aggregate sweep stats.
func _probe_blood_ritual_sp() -> void:
	var mm: Node = _fresh_match()
	var sacrifice: Variant = _place(mm, _mk(&"sl_minor_vampire", true), true)
	var big: Variant = _place(mm, _mk(&"mg_arch_mage_mara", false), false)
	var small: Variant = _place(mm, _mk(&"mg_novice_flame_mage", false), false)
	var big_hp: int = big.current_hp
	var small_hp: int = small.current_hp
	var sacrifice_hp: int = sacrifice.current_hp
	var ritual: Variant = _mk(&"sl_special_blood_ritual", true)
	var res: Dictionary = _resolver.resolve_special(ritual, sacrifice, mm.board_state, true, null)
	_ck("blood ritual killed the sacrifice", sacrifice.current_hp == 0)
	_ck("ritual banks the sacrifice's HP as SP",
		int(res.get("ally_sp_bonus", 0)) == sacrifice_hp,
		"sp %d for a %d HP body" % [int(res.get("ally_sp_bonus", 0)), sacrifice_hp])
	_ck("the SP lands this turn", int(res.get("ally_sp_bonus_turns", 0)) == 1)
	_ck("no enemy is touched",
		small.current_hp == small_hp and big.current_hp == big_hp,
		"small %d/%d big %d/%d" % [small.current_hp, small_hp, big.current_hp, big_hp])
	mm.free()


func _probe_regrowth_chosen() -> void:
	var mm: Node = _fresh_match()
	var strong: Variant = _mk(&"tf_mama_trash_cat", true)
	var weak: Variant = _mk(&"tf_deer_herd", true)
	mm.board_state.get_graveyard(true).append(strong)
	mm.board_state.get_graveyard(true).append(weak)
	var regrowth: Variant = _mk(&"tf_special_regrowth", true)
	var res: Dictionary = _resolver.resolve_special(regrowth, null, mm.board_state, true, weak)
	var raised: Variant = null
	for hit: Dictionary in res.get("targets_hit", []):
		raised = hit.get("creature")
	_ck("regrowth raised the CHOSEN creature (not the value pick)", raised == weak)
	_ck("regrowth raise is alive, not undead",
		raised != null and int(raised.current_living_type) != int(CoreEnums.LivingType.UNDEAD))
	mm.free()


func _probe_health_potion_overheal() -> void:
	var mm: Node = _fresh_match()
	var full: Variant = _place(mm, _mk(&"il_royal_guard", true), true)
	full.current_hp = full.max_hp
	var potion: Variant = _mk(&"il_health_potion", true)
	full.equip_gear(potion)
	var res: Dictionary = full.apply_consumable_upkeep()
	_ck("health potion on a full body overheals its tick",
		int(res.get("overheal", 0)) == 2 and full.overheal >= 2,
		"overheal key %d, buffer %d" % [int(res.get("overheal", 0)), full.overheal])
	var hurt: Variant = _place(mm, _mk(&"il_royal_guard", true), true)
	hurt.current_hp = maxi(hurt.max_hp - 1, 1)
	var potion2: Variant = _mk(&"il_health_potion", true)
	hurt.equip_gear(potion2)
	var res2: Dictionary = hurt.apply_consumable_upkeep()
	_ck("partly-hurt body heals first, surplus overheals",
		int(res2.get("healed", 0)) == 1 and int(res2.get("overheal", 0)) == 1,
		"healed %d over %d" % [int(res2.get("healed", 0)), int(res2.get("overheal", 0))])
	mm.free()


func _probe_stamina_recommit() -> void:
	var mm: Node = _fresh_match()
	mm.is_player_turn = true
	mm.active_spawn_points = 4
	var attacker: Variant = _place(mm, _mk(&"il_royal_guard", true), true)
	attacker.prepare_for_combat()
	attacker.commit_combat_turns()
	attacker.combat_turns_remaining = 0  # fully spent
	var potion: Variant = _mk(&"tf_stamina_potion", true)
	var hand: Array = mm.board_state.get_hand(true)
	hand.clear()
	hand.append(potion)
	var ok: bool = mm._do_equip(potion, hand, 0, attacker)
	_ck("stamina potion equips", ok)
	_ck("spent attacker regains exactly the granted swing",
		attacker.combat_turns_remaining == 1, "remaining %d" % attacker.combat_turns_remaining)
	mm.free()


func _probe_multiply_banking() -> void:
	var mm: Node = _fresh_match()
	mm.is_player_turn = true
	var deer: Variant = _place(mm, _mk(&"tf_deer_herd", true), true)
	deer.stance = TCGConst.Stance.DEFENSE
	deer.current_hp = deer.max_hp
	deer.prepare_for_combat()  # derives combat turns from effective speed
	_upkeep.bank_multiply_turns(mm.board_state, true)
	_ck("multiply banks exactly 1 after a wholly unspent turn",
		deer.multiply_banked == 1, "banked %d" % deer.multiply_banked)
	var before_over: int = deer.overheal
	var events: Array = []
	_upkeep.run_healing_keywords(mm.board_state, true, mm.stats, events)
	_ck("next upkeep pays exactly +1 growth",
		deer.overheal - before_over == 1 and deer.multiply_banked == 0,
		"grew %d want 1" % [deer.overheal - before_over])
	# Any attack forfeits the entire payout, even when the fast Beast has turns remaining.
	deer.prepare_for_combat()
	deer.commit_combat_turns()
	deer.combat_turns_remaining -= 1
	_upkeep.bank_multiply_turns(mm.board_state, true)
	_ck("an attacking beast banks 0 despite remaining speed", deer.multiply_banked == 0)
	before_over = deer.overheal
	_upkeep.run_healing_keywords(mm.board_state, true, mm.stats, events)
	_ck("an attacking beast receives no HP bonus", deer.overheal == before_over)
	mm.free()


func _probe_gourmet_special_tune() -> void:
	print("\n-- Gourmet special tune --")
	var mm: Node = _fresh_match()

	# Royal Feast is a true heal-to-full and must preserve any existing overheal ceiling.
	var royal_target: Variant = _place(mm, _mk(&"il_royal_guard", true), true)
	royal_target.current_hp = 1
	_resolver.resolve_special(_mk(&"gg_special_royal_feast", true), null, mm.board_state, true)
	_ck("Royal Feast heals allies to full", royal_target.current_hp == royal_target.max_hp)

	# Iron Chef's temporary body buff is +2 HP / +1 SHD, not its former attack buff.
	var hp_before: int = royal_target.max_hp
	var shield_before: int = royal_target.current_shield
	_resolver.resolve_special(_mk(&"gg_special_iron_chef", true), null, mm.board_state, true)
	_ck("Iron Chef grants +2 HP", royal_target.max_hp == hp_before + 2)
	_ck("Iron Chef grants +1 SHD", royal_target.current_shield == shield_before + 1)

	_resolver.resolve_special(_mk(&"gg_special_liquid_courage", true), null, mm.board_state, true)
	_ck("Liquid Courage grants 50% all-damage resist for 2 turns",
		is_equal_approx(royal_target.get_damage_resist_pct(), 0.5)
		and royal_target.board_aura_effects.size() == 2
		and royal_target.board_aura_effects[-1].ticks_remaining == 4)
	mm.free()

	# Kitchen Fire is the ODD two-damage sweep with two guaranteed burn pips.
	mm = _fresh_match()
	var kitchen_target: Variant = _place(mm, _mk(&"il_royal_guard", false), false)
	var kitchen_total: int = kitchen_target.current_hp + kitchen_target.current_shield
	_resolver.resolve_special(_mk(&"gg_special_kitchen_fire", true), null, mm.board_state, true)
	_ck("Kitchen Fire deals 2 FIRE to every enemy",
		kitchen_total - kitchen_target.current_hp - kitchen_target.current_shield == 2)
	_ck("Kitchen Fire applies +2 burn", int(kitchen_target.element_stacks.get(CoreEnums.ElementType.FIRE, 0)) == 2)
	_ck("Kitchen Fire is ODD", int(_card_db.get_card(&"gg_special_kitchen_fire").rarity) == 1)
	mm.free()

	# Feast pulses HEAL across both sides: Living heal, Undead take 150%, enemies lose 3 turns.
	mm = _fresh_match()
	var feast_ally: Variant = _place(mm, _mk(&"il_royal_guard", true), true)
	var feast_enemy: Variant = _place(mm, _mk(&"il_royal_guard", false), false)
	var feast_undead: Variant = _place(mm, _mk(&"sl_bonehunter_squatch", false), false)
	feast_undead._living_type_overridden = true
	feast_undead.current_living_type = CoreEnums.LivingType.UNDEAD
	feast_ally.current_hp = maxi(1, feast_ally.max_hp - 4)
	feast_enemy.current_hp = maxi(1, feast_enemy.max_hp - 4)
	var ally_before: int = feast_ally.current_hp
	var enemy_before: int = feast_enemy.current_hp
	var undead_before: int = feast_undead.current_hp
	var feast_preview: Array[Dictionary] = _resolver.get_special_preview(
		_card_db.get_card(&"gg_special_feast_of_champions"), null, mm.board_state, true)
	var feast_preview_by_body: Dictionary = {}
	for preview_hit: Dictionary in feast_preview:
		feast_preview_by_body[preview_hit.get("creature")] = preview_hit
	_ck("Feast preview shows enemy Living heal and Undead HEAL damage",
		bool(feast_preview_by_body.get(feast_enemy, {}).get("is_heal", false))
		and int(feast_preview_by_body.get(feast_enemy, {}).get("amount", 0)) == 3
		and not bool(feast_preview_by_body.get(feast_undead, {}).get("is_heal", true))
		and int(feast_preview_by_body.get(feast_undead, {}).get("amount", 0)) == 5)
	_resolver.resolve_special(_mk(&"gg_special_feast_of_champions", true), null, mm.board_state, true)
	_ck("Feast immediately heals Living creatures on both sides",
		feast_ally.current_hp - ally_before == 3 and feast_enemy.current_hp - enemy_before == 3)
	_ck("Feast HEAL deals 150% to Undead", undead_before - feast_undead.current_hp == 5)
	_ck("Feast stuns all enemies for 3 turns",
		feast_enemy.lost_turn_count == 3 and feast_undead.lost_turn_count == 3)
	_ck("Feast stores its two later owner-upkeep pulses",
		feast_ally.feast_heal_turns == 2 and feast_enemy.feast_heal_turns == 2)
	feast_ally.current_hp = maxi(1, feast_ally.max_hp - 6)
	feast_ally.tick_feast_heal()
	feast_ally.tick_feast_heal()
	_ck("Feast resolves exactly two later +3 pulses",
		feast_ally.current_hp == feast_ally.max_hp and feast_ally.feast_heal_turns == 0)
	mm.free()

	# The three five-cell attacks share their damage footprint. Elemental cards keep 100% core /
	# 50% outer pips; Siege Volley is the stronger physical, pip-free member.
	for spec: Dictionary in [
		{"id": &"mg_special_ball_lightning", "falloff": [1, 3, 5, 3, 1], "element": CoreEnums.ElementType.STORM, "pips": true},
		{"id": &"gg_special_spice_bomb", "falloff": [1, 3, 5, 3, 1], "element": CoreEnums.ElementType.FIRE, "pips": true},
		{"id": &"il_special_siege_volley", "falloff": [2, 4, 6, 4, 2], "element": CoreEnums.ElementType.PHYSICAL, "pips": false},
	]:
		mm = _fresh_match()
		var row: Array = mm.board_state.get_front_row(false)
		var totals: Array[int] = []
		for idx: int in 5:
			var body: Variant = _mk(&"sl_bonehunter_squatch", false)
			mm.board_state.place_creature(body, TCGConst.BoardRow.FRONT, idx, false)
			body.creature_state = TCGConst.CreatureState.AWAKE
			totals.append(body.current_hp + body.current_shield)
		var numeric_preview: Array[Dictionary] = _resolver.get_special_preview(
			_card_db.get_card(spec["id"]), row[2], mm.board_state, true)
		var preview_by_body: Dictionary = {}
		for preview_hit: Dictionary in numeric_preview:
			preview_by_body[preview_hit.get("creature")] = int(preview_hit.get("amount", -1))
		var preview_values: Array[int] = []
		for idx: int in 5:
			preview_values.append(int(preview_by_body.get(row[idx], -1)))
		_ck("%s preview uses %s" % [String(spec["id"]), str(spec["falloff"])],
			preview_values == spec["falloff"], str(preview_values))
		_resolver.resolve_special(_mk(spec["id"], true), row[2], mm.board_state, true)
		var dealt: Array[int] = []
		for idx: int in 5:
			dealt.append(totals[idx] - row[idx].current_hp - row[idx].current_shield)
		_ck("%s uses %s" % [String(spec["id"]), str(spec["falloff"])], dealt == spec["falloff"], str(dealt))
		if spec["pips"]:
			_ck("%s guarantees its three-cell core pip" % String(spec["id"]),
				int(row[1].element_stacks.get(spec["element"], 0)) == 1
				and int(row[2].element_stacks.get(spec["element"], 0)) == 1
				and int(row[3].element_stacks.get(spec["element"], 0)) == 1)
		else:
			var any_pips: bool = false
			for body: Variant in row.slice(0, 5):
				any_pips = any_pips or not body.element_stacks.is_empty()
			_ck("Siege Volley applies no elemental pips", not any_pips)
		mm.free()
	_ck("Spice Bomb is RARE", int(_card_db.get_card(&"gg_special_spice_bomb").rarity) == 2)


func _probe_data_values() -> void:
	_ck("HEAL_ON_KILL exposes its count parameter in the card editor",
		TCGConst.keyword_param(&"HEAL_ON_KILL") == &"count")
	# The Novice Ward is an ELEMENT resist (MAGIC) at 50%, not a spell-type resist. This probe used to
	# look for RESIST_SPELL at 25% — an expectation from an older balance round that the shipped card
	# has not matched for some time. Since the 0.6.1 ward split the two keywords are no longer
	# interchangeable at all: RESIST covers its element only, RESIST_SPELL covers spell attacks of any
	# element, and Greater Ward is the one shipped carrier of the latter.
	var novice: Resource = _card_db.get_card(&"mg_novice_frost_mage")
	var ward: Resource = null
	for ability: Variant in [novice.attack_ability, novice.defense_ability, novice.passive_ability]:
		if ability != null and ability.keyword == &"RESIST":
			ward = ability
	_ck("novice ward is a 50%% MAGIC element resist",
		ward != null and ward.get_resist_pct() == 50,
		"pct %s" % (str(ward.get_resist_pct()) if ward != null else "no RESIST ability"))
	_ck("huntress hp is 2", _card_db.get_card(&"il_huntress").hp == 2)
	_ck("minor vampire hp is 3", _card_db.get_card(&"sl_minor_vampire").hp == 3)
	var blizzard_mirror: Dictionary = _resolver.SPECIAL_PREVIEW.get(&"mg_special_blizzard", {})
	# Blizzard is authored at stack_count = 2 ("2 FROST DMG + 2 frost to all enemies"); the
	# preview mirror must agree with the card, not with the older 1-pip tuning.
	_ck("blizzard mirror stacks 2", int(blizzard_mirror.get("stacks", 0)) == 2)
	# And the resolver actually applies 2 pips: cast Blizzard into one enemy and count.
	var mm: Node = _fresh_match()
	var victim: Variant = _place(mm, _mk(&"il_royal_guard", false), false)
	var blizzard: Variant = _mk(&"mg_special_blizzard", true)
	_resolver.resolve_special(blizzard, null, mm.board_state, true)
	_ck("blizzard applies exactly 2 frost pips",
		int(victim.element_stacks.get(CoreEnums.ElementType.FROST, 0)) == 2,
		"pips %d" % int(victim.element_stacks.get(CoreEnums.ElementType.FROST, 0)))
	mm.free()
