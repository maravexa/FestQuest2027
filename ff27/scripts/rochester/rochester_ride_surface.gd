## Use the real streamed collision surfaces, not bare DEM heights or map labels.
extends RefCounted


static func below(body: CharacterBody3D, point: Vector3, above_m: float, below_m: float) -> Dictionary:
	var world := body.get_world_3d()
	if world == null:
		return {}
	var query := PhysicsRayQueryParameters3D.create(point+Vector3.UP*above_m,
		point-Vector3.UP*below_m,1,[body.get_rid()])
	query.hit_back_faces = false
	var hit := world.direct_space_state.intersect_ray(query)
	if hit.is_empty() or (hit.normal as Vector3).y < 0.66:
		return {}
	var floor_node := hit.collider as Node
	if floor_node == null or not (floor_node.is_in_group("rochester_ground_surface")
			or floor_node.is_in_group("rochester_road_surface")):
		return {}
	return hit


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
