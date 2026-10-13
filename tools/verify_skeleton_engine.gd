## Focused Restless Bones / Cannabilize / Bonehunter engine verification.
##
##   godot --headless --path . --script tools/verify_skeleton_engine.gd -- --no-mods
extends SceneTree

const CoreEnums := preload("res://autoloads/constants/core_enums.gd")
const TCGConst := preload("res://autoloads/constants/tcg_constants.gd")
const MATCH_MANAGER_PATH := "res://icons_tcg/scripts/tcg_match_manager.gd"
const INSTANCE_PATH := "res://icons_tcg/scripts/tcg_card_instance.gd"

var _frames: int = 0
var _fails: int = 0
var _card_db: Node
var _instance_script: GDScript


func _process(_delta: float) -> bool:
	_frames += 1
	if _frames < 2:
		return false
	_run()
	return true


func _check(label: String, condition: bool) -> void:
	print("  %s %s" % ["PASS" if condition else "FAIL", label])
	if not condition:
		_fails += 1


func _mk(card_id: StringName, side: bool) -> Variant:
	return _instance_script.create_from_definition(_card_db.get_card(card_id), side)


func _fresh_match() -> Node:
	var deck: Resource = load("res://shared/data/decks/exotic/mages_guild_elemental_storm.tres")
	var opponent: Resource = load("res://shared/data/decks/exotic/shadow_legion_dark_shadows.tres")
	var personality: Resource = load("res://shared/types/ai_personality.gd").new()
	personality.mode = 0
	personality.difficulty_tier = 2
	var manager: Node = load(MATCH_MANAGER_PATH).new()
	manager.ai_action_delay = 0.0
	manager.turn_time_limit = 0.0
	manager.setup_match(deck, opponent, personality, [CoreEnums.Season.S25], false, 818, false)
	manager.current_phase = TCGConst.TurnPhase.PLAY
	manager.is_player_turn = true
	manager._waiting_for_player_combat = true
	return manager


func _run() -> void:
	_card_db = root.get_node("CardDatabase")
	_instance_script = load(INSTANCE_PATH)
	print("--- verify_skeleton_engine ---")
	var manager: Node = _fresh_match()
	var board: Variant = manager.board_state
	# Recruit Skeleton is a captured live-price scope. Restless Bones must use it even though the
	# card is in the graveyard rather than hand.
	board.turn_spawn_cost_reduction_scopes[true] = [{
		"amount": 1,
		"card_class": TCGConst.CardClass.MINION,
		"subclass": "Skeleton",
	}]
	var warrior: Variant = _mk(&"sl_skeleton_warrior", true)
	board.get_graveyard(true).append(warrior)
	manager.active_spawn_points = 1
	var respawned: bool = manager.request_restless_bones(warrior)
	_check("Recruit Skeleton discounts the base price while retaining the Restless Bones surcharge",
		respawned and manager.active_spawn_points == 0)
	_check("Restless Bones returns its exact card fresh and Sleeping",
		board.get_all_creatures(true).has(warrior)
		and not board.get_graveyard(true).has(warrior)
		and warrior.creature_state == TCGConst.CreatureState.SLEEPING
		and not warrior.has_intrinsic_keyword(&"HASTE"))

	var giant: Variant = _mk(&"sl_giant_skeleton", true)
	var bonehunter: Variant = _mk(&"sl_bonehunter_squatch", true)
	board.place_creature(giant, TCGConst.BoardRow.FRONT, 1, true)
	board.place_creature(bonehunter, TCGConst.BoardRow.BACK, 0, true)
	giant.switch_stance(TCGConst.Stance.DEFENSE)
	var sacrificed_hp: int = warrior.current_hp
	manager._resolve_attack(giant, warrior)
	_check("Cannabilize sacrifices a friendly Skeleton through the graveyard death path",
		board.get_graveyard(true).has(warrior) and not board.get_all_creatures(true).has(warrior))
	_check("Cannabilize adds sacrificed current HP as overhealth",
		giant.overheal == sacrificed_hp and giant.current_hp == giant.max_hp + sacrificed_hp)
	_check("Cannabilize corpse triggers Bonehunter armour",
		bonehunter.overshield == 1 and bonehunter.current_shield == bonehunter.get_effective_shield() + 1)

	# The AI buys the renewable corpse before hand planning, then identifies the Sleeping body as
	# Cannabilize fuel; this is the intended Restless → Cannabilize → Bonehunter loop.
	manager.active_spawn_points = 1
	manager._run_ai_restless_bones(true)
	var ai_fuel: Variant = manager._ai_select_cannibalize_target(giant, true)
	_check("AI respawns discounted Restless fuel and selects it for Cannabilize",
		ai_fuel == warrior and warrior.creature_state == TCGConst.CreatureState.SLEEPING)

	manager.free()
	print("--- verify_skeleton_engine %s (%d failures) ---" % [
		"PASSED" if _fails == 0 else "FAILED", _fails])
	quit(0 if _fails == 0 else 1)
