## EIGodAbilityDef — a deity "god ability" derived from a SPECIAL card.
## Wraps a CardDefinition's special_ability into an RTS ground-targeted ability with a cooldown.
## Built at runtime by EIGodAbilities from the faction's SPECIAL cards (not authored as .tres),
## but kept as a Resource so it can be inspected / serialized later.
class_name EIGodAbilityDef
extends Resource

@export var card_id: StringName
@export var display_name: String
## Effect radius on the ground (world units).
@export var radius: float = 6.0
## Positive = damage, negative = heal applied within the radius.
@export var power: int = 20
## Constants.ElementType for proc/DoT flavor via the shared pipeline.
@export var element: int = Constants.ElementType.PHYSICAL
## Cooldown in seconds (design: all god abilities share a 120 s cooldown).
@export var cooldown: float = 120.0
## True heals friendlies in radius; false damages enemies in radius.
@export var is_heal: bool = false
## Civ tier (rarity) at which this ability unlocks (two unlock per level-up).
@export var unlock_tier: int = Constants.Rarity.COMMON
