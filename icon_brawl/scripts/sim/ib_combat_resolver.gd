## IBCombatResolver — central per-frame hit resolution for an Icon Brawl match.
##
## Each fighter advances a STARTUP → ACTIVE → RECOVERY state machine and, only while ACTIVE, publishes a
## `live_hitbox` describing where its strike currently reaches. This resolver runs once per physics frame
## AFTER the fighters have advanced (a higher process priority), and arbitrates the whole frame at once:
##
##   1. Gather every "connect" — an attacker's live hitbox overlapping a target it hasn't hit this swing.
##   2. Resolve mutual connects (both fighters' hitboxes reaching each other) by **priority**: equal → a
##      **clash** (both swings cancel and bounce, no damage); unequal → the higher-priority move wins and the
##      lower-priority attacker eats the hit (its swing is interrupted before it lands).
##   3. Apply the remaining one-way hits. A hit on a fighter that is itself mid-attack is a **counter-hit**
##      (take_hit adds the bonus); every hit freezes BOTH parties with **hit-stop** so the impact reads.
##
## Gathering before applying keeps it order-independent (applying a hit interrupts the victim's own attack,
## which would otherwise retroactively cancel an equally-live hitbox depending on array order).
##
## A dodging target's i-frames make a strike (or grab) pass through. take_hit reports whether the hit was a
## clean HIT, a BLOCKED hit (shield soak → shieldstun) or a shield BREAK, and this resolver picks the FX /
## hit-stop accordingly. After strikes, a second pass resolves GRABS (which beat shields and throw) — run
## last so a strike that interrupts a grab attempt wins ("attack beats grab").
##
## Lives inside the match SubViewport (a child of it), so it freezes with the fighters when the match is
## paused. `match_ctrl` is kept untyped to avoid a cyclic class_name dependency with IBMatchController.
class_name IBCombatResolver
extends Node

## Hit-stop (freeze-on-contact) duration: a base freeze plus a scale with the hit's strength, capped, then
## boosted on a counter-hit so a big read freezes longer (juicier). Seconds.
const HITSTOP_BASE: float = 0.04
const HITSTOP_PER_STRENGTH: float = 0.005
const HITSTOP_MAX: float = 0.12
const HITSTOP_COUNTER_MULT: float = 1.6
## A small mutual freeze on a blocked hit (the block's "thud" — shorter than a clean hit).
const HITSTOP_BLOCK: float = 0.05

## The fighters to resolve between (parallel to the controller's roster). Set by configure().
var _fighters: Array[IBFighter] = []
## The IBMatchController (for the on-hit / clash FX hooks). Untyped — see the class note.
var match_ctrl = null


## Wire the resolver to the match. `process_physics_priority` is bumped so this runs AFTER every fighter's
## _physics_process in the same frame (fighters use the default 0), guaranteeing their live hitboxes are
## already up to date for this frame when we read them.
func configure(fighters: Array[IBFighter], controller) -> void:
	_fighters = fighters
	match_ctrl = controller
	process_physics_priority = 100


## Gather this frame's strike connects and arbitrate (clash / priority / counter-hit + hit-stop), then run
## the grab pass. Strikes resolve first so an interrupting strike beats a grab attempt.
func _physics_process(_delta: float) -> void:
	var connects: Array = []
	for attacker: IBFighter in _fighters:
		if not is_instance_valid(attacker) or attacker.is_frozen():
			continue  # a frozen attacker's hitbox is held mid-impact; it doesn't scan for new victims
		var hb: Dictionary = attacker.live_hitbox
		if hb.is_empty():
			continue
		for target: IBFighter in _fighters:
			if target == attacker or not is_instance_valid(target):
				continue
			if target.is_invulnerable() or (match_ctrl != null and match_ctrl.are_allies(attacker, target)):
				continue  # i-frames (a dodge) — the strike passes through and the attacker whiffs
			if attacker.has_hit_this_swing(target):
				continue
			if _overlaps(hb, target):
				connects.append({"attacker": attacker, "target": target, "hb": hb})
	if not connects.is_empty():
		_resolve(connects)
	if match_ctrl != null and match_ctrl.has_method("resolve_projectiles"):
		match_ctrl.resolve_projectiles(self)
		match_ctrl.resolve_spell_fields(_delta, self)
	for fighter: IBFighter in _fighters:
		fighter.tick_grab_hold(_delta)
	_resolve_grabs()


