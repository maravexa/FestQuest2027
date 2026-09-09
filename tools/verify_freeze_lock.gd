## verify_freeze_lock.gd — headless checks that a FROZEN creature cannot attack.
##
## FROST is a passive speed tax plus an upkeep freeze roll: one pip freezes for the upcoming turn
## 50% of the time, while two or more pips freeze unconditionally. The very next END-phase step
## decays a pip, so the FROZEN flag must remain the hard gate for a successful one-pip roll even
## after effective speed climbs back up before combat begins.
##
##   godot --headless tools/verify_freeze_lock.tscn
extends Node

var _failures: int = 0

## Sections that must run to completion. A GDScript runtime error aborts the enclosing function
## silently, so without this a section that died half-way would report as a clean pass.
const REQUIRED_SECTIONS: Array[String] = [
	"frost thresholds", "upkeep order", "burrow", "clear", "network view",
]
var _completed: Array[String] = []


func _ready() -> void:
	await get_tree().process_frame
	_check_frost_thresholds()
	_check_upkeep_order()
	_check_burrow_surface()
	_check_clear()
	_check_network_view()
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


## A live 1-speed creature, awake and ready to act.
func _make_creature() -> TCGCardInstance:
	for card: CardDefinition in CardDatabase.get_all_cards():
		if card.card_class != Constants.CardClass.MINION or card.season != Constants.Season.S25:
			continue
		var inst: TCGCardInstance = TCGCardInstance.create_from_definition(card, true)
		inst.creature_state = Constants.CreatureState.AWAKE
		if inst.get_effective_speed() == 1:
			return inst
	return null


## Exercises the live resolver rather than duplicating its formula: a lone pip should converge on
## 50%, while a deep stack must freeze even a creature whose remaining effective speed is positive.
func _check_frost_thresholds() -> void:
	print("\n-- frost freeze thresholds --")
	var c: TCGCardInstance = _make_creature()
	if c == null:
		_failures += 1
		print("  FAIL no S25 minion to test frost thresholds")
		return
	seed(20260905)
	const ROLLS: int = 2000
	var freezes: int = 0
	c.element_stacks[Constants.ElementType.FROST] = 1
	for i: int in range(ROLLS):
		c.clear_freeze()
		var result: Dictionary = EffectElements.resolve_element_ticks(c)
		if result.get("frost", {}).get("frozen", false):
			freezes += 1
	var rate: float = float(freezes) / float(ROLLS)
	_ok("one frost pip freezes about half the time", rate >= 0.45 and rate <= 0.55,
		"%d/%d (%.1f%%)" % [freezes, ROLLS, rate * 100.0])

	# The threshold is stack-based, not another effective-speed-zero check.
	c.clear_freeze()
	c.current_speed = 5
	c.element_stacks[Constants.ElementType.FROST] = 2
	var deep_result: Dictionary = EffectElements.resolve_element_ticks(c)
	_ok("two frost pips always freeze", deep_result.get("frost", {}).get("frozen", false))
	_ok("two pips freeze even above zero effective speed", c.get_effective_speed() > 0 and c.is_frozen,
		"speed %d" % c.get_effective_speed())
	_completed.append("frost thresholds")


## Reproduces the END phase's real ordering for the side that is about to act: element ticks raise
## the freeze, THEN stacks decay, THEN the creature's turn begins and derives its sub-turns.
func _check_upkeep_order() -> void:
	print("\n-- upkeep order (tick -> decay -> act) --")
	var c: TCGCardInstance = _make_creature()
	if c == null:
		_failures += 1
		print("  FAIL no 1-speed S25 minion to test against")
		return
	print("  using '%s' (speed %d)" % [c.definition.card_name, c.get_effective_speed()])

	c.apply_element_stack(Constants.ElementType.FROST, 1)
	_ok("one frost pip zeroes a 1-speed creature", c.get_effective_speed() == 0,
		"speed %d" % c.get_effective_speed())

	# Step 1 of TCGMatchManager._execute_end_phase. Seek the successful half of the one-pip roll;
	# the threshold distribution itself is checked separately above.
	seed(20260905)
	var ticks: Dictionary = {}
	for attempt: int in range(64):
		c.clear_freeze()
		ticks = EffectElements.resolve_element_ticks(c)
		if ticks.get("frost", {}).get("frozen", false):
			break
	_ok("a successful one-pip upkeep roll reports the freeze",
		ticks.get("frost", {}).get("frozen", false))
	_ok("the creature is flagged frozen", c.is_frozen)

	# Step 3 of the same END phase — the pip that did the locking is decayed away.
	EffectElements.decay_all_stacks(c)
	_ok("decay takes the pip back off", c.element_stacks.get(Constants.ElementType.FROST, 0) == 0)
	_ok("effective speed climbs back to 1 (this is the trap)", c.get_effective_speed() == 1,
		"speed %d" % c.get_effective_speed())

	# The creature's own turn now begins.
	c.arm_vengeance()
	c.prepare_for_combat()
	_ok("prepare_for_combat still hands it a sub-turn", c.combat_turns_remaining == 1,
		"turns %d" % c.combat_turns_remaining)
	_ok("THE FIX: a frozen creature cannot attack", not c.can_attack())
	_ok("...and has no combat action at all", not c.can_act_in_combat())
	_completed.append("upkeep order")


