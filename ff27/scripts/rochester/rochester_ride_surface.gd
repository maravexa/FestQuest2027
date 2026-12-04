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


## Only release snap if the measured uphill tangent would outrun an actual
## convex crest. No impulse from throttle, Space, curb height or the DEM.
static func sedan_takeoff(body: CharacterBody3D, planar: Vector3, measured: Vector3,
		delta: float, acceleration: float) -> float:
	var speed := planar.length()
	if speed < 13.0 or measured.y < 1.1 or not body.is_on_floor():
		return 0.0
	var normal := body.get_floor_normal()
	var tangent := -normal.dot(planar)/maxf(normal.y,0.66)
	var vertical := minf(tangent,measured.y)
	if vertical < 1.1:
		return 0.0
	var ground := body.global_position-Vector3.UP*0.18
	# The longitudinal sedan capsule continues to track its front support
	# even while the center is roughly a meter behind a slope transition.
	# Look beyond that support with only a few ticks of predictive travel.
	var distance := 1.25+clampf(speed*delta*3.0,0.80,1.85)
	var now := below(body,ground,0.33,0.75)
	var ahead := below(body,ground+planar.normalized()*distance,0.68,1.30)
	if now.is_empty() or ahead.is_empty():
		return 0.0
	var dt := distance/speed
	var clearance: float = now.position.y + vertical*dt - 0.5*acceleration*dt*dt - ahead.position.y
	# A rounded change in gradient at continuous speed is not necessarily a
	# jump. Require a genuine height break large enough to beat contact slop.
	return vertical if clearance > 0.095 else 0.0