## Arbitrate the gathered connects. Pass 1 settles mutual pairs (clash / priority); pass 2 applies the
## remaining one-way hits.
func _resolve(connects: Array) -> void:
	var handled: Dictionary = {}  # pair_key → true (a mutual pair already settled; skip both directions)

	# Pass 1: mutual connects — the two fighters' hitboxes reach each other this frame.
	for c: Dictionary in connects:
		var a: IBFighter = c["attacker"]
		var b: IBFighter = c["target"]
		var key: String = _pair_key(a, b)
		if handled.has(key):
			continue
		var recip: Dictionary = _find(connects, b, a)
		if recip.is_empty():
			continue  # one-way — handled in pass 2
		handled[key] = true
		var pa: int = int(c["hb"]["priority"])
		var pb: int = int(recip["hb"]["priority"])
		if pa == pb:
			_clash(a, b)
		elif pa > pb:
			_apply_hit(a, c["hb"], b)   # a's higher-priority move wins; b is hit before its move lands
		else:
			_apply_hit(b, recip["hb"], a)

	# Pass 2: remaining one-way connects.
	for c: Dictionary in connects:
		var a: IBFighter = c["attacker"]
		var b: IBFighter = c["target"]
		if handled.has(_pair_key(a, b)):
			continue
		if not is_instance_valid(a) or not is_instance_valid(b):
			continue
		if a.has_hit_this_swing(b):
			continue  # safety (e.g. already consumed by a clash interrupt)
		_apply_hit(a, c["hb"], b)


## Apply `attacker`'s hitbox `hb` to `target` and react to what take_hit reports. A clean HIT freezes both
## with hit-stop (counter-hit when the target was caught mid-attack); a BLOCKED hit gets a small mutual
## freeze (the defender's shieldstun + pushback was applied inside take_hit); a shield BREAK leaves the
## attacker free (no freeze) to punish the daze. Records the swing connect and pings the controller for FX.
func _apply_hit(attacker: IBFighter, hb: Dictionary, target: IBFighter, shot: Node = null) -> bool:
	var world_pos: Vector3 = hb["world_pos"]
	var melee: bool = hb.get("attack_source", &"melee") == &"melee"
	var strength: float = hb["strength"]
	if melee:
		attacker.mark_hit(target)
	if match_ctrl != null and shot == null and match_ctrl.arcane_protects(target, attacker):
		match_ctrl.on_blocked(world_pos)
		return false
	if target.special.parry > 0.0 and melee:
		target.special.parry = 0.0
		if not attacker.is_invulnerable():
			attacker.take_hit(target._attack_strength * 1.45, (attacker.global_position - target.global_position + Vector3.UP * 0.45).normalized(), 1.0, true)
		if match_ctrl != null:
			match_ctrl.on_timed_guard(world_pos)
		return false
	var defense: Dictionary = target.special.absorb(strength, shot != null)
	strength = defense.damage
	if defense.has("ward") and melee:
		var category: int = defense.ward
		attacker.special.apply_ailment(attacker, 0.65 if category == 2 else 0.0, 4.0 if category == 3 else 0.0, 0.0)
	if defense.get("reflect", false) and shot.reflect_from(target):
		if match_ctrl != null:
			match_ctrl.on_timed_guard(world_pos)
		return true
	if strength <= 0.0:
		if match_ctrl != null:
			match_ctrl.on_blocked(world_pos)
		return false
	var warded := defense.has("ward")
	var was_attacking: bool = target.is_in_attack() and not warded
	var launch: Vector3 = hb["knock_dir"]
	if hb.get("radial", false):
		var side := signf(target.global_position.x - attacker.global_position.x)
		launch = Vector3(side, 0.4, 0.0).normalized()
	var result: int = target.take_hit(strength, launch, hb["knock_scale"], false, warded)
	if result == IBFighter.HitResult.TIMED_GUARD:
		attacker.apply_hitstop(0.09)
		if match_ctrl != null and match_ctrl.has_method("on_timed_guard"):
			match_ctrl.on_timed_guard(world_pos)
	elif result == IBFighter.HitResult.BLOCKED:
		attacker.apply_hitstop(HITSTOP_BLOCK)
		target.apply_hitstop(HITSTOP_BLOCK)
		if match_ctrl != null and match_ctrl.has_method("on_blocked"):
			match_ctrl.on_blocked(world_pos)
	elif result == IBFighter.HitResult.BROKEN:
		if match_ctrl != null and match_ctrl.has_method("on_shield_break"):
			match_ctrl.on_shield_break(world_pos)
	else:
		attacker.on_move_landed(int(hb["kind"]))  # stale this move so repeating it hits softer
		attacker.gain_meter_for_dealing(strength)
		var kit: Dictionary = hb.get("kit", {})
		target.special.apply_ailment(target, kit.get("freeze", 0.0), kit.get("burn", 0.0), kit.get("stun", 0.0))
		var stop: float = _hitstop_for(strength, was_attacking)
		attacker.apply_hitstop(stop)
		target.apply_hitstop(stop)
		if match_ctrl != null and match_ctrl.has_method("on_hit_connected"):
			match_ctrl.on_hit_connected(world_pos, int(hb["element"]), was_attacking, hb.get("presentation", {}))
	return false


