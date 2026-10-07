extends RefCounted
## Pinned Original Bazaar formula with wiki resource prices (the upstream client has free pillars).
const CURRENCY_ID := "iconic_elements:electrum"
const UPGRADE_COST := 1500

static func purchasable(card: Dictionary) -> bool:
	return not card.is_empty() and not bool(card.get("upgraded", false)) and not bool(card.get("token", false)) and not str(card.get("name", "")).begins_with("Mark of ") and str(card.get("name", "")) != "Relic" and int(card.get("rarity", 0)) <= 4

static func buy_price(card: Dictionary) -> int:
	if not purchasable(card):
		return 0
	if "pillar" in card.get("flags", []):
		return 24 if int(card.code) % 100 == 50 else 6
	var rarity := int(card.get("rarity", 0))
	return 6 * rarity * rarity + maxi(0, int(card.get("cost", 0)))

static func sell_price(card: Dictionary) -> int:
	if card.is_empty() or bool(card.get("token", false)):
		return 0
	if "pillar" in card.get("flags", []):
		if bool(card.get("upgraded", false)):
			return 1156
		return 16 if int(card.code) % 100 == 50 else 4
	var rarity := int(card.get("rarity", 0))
	return 4 * rarity * rarity + maxi(0, int(card.get("cost", 0)))
