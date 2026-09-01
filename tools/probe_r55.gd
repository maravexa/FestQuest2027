## probe_r55.gd — functional verification of the round-55 mechanics (2026-08-30).
##
## The balance sweep cannot see most of these (few copies, or edge behavior the AI never reaches),
## so per the audit's round-7 rule each is exercised DIRECTLY on a built match: the SP-bonus
## economy (Conscription / War Drums), Necromancy's either-graveyard raise, Grave Robbing's gear
## steal (including the full-hand self-slot discount), Blood Ritual's chosen damage target,
## Regrowth's chosen raise, Health Potion overheal, the Stamina Potion mid-combat recommit,
## Multiply's unspent-turn banking, and the Mage Robes 25% figure.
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
const CoreEnums := preload("res://autoloads/constants/core_enums.gd")
const TCGConst := preload("res://autoloads/constants/tcg_constants.gd")

var _frames: int = 0
var _fails: int = 0
var _card_db: Node = null
var _mm_script: GDScript = null
var _resolver: GDScript = null
var _upkeep: GDScript = null
var _inst_script: GDScript = null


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

	print("--- probe_r55 ---")
	_probe_sp_bonus()
	_probe_necromancy_union()
	_probe_grave_robbing()
	_probe_blood_ritual_aux()
	_probe_regrowth_chosen()
	_probe_health_potion_overheal()
	_probe_stamina_recommit()
	_probe_multiply_banking()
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
		int(res.get("ally_sp_bonus", 0)) == 2 and int(res.get("ally_sp_bonus_turns", 0)) == 2)
	# +2 granted, 1 spent on the cast (ODD special costs 1) => net 5.
	_ck("conscription nets +1 SP this turn (4 -> 5)", mm.active_spawn_points == 5,
		"got %d" % mm.active_spawn_points)
	_ck("conscription queues +2 on the next refresh",
		mm.sp_bonus_upcoming[true] == [2], str(mm.sp_bonus_upcoming[true]))
	# War Drums stacks its own +1 on the same queue entry.
	var drums: Variant = _mk(&"bc_special_war_drums", true)
	hand_typed.append(drums)
	mm._resolve_special_play(drums, null, true, false, hand_typed, hand_typed.find(drums))
	_ck("war drums stacks the queue to +3", mm.sp_bonus_upcoming[true] == [3],
		str(mm.sp_bonus_upcoming[true]))
	# The next player refresh collects the queued bonus on top of the standard pool.
	mm.current_turn = 2  # past the opening-hand special case
	mm.is_player_turn = true
	mm._execute_draw_phase()
	var expected: int = TCGConst.SPAWN_POINTS_PER_TURN + 3
	_ck("next refresh grants pool + queued bonus", mm.active_spawn_points == expected,
		"got %d want %d" % [mm.active_spawn_points, expected])
	_ck("queue consumed", (mm.sp_bonus_upcoming[true] as Array).is_empty())
	mm.free()


func _probe_necromancy_union() -> void:
	var mm: Node = _fresh_match()
	# Strong corpse in the CASTER'S OWN graveyard, weak one in the enemy's — the union pick must
	# take the strong one and raise it on the caster's side as UNDEAD.
	var own_corpse: Variant = _mk(&"mg_arch_mage_mara", true)   # Icon, big stat sum
	var enemy_corpse: Variant = _mk(&"sl_minor_vampire", false)
	mm.board_state.get_graveyard(true).append(own_corpse)
	mm.board_state.get_graveyard(false).append(enemy_corpse)
	var necro: Variant = _mk(&"sl_special_necromancy", true)
	var res: Dictionary = _resolver.resolve_special(necro, null, mm.board_state, true)
	_ck("necromancy resolves as resurrect", String(res.get("special_effect", "")) == "resurrect",
		String(res.get("special_effect", "")))
	var raised: Variant = null
	for hit: Dictionary in res.get("targets_hit", []):
		raised = hit.get("creature")
	_ck("necromancy raised the OWN-graveyard body (union pick)",
		raised == own_corpse)
	_ck("raised body is UNDEAD on the caster's side",
		raised != null and raised.controller_is_player and int(raised.current_living_type) == int(CoreEnums.LivingType.UNDEAD))
	mm.free()