## Equal-priority clash: both swings cancel and the fighters bounce apart (a mirrored shove), with a brief
## lockout + freeze and no damage. Pings the controller for the clash FX at the midpoint.
func _clash(a: IBFighter, b: IBFighter) -> void:
	var dir: float = signf(a.global_position.x - b.global_position.x)
	if is_equal_approx(dir, 0.0):
		dir = 1.0
	a.clash(dir)
	b.clash(-dir)
	if match_ctrl != null and match_ctrl.has_method("on_clash"):
		var mid: Vector3 = (a.global_position + b.global_position) * 0.5 + Vector3(0.0, 0.9, 0.0)
		match_ctrl.on_clash(mid)


## Resolve every live grab box (a grabber's ACTIVE window) against grabbable targets. A grab beats the
## shield and creates a held pair. In overlapping catches, choose the closest grabbable target.
func _resolve_grabs() -> void:
	for grabber: IBFighter in _fighters:
		if not is_instance_valid(grabber) or grabber.is_frozen():
			continue
		if not grabber.is_grabbing_active():
			continue
		var gb: Dictionary = grabber.live_grabbox
		if gb.is_empty():
			continue
		var nearest: IBFighter
		var distance := INF
		for target: IBFighter in _fighters:
			if target == grabber or not is_instance_valid(target) or (match_ctrl != null and match_ctrl.are_allies(grabber, target)):
				continue
			if target.is_invulnerable() or not target.is_grabbable() or not _overlaps(gb, target):
				continue
			var d := grabber.global_position.distance_squared_to(target.global_position)
			if d < distance:
				nearest = target
				distance = d
		if nearest != null:
			grabber.on_grab_connect(nearest)
			if match_ctrl != null and match_ctrl.has_method("on_grab"):
				match_ctrl.on_grab(gb["world_pos"])


## True when `hb` (an attacker's live hitbox) reaches `target`'s torso point (+0.5 fudge for body width).
func _overlaps(hb: Dictionary, target: IBFighter) -> bool:
	var world_pos: Vector3 = hb["world_pos"]
	var target_point: Vector3 = target.hurt_center()
	return world_pos.distance_to(target_point) <= float(hb["radius"]) + 0.5


## Find the connect with this exact (attacker, target), or an empty Dictionary if there is none.
func _find(connects: Array, attacker: IBFighter, target: IBFighter) -> Dictionary:
	for c: Dictionary in connects:
		if c["attacker"] == attacker and c["target"] == target:
			return c
	return {}


## Order-independent key for a fighter pair (so a→b and b→a map to the same settled pair).
func _pair_key(a: IBFighter, b: IBFighter) -> String:
	var ia: int = a.get_instance_id()
	var ib: int = b.get_instance_id()
	return "%d_%d" % [mini(ia, ib), maxi(ia, ib)]


## Hit-stop duration for a hit of `strength` (boosted on a counter-hit).
func _hitstop_for(strength: float, is_counter: bool) -> float:
	var s: float = clampf(HITSTOP_BASE + strength * HITSTOP_PER_STRENGTH, HITSTOP_BASE, HITSTOP_MAX)
	if is_counter:
		s *= HITSTOP_COUNTER_MULT
	return s
