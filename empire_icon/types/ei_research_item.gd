## EIResearchItem — one node in an Empire Icon faction's research tree.
##
## Each item is attached to a building (an EIBuildingDef id) at a specific building LEVEL — "every
## building at every level gets a research array". An item can be authored from scratch (CUSTOM) or
## seeded from an existing GEAR / SPECIAL card (which populates its name + art). Researching it grants
## the tunable buffs in `effects`.
##
## Stored as a sub-resource inside EIFactionDef.research_items, so a faction's whole research tree
## round-trips through the Faction / Research-Tree editors' Save-to-Core. The new building+level tree is
## the canonical Empire Icon tech tree (replacing the old gear-card-by-rarity grouping).
class_name EIResearchItem
extends Resource

## Where this item's identity came from.
enum Source {
	CUSTOM = 0,        ## authored from scratch
	GEAR_CARD = 1,     ## seeded from a CardClass.GEAR card
	SPECIAL_CARD = 2,  ## seeded from a CardClass.SPECIAL card
}

## What a research item hangs off: a BUILDING (the original behavior) or an individual UNIT (a unit
## card). Research now attaches to "every building at every level" AND "every unit at every level"; the
## subject kind tells which the building_id / building_level fields below refer to. Defaults to BUILDING
## so every previously-authored item (which had no subject_kind) keeps working unchanged.
enum SubjectKind {
	BUILDING = 0,
	UNIT = 1,
}

@export var id: StringName = &""
## Whether this item is attached to a building or to a unit (see SubjectKind). Additive + defaults to
## BUILDING, so legacy .tres data loads as building research exactly as before.
@export var subject_kind: int = SubjectKind.BUILDING
## The SUBJECT this research hangs off. For a BUILDING subject it is an EIBuildingDef id (e.g.
## &"command_center"); for a UNIT subject it is the unit's CardDefinition id. (The field keeps its
## original name for .tres back-compat; use subject_id() for clarity.)
@export var building_id: StringName = &""
## The subject LEVEL that unlocks this research (1-based). For a building it's the building level; for a
## unit it's the unit's level (1→4, the rarity tiers). Drives which RARITY ROW the item renders on in the
## tech-tree canvas. (Field keeps its original name for back-compat; use subject_level() for clarity.)
@export var building_level: int = 1
## The COLUMN this item occupies within its row (0-based, left→right). The companion to building_level
## (the row): together they place the square on the 2D tree grid. `-1` means "unassigned" — the canvas
## auto-flows such items left→right into the first free columns (so legacy items, and freshly added ones,
## keep the old append-at-the-end behavior). Authored live in the Research Tree Editor by dragging a
## square horizontally, and auto-set when a prerequisite link stacks a dependent under its prerequisite.
@export var column: int = -1
@export var display_name: String = ""
@export var description: String = ""
## How the item was sourced (CUSTOM, or populated from a GEAR / SPECIAL card).
@export var source: int = Source.CUSTOM
## When source != CUSTOM, the card id whose name + art seeded this item ("" for CUSTOM). Also resolves
## the item's icon at display time (CardDatabase.get_card_texture).
@export var source_card_id: StringName = &""
## Optional explicit res:// image path for the icon ("" → fall back to the source card art, then none).
@export var icon_path: String = ""
## Resource cost to research (EILibrary.ResourceKind int → amount). Empty → use the EILibrary default
## for the building level (gear_research_cost by tier).
@export var cost: Dictionary = {}
## Seconds to complete research (0 → EILibrary.RESEARCH_SECONDS default).
@export var research_seconds: float = 0.0
## The tunable buffs applied to friendly units once this item is researched.
@export var effects: Array[EIResearchEffect] = []
## Ids of other research items (same faction + building, strictly lower level) that must be researched
## before this one — the dependency tree authored in the Research Tree Editor. Drawn as connecting lines
## in the editor + the in-match research popup, and ENFORCED in-match: an item with unmet prerequisites
## is locked (excluded from EIFactionState.available_research_items and refused by try_research_item).
@export var prerequisites: Array[StringName] = []


## True when this item is attached to a unit (rather than a building).
func is_unit_subject() -> bool:
	return subject_kind == SubjectKind.UNIT


## The subject id this research hangs off (a building id or a unit card id) — a readable alias for the
## back-compat-named `building_id` field.
func subject_id() -> StringName:
	return building_id


## The subject level (building level, or unit level 1→4) — a readable alias for `building_level`.
func subject_level() -> int:
	return building_level


## Effective research time, falling back to the library default when unset.
func effective_seconds() -> float:
	return research_seconds if research_seconds > 0.0 else EILibrary.RESEARCH_SECONDS


## Effective resource cost, falling back to the library tier default (keyed off building_level) when
## the author left the cost blank.
func effective_cost() -> Dictionary:
	if cost != null and not cost.is_empty():
		return cost
	# Map building level 1..4 onto the civ rarity tiers for the default research cost.
	var tiers: Array = EILibrary.CIV_TIERS
	var idx: int = clampi(building_level - 1, 0, tiers.size() - 1)
	return EILibrary.gear_research_cost(int(tiers[idx]))
