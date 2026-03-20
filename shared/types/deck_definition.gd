## DeckDefinition — a named list of card IDs that forms a playable deck.
class_name DeckDefinition
extends Resource

@export_group("Identity")
@export var deck_name: String = ""

@export_group("Contents")
## Ordered list of card IDs in this deck.
@export var card_ids: Array[StringName] = []

# ---------------------------------------------------------------------------
# Computed properties
# ---------------------------------------------------------------------------

## Returns a Vector3i counting [Living, Undead, Mech] cards in the deck.
## Requires access to CardDatabase autoload.
func get_type_vector(card_db: Node) -> Vector3i:
	var vec: Vector3i = Vector3i.ZERO
	for cid: StringName in card_ids:
		var card: CardDefinition = card_db.get_card(cid)
		if card == null:
			continue
		match card.living_type:
			Constants.LivingType.LIVING:
				vec.x += 1
			Constants.LivingType.UNDEAD:
				vec.y += 1
			Constants.LivingType.MECH:
				vec.z += 1
	return vec

## Returns the normalized type composition as a Vector3 (ratios summing to 1.0).
func get_normalized_vector(card_db: Node) -> Vector3:
	var iv: Vector3i = get_type_vector(card_db)
	var total: int = iv.x + iv.y + iv.z
	if total == 0:
		return Vector3.ZERO
	return Vector3(float(iv.x), float(iv.y), float(iv.z)) / float(total)

## Returns an Array of unique Constants.Season values present in the deck.
func get_season_set(card_db: Node) -> Array:
	var seasons: Array = []
	for cid: StringName in card_ids:
		var card: CardDefinition = card_db.get_card(cid)
		if card == null:
			continue
		if card.season not in seasons:
			seasons.append(card.season)
	return seasons

## Returns true if the deck's card count is within [min_cards, max_cards].
func is_legal(min_cards: int, max_cards: int) -> bool:
	var count: int = card_ids.size()
	return count >= min_cards and count <= max_cards
