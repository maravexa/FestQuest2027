## probe_recoil_repair_screen — the 0.6.2 Imperial Legion retune and the burrow-AI fixes.
##
##   1. Royal General Daniel / Royal Captain Tony — INSPIRE moved to the DEFENSE slot (so the aura
##      is paid for by bracing) and PARRY moved to the PASSIVE slot (so the counter is unconditional).
##   2. Imperial Trebuchet RECOIL — attacking stuns the Trebuchet for one turn; holding DEFENSE does
##      not. The rule was printed on the card for the whole 0.5 line with nothing implementing it.
##   3. Imperial Trebuchet REPAIR — +1 HP per upkeep while braced, through the shared HealEffMatrix's
##      `repair` row, so it works on the MECH that Heal cannot touch. Replaces OVERHEAL_PER_TURN, which paid
##      in overheal (growth above the cap) rather than restoring what the Trebuchet had lost.
##   4. AIBurrowPlanner.surfaced_speed sees SPEED KEYWORDS across a stance flip, not just the
##      authored speed_modifier field — the bug that left every Scraphopper underground once its
##      attack slot moved from Fury (a modifier) to Herdstrike (a keyword).
##   5. AIBurrowPlanner screening — a side whose whole board is burrowed presents no legal target, so
##      every enemy swing goes to the face. Below a health floor the burrowers stand up and block.
##
##   godot --headless tools/probe_recoil_repair_screen.tscn
extends Node

var _failures: int = 0
var _checks: int = 0

var _db: Node = null


func _check(cond: bool, label: String, detail: String = "") -> void:
	_checks += 1
	if cond:
		print("PASS  %s%s" % [label, ("  — " + detail) if detail != "" else ""])
	else:
		_failures += 1
		print("FAIL  %s%s" % [label, ("  — " + detail) if detail != "" else ""])


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	_db = get_node_or_null("/root/CardDatabase")
	_run_aura_parry_slots()
	_run_recoil()
	_run_repair()
	_run_surfaced_speed()
	_run_screening()
	print("\n%d checks, %d failures" % [_checks, _failures])
	print("RESULT: %s" % ("PASS" if _failures == 0 else "FAIL"))
	get_tree().quit(1 if _failures > 0 else 0)


## A manager with just enough of itself to drive the two attack resolvers. board_state is normally
## built by start_match(), which would also deal hands and run a whole turn — far more than these
## checks want, and enough setup to hide what they are testing.
func _bare_manager() -> TCGMatchManager:
	var mgr: TCGMatchManager = TCGMatchManager.new()
	mgr.board_state = TCGBoardState.new()
	return mgr


func _spawn(card_id: String, is_player: bool, board: TCGBoardState,
		row: Constants.BoardRow = Constants.BoardRow.FRONT, slot: int = 0) -> TCGCardInstance:
	var def: CardDefinition = _db.get_card(StringName(card_id))
	if def == null:
		_check(false, "card %s exists" % card_id)
		return null
	var inst: TCGCardInstance = TCGCardInstance.create_from_definition(def, is_player)
	inst.creature_state = Constants.CreatureState.AWAKE
	board.place_creature(inst, row, slot, is_player)
	return inst


# ---------------------------------------------------------------------------
# 1 · Daniel / Tony slot swap
# ---------------------------------------------------------------------------

func _run_aura_parry_slots() -> void:
	print("\n--- 1 · INSPIRE to DEFENSE, PARRY to PASSIVE ---")
	for card_id: String in ["il_royal_general_daniel", "il_royal_captain_tony"]:
		var board: TCGBoardState = TCGBoardState.new()
		var icon: TCGCardInstance = _spawn(card_id, false, board, Constants.BoardRow.BACK, 0)
		if icon == null:
			continue
		icon.switch_stance(Constants.Stance.DEFENSE)
		var inspire_def: bool = icon.has_keyword(&"INSPIRE")
		var parry_def: bool = icon.has_keyword(&"PARRY")
		icon.switch_stance(Constants.Stance.ATTACK)
		var inspire_atk: bool = icon.has_keyword(&"INSPIRE")
		var parry_atk: bool = icon.has_keyword(&"PARRY")
		_check(inspire_def and not inspire_atk,
			"%s: INSPIRE is DEFENSE-only" % card_id,
			"def=%s atk=%s" % [inspire_def, inspire_atk])
		_check(parry_def and parry_atk,
			"%s: PARRY holds in BOTH stances" % card_id,
			"def=%s atk=%s" % [parry_def, parry_atk])
		for stance: Constants.Stance in [Constants.Stance.ATTACK, Constants.Stance.DEFENSE]:
			var mgr: TCGMatchManager = _bare_manager()
			var attacker: TCGCardInstance = _spawn(
				"il_legion_recruit", true, mgr.board_state, Constants.BoardRow.FRONT, 0)
			var defender: TCGCardInstance = _spawn(
				card_id, false, mgr.board_state, Constants.BoardRow.FRONT, 0)
			defender.switch_stance(stance)
			attacker.max_hp = 100
			attacker.current_hp = 100
			attacker.current_shield = 0
			var expected_counter: int = defender.get_effective_attack()
			mgr._resolve_attack(attacker, defender)
			_check(attacker.current_hp == 100 - expected_counter,
				"%s: committed PARRY counters in %s stance" % [
					card_id, "ATTACK" if stance == Constants.Stance.ATTACK else "DEFENSE"],
				"counter=%d expected=%d" % [100 - attacker.current_hp, expected_counter])
			mgr.free()


