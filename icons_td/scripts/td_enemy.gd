## TDEnemy — a creep walking the path toward the player's base.
##
## Wraps a TCGCardInstance built from a shared CardDefinition, so all of the creep's
## durability and damage interactions reuse the Icons & Minions combat model:
##   * HP / shield / living-type come from the card (via create_from_definition)
##   * incoming tower hits run through TCGCardInstance.resolve_incoming_damage (RESIST,
##     undead physical resist, ANTIDOTE, immunities) then take_damage (shield → HP)
##   * element procs/stacks use EffectElements.apply_element_on_hit
##   * damage-over-time (burn/poison/sanguine), freeze, and shock reuse
##     EffectElements.resolve_element_ticks / resolve_poison_tick on a real-time tick
##
## STORM shock (stun) and FROST freeze are repurposed for TD: a stunned/frozen creep
## halts on the path until the status clears on the next element tick.
class_name TDEnemy
extends RefCounted

## How often (seconds) damage-over-time / freeze / shock ticks resolve, standing in for
## the card game's per-turn END phase.
const TICK_INTERVAL: float = 1.0

var inst: TCGCardInstance = null
## Movement speed along the path, in grid cells per second.
var speed_cells: float = 1.6
var world_pos: Vector2 = Vector2.ZERO

## Path traversal: world-space centre points of each path cell, and the next one to reach.
var _path_points: Array[Vector2] = []
var _target_index: int = 1

## Per-frame slow accumulator (0..1), set by ward bubbles each frame before advance().
var slow_pct: float = 0.0

## Base HP this creep subtracts if it reaches the end (bosses leak more).
var leak_damage: int = 1

var _tick_accum: float = 0.0
var _reached_end: bool = false

func _init(card_def: CardDefinition, path_points: Array[Vector2], move_speed_cells: float, hp_mult: float) -> void:
	inst = TCGCardInstance.create_from_definition(card_def, false)
	# Creeps are never "summoning sick" in TD — they march immediately.
	inst.creature_state = Constants.CreatureState.AWAKE
	inst.turns_until_active = 0
	# Scale durability for wave difficulty.
	if hp_mult != 1.0:
		inst.max_hp = maxi(1, int(round(float(inst.max_hp) * hp_mult)))
		inst.current_hp = inst.max_hp
	_path_points = path_points
	speed_cells = move_speed_cells
	if not _path_points.is_empty():
		world_pos = _path_points[0]
	_target_index = 1

# ---------------------------------------------------------------------------
# Queries
# ---------------------------------------------------------------------------

func is_alive() -> bool:
	return inst != null and inst.is_alive()

func reached_end() -> bool:
	return _reached_end

## Monotonic progress along the path (higher = closer to the base). Used by towers to
## pick the "first" (most advanced) creep in range.
func get_path_progress() -> float:
	return float(_target_index)

func hp_fraction() -> float:
	if inst == null or inst.max_hp <= 0:
		return 0.0
	return clampf(float(inst.current_hp) / float(inst.max_hp), 0.0, 1.0)

func is_halted() -> bool:
	return inst != null and (inst.is_stunned or inst.is_frozen)

## True if the creep currently carries any element stacks (drives a small status tint).
func dominant_status_color(fallback: Color) -> Color:
	if inst == null or inst.element_stacks.is_empty():
		return fallback
	var best_el: int = -1
	var best_n: int = 0
	for el: int in inst.element_stacks:
		if int(inst.element_stacks[el]) > best_n:
			best_n = int(inst.element_stacks[el])
			best_el = el
	if best_el < 0:
		return fallback
	return Constants.ELEMENT_COLORS.get(best_el, fallback)

# ---------------------------------------------------------------------------
# Movement
# ---------------------------------------------------------------------------

## Advances the creep along the path. Returns true the frame it reaches the end.
## cell_size converts the cells/sec speed to pixels/sec.
func advance(delta: float, cell_size: float) -> bool:
	if _reached_end or not is_alive():
		return false
	# Stunned (STORM shock) or frozen (FROST) creeps hold position until the status clears.
	if is_halted():
		return false
	if _target_index >= _path_points.size():
		_reached_end = true
		return true
	var effective_cells: float = speed_cells * (1.0 - clampf(slow_pct, 0.0, 0.95))
	var step: float = effective_cells * cell_size * delta
	var to_target: Vector2 = _path_points[_target_index] - world_pos
	while step > 0.0 and _target_index < _path_points.size():
		var dist: float = to_target.length()
		if dist <= step:
			world_pos = _path_points[_target_index]
			step -= dist
			_target_index += 1
			if _target_index >= _path_points.size():
				_reached_end = true
				return true
			to_target = _path_points[_target_index] - world_pos
		else:
			world_pos += to_target.normalized() * step
			step = 0.0
	return false

# ---------------------------------------------------------------------------
# Combat (reuses the shared damage + element pipeline)
# ---------------------------------------------------------------------------

## Applies one tower hit. Returns {"killed": bool, "damage": int}.
func apply_hit(damage: int, element: Constants.ElementType, is_melee: bool, proc_chance: int, stacks: int) -> Dictionary:
	if not is_alive():
		return {"killed": false, "damage": 0}
	var resolved: Dictionary = inst.resolve_incoming_damage(element, damage, is_melee)
	if resolved.get("immune", false):
		# Negated entirely (e.g. undead vs poison). ROTBORN transmutes it to healing.
		if resolved.has("heal"):
			inst.current_hp = mini(inst.max_hp, inst.current_hp + int(resolved["heal"]))
		return {"killed": false, "damage": 0}
	var dmg: int = int(resolved["damage"])
	var result: Dictionary = inst.take_damage(dmg)
	# Element stacks (burn/poison/frost/storm/hex/shred) apply on hit, independent of the
	# shield-absorbed amount, exactly like the card game.
	if proc_chance > 0:
		EffectElements.apply_element_on_hit(null, inst, element, proc_chance, stacks)
	return {"killed": bool(result["killed"]), "damage": dmg}

## Resolves damage-over-time, freeze, and shock on a real-time tick. Returns true if the
## creep died from a tick (so the engine can credit/clean it up).
func tick_elements(delta: float) -> bool:
	if not is_alive():
		return false
	_tick_accum += delta
	if _tick_accum < TICK_INTERVAL:
		return false
	_tick_accum -= TICK_INTERVAL
	var was_alive: bool = inst.is_alive()
	# Clear last tick's transient halt before re-rolling shock/freeze this tick.
	inst.is_stunned = false
	inst.is_frozen = false
	EffectElements.resolve_element_ticks(inst)   # fire/sanguine/frost/storm
	EffectElements.resolve_poison_tick(inst)     # true damage (bypasses shields)
	EffectElements.decay_all_stacks(inst)
	# Report a death caused by this tick so the engine credits the kill exactly once.
	return was_alive and not inst.is_alive()
