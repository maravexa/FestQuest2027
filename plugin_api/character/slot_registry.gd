## SlotRegistry — the additive-only registry of equipment SLOTS, their draw/layer ORDER, and the per-slot
## default body-region HIDE MASK. This is the Skyrim biped-slot + hide-bitmask model: an item occupies one
## or more numbered slots, and equipping it hides the base-body regions it replaces (so the body can't poke
## through cloth — see HumanoidBodyMask / BodyRegion).
##
## HARD INVARIANT (frozen Phase 0): slot `bit` numbers are STABLE and ADDITIVE-ONLY — never renumber or
## reuse a freed number; a retired slot is marked `deprecated`, not deleted. `layer` sets paint/draw order
## (higher = outer, drawn/resolved later). The hide masks reuse the existing `BodyRegion` vocabulary so the
## whole outfit stack speaks ONE region language. registry_validation.gd enforces additivity vs a snapshot.
##
## `default_hide` is a SUGGESTION baked into the slot; a concrete OutfitItem carries its own `hide_mask`
## (it may hide more or less than its slot's default — e.g. a midriff-baring top in the BODY slot).
class_name SlotRegistry

## A slot descriptor.
##   id           : StringName — stable semantic key (additive-only).
##   bit          : int        — stable slot index, also the bit position for a packed occupancy mask.
##   display_name : String     — UI label, free to edit.
##   layer        : int        — draw/resolve order; higher = outer (resolved on top).
##   default_hide : int        — BodyRegion bitmask of base-body regions this slot typically replaces.
##   deprecated   : bool       — retired slot, kept for back-compat, hidden from new UIs.
const ENTRIES: Array[Dictionary] = [
	{"id": &"head", "bit": 0, "display_name": "Head", "layer": 40, "default_hide": BodyRegion.HEAD, "deprecated": false},
	{"id": &"hair", "bit": 1, "display_name": "Hair", "layer": 45, "default_hide": BodyRegion.NONE, "deprecated": false},
	{"id": &"face", "bit": 2, "display_name": "Face / Brows", "layer": 46, "default_hide": BodyRegion.NONE, "deprecated": false},
	{"id": &"neck", "bit": 3, "display_name": "Neck / Amulet", "layer": 30, "default_hide": BodyRegion.NONE, "deprecated": false},
	{"id": &"body", "bit": 4, "display_name": "Body / Torso", "layer": 10, "default_hide": BodyRegion.TORSO, "deprecated": false},
	{"id": &"arms", "bit": 5, "display_name": "Arms / Sleeves", "layer": 12, "default_hide": BodyRegion.ARMS, "deprecated": false},
	{"id": &"hands", "bit": 6, "display_name": "Hands / Gloves", "layer": 20, "default_hide": BodyRegion.HANDS, "deprecated": false},
	{"id": &"waist", "bit": 7, "display_name": "Waist / Belt", "layer": 22, "default_hide": BodyRegion.NONE, "deprecated": false},
	{"id": &"legs", "bit": 8, "display_name": "Legs", "layer": 11, "default_hide": BodyRegion.LEGS, "deprecated": false},
	{"id": &"feet", "bit": 9, "display_name": "Feet / Boots", "layer": 21, "default_hide": BodyRegion.FEET, "deprecated": false},
	{"id": &"back", "bit": 10, "display_name": "Back / Cape", "layer": 5, "default_hide": BodyRegion.NONE, "deprecated": false},
	{"id": &"ring_l", "bit": 11, "display_name": "Ring (Left)", "layer": 31, "default_hide": BodyRegion.NONE, "deprecated": false},
	{"id": &"ring_r", "bit": 12, "display_name": "Ring (Right)", "layer": 31, "default_hide": BodyRegion.NONE, "deprecated": false},
	{"id": &"ears", "bit": 13, "display_name": "Ears", "layer": 47, "default_hide": BodyRegion.NONE, "deprecated": false},
	{"id": &"eyes", "bit": 14, "display_name": "Eyes / Visor", "layer": 41, "default_hide": BodyRegion.NONE, "deprecated": false},
]


## All slot ids in registration order (deprecated included).
static func ids() -> Array[StringName]:
	var out: Array[StringName] = []
	for e: Dictionary in ENTRIES:
		out.append(e["id"])
	return out


## The descriptor for `id`, or {} when unknown.
static func entry(id: StringName) -> Dictionary:
	for e: Dictionary in ENTRIES:
		if e["id"] == id:
			return e
	return {}


## The descriptor for slot index `bit`, or {} when unknown.
static func entry_by_bit(bit: int) -> Dictionary:
	for e: Dictionary in ENTRIES:
		if int(e["bit"]) == bit:
			return e
	return {}


static func has_slot(id: StringName) -> bool:
	return not entry(id).is_empty()


static func bit_of(id: StringName) -> int:
	return int(entry(id).get("bit", -1))


static func layer_of(id: StringName) -> int:
	return int(entry(id).get("layer", 0))


static func default_hide_of(id: StringName) -> int:
	return int(entry(id).get("default_hide", BodyRegion.NONE))


static func is_deprecated(id: StringName) -> bool:
	var e: Dictionary = entry(id)
	return not e.is_empty() and bool(e.get("deprecated", false))


## A packed occupancy mask (1 << bit per slot) from a list of slot ids — the cheap conflict test for
## "do these two items fight over a slot": `(mask_a & mask_b) != 0`.
static func pack_occupancy(slot_ids: Array) -> int:
	var mask: int = 0
	for s: Variant in slot_ids:
		var bit: int = bit_of(StringName(str(s)))
		if bit >= 0:
			mask |= (1 << bit)
	return mask


## Slot ids sorted by ascending layer (inner → outer), for resolving a worn stack in paint order. Stable
## for equal layers (registration order preserved).
static func ids_by_layer() -> Array[StringName]:
	var sorted: Array[Dictionary] = ENTRIES.duplicate()
	sorted.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return int(a["layer"]) < int(b["layer"]))
	var out: Array[StringName] = []
	for e: Dictionary in sorted:
		out.append(e["id"])
	return out
