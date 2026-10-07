extends RefCounted
## Commands share the core console renderer but operate only on the EtG collection.
const Collection = preload("res://mods/iconic_elements/scripts/collection_service.gd")

static func run(raw: String, extra_help: Array = []) -> Array:
	if not TCGModContext.elements_enabled() or not DevTools.is_dev_tools_enabled():
		return [_line("Enable Iconic Elements and Dev Tools first.", "error")]
	var parts := raw.trim_prefix("/").strip_edges().split(" ", false)
	if parts.is_empty():
		return [_line("Try /help.", "error")]
	var command := parts[0].to_lower()
	if command in ["help", "etg"]:
		var result: Array = [_line("Iconic Elements commands", "head")]
		for entry: String in ["/cardcollector — add 5 copies of every EtG card", "/deckmaxxing — grant and save original 30–60 card decks", "/ilovemoney <amount> — add Electrum", "/opensesame — all EtG cards, decks and 1,000,000 Electrum"]:
			result.append(_line(entry))
		for entry: Variant in extra_help:
			result.append(_line(str(entry)))
		return result
	if command == "ilovemoney":
		if parts.size() != 2 or not parts[1].is_valid_int() or parts[1].to_int() <= 0 or parts[1].to_int() > 100000000:
			return [_line("Usage: /ilovemoney <1–100000000>", "error")]
		CurrencyMgr.register_currency(Collection.CURRENCY_ID, {"name": "Electrum", "symbol_overlay": "e"})
		if CurrencyMgr.apply_currency_transaction(Collection.CURRENCY_ID, "iconic_elements:dev:" + Crypto.new().generate_random_bytes(16).hex_encode(), parts[1].to_int(), {}, str(ProfileMgr.get_profile_id())) != OK:
			return [_line("Unable to save Electrum grant.", "error")]
		return [_line("Added %s Electrum." % parts[1], "ok")]
	if command not in ["cardcollector", "deckmaxxing", "opensesame"]:
		return [_line("Unknown Iconic Elements command '/%s'. Try /help." % command, "error")]
	var catalog := TCGModContext.elements_catalog()
	var collection := Collection.new()
	collection.configure(catalog)
	if not collection.error.is_empty():
		return [_line(collection.error, "error")]
	if command in ["cardcollector", "opensesame"]:
		var grant: Array = []
		for id: String in catalog.cards:
			if bool(catalog.cards[id].get("token", false)):
				continue
			for _copy: int in range(5):
				grant.append(id)
		if collection.grant_cards(grant) != OK:
			return [_line(collection.error, "error")]
	if command in ["deckmaxxing", "opensesame"]:
		var previous: Dictionary = collection.active_deck()
		for source: Dictionary in catalog.deck_definitions():
			if not source.get("valid", false) or source.cards.size() < 30 or source.cards.size() > 60 or not Collection.Rules.validate_cards(catalog.cards, source.cards).is_empty():
				continue
			var grant: Array = []
			var counts := Collection.count_cards(source.cards)
			for id: String in counts:
				for _copy: int in range(maxi(0, int(counts[id]) - collection.owned_count(id))):
					grant.append(id)
			if collection.grant_cards(grant) != OK:
				return [_line(collection.error, "error")]
			var deck := source.duplicate(true)
			deck.id = "ie_dev_" + str(source.id)
			if collection.save_deck(deck) != OK:
				return [_line(collection.error, "error")]
		if not previous.is_empty():
			collection.set_active_deck(str(previous.id))
	if command == "opensesame":
		if CurrencyMgr.apply_currency_transaction(Collection.CURRENCY_ID, "iconic_elements:dev:" + Crypto.new().generate_random_bytes(16).hex_encode(), 1000000, {}, str(ProfileMgr.get_profile_id())) != OK:
			return [_line("Unable to save Electrum grant.", "error")]
	return [_line("Iconic Elements %s complete." % command, "ok")]

static func _line(value: String, level: String = "info") -> Dictionary:
	return {"text": value, "level": level}
