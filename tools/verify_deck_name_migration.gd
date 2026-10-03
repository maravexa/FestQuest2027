extends Node
func _ready() -> void:
	var manager: Node = load("res://autoloads/06_deck_mgr.gd").new()
	manager.deserialize({"player_decks": [
		{"deck_name": "COMMON - Elemental Storm", "card_ids": ["mg_novice_fire_mage"]},
		{"deck_name": "EXOTIC - Elemental Storm", "card_ids": ["mg_arch_mage_mara"]}
	], "active_deck": "EXOTIC - Elemental Storm"})
	var data: Dictionary = manager.serialize()
	var passed: bool = data.player_decks.size() == 2 \
		and data.player_decks[0].deck_name == "Furious Conflagration" \
		and data.player_decks[1].deck_name == "Furious Conflagration (2)" \
		and data.player_decks[1].card_ids == ["mg_arch_mage_mara"] \
		and data.active_deck == "Furious Conflagration (2)"
	manager.deserialize(data)
	passed = passed and manager.serialize() == data
	manager.free()
	print("Deck name migration: ", "PASS" if passed else "FAIL")
	get_tree().quit(0 if passed else 1)
