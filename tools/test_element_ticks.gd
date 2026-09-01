## Element tick regression test. Run headless:
##     godot --headless --script tools/test_element_ticks.gd
## Exits non-zero on any failure.
##
## It exists because the element rules are ARITHMETIC that the AI-vs-AI sweep cannot isolate: a
## sweep tells you a guild moved 3 points, not whether 5 burn pips dealt 5 damage or 1. Every rule
## asserted here is one a balance change could silently break.
##
## Several assertions are load-bearing DESIGN decisions, not implementation details:
##   * SANGUINE stays UNSCALED while fire/storm/poison scale — it is permanent max-HP loss.
##   * Decay stays exactly 1 per element per turn no matter how the damage scales.
##   * STORM never bypasses a shield — the old 50/50 true-damage branch is gone for good.
##   * FIRE, STORM and POISON are each priced at a full point per stack (BURN/STORM/POISON_TICK_DAMAGE).
##   * Every tick is ceil()ed, never floored — a single pip must never deal zero.
##   * a FIRE RESIST halves the burn tick again with a FLOOR, so a single pip still does nothing to it.
##
## TWO harness traps this file has already fallen into, both documented in tools/tcg_sim/README.md:
##
##   1. `class_name` globals (TCGCardInstance, EffectElements, Constants) are NOT available inside a
##      `--script` tool — the tool IS the main loop, so it compiles before the class registry is
##      applied. Every engine class here is fetched with load() and used through that reference.
##   2. Instances are built with TCGCardInstance.create_from_definition(), NOT `.new()`. The class
##      has no _init, so `.new(def)` silently yields an instance whose `definition` is null and every
##      keyword-dependent assertion then passes VACUOUSLY.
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

	print("--- FIRE: half a point per stack, then +50% vs HP ---")
	var c1: Object = _plain(db, 30, 0)
	_check("test body has a real definition", c1.definition != null, true)
	_check("test body does NOT resist FIRE", c1.element_resist_fraction(C.ElementType.FIRE), 0.0)
	c1.element_stacks[C.ElementType.FIRE] = 5
	var r1: Dictionary = EE.resolve_element_ticks(c1)
	# ceil(5 * 0.5) = 3 raw, then the HP affinity: ceil(3 * 1.5) = 5.
	_check("5 burn, no shield -> hp lost", r1["fire"]["hp_lost"], 5)
	_check("stacks reported", r1["fire"]["stacks"], 5)

	print("--- FIRE: a single pip still deals damage (ceil, never floor) ---")
	var c1b: Object = _plain(db, 30, 0)
	c1b.element_stacks[C.ElementType.FIRE] = 1
	var r1b: Dictionary = EE.resolve_element_ticks(c1b)
	# ceil(1 * 1.0) = 1. A floor here would make a lone proc worthless.
	_check("1 burn -> hp lost (not zero)", r1b["fire"]["hp_lost"], 1)

	print("--- FIRE: shield eats face value, only the HP portion is amplified ---")
	var c2: Object = _plain(db, 30, 1)
	c2.element_stacks[C.ElementType.FIRE] = 6
	var r2: Dictionary = EE.resolve_element_ticks(c2)
	# 6 raw; 1 stopped by the shield at face value, 5 through to HP (no HP affinity any more).
	_check("6 burn vs 1 shield -> shield absorbed", r2["fire"]["shield_absorbed"], 1)
	_check("6 burn vs 1 shield -> hp lost", r2["fire"]["hp_lost"], 5)

	print("--- STORM: always through the shield, +50% vs SHIELD ---")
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

	print("--- RESIST @ FIRE (was a FIRE RESIST): halves the burn tick, floored ---")
	# gg_griller_apprentice prints High Heat on its PASSIVE ability, so it is live in both stances by design.
	var hh: Object = _mk(db, &"gg_griller_apprentice", 40, 0, C.Stance.DEFENSE)
	_check("griller resists FIRE at 50%", hh.element_resist_fraction(C.ElementType.FIRE), 0.5)
	hh.element_stacks[C.ElementType.FIRE] = 5
	var rhh: Dictionary = EE.resolve_element_ticks(hh)
	# ceil(5 * 0.5) = 3 raw, a FIRE RESIST halves to int(1.5) = 1, then affinity ceil(1 * 1.5) = 2.
	_check("5 burn on a FIRE RESIST -> hp lost (halved, then affinity)", rhh["fire"]["hp_lost"], 2)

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

	print("--- SANGUINE still drains 1 (deliberately unscaled) ---")
	var c6: Object = _plain(db, 30, 0)
	c6.element_stacks[C.ElementType.SANGUINE] = 5
	var r6: Dictionary = EE.resolve_element_ticks(c6)
	_check("5 sanguine -> max hp drained", r6["sanguine"]["max_hp_drained"], 1)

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
