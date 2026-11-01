extends Node
const Geometry = preload("res://icons_tcg/scripts/effects/area_geometry.gd")
const Codec = preload("res://shared/util/custom_card_codec.gd")
var checks := 0
var failures := 0
func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok: failures += 1; push_error(label)
func body(side: bool, hp := 100) -> TCGCardInstance:
	var definition := CardDefinition.new(); definition.hp = hp; definition.attack = 6; definition.defense = 0
	definition.attack_ability = CardAbility.new(); definition.attack_ability.element = Constants.ElementType.PHYSICAL
	definition.attack_ability.attack_type = Constants.AttackType.RANGED
	var card := TCGCardInstance.create_from_definition(definition, side)
	card.creature_state = Constants.CreatureState.AWAKE; card.switch_stance(Constants.Stance.ATTACK)
	return card
func populate(board: TCGBoardState, side: bool) -> void:
	for x in 9: board.place_creature(body(side), Constants.BoardRow.FRONT, x, side)
	for x in 4: board.place_creature(body(side), Constants.BoardRow.BACK, x, side)
func _ready() -> void:
	run.call_deferred()
func run() -> void:
	for side in [true, false]:
		var board := TCGBoardState.new(); populate(board, not side)
		var attacker := body(side); board.place_creature(attacker, Constants.BoardRow.FRONT, 0, side)
		var center: TCGCardInstance = board.get_front_row(not side)[3]
		for spec in [[1,4], [2,7], [3,10]]:
			var entries := Geometry.entries(board, center, Geometry.SPLASH, spec[0])
			check(entries.size() == spec[1], "splash footprint clips non-creature columns radius %d" % spec[0])
			check(entries.all(func(e: Dictionary) -> bool: return e.creature.controller_is_player != side), "same side of target only")
		check(Geometry.entries(board, board.get_front_row(not side)[0], 1, 1).size() == 2, "outer flank splash clipped")
		check(Geometry.entries(board, center, Geometry.FAN, 1, 2, 3).size() == 3, "Fan3 total width")
		for direction in [-1,1]:
			var entries := Geometry.entries(board, center, Geometry.SWEEP, 1, 2, 3, direction)
			check(entries.size() == 3 and entries[1].slot == 3 + direction and entries[2].slot == 3 + 2 * direction, "sweep ordered cells")
		var rng := board.match_rng.state
		for x in 9:
			var target: TCGCardInstance = board.get_front_row(not side)[x]
			var preview := EffectMomentum.preview_chain(attacker, target, 7, board)
			check(preview.size() == (2 if x == 4 else 1 if x in [2,3,5,6] else 0), "momentum behind-only candidates")
		check(board.match_rng.state == rng, "momentum preview never consumes or reveals RNG")
		var middle: TCGCardInstance = board.get_front_row(not side)[4]
		board.match_rng.seed = 4421
		var state := board.match_rng.state
		var result := EffectMomentum.resolve_chain(attacker, middle, 7, board)
		check(result.size() == 1 and result[0].target in [board.get_back_row(not side)[1], board.get_back_row(not side)[2]] and result[0].damage == 7, "center momentum chooses one central Icon")
		result[0].target.current_hp = 100
		board.match_rng.state = state
		var replay := EffectMomentum.resolve_chain(attacker, middle, 7, board)
		check(replay[0].target == result[0].target, "deterministic momentum replay")
		check(board.get_hp(not side) == Constants.PLAYER_MAX_HP, "momentum never damages player")
		var empress: TCGCardInstance = board.get_back_row(not side)[1]
		empress.definition.keywords = [&"UNTARGETABLE_UNTIL_LAST"]; empress.invalidate_printed_keywords(); empress._has_friendly_allies = true
		check(not empress.can_be_targeted_by(side) and Geometry.collateral(empress, side), "Body Double blocks direct selection but permits collateral")
		for pattern in [1,2,3]:
			var manager := TCGMatchManager.new(); manager.board_state = TCGBoardState.new(); populate(manager.board_state, not side)
			var source := body(side); source.definition.attack_ability.damage_pattern = pattern
			source.definition.attack_ability.sweep_decay = 1
			manager.board_state.place_creature(source, Constants.BoardRow.FRONT, 0, side)
			var target: TCGCardInstance = manager.board_state.get_front_row(not side)[3]
			var events: Array[Dictionary] = []
			manager.splash_resolved.connect(func(_a: TCGCardInstance,_p: TCGCardInstance,t: TCGCardInstance,r: Dictionary) -> void: events.append({"target": t,"result": r}))
			manager._resolve_attack(source, target, 0, false, -1)
			check(target.current_hp == 94, "primary damage unchanged")
			check(events.size() == (3 if pattern == 1 else 2), "actual resolver matches footprint")
			for event in events:
				var x := int(manager.board_state.find_card_position(event.target).slot)
				var expected := 3 if pattern == 1 else 6 - (3 - x) if pattern == 2 else 6
				check(event.result.hp_lost == expected, "area damage percentage/decay/equal fan")
				check(event.result.area_pattern == pattern, "presentation receives footprint identity")
			manager.free()

		# Empty cells consume Sweep distance and decay; they are never jumped over for free.
		var gap_board := TCGBoardState.new(); populate(gap_board, not side)
		gap_board.get_front_row(not side)[2] = null
		var gap_center: TCGCardInstance = gap_board.get_front_row(not side)[3]
		var gap_entries := Geometry.entries(gap_board, gap_center, 2, 1, 2, 3, -1)
		check(gap_entries.size() == 2 and gap_entries[1].slot == 1 and gap_entries[1].distance == 2, "Sweep gap costs a hop")
		# Direct custom Specials and their read-only previews share the shape and defenses.
		for shape in [1,2,3]:
			var special_board := TCGBoardState.new(); populate(special_board, not side)
			var definition := CardDefinition.new(); definition.id = &"ui33_custom_area"; definition.card_class = Constants.CardClass.SPECIAL
			definition.special_target_type = Constants.SpecialTarget.SINGLE_ENEMY
			definition.special_ability = CardAbility.new(); definition.special_ability.damage_pattern = shape
			definition.special_ability.damage_modifier = 8; definition.special_ability.sweep_decay = 1
			var special := TCGCardInstance.create_from_definition(definition, side)
			var primary: TCGCardInstance = special_board.get_front_row(not side)[3]
			var before_rng := special_board.match_rng.state
			var preview := SpecialResolver.get_special_preview(definition, primary, special_board, side, -1)
			check(special_board.match_rng.state == before_rng, "Special preview RNG unchanged")
			var resolved := SpecialResolver.resolve_special(special, primary, special_board, side, {"direction": -1})
			check(preview.size() == resolved.targets_hit.size(), "Special preview/commit footprint")
			for i in preview.size(): check(preview[i].amount == resolved.targets_hit[i].damage, "Special preview/commit damage")
		var manager := TCGMatchManager.new(); manager.board_state = TCGBoardState.new()
		var source := body(side); source.definition.keywords = [&"MOMENTUM"]; source.invalidate_printed_keywords()
		var primary := body(not side, 2); primary.current_shield = 1
		var behind := body(not side); behind.current_shield = 1
		var lateral := body(not side)
		manager.board_state.place_creature(source, Constants.BoardRow.FRONT, 0, side)
		manager.board_state.place_creature(primary, Constants.BoardRow.FRONT, 2, not side)
		manager.board_state.place_creature(lateral, Constants.BoardRow.FRONT, 3, not side)
		manager.board_state.place_creature(behind, Constants.BoardRow.BACK, 0, not side)
		manager._resolve_attack(source, primary)
		check(behind.current_hp == 98 and behind.current_shield == 0 and lateral.current_hp == 100, "real kill carries remainder through behind shield only")
		manager.free()
		var direction_board := TCGBoardState.new(); populate(direction_board, not side)
		var sweep := body(side); sweep.definition.attack_ability.damage_pattern = Geometry.SWEEP
		sweep.definition.attack_ability.sweep_distance = 2
		direction_board.place_creature(sweep, Constants.BoardRow.FRONT, 0, side)
		var edge: TCGCardInstance = direction_board.get_front_row(not side)[8]
		var direction_rng := direction_board.match_rng.state
		check(Geometry.best_direction(direction_board, sweep, edge) == -1, "AI Sweep chooses occupied side at right edge")
		check(direction_board.match_rng.state == direction_rng, "AI direction forecast preserves RNG")
		check(Geometry.entries(direction_board, direction_board.get_back_row(not side)[0], Geometry.SPLASH, 1).size() == 3, "back Splash clips identity/support and reaches front")
	var ability := CardAbility.new(); ability.damage_pattern = 2; ability.sweep_distance = 7; ability.sweep_decay = 1; ability.area_radius = 3; ability.fan_width = 5
	var encoded: Dictionary = Codec.ability_to_json(ability)
	var decoded := Codec.ability_from_json(encoded)
	check(decoded.damage_pattern == 2 and decoded.sweep_distance == 7 and decoded.sweep_decay == 1 and decoded.fan_width == 5, "authoring JSON roundtrip")
	check(Codec.ability_from_json({"fan_width": 4}).fan_width == 3, "even fan widths normalize to lower odd width")
	check(encoded.damage_pattern == 2 and encoded.sweep_distance == 7 and encoded.fan_width == 5, "authoring JSON stores shape parameters")
	print("AREA33: %d checks; %d failures" % [checks,failures])
	AudioMgr.request_quit(0 if failures == 0 else 1)