# ---------------------------------------------------------------------------
# 2 · RECOIL
# ---------------------------------------------------------------------------

func _run_recoil() -> void:
	print("\n--- 2 · Trebuchet RECOIL ---")
	var mgr: TCGMatchManager = _bare_manager()
	var board: TCGBoardState = mgr.board_state
	var treb: TCGCardInstance = _spawn("il_imperial_trebuchet", false, board)
	var victim: TCGCardInstance = _spawn("il_legion_recruit", true, board)
	if treb == null or victim == null:
		return

	treb.switch_stance(Constants.Stance.DEFENSE)
	_check(not treb.has_keyword(&"RECOIL"), "braced Trebuchet does not carry RECOIL")

	treb.switch_stance(Constants.Stance.ATTACK)
	_check(treb.has_keyword(&"RECOIL"), "firing Trebuchet carries RECOIL")

	treb.prepare_for_combat()
	var turns_before: int = treb.lost_turn_count
	mgr._resolve_attack(treb, victim)
	_check(treb.lost_turn_count == turns_before + 1,
		"one swing costs exactly one turn of recoil",
		"lost_turn_count %d -> %d" % [turns_before, treb.lost_turn_count])
	_check(treb.is_stunned, "and the Trebuchet reads as stunned")

	# The face path is a separate resolver and has to charge the same cost.
	var mgr2: TCGMatchManager = _bare_manager()
	var treb2: TCGCardInstance = _spawn("il_imperial_trebuchet", false, mgr2.board_state)
	treb2.switch_stance(Constants.Stance.ATTACK)
	treb2.prepare_for_combat()
	mgr2._resolve_direct_player_damage(treb2, true)
	_check(treb2.lost_turn_count >= 1, "a swing at the undefended face recoils too",
		"lost_turn_count=%d" % treb2.lost_turn_count)

	# A creature with no RECOIL must be untouched by any of this.
	var mgr3: TCGMatchManager = _bare_manager()
	var plain: TCGCardInstance = _spawn("il_legion_recruit", false, mgr3.board_state)
	var plain_victim: TCGCardInstance = _spawn("il_legion_recruit", true, mgr3.board_state)
	plain.switch_stance(Constants.Stance.ATTACK)
	plain.prepare_for_combat()
	mgr3._resolve_attack(plain, plain_victim)
	_check(plain.lost_turn_count == 0 and not plain.is_stunned,
		"a card without RECOIL is unaffected", "lost_turn_count=%d" % plain.lost_turn_count)


# ---------------------------------------------------------------------------
# 3 · REPAIR
# ---------------------------------------------------------------------------

func _run_repair() -> void:
	print("\n--- 3 · Trebuchet REPAIR (MECH-only restore) ---")
	var board: TCGBoardState = TCGBoardState.new()
	var treb: TCGCardInstance = _spawn("il_imperial_trebuchet", false, board)
	if treb == null:
		return
	_check(treb.definition.living_type == Constants.LivingType.MECH,
		"the Trebuchet is a MECH", "living_type=%d" % treb.definition.living_type)
	_check(HealResolver.resolve_heal(1, treb.definition.living_type) == 0,
		"...so ordinary healing does nothing to it")
	_check(HealResolver.resolve_heal(1, treb.definition.living_type, true) == 1,
		"...and REPAIR is the only thing that reaches it")

	var stats: TCGMatchStats = TCGMatchStats.new()
	treb.switch_stance(Constants.Stance.DEFENSE)
	treb.current_hp = treb.max_hp - 3
	var before: int = treb.current_hp
	TCGUpkeepResolver.run_healing_keywords(board, false, stats)
	_check(treb.current_hp == before + 1, "braced, it restores 1 HP per upkeep",
		"%d -> %d" % [before, treb.current_hp])
	_check(treb.overheal == 0,
		"and it RESTORES rather than growing overheal (the OVERHEAL_PER_TURN behaviour it replaced)",
		"overheal=%d" % treb.overheal)

	# Full HP: the tick is simply worth nothing. It must not bank overheal.
	treb.current_hp = treb.max_hp
	TCGUpkeepResolver.run_healing_keywords(board, false, stats)
	_check(treb.current_hp == treb.max_hp and treb.overheal == 0,
		"a full-HP Trebuchet does not grow past its maximum",
		"hp=%d/%d overheal=%d" % [treb.current_hp, treb.max_hp, treb.overheal])

	# ATTACK stance: it is firing, not repairing.
	treb.switch_stance(Constants.Stance.ATTACK)
	treb.current_hp = treb.max_hp - 3
	var atk_before: int = treb.current_hp
	TCGUpkeepResolver.run_healing_keywords(board, false, stats)
	_check(treb.current_hp == atk_before, "firing, it repairs nothing",
		"%d -> %d" % [atk_before, treb.current_hp])


