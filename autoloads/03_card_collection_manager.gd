## CardCollectionMgr — tracks which cards the player owns, in what quantities,
## and maintains the player's saved decks.
## Season filtering happens HERE at the read boundary (invariant #2).
extends Node

signal card_added(card_id: StringName, source: String)
signal card_removed(card_id: StringName)

## Internal storage: StringName → { count: int, source: String, date_acquired: String }
var owned_cards: Dictionary = {}

## Player-authored decks.
var player_decks: Array[DeckDefinition] = []

# ---------------------------------------------------------------------------
# Card ownership
# ---------------------------------------------------------------------------

## Adds one copy of a card to the collection. Emits card_added.
func add_card(id: StringName, source: String) -> void:
	if owned_cards.has(id):
		owned_cards[id]["count"] += 1
	else:
		owned_cards[id] = {
			"count": 1,
			"source": source,
			"date_acquired": Time.get_date_string_from_system(),
		}
	card_added.emit(id, source)

## Removes one copy of a card. Removes the entry when count reaches 0. Emits card_removed.
func remove_card(id: StringName) -> void:
	if not owned_cards.has(id):
		push_warning("CardCollectionMgr.remove_card: card '%s' not owned" % id)
		return
	owned_cards[id]["count"] -= 1
	if owned_cards[id]["count"] <= 0:
		owned_cards.erase(id)
	card_removed.emit(id)

## Returns true if the player owns at least one copy of the card.
func has_card(id: StringName) -> bool:
	return owned_cards.has(id) and owned_cards[id]["count"] > 0

## Returns the number of copies of a card the player owns.
func get_owned_count(id: StringName) -> int:
	if not owned_cards.has(id):
		return 0
	return owned_cards[id]["count"]

## Returns owned CardDefinitions filtered to the provided season list.
## Pass [Constants.Season.S25] for Act 1, [S25, S26] for Act 2, etc.
func get_available_cards(seasons: Array) -> Array[CardDefinition]:
	var result: Array[CardDefinition] = []
	for id: StringName in owned_cards.keys():
		var card: CardDefinition = CardDatabase.get_card(id)
		if card == null:
			continue
		if card.matches_season_filter(seasons):
			result.append(card)
	return result

# ---------------------------------------------------------------------------
# Deck helpers
# ---------------------------------------------------------------------------

## Returns the type vector [Living, Undead, Mech] for a deck.
func get_deck_type_vector(deck: DeckDefinition) -> Vector3i:
	return deck.get_type_vector(CardDatabase)

# ---------------------------------------------------------------------------
# Serialization helpers (called by SaveManager)
# ---------------------------------------------------------------------------

func serialize() -> Dictionary:
	var decks_data: Array = []
	for deck: DeckDefinition in player_decks:
		var ids: Array = []
		for cid: StringName in deck.card_ids:
			ids.append(str(cid))
		decks_data.append({"deck_name": deck.deck_name, "card_ids": ids})
	var owned_data: Dictionary = {}
	for id: StringName in owned_cards.keys():
		owned_data[str(id)] = owned_cards[id]
	return {
		"owned_cards": owned_data,
		"player_decks": decks_data,
	}

func deserialize(data: Dictionary) -> void:
	owned_cards.clear()
	player_decks.clear()
	if data.has("owned_cards"):
		for key: String in data["owned_cards"].keys():
			owned_cards[StringName(key)] = data["owned_cards"][key]
	if data.has("player_decks"):
		for deck_data: Dictionary in data["player_decks"]:
			var deck: DeckDefinition = DeckDefinition.new()
			deck.deck_name = deck_data.get("deck_name", "")
			for cid: String in deck_data.get("card_ids", []):
				deck.card_ids.append(StringName(cid))
			player_decks.append(deck)
