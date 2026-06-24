## IBDebugFx — throwaway debug visuals for the Icon Brawl fighter: a red impact sphere dropped wherever a
## hitbox connects, so the otherwise-invisible attack pulses are legible for tuning ("did that swing hit,
## and where?"). Mirrors the Icon Arena IADebugFx pattern but stays inside icon_brawl/.
##
## Pure static factory (no instance state): each call builds a tiny self-freeing MeshInstance3D under the
## match world and schedules its own queue_free via a SceneTree timer, so callers fire-and-forget. The
## sphere is unshaded (no lighting cost), shadow-free, and low-poly (8×4) to stay inside the
## Compatibility-renderer budget even with several hits in flight.
class_name IBDebugFx
extends RefCounted

## How long an impact marker lingers before it frees itself (seconds).
const MARKER_LIFE: float = 0.4
## Marker colour (bright unshaded red — reads as a glowing damage hit).
const HIT_COLOR: Color = Color(1.0, 0.12, 0.10)
## Marker sphere radius.
const MARKER_RADIUS: float = 0.3


## Drop a red sphere at `pos` (world space) under `world`, marking where a hitbox landed on a fighter.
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
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = color
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.position = pos
	world.add_child(mi)

	var tree: SceneTree = world.get_tree()
	if tree == null:
		return
	var timer: SceneTreeTimer = tree.create_timer(MARKER_LIFE)
	timer.timeout.connect(func() -> void:
		if is_instance_valid(mi):
			mi.queue_free())