# ---------------------------------------------------------------------------
# 4 · surfaced_speed sees speed KEYWORDS
# ---------------------------------------------------------------------------

func _run_surfaced_speed() -> void:
	print("\n--- 4 · burrow planner speed projection ---")
	var board: TCGBoardState = TCGBoardState.new()
	var hopper: TCGCardInstance = _spawn("tf_scraphopper", false, board)
	if hopper == null:
		return
	hopper.switch_stance(Constants.Stance.DEFENSE)

	var projected: int = AIBurrowPlanner.surfaced_speed(hopper)
	# The truth: flip it for real, read the engine, flip it back.
	hopper.switch_stance(Constants.Stance.ATTACK)
	var actual: int = hopper.get_effective_speed()
	hopper.switch_stance(Constants.Stance.DEFENSE)

	_check(projected == actual, "projected surfaced speed matches the engine's",
		"projected=%d actual=%d" % [projected, actual])
	_check(projected >= 2,
		"a burrower with a speed keyword projects more than one swing — so it has a sub-turn "
		+ "spare to dive back under", "swings=%d" % projected)


# ---------------------------------------------------------------------------
# 5 · row-aware face screening
# ---------------------------------------------------------------------------

func _run_screening() -> void:
	print("\n--- 5 · row-aware face screening ---")
	var board: TCGBoardState = TCGBoardState.new()
	# AI side: three burrowed Scraphoppers and nothing else.
	var hoppers: Array[TCGCardInstance] = []
	for i: int in 3:
		var h: TCGCardInstance = _spawn("tf_scraphopper", false, board, Constants.BoardRow.FRONT, i)
		if h == null:
			return
		h.switch_stance(Constants.Stance.DEFENSE)
		hoppers.append(h)
	# Player side: one real threat.
	var threat: TCGCardInstance = _spawn("il_royal_general_daniel", true, board, Constants.BoardRow.BACK, 0)
	threat.switch_stance(Constants.Stance.ATTACK)

	_check(AIBurrowPlanner.is_burrowed(hoppers[0]), "the hoppers are underground")
	_check(AIBurrowPlanner.screen_targets(board, false).is_empty(),
		"the AI side presents no legal creature target")
	_check(not board.has_face_blocker(false),
		"an untargetable front line does not block face attacks")

	# Healthy face: hiding is still correct.
	board.set_hp(false, board.get_max_hp(false))
	_check(not AIBurrowPlanner.should_surface_to_screen(hoppers[0], board),
		"at full face HP they stay hidden")

	# Threatened face: one hidden body must surface, because hiding no longer screens the player.
	board.set_hp(false, int(float(board.get_max_hp(false)) * 0.3))
	_check(AIBurrowPlanner.should_surface_to_screen(hoppers[0], board),
		"below the health floor one surfaces to screen",
		"hp=%d/%d incoming=%d" % [board.get_hp(false), board.get_max_hp(false),
			AIBurrowPlanner.incoming_face_damage(board, false)])
	# Once one is up, the others may stay down — one screen is enough.
	hoppers[0].switch_stance(Constants.Stance.ATTACK)
	_check(not AIBurrowPlanner.should_surface_to_screen(hoppers[1], board),
		"a second body is not spent once one is already screening")
	# ...and that surfaced screen must remain exposed while the face is in danger.
	_check(not AIBurrowPlanner.should_reburrow(hoppers[0], board, Constants.AIPersonalityMode.DEFENSIVE),
		"the surfaced body stays up while re-burrowing would expose the face")

	# Shadow Assassin uses the same generic release rule as Scraphopper; the planner has no card-id
	# special case. On an empty enemy board its DIRECT strike is guaranteed free face damage.
	var assassin_board: TCGBoardState = TCGBoardState.new()
	var assassin: TCGCardInstance = _spawn("sl_shadow_assassin", false, assassin_board)
	if assassin != null:
		assassin.switch_stance(Constants.Stance.DEFENSE)
		_check(AIBurrowPlanner.can_release_burrow(assassin),
			"Shadow Assassin is recognized as a releasable untargetable")
		_check(AIBurrowPlanner.should_surface(assassin, assassin_board,
			Constants.AIPersonalityMode.DEFENSIVE, 3),
			"Shadow Assassin surfaces for a free face attack")
