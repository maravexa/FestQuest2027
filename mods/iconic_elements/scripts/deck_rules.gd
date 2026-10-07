extends RefCounted
## Player admission rules; AI and generated in-match cards deliberately use other contracts.

static func family(card: Dictionary) -> int:
	return int(card.get("code", 0)) - (2000 if bool(card.get("upgraded", false)) else 0)

static func validate_cards(cards: Dictionary, ids: Array, require_size: bool = true) -> String:
	if require_size and (ids.size() < 30 or ids.size() > 60):
		return "Elements decks need 30–60 cards."
	var families: Dictionary = {}
	for id: Variant in ids:
		if not id is String or not cards.has(id):
			return "This deck contains a card outside the EtG season."
		var card: Dictionary = cards[id]
		if bool(card.get("token", false)):
			return "%s is generated during play and cannot enter a player deck." % card.name
		if "pillar" in card.get("flags", []):
			continue
		var key := family(card)
		families[key] = int(families.get(key, 0)) + 1
		if int(families[key]) > 6:
			return "Use at most six copies of %s, counting its upgraded form." % card.name
	return ""
