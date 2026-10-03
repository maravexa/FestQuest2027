## AttackPreview — typed result of TCGMatchManager.preview_attack(): the
## non-destructive, RNG-free prediction of attacker hitting target that
## drives the hover damage preview (square highlight + tracer + number).
class_name AttackPreview
extends RefCounted

## The attack element (for tracer color).
var element: Constants.ElementType = Constants.ElementType.PHYSICAL
## True when this attack would heal the target instead of damaging it.
var is_heal: bool = false

## True when a HEAL-element attack would restore an enemy's HP. The UI warns before commitment.

var heals_enemy: bool = false
## True when fully negated (ROTBORN / FIRE_IMMUNE / MECH heal).
var immune: bool = false
## Full post-resist damage (drives SPLASH math). For heals: the capped heal.
var damage: int = 0
## Damage actually landed on the target (capped at shield+HP, or the capped
## heal amount); used for the heal tracer and as the primary attack tracer
## only when MOMENTUM carries the overkill onward. Otherwise the tracer shows
## `damage` (the full post-resist punch, including wasted overkill).
var dealt: int = 0
## Damage prevented by resistances (0 if none).
var resisted: int = 0
## True if the damage would drop the target to 0 HP.
var kills: bool = false
## Leftover damage past the target's shield+HP (for momentum).
var overkill: int = 0

## Independent retaliation components: source, damage, chance (percent), element,
## attack_type. A possible parry and a guaranteed ward must never share one chance.
var return_components: Array[Dictionary] = []
## Legacy single-component summary. Mixed components have no single damage identity
## or chance: consumers must read return_components instead (these remain zero).
var return_damage: int = 0
var return_damage_chance: int = 0
var return_element: Constants.ElementType = Constants.ElementType.PHYSICAL
var return_attack_type: int = -1
## A ward's status rider is separate from its damage component.
var return_pip_element: int = -1
var return_pip_count: int = 0
var return_pip_chance: int = 0
var return_pip_attack_type: int = -1


func add_return_component(source: String, amount: int, chance: int,
		component_element: Constants.ElementType, attack_type: int) -> void:
	if amount <= 0 or chance <= 0:
		return
	return_components.append({"source": source, "damage": amount, "chance": chance,
		"element": component_element, "attack_type": attack_type})
	if return_components.size() == 1:
		return_damage = amount
		return_damage_chance = chance
		return_element = component_element
		return_attack_type = attack_type
	else:
		return_damage = 0
		return_damage_chance = 0
		return_element = Constants.ElementType.PHYSICAL
		return_attack_type = -1
