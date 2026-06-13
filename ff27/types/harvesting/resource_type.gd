## ResourceType — the catalogue of raw materials a HarvestableStructure can drop, plus
## the adapter maps that translate an enum value into the existing ItemDatabase string id
## and a stack amount. Kept as a `class_name` (NOT an autoload, matching the project's
## class-name-per-file convention, e.g. ProfilerGroups) so typed exports can write
## `@export var resource_type: ResourceType.Type`.
##
## Mapping rationale: ItemDatabase has no twig/stick/log items — they are all "wood" of
## increasing magnitude, so TWIG/STICK/LOG map onto "wood" with an amount multiplier
## (1 / 2 / 4). Stone, ores and gems map 1:1 onto their existing item ids. Keeping the
## mapping here (data) and out of the inventory adapter (plumbing) means a new resource
## only needs one edit.
class_name ResourceType
extends RefCounted


enum Type {
	TWIG,
	STICK,
	LOG,
	STONE,
	COPPER_ORE,
	IRON_ORE,
	GOLD_ORE,
	RUBY,
	SAPPHIRE,
	EMERALD,
}


## The ItemDatabase string id a resource type deposits into the inventory.
const ITEM_IDS: Dictionary = {
	Type.TWIG: "wood",
	Type.STICK: "wood",
	Type.LOG: "wood",
	Type.STONE: "stone",
	Type.COPPER_ORE: "copper_ore",
	Type.IRON_ORE: "iron_ore",
	Type.GOLD_ORE: "gold_ore",
	Type.RUBY: "ruby",
	Type.SAPPHIRE: "sapphire",
	Type.EMERALD: "emerald",
}

## How many of the mapped item one unit of this resource is worth. Twigs/sticks/logs are
## "wood" of growing size; everything else is 1:1.
const ITEM_AMOUNTS: Dictionary = {
	Type.TWIG: 1,
	Type.STICK: 2,
	Type.LOG: 4,
}

## Human-readable name for harvest-prompt / flash-message text.
const DISPLAY_NAMES: Dictionary = {
	Type.TWIG: "Twig",
	Type.STICK: "Stick",
	Type.LOG: "Log",
	Type.STONE: "Stone",
	Type.COPPER_ORE: "Copper Ore",
	Type.IRON_ORE: "Iron Ore",
	Type.GOLD_ORE: "Gold Ore",
	Type.RUBY: "Ruby",
	Type.SAPPHIRE: "Sapphire",
	Type.EMERALD: "Emerald",
}


## The ItemDatabase id a resource type deposits into the inventory.
static func item_id_for(t: Type) -> String:
	return ITEM_IDS.get(t, "wood")


## The item-stack multiplier for one unit of this resource (wood scales by size, else 1).
static func amount_for(t: Type) -> int:
	return int(ITEM_AMOUNTS.get(t, 1))


## Display name for prompts and floating "+N" messages.
static func display_name_for(t: Type) -> String:
	return DISPLAY_NAMES.get(t, "Resource")
