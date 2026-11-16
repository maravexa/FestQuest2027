## Element tick regression test. Run headless:
##     godot --headless --script tools/test_element_ticks.gd
## Exits non-zero on any failure.
##
## Tick arithmetic, resistance, decay, proc probabilities, and behavior of current authored
## elemental cards. Sanguine locks HP cells; it does not permanently reduce maximum HP.
## Engine classes are loaded explicitly because this file runs as the main loop.
extends SceneTree

var _f: int = 0
var _fails: int = 0
var CI: GDScript = null
var EE: GDScript = null
var C: GDScript = null

func _check(label: String, got: Variant, want: Variant) -> void:
	if got == want:
		print("  PASS  %-52s = %s" % [label, str(got)])
	else:
		_fails += 1
		printerr("  FAIL  %-52s got %s, want %s" % [label, str(got), str(want)])

## A live instance of `card_id` with the given pools and stance. Aborts the run outright on an
## unknown id: returning null instead would leave _process re-entering every frame forever.
func _mk(db: Node, card_id: StringName, hp: int, shield: int, stance: int) -> Object:
	var def: Resource = db.get_card(card_id)
	if def == null:
		printerr("FATAL: could not resolve card definition '%s'" % card_id)
		quit(1)
		return null
	var c: Object = CI.create_from_definition(def, true)
	c.max_hp = hp
	c.current_hp = hp
	c.current_shield = shield
	c.stance = stance
	c.element_stacks.clear()
	return c

## A vanilla body with no keywords that could interfere with the pure damage arithmetic.
func _plain(db: Node, hp: int, shield: int) -> Object:
	return _mk(db, &"gg_line_cook", hp, shield, C.Stance.ATTACK)

