## IBDamageModel — per-fighter damage accumulator + knockback math for the Icon Brawl platform fighter.
##
## Smash-style: a fighter has no shrinking HP bar; instead it accumulates a `damage_percent` that makes
## every hit knock it FARTHER. There is no "death by damage" — a fighter is KO'd ONLY when it is launched
## past the stage's blast bounds (off the screen). The shield ring (IBShieldRing) is a separate,
## regenerating layer that soaks a hit before damage accrues; once shield is gone, hits land on the percent.
##
## The accumulated percent is read as one of five equidistant "zones" between 0 and the red-zone threshold
## (`card.hp * 10`): BLUE (fresh) → GREEN → YELLOW → ORANGE → RED (final danger zone). Each zone scales
## knockback up — a hit in the BLUE zone barely nudges, a hit in the RED zone launches at 10× — so as a
## fighter accrues damage it flies farther per hit until a clean hit carries it off the screen. The HUD
## tints its percent readout with the same `zone_color()` so the player can read the danger at a glance.
##
## Pure math + state (no scene tree). The fighter owns one of these and asks it for knockback per hit.
class_name IBDamageModel
extends RefCounted

## Knockback (world units of launch impulse) a 1-strength hit imparts in the BLUE (fresh) zone. Real
## knockback scales up from here with the hit's strength AND the current zone multiplier.
const BASE_KNOCKBACK: float = 1.8

## Per-zone knockback multipliers, indexed by zone_index() (BLUE..RED). They rise linearly from 1× in the
## blue zone to 10× in the red zone (the "final danger zone" launch), so each colour the percent passes
## through hits noticeably harder than the last.
const ZONE_KNOCKBACK_MULT: Array[float] = [1.0, 3.25, 5.5, 7.75, 10.0]
## Number of zones (matches ZONE_KNOCKBACK_MULT / the colour stops). The first four split [0, threshold)
## into equal quarters; the fifth (RED) is everything at/above the threshold.
const ZONE_COUNT: int = 5

## Accumulated damage percent (Smash's "120%"). Rises with every hit that lands on the body; cleared on
## respawn. Never negative.
var damage_percent: float = 0.0
## The red-zone threshold for THIS fighter: card.hp * 10 (set in configure). Reaching it = the RED zone.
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
## readout and knockback is at its 10× peak.
func is_red_zone() -> bool:
	return zone_index() >= ZONE_COUNT - 1


## Which colour zone the fighter is in right now (0 = BLUE/fresh .. 4 = RED/danger). The lower four zones
## split [0, red_zone_threshold) into equal quarters; the top zone is everything past the threshold.
func zone_index() -> int:
	var frac: float = damage_percent / maxf(red_zone_threshold, 0.001)
	return clampi(int(floor(frac * float(ZONE_COUNT - 1))), 0, ZONE_COUNT - 1)


## The HUD colour for the current zone: blue → green → yellow → orange → red as damage climbs.
func zone_color() -> Color:
	match zone_index():
		0:
			return Color(0.32, 0.58, 1.0)   # blue — fresh
		1:
			return Color(0.34, 0.90, 0.42)  # green
		2:
			return Color(1.0, 0.90, 0.22)   # yellow
		3:
			return Color(1.0, 0.58, 0.12)   # orange
		_:
			return Color(1.0, 0.27, 0.22)   # red — final danger zone


## The knockback multiplier for the current zone (1× blue .. 10× red).
func zone_knockback_mult() -> float:
	return ZONE_KNOCKBACK_MULT[zone_index()]


## The knockback impulse magnitude a hit of `hit_strength` produces against THIS fighter right now:
## the base impulse, scaled by the hit's strength and by the current zone multiplier. There is no
## damage-threshold instant KO — a fighter is KO'd purely by being launched past the blast bounds, so a
## red-zone hit flies 10× as far (typically off the screen) while a blue-zone hit barely moves it.
func knockback_for(hit_strength: float) -> float:
	return BASE_KNOCKBACK * maxf(hit_strength, 1.0) * zone_knockback_mult()
