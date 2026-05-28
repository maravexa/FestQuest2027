## DeckMgr — stores and manages the player's saved decks.
## Extracted from CardCollectionMgr so that card ownership and deck management
## are separate concerns. CardCollectionMgr only tracks owned cards.
extends Node

signal deck_saved(deck: DeckDefinition)
signal deck_deleted(deck_id: StringName)

## Standalone persistence file. Decks saved in the Deck Builder are written here
## immediately so they survive game restarts independent of save slots — mirroring
## how the Card Editor persists custom cards to user://. SaveManager still
## serializes decks into save slots via serialize()/deserialize().
const DECKS_PATH := "user://decks.json"

## All saved decks keyed by deck_name (StringName).
var _decks: Array[DeckDefinition] = []

func _ready() -> void:
	_load_from_disk()

# ---------------------------------------------------------------------------
# Deck mutations
# ---------------------------------------------------------------------------

## Saves a deck. If a deck with the same deck_name already exists it is replaced.
func save_deck(deck: DeckDefinition) -> void:
	if deck == null:
		push_warning("DeckMgr.save_deck: null deck")
		return
	for i: int in range(_decks.size()):
		if _decks[i].deck_name == deck.deck_name:
			_decks[i] = deck
			_save_to_disk()
			deck_saved.emit(deck)
			return
	_decks.append(deck)
	_save_to_disk()
	deck_saved.emit(deck)

## Removes a deck by name.
func delete_deck(deck_name: StringName) -> void:
	for i: int in range(_decks.size()):
		if _decks[i].deck_name == deck_name:
			var removed: DeckDefinition = _decks[i]
			_decks.remove_at(i)
			_save_to_disk()
			deck_deleted.emit(removed.deck_name)
			return

# ---------------------------------------------------------------------------
# Deck queries
# ---------------------------------------------------------------------------

## Returns the deck with the given name, or null if not found.
func get_deck(deck_name: StringName) -> DeckDefinition:
	for deck: DeckDefinition in _decks:
		if deck.deck_name == deck_name:
			return deck
	return null

## Returns all saved decks.
func get_all_decks() -> Array[DeckDefinition]:
	return _decks.duplicate()

## Returns the type vector [Living, Undead, Mech] for a deck.
func get_deck_type_vector(deck: DeckDefinition) -> Vector3i:
	return deck.get_type_vector(CardDatabase)

# ---------------------------------------------------------------------------
# Serialization (called by SaveManager)
# ---------------------------------------------------------------------------

func serialize() -> Dictionary:
	var decks_data: Array = []
	for deck: DeckDefinition in _decks:
		var ids: Array = []
		for cid: StringName in deck.card_ids:
			ids.append(str(cid))
		decks_data.append({"deck_name": deck.deck_name, "card_ids": ids})
	return {"player_decks": decks_data}

func deserialize(data: Dictionary) -> void:
	_decks.clear()
	for deck_data: Dictionary in data.get("player_decks", []):
		var deck: DeckDefinition = DeckDefinition.new()
		deck.deck_name = deck_data.get("deck_name", "")
		for cid: String in deck_data.get("card_ids", []):
			deck.card_ids.append(StringName(cid))
		_decks.append(deck)

# ---------------------------------------------------------------------------
# Standalone disk persistence (independent of save slots)
# ---------------------------------------------------------------------------

func _save_to_disk() -> void:
	var file: FileAccess = FileAccess.open(DECKS_PATH, FileAccess.WRITE)
	if file == null:
		push_warning("DeckMgr: cannot write decks to '%s'" % DECKS_PATH)
		return
	file.store_string(JSON.stringify(serialize(), "\t"))
	file.close()

func _load_from_disk() -> void:
	if not FileAccess.file_exists(DECKS_PATH):
		return
	var file: FileAccess = FileAccess.open(DECKS_PATH, FileAccess.READ)
	if file == null:
		push_warning("DeckMgr: cannot read decks from '%s'" % DECKS_PATH)
		return
	var text: String = file.get_as_text()
	file.close()
	var parsed: Variant = JSON.parse_string(text)
	if parsed is Dictionary:
		deserialize(parsed)
