## TDFormat — small display-text/color helpers shared across the IconsTD UI.
##
## Centralizes the star-rating string (campaign board, Quick Play list, end-of-match overlay) and
## the Constants enum→label / element→color conversions (preview popup, battle HUD) so they aren't
## hand-rolled — and allowed to drift — in several places. Rarity names come from the shared
## RarityBadge; these cover the IconsTD-specific enums.
##
## Pure static helpers (no state); call as TDFormat.stars_text(2), TDFormat.element_name(el), etc.
class_name TDFormat

## A star rating string, e.g. 2 → "★★☆". `total` sets how many slots are drawn.
static func stars_text(stars: int, total: int = 3) -> String:
	var s: String = ""
	for i: int in range(total):
		s += "★" if i < stars else "☆"
	return s

## Capitalized ElementType label, e.g. "Storm".
static func element_name(element: int) -> String:
	return String(Constants.ElementType.keys()[element]).capitalize()

## Capitalized LivingType label, e.g. "Undead".
static func living_name(living: int) -> String:
	return String(Constants.LivingType.keys()[living]).capitalize()

## Capitalized AttackType label, e.g. "Spell" (a tower's range tier reads off this).
static func attack_type_name(attack_type: int) -> String:
	return String(Constants.AttackType.keys()[attack_type]).capitalize()

## The shared element tint, falling back to a neutral when the element is unknown.
static func element_color(element: int) -> Color:
	return Constants.ELEMENT_COLORS.get(element, Color(0.7, 0.7, 0.8))
