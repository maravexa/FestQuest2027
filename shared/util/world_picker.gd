## WorldPicker — camera + mouse → world position helpers.
##
## Generalizes the private _raycast_terrain() that was buried in FF27's build_mode_controller.gd
## so any 3D layer (Empire Icon RTS, build mode, future layers) can convert a screen point into a
## world point. Two strategies are offered:
##   * ray_plane()    — intersect the view ray with a horizontal plane (cheap, collider-free).
##   * pick_terrain() — ray-march against an analytic height function (handles hilly terrain
##                      without needing a baked collision shape — the editor isn't available to
##                      bake one in this environment).
##   * pick_body()    — physics raycast for picking actual bodies (units/buildings) when wanted.
##
## screen_pos must be in the CAMERA'S viewport space (for a nested SubViewport, the
## SubViewportContainer-local mouse position when stretch is on).
class_name WorldPicker
extends RefCounted


## Intersect the camera ray through screen_pos with the horizontal plane y = plane_y.
## Returns the hit point, or a far point along the ray if the ray is parallel to the plane.
static func ray_plane(camera: Camera3D, screen_pos: Vector2, plane_y: float = 0.0) -> Vector3:
	if camera == null:
		return Vector3.ZERO
	var origin: Vector3 = camera.project_ray_origin(screen_pos)
	var dir: Vector3 = camera.project_ray_normal(screen_pos)
	if absf(dir.y) < 0.00001:
		return origin + dir * 1000.0
	var t: float = (plane_y - origin.y) / dir.y
	if t < 0.0:
		return origin + dir * 1000.0
	return origin + dir * t


## Ray-march the camera ray and return the first point at or below the terrain surface defined
## by height_func (a Callable taking (x: float, z: float) and returning a float height).
static func pick_terrain(camera: Camera3D, screen_pos: Vector2, height_func: Callable, max_dist: float = 2000.0, step: float = 0.5) -> Vector3:
	if camera == null:
		return Vector3.ZERO
	if not height_func.is_valid():
		return ray_plane(camera, screen_pos, 0.0)
	var origin: Vector3 = camera.project_ray_origin(screen_pos)
	var dir: Vector3 = camera.project_ray_normal(screen_pos)
	var dist: float = 0.0
	var prev: Vector3 = origin
	while dist < max_dist:
		var p: Vector3 = origin + dir * dist
		var h: float = float(height_func.call(p.x, p.z))
		if p.y <= h:
			# Refine between prev (above) and p (below) with a short binary search.
			var lo: Vector3 = prev
			var hi: Vector3 = p
			for _i in range(8):
				var mid: Vector3 = (lo + hi) * 0.5
				if mid.y <= float(height_func.call(mid.x, mid.z)):
					hi = mid
				else:
					lo = mid
			var out: Vector3 = (lo + hi) * 0.5
			out.y = float(height_func.call(out.x, out.z))
			return out
		prev = p
		dist += step
	return ray_plane(camera, screen_pos, 0.0)


## Physics raycast for picking a body (unit/building). Returns the intersect_ray dictionary
## ({} on miss). collision_mask selects which physics layers to hit.
static func pick_body(camera: Camera3D, screen_pos: Vector2, collision_mask: int = 0xFFFFFFFF, max_dist: float = 2000.0) -> Dictionary:
	if camera == null:
		return {}
	var from: Vector3 = camera.project_ray_origin(screen_pos)
	var to: Vector3 = from + camera.project_ray_normal(screen_pos) * max_dist
	var query := PhysicsRayQueryParameters3D.create(from, to)
	query.collision_mask = collision_mask
	query.collide_with_areas = true
	var space: PhysicsDirectSpaceState3D = camera.get_world_3d().direct_space_state
	return space.intersect_ray(query)
