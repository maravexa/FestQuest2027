## Narrow headless regression probe for side-symmetric match telemetry and terminal classification.
##
##     godot --headless --path . --script tools/probe_tcg_telemetry_stats.gd
extends SceneTree

const STATS_PATH: String = "res://icons_tcg/scripts/match/tcg_match_stats.gd"

var _frames: int = 0
var _failures: int = 0


func _check(label: String, got: Variant, expected: Variant) -> void:
	if got == expected:
		print("  PASS %-42s = %s" % [label, str(got)])
	else:
		_failures += 1
		printerr("  FAIL %-42s got %s, expected %s" % [label, str(got), str(expected)])


func _process(_delta: float) -> bool:
	_frames += 1
	if _frames < 2:
		return false
	var stats_script: GDScript = load(STATS_PATH)
	var stats: Object = stats_script.new()
	stats.record_healing_for_side(true, 4)
	stats.record_healing_for_side(false, 7)
	stats.record_resisted_for_side(true, 3)
	stats.record_resisted_for_side(false, 5)
	stats.record_gear_equipped("weapon")
	stats.record_gear_equipped("armor", false)
	stats.record_face_damage(true, 9)
	stats.record_face_damage(false, 6)
	stats.record_deckout_damage(true, 2)
	stats.record_deckout_damage(false, 1)
	stats.record_sp_spent(true, 5)
	stats.record_sp_spent(false, 8)
	stats.record_turn_end_economy(true, 3)
	stats.record_turn_end_economy(false, 4)
	stats.record_paid_draw(true)
	stats.record_paid_draw(false)
	stats.record_match_outcome("face_lethal", true, true)
	stats.record_match_outcome("deckout", false, false)
	stats.record_match_outcome("turn_limit", false, true)
	var data: Dictionary = stats.to_dict()

	_check("legacy player healing", data["player_healing"], 4)
	_check("opponent healing", data["opponent_healing"], 7)
	_check("legacy player resistance", data["player_damage_resisted"], 3)
	_check("opponent resistance", data["opponent_damage_resisted"], 5)
	_check("legacy player gear", data["gear_equipped_by_subclass"], {"weapon": 1})
	_check("opponent gear", data["opponent_gear_equipped_by_subclass"], {"armor": 1})
	_check("player face damage", data["player_face_damage_dealt"], 9)
	_check("opponent face damage", data["opponent_face_damage_dealt"], 6)
	_check("player deckout damage", data["player_deckout_damage_taken"], 2)
	_check("opponent deckout damage", data["opponent_deckout_damage_taken"], 1)
	_check("player SP spent", data["player_sp_spent"], 5)
	_check("opponent SP spent", data["opponent_sp_spent"], 8)
	_check("player SP banked at turn end", data["player_sp_banked_at_turn_end"], 3)
	_check("opponent SP banked at turn end", data["opponent_sp_banked_at_turn_end"], 4)
	_check("player turn ends recorded", data["player_turn_ends_recorded"], 1)
	_check("opponent turn ends recorded", data["opponent_turn_ends_recorded"], 1)
	_check("player paid draws", data["player_paid_draws"], 1)
	_check("opponent paid draws", data["opponent_paid_draws"], 1)
	_check("end causes", data["end_causes"], {"face_lethal": 1, "deckout": 1, "turn_limit": 1})
	_check("terminal games", data["first_move_outcomes"]["games"], 3)
	_check("first-mover wins", data["first_move_outcomes"]["first_mover_wins"], 2)
	_check("second-mover wins", data["first_move_outcomes"]["second_mover_wins"], 0)
	_check("timeouts", data["first_move_outcomes"]["timeouts"], 1)

	print("telemetry stats probe: %s" % ("PASS" if _failures == 0 else "FAIL"))
	quit(1 if _failures else 0)
	return true
