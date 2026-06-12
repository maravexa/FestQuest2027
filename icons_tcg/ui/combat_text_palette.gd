## CombatTextPalette — shared color resolution for floating combat text and
## buff/stat preview tokens.
class_name CombatTextPalette
extends RefCounted

## Colour of a floating combat-text number for the given damage element. Used by the live
## combat handlers (attack / splash / momentum results) and the hover damage previews so a
## previewed hit reads exactly like the committed one.
static func floating_text_color(element: Constants.ElementType) -> Color:
	match element:
		Constants.ElementType.PHYSICAL:
			return Color("#947A66")
		Constants.ElementType.FIRE:
			return Color("#FF4400")
		Constants.ElementType.STORM:
			return Color("#FFDD00")
		Constants.ElementType.FROST:
			return Color("#44DDFF")
		Constants.ElementType.POISON:
			return Color("#000000")
		Constants.ElementType.MAGIC:
			return Color("#8822CC")
		Constants.ElementType.SANGUINE:
			return Color("#CC0022")
		Constants.ElementType.HEAL:
			return Color("#44FF44")
		Constants.ElementType.HEX:
			return Color("#AA44FF")
		Constants.ElementType.SHRED:
			return Color("#BB6600")
		_:
			return Color.WHITE