func _process(_d: float) -> bool:
	_f += 1
	if _f < 3:
		return false
	var db: Node = root.get_node_or_null("CardDatabase")
	if db == null:
		printerr("no CardDatabase autoload")
		quit(1)
		return true
	CI = load("res://icons_tcg/scripts/tcg_card_instance.gd")
	EE = load("res://icons_tcg/scripts/effects/effect_elements.gd")
	C = load("res://autoloads/constants/constants.gd")

	print("--- Cumulative elemental chance and authored gear bonuses ---")
	var luna: Object = _mk(db, &"mg_luna_starpaw", 30, 0, C.Stance.ATTACK)
	_check("Luna uses the normal Icon chance", luna.get_active_proc().chance, 150)
	_check("Hex Bite has one base pip", luna.get_active_proc().stacks, 1)
	for pct: int in [0, 50, 100, 150, 200, 250]:
		var total: int = 0
		var valid: bool = true
		seed(20250)
		for roll: int in range(1000):
			var target: Object = _plain(db, 30, 0)
			EE.apply_element_on_hit(null, target, C.ElementType.HEX, pct)
			var count: int = target.element_stacks.get(C.ElementType.HEX, 0)
			valid = valid and count >= pct / 100 and count <= ceili(pct / 100.0)
			total += count
		_check("%d%% guarantees whole pips and rolls only the remainder" % pct, valid, true)
		_check("%d%% has the expected mean" % pct, absf(total / 1000.0 - pct / 100.0) < 0.06, true)
	for staff_id: StringName in [&"mg_flame_staff", &"mg_frost_staff", &"mg_storm_staff"]:
		luna.equipped_weapon = CI.create_from_definition(db.get_card(staff_id), true)
		_check("%s adds 150 percentage points" % staff_id, luna.get_active_proc().chance, 300)
		_check("%s does not multiply base pips" % staff_id, luna.get_active_proc().stacks, 1)
		var target: Object = _plain(db, 30, 0)
		EE.apply_element_on_hit(null, target, luna.get_active_element(), luna.get_active_proc().chance, luna.get_active_proc().stacks)
		_check("%s guarantees three pips" % staff_id, target.element_stacks.get(luna.get_active_element(), 0) == 3, true)
	var mik: Object = _mk(db, &"mg_fire_mage_mik", 30, 0, C.Stance.ATTACK)
	mik.equipped_weapon = CI.create_from_definition(db.get_card(&"mg_flame_staff"), true)
	_check("matching staff also has one base pip", mik.get_active_proc().stacks, 1)
	_check("matching staff reaches 300%", mik.get_active_proc().chance, 300)
	mik.stance = C.Stance.DEFENSE
	_check("weapon chance bonus is attack-stance only", mik.get_active_proc().chance, mik.definition.proc_chance_for(mik.get_active_ability()))
	var custom: Resource = luna.definition.duplicate(true)
	custom.attack_ability.use_proc_standard = false
	custom.attack_ability.elemental_chance = 250
	_check("authored chance overrides standard when opted out", custom.proc_chance_for(custom.attack_ability), 250)
	var mesmer_count: int = 0
	var match_script: GDScript = load("res://icons_tcg/scripts/tcg_match_manager.gd")
	var match_board: GDScript = load("res://icons_tcg/scripts/tcg_board_state.gd")
	for card: Resource in db.get_all_cards():
		for slot: String in ["attack_ability", "defense_ability", "passive_ability"]:
			var ability: Resource = card.get(slot)
			if ability == null or ability.ability_name != "Mesmerize":
				continue
			mesmer_count += 1
			_check("%s authors guaranteed one-turn Mesmerize" % card.id,
				ability.keyword == &"STUN" and ability.get_stun_pct() == 100
				and ability.description == "100% chance to stun for 1 turn on hit", true)
			var caster: Object = CI.create_from_definition(card, true)
			caster.stance = C.Stance.DEFENSE if slot == "defense_ability" else C.Stance.ATTACK
			caster.creature_state = C.CreatureState.AWAKE
			var victim: Object = _plain(db, 30, 20)
			victim.controller_is_player = false
			victim.owner_is_player = false
			var match_manager: Node = match_script.new()
			match_manager.board_state = match_board.new()
			match_manager.board_state.match_rng.seed = 51241
			match_manager.board_state.place_creature(caster, C.BoardRow.FRONT, 0, true)
			match_manager.board_state.place_creature(victim, C.BoardRow.FRONT, 0, false)
			match_manager._resolve_attack(caster, victim)
			_check("%s actual Mesmerize hit stuns once" % card.id,
				victim.is_alive() and victim.is_stunned and victim.lost_turn_count == 1, true)
			match_manager.free()
	_check("current corpus contains exercised Mesmerize moves", mesmer_count > 0, true)
	print("Mesmerize behavior checked on %d authored moves; roster size is not a rule." % mesmer_count)

	print("--- Mage gear and matching-element turn surges ---")
	var board_script: GDScript = load("res://icons_tcg/scripts/tcg_board_state.gd")
	var resolver: GDScript = load("res://icons_tcg/scripts/effects/special_resolver.gd")
	for spell_id: StringName in [&"mg_special_blizzard", &"mg_special_firestorm", &"mg_special_thunderstorm"]:
		var board: Object = board_script.new()
		var spell: Object = CI.create_from_definition(db.get_card(spell_id), true)
		var element: int = spell.definition.get_special_ability().element
		var ally: Object = _plain(db, 30, 0)
		var own_def: Resource = ally.definition.duplicate(true)
		own_def.attack_ability.element = element
		ally.definition = own_def
		var baseline: int = ally.get_active_proc(board).chance
		var victim: Object = _plain(db, 30, 0)
		victim.controller_is_player = false
		victim.equipped_armor = CI.create_from_definition(db.get_card(&"mg_rainbow_corset"), false)
		board.place_creature(victim, C.BoardRow.FRONT, 0, false)
		resolver.resolve_special(spell, null, board, true)
		_check("%s grants matching chance" % spell_id, ally.get_active_proc(board).chance, baseline + 100)
		_check("%s retains +1 damage" % spell_id, board.get_element_attack_bonus(true, element), 1)
		_check("%s respects Corset stack immunity" % spell_id, victim.element_stacks.is_empty(), true)
		_check("%s queues damage rather than hitting immediately" % spell_id, victim.current_hp, 30)
		var weather_manager: Object = load("res://icons_tcg/scripts/tcg_match_manager.gd").new()
		weather_manager.board_state = board
		weather_manager._resolve_environment_upkeep(false)
		board.finish_environment_upkeep(false)
		weather_manager._resolve_environment_upkeep(false)
		board.finish_environment_upkeep(false)
		_check("%s upkeep pulses still damage through Corset" % spell_id, victim.current_hp < 30, true)
		_check("%s upkeep pulses preserve Corset pip immunity" % spell_id, victim.element_stacks.is_empty(), true)
		weather_manager.free()
		_check("%s leaves opponent chance unchanged" % spell_id, board.get_element_chance_bonus(false, element), 0)
		own_def.attack_ability.element = C.ElementType.HEX
		_check("surge excludes nonmatching elements", ally.get_active_proc(board).chance, ally.get_active_proc().chance)
		own_def.attack_ability.element = element
		resolver.resolve_special(spell, null, board, true)
		_check("two matching surges add", ally.get_active_proc(board).chance, baseline + 200)
		board.clear_element_attack_bonus(true)
		_check("turn cleanup expires chance", ally.get_active_proc(board).chance, baseline)
	var wearer: Object = _plain(db, 30, 0)
	_check("Corset equips", wearer.equip_gear(CI.create_from_definition(db.get_card(&"mg_rainbow_corset"), true)), true)
	_check("Corset grants +1 SHD", wearer.current_shield, 1)
	_check("Corset grants no direct damage resistance", wearer.resolve_incoming_damage(C.ElementType.FIRE, 10, false, C.AttackType.SPELL).damage, 10)
	for element: int in C.STACKING_ELEMENTS:
		EE.apply_element_on_hit(null, wearer, element, 300, 2)
		wearer.apply_element_stack(element, 3)
	_check("Corset blocks all proc and guaranteed stacks", wearer.element_stacks.is_empty(), true)
	wearer.equipped_armor = null
	wearer.apply_element_stack(C.ElementType.FIRE, 1)
	_check("immunity disappears when Corset is removed", wearer.element_stacks.get(C.ElementType.FIRE, 0), 1)
	var ring_wearer: Object = _plain(db, 30, 0)
	_check("Ring equips", ring_wearer.equip_gear(CI.create_from_definition(db.get_card(&"mg_ring_of_warding"), true)), true)
	_check("Ring retains +2 SHD", ring_wearer.current_shield, 2)
	_check("Ring halves spell damage", ring_wearer.resolve_incoming_damage(C.ElementType.FIRE, 10, false, C.AttackType.SPELL).damage, 5)
	_check("Ring does not reduce ranged damage", ring_wearer.resolve_incoming_damage(C.ElementType.FIRE, 10, false, C.AttackType.RANGED).damage, 10)

	print("--- FIRE: one damage per stack through shields before HP ---")
	var c1: Object = _plain(db, 30, 0)
	_check("test body has a real definition", c1.definition != null, true)
	_check("test body does NOT resist FIRE", c1.element_resist_fraction(C.ElementType.FIRE), 0.0)
	c1.element_stacks[C.ElementType.FIRE] = 5
	var r1: Dictionary = EE.resolve_element_ticks(c1)
	# Five pips deal five damage before resistance, with no HP affinity multiplier.
	_check("5 burn, no shield -> hp lost", r1["fire"]["hp_lost"], 5)
	_check("stacks reported", r1["fire"]["stacks"], 5)

	print("--- FIRE: a single pip still deals damage (ceil, never floor) ---")
	var c1b: Object = _plain(db, 30, 0)
	c1b.element_stacks[C.ElementType.FIRE] = 1
	var r1b: Dictionary = EE.resolve_element_ticks(c1b)
	# ceil(1 * 1.0) = 1. A floor here would make a lone proc worthless.
	_check("1 burn -> hp lost (not zero)", r1b["fire"]["hp_lost"], 1)

	print("--- FIRE: shield absorbs first; remaining damage reaches HP ---")
	var c2: Object = _plain(db, 30, 1)
	c2.element_stacks[C.ElementType.FIRE] = 6
	var r2: Dictionary = EE.resolve_element_ticks(c2)
	# 6 raw; 1 stopped by the shield at face value, 5 through to HP (no HP affinity any more).
	_check("6 burn vs 1 shield -> shield absorbed", r2["fire"]["shield_absorbed"], 1)
	_check("6 burn vs 1 shield -> hp lost", r2["fire"]["hp_lost"], 5)

	print("--- STORM: shields absorb ordinary damage first ---")
	# Deterministic now that the true-damage coin flip is gone. Looped anyway: if a random bypass
	# branch ever returns, this fails every run instead of half of them.
	var storm_ok: bool = true
	for i: int in range(20):
		var c: Object = _plain(db, 30, 20)
		c.element_stacks[C.ElementType.STORM] = 4
		var r: Dictionary = EE.resolve_element_ticks(c)
		# 4 raw, all stopped by the shield at face value.
		if r["storm"]["shield_absorbed"] != 4 or r["storm"]["hp_lost"] != 0:
			storm_ok = false
			printerr("    iteration %d: %s" % [i, str(r["storm"])])
			break
	_check("4 storm vs 20 shield -> 4 shield, 0 HP, 20 runs", storm_ok, true)

	print("--- STORM: overflow past a small shield lands on HP at face value ---")
	var c3: Object = _plain(db, 30, 1)
	c3.element_stacks[C.ElementType.STORM] = 6
	var r3: Dictionary = EE.resolve_element_ticks(c3)
	# 6 raw; 1 stopped by the shield, 5 spill to HP at face value (no HP affinity).
	_check("6 storm vs 1 shield -> shield absorbed", r3["storm"]["shield_absorbed"], 1)
	_check("6 storm vs 1 shield -> hp lost (no HP affinity)", r3["storm"]["hp_lost"], 5)

	print("--- FIRE resistance halves tick damage, rounded down ---")
	# gg_griller_apprentice prints High Heat on its PASSIVE ability, so it is live in both stances by design.
	var hh: Object = _mk(db, &"gg_griller_apprentice", 40, 0, C.Stance.DEFENSE)
	_check("griller resists FIRE at 50%", hh.element_resist_fraction(C.ElementType.FIRE), 0.5)
	hh.element_stacks[C.ElementType.FIRE] = 5
	var rhh: Dictionary = EE.resolve_element_ticks(hh)
	# Five raw damage at 50% resistance rounds down to two.
	_check("5 burn on FIRE resistance -> hp lost (half, rounded down)", rhh["fire"]["hp_lost"], 2)

	var hh_atk: Object = _mk(db, &"gg_griller_apprentice", 40, 0, C.Stance.ATTACK)
	_check("passive FIRE resist stays on in attack stance", hh_atk.element_resist_fraction(C.ElementType.FIRE), 0.5)

	var hh1: Object = _mk(db, &"gg_griller_apprentice", 40, 0, C.Stance.DEFENSE)
	hh1.element_stacks[C.ElementType.FIRE] = 1
	var rhh1: Dictionary = EE.resolve_element_ticks(hh1)
	# int(1 * 0.5) floors to 0 — a single pip still does nothing to a creature that lives in the fire.
	_check("1 burn on a FIRE RESIST -> hp lost (floored to 0)", rhh1["fire"]["hp_lost"], 0)

	print("--- POISON: still a FULL point per stack, still bypasses shields ---")
	var c4: Object = _plain(db, 30, 10)
	c4.element_stacks[C.ElementType.POISON] = 3
	var r4: Dictionary = EE.resolve_poison_tick(c4)
	_check("3 poison -> hp lost", r4["hp_lost"], 3)
	_check("shield untouched", c4.current_shield, 10)

	print("--- Decay is still exactly 1 per element ---")
	var c5: Object = _plain(db, 30, 0)
	c5.element_stacks[C.ElementType.FIRE] = 5
	c5.element_stacks[C.ElementType.POISON] = 2
	EE.decay_all_stacks(c5)
	_check("fire 5 -> 4", c5.element_stacks.get(C.ElementType.FIRE, 0), 4)
	_check("poison 2 -> 1", c5.element_stacks.get(C.ElementType.POISON, 0), 1)

	print("--- SANGUINE locks HP cells without changing max HP ---")
	var c6: Object = _plain(db, 30, 0)
	c6.element_stacks[C.ElementType.SANGUINE] = 5
	var r6: Dictionary = EE.resolve_element_ticks(c6)
	_check("5 sanguine -> five cells blocked", r6["sanguine"]["hp_lost"], 5)
	_check("Sanguine preserves max HP", c6.max_hp, 30)

	print("--- MULTI-ATTACK proc scaling: >1 swing per turn halves the printed chance ---")
	# A creature rolls its proc once PER SWING, so effective SPEED is the attack budget. Verified
	# statistically over many rolls rather than by reading the helper, so the wiring from
	# apply_element_on_hit through to the roll is covered too.
	var single: Object = _plain(db, 30, 0)
	single.current_speed = 0  # get_effective_speed() floors at 1
	_check("single-attack creature has speed 1", single.get_effective_speed(), 1)
	var multi: Object = _plain(db, 30, 0)
	multi.current_speed = 3
	_check("multi-attack creature has speed > 1", multi.get_effective_speed() > 1, true)

	# At a printed 100%, a single-attacker always applies and a multi-attacker applies ~50%.
	var single_hits: int = 0
	var multi_hits: int = 0
	const ROLLS: int = 2000
	for i: int in range(ROLLS):
		var t1: Object = _plain(db, 30, 0)
		if EE.apply_element_on_hit(single, t1, C.ElementType.FIRE, 100, 1)["applied"]:
			single_hits += 1
		var t2: Object = _plain(db, 30, 0)
		if EE.apply_element_on_hit(multi, t2, C.ElementType.FIRE, 100, 1)["applied"]:
			multi_hits += 1
	_check("single-attacker procs every time at 100%", single_hits, ROLLS)
	var rate: float = float(multi_hits) / ROLLS
	_check("multi-attacker procs ~50%% at a printed 100%% (got %.2f)" % rate,
		rate > 0.45 and rate < 0.55, true)

	# A null attacker (IconsTD reuses this funnel) must keep its full chance.
	var td_hits: int = 0
	for i: int in range(200):
		var t3: Object = _plain(db, 30, 0)
		if EE.apply_element_on_hit(null, t3, C.ElementType.FIRE, 100, 1)["applied"]:
			td_hits += 1
	_check("null attacker keeps full chance (IconsTD reuse)", td_hits, 200)

	print("\n%s (failures=%d)" % ["ALL PASS" if _fails == 0 else "FAILURES", _fails])
	quit(1 if _fails > 0 else 0)
	return true
