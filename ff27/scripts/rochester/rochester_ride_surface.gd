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
