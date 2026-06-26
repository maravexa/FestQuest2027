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


## Gather this frame's connects, then arbitrate clash / priority / counter-hit + hit-stop.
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
			if attacker.has_hit_this_swing(target):
				continue
			if _overlaps(hb, target):
				connects.append({"attacker": attacker, "target": target, "hb": hb})
	if not connects.is_empty():
		_resolve(connects)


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


## Apply `attacker`'s hitbox `hb` to `target`: route damage / knockback into take_hit (which adds the
## counter-hit bonus itself when the target is mid-attack), record the swing connect, freeze both parties
## with hit-stop, and ping the controller for the connect FX.
func _apply_hit(attacker: IBFighter, hb: Dictionary, target: IBFighter) -> void:
	var is_counter: bool = target.is_in_attack()
	target.take_hit(hb["strength"], hb["knock_dir"], hb["knock_scale"])
	attacker.mark_hit(target)
	var stop: float = _hitstop_for(float(hb["strength"]), is_counter)
	attacker.apply_hitstop(stop)
	target.apply_hitstop(stop)
	if match_ctrl != null and match_ctrl.has_method("on_hit_connected"):
		match_ctrl.on_hit_connected(hb["world_pos"], int(hb["element"]), is_counter)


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


## True when `hb` (an attacker's live hitbox) reaches `target`'s torso point (+0.5 fudge for body width).
func _overlaps(hb: Dictionary, target: IBFighter) -> bool:
	var world_pos: Vector3 = hb["world_pos"]
	var target_point: Vector3 = target.global_position + Vector3(0.0, 0.9, 0.0)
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
