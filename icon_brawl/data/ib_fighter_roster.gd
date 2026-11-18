extends RefCounted
## The built-in S25 pool is shared by LAN admission and unrestricted campaign rolls.

static func is_core_icon(card: CardDefinition) -> bool:
	return card != null and card.card_class == Constants.CardClass.ICON and card.season == Constants.Season.S25 \
		and card.resource_path.begins_with("res://shared/data/cards/s25/")


static func core_icons() -> Array[CardDefinition]:
	return CardDatabase.get_all_cards().filter(is_core_icon)
