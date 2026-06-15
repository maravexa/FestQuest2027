## Creature — an ambient, animated four-legged overworld animal (Quaternius "Ultimate Animated
## Animals": Deer / Fox / Stag / Wolf). The visual is the creature's GLB, dressed onto this node by
## ModelMeshBuilder from its SceneAssetRegistry "model" field — exactly the seam the dev build menu,
## the palette thumbnail/ghost previews and the world spawners all route through, so one "model"
## entry flows the art everywhere with no per-creature code.
##
## This script keeps the dressed model ALIVE: it wanders nearby flat ground via a WanderMover (with
## occasional run bursts) and drives a HumanoidAnimator so the shared quadruped rig plays
## Idle / Walk / Gallop matched to its actual speed. The whole node turns to face travel, carrying
## the dressed model with it.
##
## Horses are NOT Creatures (they are rideable — see Horse) but share the same rig, GLB dressing and
## animation approach via attach_gait() below.
##
## Tagged with the NPCs profiler group so the Performance panel attributes its cost. Spawners
## distance-cull + object-shadow it; hand placements in the dev menu stay un-culled like other
## hand-placed objects.
class_name Creature
extends Node3D

## Wander gait shared by all wildlife (a first pass — per-species tuning is a later polish item).
const WALK_SPEED: float = 1.5            # stroll gait (world units/sec)
const RUN_SPEED: float = 6.0             # gallop gait
const RUN_CHANCE: float = 0.25           # chance a given wander leg is run rather than walked
const HOME_RADIUS: float = 24.0          # how far it strays from its spawn home
const STEP_MAX: float = 16.0             # max distance to a new wander target

var _animator: HumanoidAnimator = null
var _last_pos: Vector3 = Vector3.ZERO
var _has_last: bool = false


func _ready() -> void:
	add_to_group(ProfilerGroups.NPCS)
	add_to_group("creature")
	_animator = attach_gait(get_node_or_null("Model") as Node3D, WALK_SPEED, RUN_SPEED)
	# Wander nearby flat ground, occasionally breaking into a run so the Gallop clip plays. The node
	# rotates to face travel (default WanderMover face node = self), turning the dressed model.
	var wander := WanderMover.new()
	wander.move_speed = WALK_SPEED
	wander.run_speed = RUN_SPEED
	wander.run_chance = RUN_CHANCE
	wander.home_radius = HOME_RADIUS
	wander.step_max = STEP_MAX
	add_child(wander)


## Drives the shared rig from the creature's ACTUAL planar speed (measured from its world-position
## delta, so it works whether the WanderMover is moving it or it has frozen off-screen): standing →
## Idle, strolling → Walk, a run burst → Gallop. Cheap — only a clip selection + speed_scale per frame.
func _physics_process(delta: float) -> void:
	if _animator == null or delta <= 0.0:
		return
	var p: Vector3 = global_position
	var speed: float = 0.0
	if _has_last:
		speed = Vector2(p.x - _last_pos.x, p.z - _last_pos.z).length() / delta
	_last_pos = p
	_has_last = true
	_animator.tick(speed, true, 0.0, delta)


## Attaches a HumanoidAnimator to a dressed animal `model` (the GLB node, with its own
## AnimationPlayer + Skeleton3D) and tunes its speed→gait mapping for the slow quadruped gaits, so
## Walk plays while strolling and Gallop (resolved from the rig's "Gallop" clip via HumanoidClipMap's
## RUN keyword) plays during a run. Returns null when `model` is absent or has no AnimationPlayer
## (e.g. a primitive fallback), so callers degrade gracefully. Shared by Creature and Horse.
static func attach_gait(model: Node3D, walk: float, run: float) -> HumanoidAnimator:
	if model == null:
		return null
	var animator: HumanoidAnimator = HumanoidAnimator.attach(model)
	if animator != null:
		# RUN triggers above the midpoint of the two gaits so a walk leg reads as Walk and a run leg
		# as Gallop; the nominal speeds make each clip play at its natural rate at that gait.
		animator.configure_locomotion((walk + run) * 0.5, walk, run)
	return animator
