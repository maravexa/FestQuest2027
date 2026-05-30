## CardCollectionMgr — tracks which cards the player owns and in what quantities.
## Season filtering happens HERE at the read boundary (invariant #2).
## Deck management has been moved to DeckMgr (autoload #6).
extends Node

signal card_added(card_id: StringName, source: String)
signal card_removed(card_id: StringName)

## Internal storage: StringName → { count: int, source: String, date_acquired: String }
var owned_cards: Dictionary = {}

## Deck whose cards seed a brand-new collection so the deck builder is usable before
## the player has bought anything. (Testing starter: the full "Arcane Academy" deck;
## all other cards stay locked until bought or earned.)
const STARTER_DECK_PATH: String = "res://shared/data/decks/default_decks/arcane_academy.tres"

# ---------------------------------------------------------------------------
# Lifecycle
# ---------------------------------------------------------------------------

func _ready() -> void:
	# Seed a fresh boot with the starter deck. Loading a save calls deserialize(),
	# which clears and replaces this with the saved collection.
	if owned_cards.is_empty():
		grant_starter_collection()

## Grants one copy per card-id occurrence in the starter deck, building the correct
## owned counts (e.g. 5× apprentice flame mage). No-op if the deck can't be loaded.
func grant_starter_collection() -> void:
	var deck: DeckDefinition = load(STARTER_DECK_PATH) as DeckDefinition
	if deck == null:
		push_warning("CardCollectionMgr: could not load starter deck '%s'" % STARTER_DECK_PATH)
		return
	for cid: StringName in deck.card_ids:
		add_card(cid, "starter")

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
# Serialization helpers (called by SaveManager)
# ---------------------------------------------------------------------------

func serialize() -> Dictionary:
	var owned_data: Dictionary = {}
	for id: StringName in owned_cards.keys():
		owned_data[str(id)] = owned_cards[id]
	return {"owned_cards": owned_data}

func deserialize(data: Dictionary) -> void:
	owned_cards.clear()
	if data.has("owned_cards"):
		for key: String in data["owned_cards"].keys():
			owned_cards[StringName(key)] = data["owned_cards"][key]
