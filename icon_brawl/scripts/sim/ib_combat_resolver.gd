## IBCombatResolver — central per-frame hit resolution for an Icon Brawl match.
##
## Replaces the old "resolve the hit instantly the moment the button is pressed" path. Each fighter now
## advances a STARTUP → ACTIVE → RECOVERY state machine and, only while ACTIVE, publishes a `live_hitbox`
## describing where its strike currently reaches. This resolver runs once per physics frame AFTER the
## fighters have advanced (a higher process priority), gathers those live hitboxes, and applies each to any
## opposing fighter it overlaps — one connect per swing (the attacker marks whom it has hit).
##
## Pulling resolution into one place is what later phases build on: Phase B adds clash / priority (compare
## two overlapping hitboxes instead of letting both land), counter-hits (striking a fighter still in its
## STARTUP), and hitstop. For Phase A it is a faithful, time-windowed version of the old proximity test.
##
## Lives inside the match SubViewport (a child of it), so it freezes with the fighters when the match is
## paused (the viewport's process_mode is disabled). `match_ctrl` is kept untyped to avoid a cyclic
## class_name dependency with IBMatchController (mirrors IBFighter).
class_name IBCombatResolver
extends Node

## The fighters to resolve between (parallel to the controller's roster). Set by configure().
var _fighters: Array[IBFighter] = []
## The IBMatchController (for the on-hit FX / element flash hook). Untyped — see the class note.
var match_ctrl = null


## Wire the resolver to the match. `process_physics_priority` is bumped so this runs AFTER every fighter's
## _physics_process in the same frame (fighters use the default 0), guaranteeing their live hitboxes are
## already up to date for this frame when we read them.
func configure(fighters: Array[IBFighter], controller) -> void:
	_fighters = fighters
	match_ctrl = controller
	process_physics_priority = 100


## Resolve every live hitbox this frame against every opposing fighter.
func _physics_process(_delta: float) -> void:
	# Snapshot every live hitbox FIRST, then resolve. Applying a hit interrupts the victim's own in-progress
	# attack (clearing its live hitbox), so resolving mid-gather would let array order silently decide a
	# simultaneous trade. Gathering first keeps it order-independent: two attacks whose active windows overlap
	# this frame both land (faithful to the old independent proximity test). Phase B replaces this with real
	# clash / priority — comparing the two hitboxes instead of letting both connect.
	var shots: Array = []
	for attacker: IBFighter in _fighters:
		if not is_instance_valid(attacker):
			continue
		var hb: Dictionary = attacker.live_hitbox
		if not hb.is_empty():
			shots.append({"attacker": attacker, "hb": hb})
	for shot: Dictionary in shots:
		_resolve_hitbox(shot["attacker"], shot["hb"])


## Apply `attacker`'s live hitbox `hb` to any OTHER fighter whose torso falls inside it and that this swing
## has not already hit. Routes strength + knockback into the target's take_hit (its shield soaks, percent
## accrues, knockback launches) and pings the controller for the connect FX.
func _resolve_hitbox(attacker: IBFighter, hb: Dictionary) -> void:
	var world_pos: Vector3 = hb["world_pos"]
	var radius: float = hb["radius"]
	for target: IBFighter in _fighters:
		if target == attacker or not is_instance_valid(target):
			continue
		if attacker.has_hit_this_swing(target):
			continue
		# Torso point of the target (the hitbox is aimed at body height); +0.5 fudge for the body's width.
		var target_point: Vector3 = target.global_position + Vector3(0.0, 0.9, 0.0)
		if world_pos.distance_to(target_point) <= radius + 0.5:
			target.take_hit(hb["strength"], hb["knock_dir"], hb["knock_scale"])
			attacker.mark_hit(target)
			if match_ctrl != null and match_ctrl.has_method("on_hit_connected"):
				match_ctrl.on_hit_connected(world_pos, int(hb["element"]))
