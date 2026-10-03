## godot --headless tools/verify_s26_refresh.tscn
extends Node

var failures: int = 0
var completed: bool = false

func check(label: String, condition: bool) -> void:
	if not condition:
		failures += 1
		push_error(label)

func _ready() -> void:
	await get_tree().process_frame
	run_checks()
	check("Checks completed", completed)
	print("S26 refresh: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	get_tree().quit(0 if failures == 0 else 1)

func run_checks() -> void:
	for old_id: StringName in CardDatabase.LEGACY_CARD_IDS:
		if not str(old_id).begins_with("s26_"):
			continue
		var resolved: CardDefinition = CardDatabase.get_card(old_id)
		check("Legacy ID resolves: " + str(old_id), resolved != null and resolved.id == CardDatabase.LEGACY_CARD_IDS[old_id])
	var prefixes: Dictionary = {6: "ra", 7: "ca", 8: "ps", 9: "mf", 10: "sh", 11: "gg", 12: "bb"}
	for definition: CardDefinition in CardDatabase.get_all_cards():
		if definition.season != Constants.Season.S26:
			continue
		check("Faction prefix: " + str(definition.id), str(definition.id).begins_with("s26_%s_" % prefixes.get(definition.faction, "INVALID")))
		check("Filename: " + str(definition.id), definition.resource_path.get_file().get_basename() == str(definition.id))
		if definition.card_class in [Constants.CardClass.ICON, Constants.CardClass.MINION]:
			check("S26 creature base SPD is 1: " + str(definition.id), definition.speed == 1)
	# Every bundled S26 deck must keep forty resolvable, canonical card IDs.
	var deck_paths: Array[String] = ResourceLibrary.list_resource_paths("res://shared/data/decks/s26", true)
	deck_paths.append_array(ResourceLibrary.list_resource_paths("res://shared/data/decks/s26_starter_decks", true))
	for path: String in deck_paths:
		var deck: DeckDefinition = load(path)
		check("Deck size: " + path, deck.card_ids.size() == 40)
		for card_id: StringName in deck.card_ids:
			var card: CardDefinition = CardDatabase.get_card(card_id)
			check("Deck entry: " + str(card_id), card != null and card.id == card_id)
			if "redfang" in path and card != null:
				check("Redfang deck faction: " + str(card_id), card.faction == Constants.GuildFaction.REDFANG_ARMADA)
	check("War Priestess art preserved", ResourceLoader.exists("res://assets/concept_art/s26/retired_cards/ra_war_priestess.png"))
	for retired: String in ["venom_blade", "war_priestess", "bloodletter", "special_no_survivors", "boarding_hook"]:
		check("Retired definition removed: " + retired, not FileAccess.file_exists("res://shared/data/cards/s26/redfang_armada/s26_ra_%s.tres" % retired))
	# Remove PARRY entirely: the passive must still halve melee of any element in either stance.
	for card_id: StringName in [&"il_blademaster_rio", &"il_mercenary_charlie"]:
		var definition: CardDefinition = CardDatabase.get_card(card_id).duplicate(true)
		definition.defense_ability = null
		definition.keywords.erase(&"PARRY")
		var creature: TCGCardInstance = TCGCardInstance.create_from_definition(definition, true)
		creature.creature_state = Constants.CreatureState.AWAKE
		for stance: int in [Constants.Stance.ATTACK, Constants.Stance.DEFENSE]:
			creature.stance = stance
			for element: int in [Constants.ElementType.PHYSICAL, Constants.ElementType.FIRE]:
				var events: Array[Dictionary] = []
				check("Duelist halves melee without Parry", DamagePipeline.defense_modifiers(creature, element, 10, true, events, Constants.AttackType.MELEE).damage == 5)
				check("Duelist leaves ranged damage unchanged", DamagePipeline.defense_modifiers(creature, element, 10, false, events, Constants.AttackType.RANGED).damage == 10)
	var hook: CardDefinition = CardDatabase.get_card(&"s26_ra_special_boarding_hook")
	check("Hook is an all-enemy special", hook.card_class == Constants.CardClass.SPECIAL and hook.special_target_type == Constants.SpecialTarget.ALL_ENEMIES)
	check("Hook art resolves", CardDatabase._default_texture_path(hook.id) != "")
	var mixed_casts: int = 0
	var stunned_total: int = 0
	for trial: int in range(100):
		var board: TCGBoardState = TCGBoardState.new()
		board.match_rng.seed = 260928 + trial
		var victims: Array[TCGCardInstance] = []
		for slot: int in range(4):
			var definition: CardDefinition = CardDefinition.new()
			definition.card_name = "Test target"
			definition.hp = 20
			definition.defense = 0
			var victim: TCGCardInstance = TCGCardInstance.create_from_definition(definition, false)
			victim.creature_state = Constants.CreatureState.AWAKE
			board.place_creature(victim, Constants.BoardRow.FRONT, slot, false)
			victims.append(victim)
		var cast: TCGCardInstance = TCGCardInstance.create_from_definition(hook, true)
		var result: Dictionary = SpecialResolver.resolve_special(cast, null, board, true)
		check("Hook deals 3 to each of four enemies", result.total_damage == 12 and result.targets_hit.size() == 4)
		var stunned: int = 0
		for victim: TCGCardInstance in victims:
			check("Victim takes 3 physical damage", victim.current_hp == 17)
			check("Stun lasts exactly one turn", victim.lost_turn_count in [0, 1])
			stunned += victim.lost_turn_count
		stunned_total += stunned
		if stunned > 0 and stunned < 4:
			mixed_casts += 1
	check("Stun rolls independently within each cast", mixed_casts > 50)
	check("Stun probability approximately 50 percent", stunned_total > 160 and stunned_total < 240)
	completed = true
