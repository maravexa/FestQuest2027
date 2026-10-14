class_name ParticleQuality
extends RefCounted
## Shared interpretation of the per-game Off/Low/Medium/High particle setting.

enum Tier { OFF, LOW, MEDIUM, HIGH }

const DENSITY := [0.0, 0.25, 0.5, 1.0]
const EFFECT_CAP := [0, 24, 64, 192]
const ACTIVE_EFFECT_CAP := [0, 4, 10, 24]
static var _tracked: Dictionary = {}

## Bounded cosmetic lifetimes shared by 3D consumers. Empty scope preserves legacy callers.
static func can_spawn(game: StringName) -> bool:
	if game == &"": return true
	if not enabled(game): return false
	var alive: Array = []
	for reference: WeakRef in _tracked.get(game, []):
		var node: Node = reference.get_ref()
		if is_instance_valid(node) and not node.is_queued_for_deletion(): alive.append(reference)
	_tracked[game] = alive
	return alive.size() < active_effect_cap(game)

static func track(node: Node, game: StringName, authored_amount: int = -1) -> void:
	if game == &"" or node == null: return
	if not _tracked.has(game): _tracked[game] = []
	_tracked[game].append(weakref(node))
	var watcher: Node = preload("res://shared/vfx/quality_effect_lifetime.gd").new()
	watcher.game = game
	watcher.authored_amount = authored_amount
	node.add_child(watcher)

static func is_within_budget(node: Node, game: StringName) -> bool:
	var count := 0
	for reference: WeakRef in _tracked.get(game, []):
		var live: Node = reference.get_ref()
		if not is_instance_valid(live) or live.is_queued_for_deletion(): continue
		if live == node: return count < active_effect_cap(game)
		count += 1
	return false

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
