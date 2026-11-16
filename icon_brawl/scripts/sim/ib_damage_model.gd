## Brawl-local damage and smooth launch growth. Percent is comparable across fighters;
## card HP adds only modest weight, never a low hidden danger threshold.
class_name IBDamageModel
extends RefCounted

const DANGER_PERCENT := 123.0
const ZONE_COUNT := 5
var damage_percent := 0.0
var red_zone_threshold := DANGER_PERCENT
var _weight := 1.0

func configure(card_hp: int) -> void:
	red_zone_threshold = DANGER_PERCENT
	_weight = lerpf(0.92, 1.08, clampf((float(card_hp) - 5.0) / 15.0, 0.0, 1.0))

## Compress TCG attack into a useful fighter range. Default weak/strong/special moves
## deal roughly 3–4.5 / 10–15 / 9–13.5 percent, before charge, stale and counter modifiers.
static func attack_strength(card_attack: int) -> float:
	return 4.5 + 0.3 * clampf(float(card_attack), 1.0, 10.0)

func add_damage(amount: float) -> void:
	if is_finite(amount) and amount > 0.0: damage_percent += amount

func reset() -> void: damage_percent = 0.0
func is_red_zone() -> bool: return damage_percent >= DANGER_PERCENT
func zone_index() -> int:
	return clampi(int(floor(damage_percent / DANGER_PERCENT * 4.0)), 0, ZONE_COUNT - 1)

func zone_color() -> Color:
	return [Color(0.32,0.58,1.0), Color(0.34,0.9,0.42), Color(1.0,0.9,0.22), Color(1.0,0.58,0.12), Color(1.0,0.27,0.22)][zone_index()]

## Cosmetic zone boundaries never introduce jumps in launch strength.
func zone_knockback_mult() -> float:
	return 1.0 + 5.0 * pow(maxf(0.0, damage_percent) / DANGER_PERCENT, 1.7)

## Move strength is sublinear so a charged/counter heavy still matters without
## multiplying raw card attack by a tenfold zone bonus. Stage/angle/DI decide KOs.
func knockback_for(hit_strength: float) -> float:
	var move_force := clampf(sqrt(maxf(0.0, hit_strength) / 12.0), 0.55, 1.8)
	return 6.0 * zone_knockback_mult() * move_force / _weight
