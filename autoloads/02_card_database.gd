## CardDatabase — loads all CardDefinition .tres files at startup and provides query API.
## This autoload is the read-only source of card schema data.
extends Node

var _cards: Dictionary = {}  # StringName → CardDefinition

func _ready() -> void:
	_load_all_cards()

# ---------------------------------------------------------------------------
# Internal loading
# ---------------------------------------------------------------------------

func _load_all_cards() -> void:
	_scan_directory("res://shared/data/cards/")

func _scan_directory(path: String) -> void:
	var dir: DirAccess = DirAccess.open(path)
	if dir == null:
		push_warning("CardDatabase: cannot open directory '%s'" % path)
		return
	dir.list_dir_begin()
	var entry: String = dir.get_next()
	while entry != "":
		if entry == "." or entry == "..":
			entry = dir.get_next()
			continue
		var full_path: String = path.path_join(entry)
		if dir.current_is_dir():
			_scan_directory(full_path)
		elif entry.ends_with(".tres"):
			var res: Resource = ResourceLoader.load(full_path)
			if res is CardDefinition:
				var card: CardDefinition = res as CardDefinition
				if card.id == &"":
					push_warning("CardDatabase: card at '%s' has no id, skipping" % full_path)
				else:
					_cards[card.id] = card
		entry = dir.get_next()
	dir.list_dir_end()

# ---------------------------------------------------------------------------
# Public API
# ---------------------------------------------------------------------------

## Returns the CardDefinition with the given id, or null if not found.
func get_card(id: StringName) -> CardDefinition:
	return _cards.get(id, null)

## Returns all loaded CardDefinition resources.
func get_all_cards() -> Array[CardDefinition]:
	var result: Array[CardDefinition] = []
	for card: CardDefinition in _cards.values():
		result.append(card)
	return result

## Returns cards matching all provided filters. Pass empty arrays to skip a filter.
## creature_tag: pass &"" to skip tag filtering.
func query(
	seasons: Array,
	rarities: Array,
	creature_tag: StringName = &""
) -> Array[CardDefinition]:
	var result: Array[CardDefinition] = []
	for card: CardDefinition in _cards.values():
		if seasons.size() > 0 and card.season not in seasons:
			continue
		if rarities.size() > 0 and card.rarity not in rarities:
			continue
		if creature_tag != &"" and card.creature_tag != creature_tag:
			continue
		result.append(card)
	return result

## Returns the exotic card associated with a specific Icon character.
func get_exotic_for_character(char_id: StringName) -> CardDefinition:
	for card: CardDefinition in _cards.values():
		if card.is_exotic() and card.unlock_source == char_id:
			return card
	return null

## Returns all cards matching a given creature_tag.
func get_cards_by_creature(tag: StringName) -> Array[CardDefinition]:
	var result: Array[CardDefinition] = []
	for card: CardDefinition in _cards.values():
		if card.creature_tag == tag:
			result.append(card)
	return result
