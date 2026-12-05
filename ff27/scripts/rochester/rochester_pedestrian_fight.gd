## A short, on-foot retaliation owned by an existing streamed street actor.
## Not a second combat or navigation system: the caller still owns the view,
## hitbox, health, routes, ragdoll and PlayerVitals damage receiver.
extends RefCounted

const LEASH := 9.0
const INTEREST := 12.0
const CHASE_SPEED := 2.10
const START_RANGE := 1.48
const HIT_RANGE := 1.63
const WINDUP := 0.23
const RECOVERY := 0.72
const FLINCH := 0.17
const SOLID_MASK := 1
const MAX_STEP_UP := 0.28
const MAX_STEP_DOWN := 0.37

var anchor: Vector3
var interest := INTEREST
var cooldown := 0.34
var windup_left := 0.0
var alternate := false
var walking := false


func _init(start: Vector3) -> void:
	anchor = start


func hurt() -> void:
	interest = INTEREST
	# The same view shows the flinch. Do not let a cancelled swing deal
	# deferred damage from an animation that is no longer visible.
	windup_left = 0.0
	cooldown = maxf(cooldown,FLINCH)
	walking = false


## Called only from physics, and only for a currently aggro on-foot NPC.
## An invalid/mounted/dead/too-distant target ends the encounter.
func advance(actor: Node3D, view: Node3D, target: CharacterBody3D, dt: float) -> bool:
	walking = false
	interest -= dt
	if interest <= 0.0 or not is_instance_valid(target) or not target.can_receive_rochester_melee() \
			or target.global_position.distance_squared_to(anchor)>LEASH*LEASH:
		return false
	var foot := actor.global_position
	var toward := target.global_position-foot
	var flat := Vector3(toward.x,0.0,toward.z)
	var metres := flat.length()
	if metres>0.02:
		actor.rotation.y=atan2(-flat.x,-flat.z)
	if windup_left>0.0:
		windup_left=maxf(windup_left-dt,0.0)
		if windup_left==0.0:
			# Recheck at contact, not just when starting the telegraph.
			if _can_reach(actor,target,HIT_RANGE):
				target.receive_rochester_melee(OverworldMelee.FIST_BASE_DAMAGE)
			cooldown=RECOVERY
		return true
	cooldown=maxf(cooldown-dt,0.0)
	if _can_reach(actor,target,START_RANGE):
		if cooldown<=0.0:
			var clip := HumanoidClipMap.PUNCH_CROSS if alternate else HumanoidClipMap.PUNCH_JAB
			alternate=not alternate
			if view.play_street_action(clip,WINDUP+0.30):
				windup_left=WINDUP
		return true
	if metres>START_RANGE*0.85 and absf(target.world_feet_y()-foot.y)<1.65:
		var next := foot+flat/metres*minf(dt*CHASE_SPEED,maxf(metres-START_RANGE*0.78,0.0))
		var space := actor.get_world_3d().direct_space_state
		var ground := _ground_step(space,foot,next,target.get_rid())
		if ground.is_finite() and ground.distance_squared_to(anchor)<LEASH*LEASH:
			actor.global_position=ground
			walking=true
	return true


static func _can_reach(actor: Node3D, target: CharacterBody3D, reach: float) -> bool:
	var at := actor.global_position
	var target_at := target.global_position
	var horizontal := Vector2(at.x-target_at.x,at.z-target_at.z)
	return horizontal.length_squared()<=reach*reach and absf(target.world_feet_y()-at.y)<=0.64 \
		and unobstructed(actor.get_world_3d().direct_space_state,at+Vector3.UP*0.92,
			target_at,target.get_rid())


## A body on a different level, or behind real world collision, is not a
## valid melee contact even when the general attack sphere overlaps it.
static func unobstructed(space: PhysicsDirectSpaceState3D, from: Vector3, to: Vector3,
		player_rid: RID) -> bool:
	var blocked:=PhysicsRayQueryParameters3D.create(from,to,SOLID_MASK,[player_rid])
	blocked.hit_from_inside=true
	return space.intersect_ray(blocked).is_empty()


static func _ground_step(space: PhysicsDirectSpaceState3D, from: Vector3, to: Vector3,
		player_rid: RID) -> Vector3:
	# Check ahead as well as the substep so a low wall does not catch the
	# whole actor after its root has already crossed, while a curb is fine.
	var direction: Vector3=(to-from).normalized()
	var push:=direction*0.27
	if not unobstructed(space,from+Vector3.UP*0.52,to+push+Vector3.UP*0.52,player_rid):
		return Vector3.INF
	var ray:=PhysicsRayQueryParameters3D.create(to+Vector3.UP*MAX_STEP_UP,
		to-Vector3.UP*MAX_STEP_DOWN,SOLID_MASK,[player_rid])
	var hit:=space.intersect_ray(ray)
	if hit.is_empty() or (hit.normal as Vector3).y<0.65:
		return Vector3.INF
	return (hit.position as Vector3)+Vector3.UP*0.02
