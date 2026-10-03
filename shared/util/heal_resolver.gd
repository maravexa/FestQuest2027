## HealResolver — single source of truth for heal/repair effect resolution.
## All three combat engines MUST use this; never duplicate the logic.
class_name HealResolver
extends Node

## Resolves the effective heal amount for a target.
## Returns positive for healing, negative for damage, zero for no effect.
## is_repair: pass true for Repair-type effects (Mech-targeted), false for Heal.
static func resolve_heal(
	base_amount: int,
	target_living_type: Constants.LivingType,
	is_repair: bool = false
) -> int:
	var effect_type: String = "repair" if is_repair else "heal"
	var multiplier: float = Constants.resolve_heal_multiplier(effect_type, target_living_type)
	var amount: float = float(base_amount) * multiplier
	return -ceili(-amount) if amount < 0.0 else int(amount)
