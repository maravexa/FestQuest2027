## Safe-surface preflight for an on-foot developer warp. This does not change
## world state; the map owns streaming, authority, and committing the relocation.
extends RefCounted

const MAX_GRADE_ERROR := 0.9
const BODY_GAP_M := 0.14
const MIN_GROUND_NORMAL_Y := 0.75
const PROBES := [
	Vector2.ZERO,
	Vector2(1.35, 0), Vector2(-1.35, 0), Vector2(0, 1.35), Vector2(0, -1.35),
	Vector2(2.35, 0), Vector2(-2.35, 0), Vector2(0, 2.35), Vector2(0, -2.35),
	Vector2(2.1, 2.1), Vector2(-2.1, 2.1), Vector2(2.1, -2.1), Vector2(-2.1, -2.1)
]


static func resolve(map: Node3D, player: CharacterBody3D, point: Vector2, upper_deck: bool) -> Vector3:
	var player_shape := player.get_node_or_null("CollisionShape3D") as CollisionShape3D
	if player_shape == null or not player_shape.shape is CapsuleShape3D:
		return Vector3.INF
	var space := map.get_world_3d().direct_space_state
	var exclude: Array[RID] = [player.get_rid()]
	for offset in PROBES:
		var p: Vector2 = point + offset
		if not map.valid_rochester_map_target(p) or not map.ready_for_motion(Vector3(p.x,0,p.y)):
			continue
		var expected: float = map._deck_height(p,1.0,"I-490") if upper_deck else map.elevation_at(p.x,p.y)
		var park_hint: float = map.park_path_landing_hint(p) if not upper_deck else INF
		if is_finite(park_hint):
			expected = park_hint
		var low: float = expected-MAX_GRADE_ERROR if upper_deck else expected-4.6
		var ray := PhysicsRayQueryParameters3D.create(Vector3(p.x,expected+MAX_GRADE_ERROR,p.y),Vector3(p.x,low,p.y),1,exclude)
		ray.hit_back_faces = false
		var floor := space.intersect_ray(ray)
		if floor.is_empty() or floor.normal.y < MIN_GROUND_NORMAL_Y:
			continue
		if upper_deck:
			if not floor.collider.is_in_group("rochester_road_surface") or map.street_at(floor.position) != "I-490":
				continue
		elif is_finite(park_hint) and not floor.collider.is_in_group("rochester_park_path"):
			continue
		elif not floor.collider.is_in_group("rochester_ground_surface") and not floor.collider.is_in_group("rochester_road_surface"):
			continue
		if not map.dev_landing_visual_clear(p, player_shape.shape.radius):
			continue
		var pos: Vector3 = floor.position + Vector3.UP*(player_shape.shape.height*0.5+BODY_GAP_M)
		var query := PhysicsShapeQueryParameters3D.new()
		query.shape = player_shape.shape
		query.transform = Transform3D(Basis.IDENTITY,pos)
		query.collision_mask = 1
		query.exclude = exclude
		if space.intersect_shape(query,1).is_empty():
			return pos
	return Vector3.INF
