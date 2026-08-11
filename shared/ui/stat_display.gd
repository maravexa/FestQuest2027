## StatDisplay — BBCode helpers for color-coded stat text (HP/DMG/SHD/SPD).
## Colors come from Constants.STAT_COLORS — never hardcode the hex values.
class_name StatDisplay


## Wraps text in a BBCode color tag using the shared stat palette.
## stat_key: "hp", "dmg", "shd", or "spd". Unknown keys render white.
static func bbcode(stat_key: String, text: String) -> String:
	var color: Color = Constants.STAT_COLORS.get(stat_key, Color.WHITE)
	return "[color=#%s]%s[/color]" % [color.to_html(false), text]


## The glyph every card view paints in place of a stat the card does not have. A filled dot rather
## than a "0" or a blank, so an empty stat still occupies its slot in the row.
const EMPTY_STAT_GLYPH: String = "●"


## Whether SPD is a real stat on this card class. Only ICON and MINION take combat turns; GEAR and
## SPECIAL never do.
##
## Ask this before displaying SPD rather than testing the number, because the number never reaches
## 0: `TCGCardInstance.get_effective_speed()` floors its result at 1 (a creature always gets at
## least one combat turn, which is what keeps a -2 SPD tattoo from freezing its holder). That floor
## is right for combat and wrong for display — it makes EVERY Gear and Special report a speed of 1
## they can never use, so the usual "0 means empty" rule can never fire for them.
##
## `CardDefinition.speed` also defaults to 1 rather than 0, which hides the same thing one layer
## down on a card that never authored the field.
##
## Nothing is lost by blanking it: a Gear card's `speed` is a bonus it GRANTS its holder, and that
## is already shown where it belongs — as "+1 SPD" in the gear cell (see
## CardDetailCreaturePanel._style_gear_cell) and in GearSlotDisplay when equipped. The top-row stat
## slot is the card's own speed, which for Gear and Specials is genuinely nothing.
static func speed_is_meaningful(card_class: int) -> bool:
	return card_class == Constants.CardClass.ICON or card_class == Constants.CardClass.MINION


## The SPD value a card view should DISPLAY: the real speed for creatures, or 0 for the classes
## that have no speed — which collapses to the empty-stat dot through the usual
## "value == default" rule, with no special-casing needed at the call site.
static func speed_display_value(card_class: int, speed: int) -> int:
	return speed if speed_is_meaningful(card_class) else 0
