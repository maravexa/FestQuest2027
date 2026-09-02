## BodyRegion — bit flags naming the regions of a humanoid body a worn outfit can cover / replace.
##
## Pure data + parse helpers, autoload-free, so the outfit data layer (OutfitDefinition / OutfitRegistry),
## the mod loader and the avatar all speak one vocabulary. An OutfitDefinition.hides mask says which
## regions of the BASE body an outfit's parts replace, so the avatar can SUPPRESS that body skin (no
## inner surface left to poke through the cloth) instead of inflating the cloth outward by a magic
## constant. See docs/systems/character/animation.md → "Worn-outfit cloth fit".
class_name BodyRegion

const NONE: int = 0
const HEAD: int = 1 << 0
const TORSO: int = 1 << 1
const ARMS: int = 1 << 2
const HANDS: int = 1 << 3
const LEGS: int = 1 << 4
const FEET: int = 1 << 5

## Everything below the neck — what a full-body outfit replaces. The shipped Modular Fantasy outfits all
## reconstruct this (and ship their own bare-skin where skin shows, e.g. the hands), so they hide it.
const BELOW_NECK: int = TORSO | ARMS | HANDS | LEGS | FEET

## Region-name string → bit, for parsing mod JSON ("torso", "arms", "below_neck", …).
const _BY_NAME: Dictionary = {
	"head": HEAD, "torso": TORSO, "arms": ARMS, "hands": HANDS, "legs": LEGS, "feet": FEET,
	"below_neck": BELOW_NECK, "full": BELOW_NECK, "none": NONE,
}

## Parses a mask from an Array of region-name strings (mod JSON). Unknown names are warned + ignored.
static func from_string_array(names: Variant) -> int:
	var mask: int = NONE
	if names is Array:
		for n: Variant in names:
			var key: String = str(n).strip_edges().to_lower()
			if _BY_NAME.has(key):
				mask |= int(_BY_NAME[key])
			else:
				push_warning("BodyRegion: unknown region '%s' ignored." % key)
	return mask

## The region-name strings for a mask (round-trips from_string_array), for serialising back to JSON.
static func to_string_array(mask: int) -> Array:
	var out: Array = []
	var rest: int = mask
	if (rest & BELOW_NECK) == BELOW_NECK:
		out.append("below_neck")
		rest &= ~BELOW_NECK
	for key: String in ["head", "torso", "arms", "hands", "legs", "feet"]:
		var bit: int = int(_BY_NAME[key])
		if (rest & bit) != 0:
			out.append(key)
	return out

## True when the mask covers any below-neck region — the Tier-1 trigger for the neck-line body clip.
static func hides_below_neck(mask: int) -> bool:
	return (mask & BELOW_NECK) != 0
