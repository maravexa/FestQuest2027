extends "res://shared/progression/mini_game_profile_store.gd"
## Profile document owns progression; legacy plugin payloads remain recovery input.
const DECK_SIZE: int = 8

func _init() -> void:
	game_id = &"icon_brawl"
	roster_limit = DECK_SIZE

# Keep the existing profile keys so saved rosters become favorites on first launch.
func get_favorites() -> Array[StringName]:
	return get_deck()


func set_favorites(ids: Array) -> bool:
	return set_deck(ids)


func unlocked_fighters() -> Array[CardDefinition]:
	var cards: Array[CardDefinition] = []
	var favorites := get_favorites()
	for id: StringName in favorites:
		var card := CardDatabase.get_card(id)
		if card != null:
			cards.append(card)
	var eligible: RefCounted = _rules()
	var owned := CardCollectionMgr.get_available_cards(eligible.seasons)
	owned.sort_custom(func(a: CardDefinition, b: CardDefinition) -> bool: return String(a.id) < String(b.id))
	for card: CardDefinition in owned:
		if card.id not in favorites and eligible.accepts(card) and CardCollectionMgr.has_card(card.id):
			cards.append(card)
	return cards
