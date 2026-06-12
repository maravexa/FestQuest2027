## RarityBadge — shared color/badge/name helpers for the Constants.Rarity
## system (Common/Odd/Rare/Exotic). FF27's ItemDatabase rarities use their own
## palette — pass an explicit color to make_badge for those.
class_name RarityBadge


## Default badge dimensions used by the shop and results lists.
const DEFAULT_BADGE_SIZE: Vector2 = Vector2(18, 72)


## Returns the shared rarity color, falling back to white for unknown values.
static func get_rarity_color(rarity: Constants.Rarity) -> Color:
	return Constants.RARITY_COLORS.get(rarity, Color.WHITE)


## Returns the display name for a rarity ("Common", "Odd", "Rare", "Exotic").
static func get_rarity_display_name(rarity: Constants.Rarity) -> String:
	var keys: Array = Constants.Rarity.keys()
	if rarity >= 0 and rarity < keys.size():
		return str(keys[rarity]).capitalize()
	return "Unknown"


## Builds a ColorRect badge with an explicit color (any rarity system).
static func make_badge(color: Color, badge_size: Vector2 = DEFAULT_BADGE_SIZE) -> ColorRect:
	var badge: ColorRect = ColorRect.new()
	badge.custom_minimum_size = badge_size
	badge.color = color
	return badge


## Builds a ColorRect badge colored by Constants.Rarity.
static func make_rarity_badge(rarity: Constants.Rarity, badge_size: Vector2 = DEFAULT_BADGE_SIZE) -> ColorRect:
	return make_badge(get_rarity_color(rarity), badge_size)
