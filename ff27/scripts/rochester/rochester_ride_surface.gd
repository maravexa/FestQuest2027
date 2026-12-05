## Use the real streamed collision surfaces, not bare DEM heights or map labels.
extends RefCounted

const ROAD := &"rochester_road_surface"
const GROUND := &"rochester_ground_surface"
const WALK := &"rochester_sidewalk_surface"
# Assign to the actual separate collider of an intentional paved jump.
const JUMP := &"rochester_jump_surface"


static func below(body: CharacterBody3D, point: Vector3, above_m: float, below_m: float, include_walk := false, also_exclude := RID()) -> Dictionary:
	var world := body.get_world_3d()
	if world == null:
		return {}
	var ignored: Array[RID] = [body.get_rid()]
	if also_exclude.is_valid():
		ignored.append(also_exclude)
	var query := PhysicsRayQueryParameters3D.create(point+Vector3.UP*above_m,
		point-Vector3.UP*below_m,1,ignored)
	query.hit_back_faces = false
	var hit := world.direct_space_state.intersect_ray(query)
	if hit.is_empty() or (hit.normal as Vector3).y < 0.66:
		return {}
	var floor_node := hit.collider as Node
	if floor_node == null or not (floor_node.is_in_group(GROUND)
			or floor_node.is_in_group(ROAD) or floor_node.is_in_group(JUMP)
			or (include_walk and floor_node.is_in_group(WALK))):
		return {}
	return hit


static func is_ordinary_road(contact: Node) -> bool:
	return is_instance_valid(contact) and contact.is_in_group(ROAD) and not contact.is_in_group(JUMP)


## A genuine contacted deck outranks terrain peeking through across that same
## roadway. Explicit jump slopes should have their own authored collider.
static func has_ordinary_road_contact(body: CharacterBody3D) -> bool:
	if not body.is_on_floor():
		return false
	var touching_road := false
	for i in body.get_slide_collision_count():
		var contact := body.get_slide_collision(i)
		if contact.get_normal().y < 0.66:
			continue
		var node := contact.get_collider() as Node
		if node != null and node.is_in_group(JUMP):
			return false
		touching_road = touching_road or is_ordinary_road(node)
	if touching_road:
		return true
	# The native floor snap need not expose a last slide contact.
	var center := body.global_position-Vector3.UP*0.18
	var hit := below(body,center,0.19,0.82)
	return not hit.is_empty() and is_ordinary_road(hit.collider as Node)


## A tiny extra recovery for the end of a step that began on real pavement.
## Require a resident actual same-level deck at the start, swept midpoint and
## end. Do not magnetize to adjacent terrain, another deck, or a missing span.
static func can_reseat_ordinary_road(body: CharacterBody3D, before: Vector3, gap_limit: float) -> bool:
	var at := body.global_position-Vector3.UP*0.18
	var origin := before-Vector3.UP*0.18
	var start := below(body,origin,0.15,0.82)
	var finish := below(body,at,0.10,gap_limit)
	if start.is_empty() or finish.is_empty():
		return false
	if not is_ordinary_road(start.collider as Node) or not is_ordinary_road(finish.collider as Node):
		return false
	var start_y: float = start.position.y
	var finish_y: float = finish.position.y
	if absf(finish_y-start_y)>0.38 or at.y-finish_y < -0.015:
		return false
	if Vector2(at.x-origin.x,at.z-origin.z).length_squared() <= 0.04:
		return true
	var half := origin.lerp(at,0.5)
	var middle := below(body,half,0.15,0.65)
	if middle.is_empty() or not is_ordinary_road(middle.collider as Node):
		return false
	return absf(float(middle.position.y)-lerpf(start_y,finish_y,0.5)) <= 0.22


## Return only existing uphill vertical momentum: no upward push may come
## from throttle, wheel graphics, a curb, or the ground-snap release itself.
## Test the actual finite-wheelbase support before the body tracks over a crest.
static func crest_takeoff(body: CharacterBody3D, measured: Vector3, support_lead_m: float,
		acceleration: float) -> float:
	var planar := Vector3(measured.x,0.0,measured.z)
	var speed := planar.length()
	if speed < 5.5 or measured.y < 0.30 or not body.is_on_floor():
		return 0.0
	var normal := body.get_floor_normal()
	var tangent := -normal.dot(planar)/maxf(normal.y,0.66)
	var vertical := minf(tangent,measured.y)
	if vertical < 0.30:
		return 0.0
	var ground := body.global_position-Vector3.UP*0.18
	var now := below(body,ground,0.30,1.45)
	if now.is_empty():
		return 0.0
	var support := now.collider as Node
	var designed_jump := support.is_in_group(JUMP)
	if not designed_jump:
		# Sidewalks and normal deck triangles are not stunt geometry.
		if not support.is_in_group(GROUND) or support.is_in_group(WALK) or has_ordinary_road_contact(body):
			return 0.0
		# A thin terrain overlap above pavement is not an off-road ramp.
		var under := below(body,now.position-Vector3.UP*0.025,0.0,0.26)
		if not under.is_empty() and is_ordinary_road(under.collider as Node):
			return 0.0
	var heading := planar/speed
	# 0.11 s scales with real travel; the lead covers the forward support of
	# the laid-down longitudinal capsule so this works at both wheelbases.
	var distance := support_lead_m+clampf(speed*0.11,0.90,3.85)
	var dt := distance/speed
	var current_y: float = now.position.y
	var line_y := current_y+tangent*dt
	var gravity_y := current_y+vertical*dt-0.5*acceleration*dt*dt
	# Look around the expected road tangent, not a fixed window around today's
	# body height. Rising grades can otherwise move right out of probe range.
	var ahead_position := Vector3(ground.x,line_y,ground.z)+heading*distance
	var ahead := below(body,ahead_position,0.38,3.6)
	if ahead.is_empty():
		return 0.0
	var ahead_normal: Vector3 = ahead.normal
	var next_tangent := -ahead_normal.dot(planar)/maxf(ahead_normal.y,0.66)
	var bent_enough := (tangent-next_tangent)/speed >= 0.022
	# Do not flatten a sampled hard step into a magic ramp. Real surface must
	# both fall away from the tangent and below the predicted free trajectory.
	return vertical if bent_enough and gravity_y-float(ahead.position.y) > 0.055 else 0.0
