extends Node
func _ready() -> void:
	await get_tree().process_frame
	var failures: int = 0
	var paths := ResourceLibrary.list_resource_paths("res://shared/data/decks/s26/exotic/redfang_armada/")
	assert(paths.size() == 3)
	var special_decks: Dictionary = {}
	for path: String in paths:
		var deck: DeckDefinition = load(path)
		if deck.deck_name == "Redfang Raiders":
			if deck.card_ids.count(&"s26_ra_boarding_lancer") != 10 or deck.card_ids.count(&"s26_ra_redfang_lancer") != 10:
				failures += 1
		if deck.deck_name == "Gnashing Fangs":
			if deck.card_ids.count(&"s26_ra_redfang_initiate") != 10 or deck.card_ids.count(&"s26_ra_redfang_corsair") != 10:
				failures += 1
		var result := deck.validate(Constants.DeckMode.STANDARD, CardDatabase)
		var counts: Array[int] = [0, 0, 0, 0]
		var seen_specials: Dictionary = {}
		var gear_types: Dictionary = {}
		var aoe_slots: int = 0
		for id: StringName in deck.card_ids:
			var card: CardDefinition = CardDatabase.get_card(id)
			counts[card.card_class] += 1
			if card.card_class == Constants.CardClass.GEAR:
				var kind: String = card.subclass.to_lower()
				gear_types[kind] = int(gear_types.get(kind, 0)) + 1
			if card.card_class == Constants.CardClass.SPECIAL and card.special_target_type in [Constants.SpecialTarget.ALL_ENEMIES, Constants.SpecialTarget.SPLASH_ENEMY]:
				aoe_slots += 1
			if CardDatabase.get_card(id).card_class == Constants.CardClass.SPECIAL:
				seen_specials[id] = true
		for id: StringName in seen_specials:
			special_decks[id] = int(special_decks.get(id, 0)) + 1
		if gear_types.get("weapon", 0) != 3 or gear_types.get("armor", 0) + gear_types.get("shield", 0) != 2 or gear_types.get("potion", 0) != 2 or gear_types.get("amulet", 0) != 1 or aoe_slots < 4:
			failures += 1
		print("Gear mix: ", gear_types, " AoE/splash SPECIALs: ", aoe_slots)
		if not result.valid or counts != [5, 20, 8, 7]:
			failures += 1
		print(deck.deck_name, ": ", result, " composition=", counts)
	if special_decks.size() != 8:
		failures += 1
	for id: StringName in special_decks:
		if special_decks[id] < 2:
			failures += 1
	print("Eight SPECIAL types each appear in at least two decks: ", failures == 0)
	get_tree().quit(1 if failures else 0)