func _probe_grave_robbing() -> void:
	var mm: Node = _fresh_match()
	var gear: Variant = _mk(&"sl_pirate_cutlass", false)
	mm.board_state.get_graveyard(false).append(gear)
	var rob: Variant = _mk(&"sl_special_grave_robbing", true)
	# Full hand INCLUDING the robbing card: its own slot must be discounted, so the rob succeeds.
	var hand: Array = mm.board_state.get_hand(true)
	hand.clear()
	for i: int in range(TCGConst.MAX_HAND_SIZE - 1):
		hand.append(_mk(&"mg_novice_flame_mage", true))
	hand.append(rob)
	var res: Dictionary = _resolver.resolve_special(rob, null, mm.board_state, true)
	_ck("grave robbing steals gear from the enemy graveyard",
		String(res.get("special_effect", "")) == "grave_rob_gear", String(res.get("special_effect", "")))
	_ck("stolen gear landed in the caster's hand, re-homed",
		hand.has(gear) and gear.owner_is_player and gear.controller_is_player)
	_ck("enemy graveyard no longer holds it", not mm.board_state.get_graveyard(false).has(gear))
	_ck("steal is reported for the stats ledger",
		res.get("stolen_gear_names", []) == [gear.definition.card_name])
	mm.free()


func _probe_blood_ritual_aux() -> void:
	var mm: Node = _fresh_match()
	var sacrifice: Variant = _place(mm, _mk(&"sl_minor_vampire", true), true)
	var big: Variant = _place(mm, _mk(&"mg_arch_mage_mara", false), false)
	var small: Variant = _place(mm, _mk(&"mg_novice_flame_mage", false), false)
	var big_hp: int = big.current_hp
	var ritual: Variant = _mk(&"sl_special_blood_ritual", true)
	var res: Dictionary = _resolver.resolve_special(ritual, sacrifice, mm.board_state, true, small)
	_ck("blood ritual killed the sacrifice", sacrifice.current_hp == 0)
	_ck("chosen (aux) enemy took the true damage, not the auto-pick",
		small.current_hp <= 0 and big.current_hp == big_hp,
		"small %d big %d/%d" % [small.current_hp, big.current_hp, big_hp])
	_ck("ritual reports its damage", int(res.get("total_damage", 0)) > 0)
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
	var unspent: int = deer.combat_turns_remaining
	_upkeep.bank_multiply_turns(mm.board_state, true)
	_ck("multiply banks the unspent combat turns (%d)" % unspent,
		deer.multiply_banked == unspent and unspent >= 1, "banked %d" % deer.multiply_banked)
	var before_over: int = deer.overheal
	var events: Array = []
	_upkeep.run_healing_keywords(mm.board_state, true, mm.stats, events)
	# Ordinary payout at full HP is +1 overheal; the bank adds `unspent` more on top.
	_ck("next upkeep pays 1 + banked as growth",
		deer.overheal - before_over == 1 + unspent and deer.multiply_banked == 0,
		"grew %d want %d" % [deer.overheal - before_over, 1 + unspent])
	# A Beast that spent everything banks nothing and grows at the historical rate.
	deer.prepare_for_combat()
	deer.commit_combat_turns()
	deer.combat_turns_remaining = 0
	_upkeep.bank_multiply_turns(mm.board_state, true)
	_ck("fully-spent beast banks 0", deer.multiply_banked == 0)
	mm.free()


func _probe_data_values() -> void:
	var novice: Resource = _card_db.get_card(&"mg_novice_frost_mage")
	var robes: Resource = null
	for ability: Variant in [novice.attack_ability, novice.defense_ability, novice.passive_ability]:
		if ability != null and ability.keyword == &"RESIST_SPELL":
			robes = ability
	_ck("mage robes resist is 25%%",
		robes != null and robes.get_resist_pct() == 25,
		"pct %s" % (str(robes.get_resist_pct()) if robes != null else "no RESIST_SPELL ability"))
	_ck("huntress hp is 2", _card_db.get_card(&"il_huntress").hp == 2)
	_ck("minor vampire hp is 3", _card_db.get_card(&"sl_minor_vampire").hp == 3)
	var blizzard_mirror: Dictionary = _resolver.SPECIAL_PREVIEW.get(&"mg_special_blizzard", {})
	_ck("blizzard mirror stacks 1", int(blizzard_mirror.get("stacks", 0)) == 1)
	# And the resolver actually applies 1 pip now: cast Blizzard into one enemy and count.
	var mm: Node = _fresh_match()
	var victim: Variant = _place(mm, _mk(&"il_royal_guard", false), false)
	var blizzard: Variant = _mk(&"mg_special_blizzard", true)
	_resolver.resolve_special(blizzard, null, mm.board_state, true)
	_ck("blizzard applies exactly 1 frost pip",
		int(victim.element_stacks.get(CoreEnums.ElementType.FROST, 0)) == 1,
		"pips %d" % int(victim.element_stacks.get(CoreEnums.ElementType.FROST, 0)))
	mm.free()
