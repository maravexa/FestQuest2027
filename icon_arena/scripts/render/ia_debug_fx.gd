## IADebugFx — throwaway debug visuals for the Icon Arena shooter: red laser tracers along every shot
## and red impact spheres where a pawn is hit. Both make the hitscan legible for tuning/debugging
## ("where did that shot go / did it connect"), as requested for the bootstrap.
##
## Pure static factory (no instance state): each call builds a tiny self-freeing MeshInstance3D under
## the world and schedules its own queue_free via a SceneTree timer, so callers fire-and-forget. Meshes
## are unshaded (no lighting cost), shadow-free, and low-poly (cylinder 6 sides, sphere 8×4) to stay
## inside the Compatibility-renderer budget even when many shots are in flight.
class_name IADebugFx
extends RefCounted

## How long a tracer / impact marker lingers before it frees itself (seconds).
const TRACER_LIFE: float = 0.06
const MARKER_LIFE: float = 0.45

const LASER_COLOR: Color = Color(1.0, 0.16, 0.12)
const HIT_COLOR: Color = Color(1.0, 0.10, 0.10)

const TRACER_RADIUS: float = 0.025
const MARKER_RADIUS: float = 0.22


## Draw a red "laser" tracer (a thin unshaded cylinder) from `from` to `to` under `world`.
static func spawn_tracer(world: Node3D, from: Vector3, to: Vector3, color: Color = LASER_COLOR) -> void:
	if world == null:
		return
	var diff: Vector3 = to - from
	var length: float = diff.length()
	if length < 0.02:
		return
	var mesh := CylinderMesh.new()
	mesh.top_radius = TRACER_RADIUS
	mesh.bottom_radius = TRACER_RADIUS
	mesh.height = length
	mesh.radial_segments = 6
	mesh.rings = 1
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = _fx_material(color)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# The cylinder's height runs along local +Y; orient that axis along the shot and centre it.
	mi.transform = Transform3D(_basis_aligned_to(diff / length), (from + to) * 0.5)
	world.add_child(mi)
	_free_after(world, mi, TRACER_LIFE)


## Drop a small red sphere at `pos` (a damage indicator marking where a pawn was hit).
static func spawn_hit_marker(world: Node3D, pos: Vector3, color: Color = HIT_COLOR) -> void:
	if world == null:
		return
	var mesh := SphereMesh.new()
	mesh.radius = MARKER_RADIUS
	mesh.height = MARKER_RADIUS * 2.0
	mesh.radial_segments = 8
	mesh.rings = 4
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = _fx_material(color)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.position = pos
	world.add_child(mi)
	_free_after(world, mi, MARKER_LIFE)


## An unshaded, shadow-free material in `color` (reads as a glowing laser/impact under flat shading).
static func _fx_material(color: Color) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_color = color
	return m


## An orthonormal basis whose local +Y axis points along `dir` (CylinderMesh extends along +Y).
static func _basis_aligned_to(dir: Vector3) -> Basis:
	var up: Vector3 = Vector3.UP
	if absf(dir.dot(up)) > 0.99:
		up = Vector3.RIGHT
	var x: Vector3 = up.cross(dir).normalized()
	var z: Vector3 = x.cross(dir).normalized()
	return Basis(x, dir, z)


## Schedule `node` to free itself after `life` seconds (survives a paused match — the tree isn't paused).
static func _free_after(world: Node3D, node: Node, life: float) -> void:
	var tree: SceneTree = world.get_tree()
	if tree == null:
		return
	var timer: SceneTreeTimer = tree.create_timer(life)
	timer.timeout.connect(func() -> void:
		if is_instance_valid(node):
			node.queue_free())