## can_surface_to_attack() shares _is_combat_ready(), so a frozen UNTARGETABLE creature must not be able to
## flip stance and swing either — otherwise the freeze would have an exit the plain path does not.
func _check_burrow_surface() -> void:
	print("\n-- burrow cannot surface out of a freeze --")
	var c: TCGCardInstance = _make_creature()
	if c == null:
		_failures += 1
		print("  FAIL no 1-speed S25 minion to test against")
		return
	c.prepare_for_combat()
	_ok("unfrozen, it can act", c.can_act_in_combat())
	c.apply_freeze("Frost", EffectSource.ELEMENT)
	_ok("frozen, it cannot surface to attack", not c.can_surface_to_attack())
	_ok("frozen, it cannot act", not c.can_act_in_combat())
	_completed.append("burrow")


## The lock is one turn: the END phase clears it on the side that has just played, and the creature
## must be free again the moment the flag goes.
func _check_clear() -> void:
	print("\n-- the lock lifts when the freeze is cleared --")
	var c: TCGCardInstance = _make_creature()
	if c == null:
		_failures += 1
		print("  FAIL no 1-speed S25 minion to test against")
		return
	c.prepare_for_combat()
	c.apply_freeze("Frost", EffectSource.ELEMENT)
	_ok("locked while frozen", not c.can_attack())
	c.clear_freeze()
	_ok("free once cleared", c.can_attack())
	_ok("a stun still only taxes sub-turns, it does not lock",
		_stunned_2_speed_still_swings())
	_completed.append("clear")


## Regression guard on the OTHER half of _is_combat_ready(): re-testing is_frozen there must not have
## dragged is_stunned back in with it. A 2-speed creature under a 1-turn stun keeps one swing.
func _stunned_2_speed_still_swings() -> bool:
	for card: CardDefinition in CardDatabase.get_all_cards():
		if card.card_class != Constants.CardClass.MINION or card.season != Constants.Season.S25:
			continue
		var inst: TCGCardInstance = TCGCardInstance.create_from_definition(card, true)
		inst.creature_state = Constants.CreatureState.AWAKE
		if inst.get_effective_speed() != 2:
			continue
		inst.apply_stun("test", EffectSource.ELEMENT, 1)
		inst.prepare_for_combat()
		return inst.can_attack()
	# No 2-speed body in the pool is not a failure of this fix.
	return true


## LAN guests and spectators rebuild cards from this compact view instead of running the match
## engine. The effective speed was already serialized, but the status flags that drive CardSlot's
## overlays used to be dropped, making the campaign/host show STUNNED while every viewer did not.
func _check_network_view() -> void:
	print("\n-- status survives the multiplayer card view --")
	var original: TCGCardInstance = _make_creature()
	if original == null:
		_failures += 1
		print("  FAIL no S25 minion to test the network view")
		return
	original.apply_stun("Lullaby", EffectSource.SPECIAL, 2)
	original.apply_freeze("Frost", EffectSource.ELEMENT)
	var restored: TCGCardInstance = TCGCardInstance.from_net_view(original.to_net_view(42), false)
	_ok("network view rebuilds the card", restored != null)
	if restored == null:
		return
	_ok("stun flag reaches viewers", restored.is_stunned)
	_ok("stun duration reaches viewers", restored.lost_turn_count == 2,
		"turns %d" % restored.lost_turn_count)
	_ok("stun attribution reaches viewers",
		restored.stun_source == "Lullaby" and restored.stun_source_kind == EffectSource.SPECIAL)
	_ok("freeze flag reaches viewers", restored.is_frozen)
	_ok("freeze attribution reaches viewers",
		restored.frozen_source == "Frost" and restored.frozen_source_kind == EffectSource.ELEMENT)
	_completed.append("network view")
