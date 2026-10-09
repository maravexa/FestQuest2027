class_name ParticleQuality
extends RefCounted
## Shared interpretation of the per-game Off/Low/Medium/High particle setting.

enum Tier { OFF, LOW, MEDIUM, HIGH }

const DENSITY := [0.0, 0.25, 0.5, 1.0]
const EFFECT_CAP := [0, 24, 64, 192]
const ACTIVE_EFFECT_CAP := [0, 4, 10, 24]

static func tier(game: StringName) -> int:
	if not is_instance_valid(MiniGameSettings) or not MiniGameSettings.has_game(game):
		return Tier.HIGH
	if MiniGameSettings.video_value(game, &"particle_quality") == null:
		return Tier.HIGH
	return clampi(MiniGameSettings.video_index(game, &"particle_quality"), Tier.OFF, Tier.HIGH)

static func enabled(game: StringName) -> bool:
	return tier(game) != Tier.OFF

static func scaled_amount(authored: int, game: StringName, minimum: int = 1) -> int:
	var current := tier(game)
	if current == Tier.OFF:
		return 0
	return mini(EFFECT_CAP[current], maxi(minimum, int(round(authored * DENSITY[current]))))

static func active_effect_cap(game: StringName) -> int:
	return ACTIVE_EFFECT_CAP[tier(game)]

static func apply_to(particles: CPUParticles2D, game: StringName, minimum: int = 1) -> bool:
	var amount := scaled_amount(particles.amount, game, minimum)
	particles.amount = maxi(1, amount) # Godot requires a positive amount even while disabled.
	particles.emitting = amount > 0
	particles.process_mode = Node.PROCESS_MODE_INHERIT if amount > 0 else Node.PROCESS_MODE_DISABLED
	return amount > 0
