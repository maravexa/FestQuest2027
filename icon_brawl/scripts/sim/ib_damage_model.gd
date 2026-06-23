## IBDamageModel — per-fighter damage accumulator + knockback math for the Icon Brawl platform fighter.
##
## Smash-style: a fighter has no shrinking HP bar; instead it accumulates a `damage_percent` that makes
## every hit knock it FARTHER. There is no "death by damage" — a fighter is KO'd only when knocked past
## the stage's blast bounds. The shield ring (IBShieldRing) is a separate, regenerating layer that soaks
## a hit before damage accrues; once shield is gone, hits land on the percent.
##
## "Red zone" = a danger threshold scaled off the card's base HP (`card.hp * 10`). Past it, the fighter
## is so loaded that ANY hit stronger than a basic weak jab launches it hard enough to be an instant KO
## (knockback is forced past the blast bounds). This is the bootstrap's stand-in for Smash's smooth
## launch-scaling — a clear, readable cliff rather than a tuned curve.
##
## Pure math + state (no scene tree). The fighter owns one of these and asks it for knockback per hit.
class_name IBDamageModel
extends RefCounted

## Knockback (world units of launch impulse) a 1-damage hit imparts at 0% accumulated damage. Real
## knockback scales up from here with both the hit's strength and the accumulated percent.
const BASE_KNOCKBACK: float = 4.0
## How much each accumulated damage-percent point adds to the knockback multiplier (Smash's "the more
## hurt you are, the farther you fly"). At 100% a hit launches ~ (1 + 100*0.012) ≈ 2.2× its base.
const PERCENT_KNOCKBACK_SCALE: float = 0.012
## A hit whose strength is at or below this is a "basic" weak jab — the only thing that does NOT instakill
## in the red zone (so a fighter can still be juggled with jabs but a real hit ends it).
const BASIC_HIT_THRESHOLD: float = 6.0
## The instant-KO launch magnitude applied in the red zone to a non-basic hit (guaranteed past blast bounds).
const INSTA_KO_KNOCKBACK: float = 9999.0

## Accumulated damage percent (Smash's "120%"). Rises with every hit that lands on the body; cleared on
## respawn. Never negative.
var damage_percent: float = 0.0
## The red-zone threshold for THIS fighter: card.hp * 10 (set in configure). Past this, non-basic hits KO.
var red_zone_threshold: float = 100.0


## Configure the red-zone threshold from the fighter's card (hp * 10). Called once at fighter setup.
func configure(card_hp: int) -> void:
	red_zone_threshold = float(maxi(card_hp, 1)) * 10.0


## Add a hit's damage to the accumulator (the body took `amount` after shield). Ignored for amount <= 0.
func add_damage(amount: float) -> void:
	if amount <= 0.0:
		return
	damage_percent += amount


## Reset on respawn (fresh fighter, no accumulated launch).
func reset() -> void:
	damage_percent = 0.0


## True once the fighter is in the red zone (accumulated damage at/above hp*10) — the HUD flashes its
## readout and any non-basic hit becomes an instant KO.
func is_red_zone() -> bool:
	return damage_percent >= red_zone_threshold


## The knockback impulse magnitude a hit of `hit_strength` produces against THIS fighter right now. In
## the red zone, a non-basic hit (stronger than a weak jab) returns the instant-KO magnitude so the
## fighter is guaranteed launched past the blast bounds; otherwise knockback scales with hit strength
## and the accumulated percent.
func knockback_for(hit_strength: float) -> float:
	if is_red_zone() and hit_strength > BASIC_HIT_THRESHOLD:
		return INSTA_KO_KNOCKBACK
	var percent_mult: float = 1.0 + damage_percent * PERCENT_KNOCKBACK_SCALE
	return BASE_KNOCKBACK * maxf(hit_strength, 1.0) * percent_mult * 0.25 + BASE_KNOCKBACK * percent_mult
