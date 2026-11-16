## Deck save policy and resource construction, independent of editor controls and layout.
extends RefCounted

const DECK_SIZE: int = 40
const MAX_ICONS: int = 6
const MAX_MINIONS: int = 20

static func blockers(deck_name: String, card_ids: Array[StringName], xl: bool,
		card_db: Node, owned_count: Callable) -> Array[String]:
	var out: Array[String] = []
	# Shared by the live Save gate and its action handler; report the missing name first.
	if deck_name.strip_edges().is_empty():
		out.append("Give the deck a name.")
	var count: int = card_ids.size()
	var limit: int = DECK_SIZE * (2 if xl else 1)
	if count != limit:
		out.append("A%s deck must have exactly %d cards to save (currently %d)." % [
			"n XL" if xl else "", limit, count])
	if _count_class(card_ids, card_db, Constants.CardClass.ICON) > (MAX_ICONS * (2 if xl else 1)):
		out.append("A deck can hold at most %d Icons." % (MAX_ICONS * (2 if xl else 1)))
	if _count_class(card_ids, card_db, Constants.CardClass.MINION) > (MAX_MINIONS * (2 if xl else 1)):
		out.append("A deck can hold at most %d Minions." % (MAX_MINIONS * (2 if xl else 1)))

	var probe: DeckDefinition = DeckDefinition.new()
	probe.card_ids = card_ids.duplicate()
	var result: Dictionary = probe.validate((Constants.DeckMode.XL if xl else Constants.DeckMode.STANDARD), card_db)
	for error: String in result.get("errors", []):
		# Size is reported above against the builder's own limit, in the builder's words.
		if not error.begins_with("Deck size"):
			out.append(error)

	# Ownership: name the cards the collection cannot cover, not just that something is short.
	var needed: Dictionary = {}
	for cid: StringName in card_ids:
		needed[cid] = int(needed.get(cid, 0)) + 1
	var short: Array[String] = []
	for cid: StringName in needed:
		var owned: int = int(owned_count.call(cid))
		if int(needed[cid]) <= owned:
			continue
		var card: CardDefinition = card_db.get_card(cid)
		var label: String = card.card_name if card != null else String(cid)
		short.append("%s (needs %d, own %d)" % [label, int(needed[cid]), owned])
	if not short.is_empty():
		short.sort()
		var listed: String = ", ".join(short.slice(0, 3))
		if short.size() > 3:
			listed += " and %d more" % (short.size() - 3)
		out.append("You don't own enough copies: %s." % listed)
	return out

static func _count_class(ids: Array[StringName], card_db: Node, card_class: int) -> int:
	var count: int = 0
	for id: StringName in ids:
		var card: CardDefinition = card_db.get_card(id)
		if card != null and card.card_class == card_class:
			count += 1
	return count

static func build_deck(deck_name: String, ids: Array[StringName], portrait: StringName = &"", campaign_difficulty: int = 0) -> DeckDefinition:
	var deck := DeckDefinition.new()
	deck.deck_name = deck_name.strip_edges()
	deck.card_ids = ids.duplicate()
	deck.profile_card_id = portrait
	deck.campaign_difficulty = campaign_difficulty
	return deck

## Core decks retain authored metadata and portrait selection; developer edits have no composition cap.
static func save_core(path: String, deck_name: String, ids: Array[StringName]) -> Dictionary:
	if path.is_empty() or deck_name.strip_edges().is_empty():
		return {"error": ERR_INVALID_PARAMETER}
	var existing: DeckDefinition = load(path) as DeckDefinition if ResourceLoader.exists(path) else null
	var deck: DeckDefinition = existing.duplicate(true) if existing != null else DeckDefinition.new()
	deck.deck_name = deck_name.strip_edges()
	deck.card_ids = ids.duplicate()
	var error: Error = ResourceSaver.save(deck, path)
	if error == OK and existing != null:
		existing.deck_name = deck.deck_name
		existing.card_ids = deck.card_ids.duplicate()
		deck = existing
	return {"error": error, "deck": deck}
