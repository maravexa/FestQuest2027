## AttackPreview — typed result of TCGMatchManager.preview_attack(): the
## non-destructive, RNG-free prediction of attacker hitting target that
## drives the hover damage preview (square highlight + tracer + number).
class_name AttackPreview
extends RefCounted

## The attack element (for tracer color).
var element: Constants.ElementType = Constants.ElementType.PHYSICAL
## True when this attack would heal the target instead of damaging it.
var is_heal: bool = false
## True when this attack would heal an ENEMY creature — a HEAL-element attacker (usually one holding
## a heal staff, which overrides its element in ATTACK stance) swinging into a living or mech foe.
## The swing deals no damage and hands the opponent HP. The AI is protected from this by
## TCGMatchManager._choose_heal_element_target(); a human clicking the attack is not, so the hover
## preview warns on it. See docs/S25_EXOTIC_BALANCE_AUDIT.md §2 (lever 1).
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
