## PlanarReflection — a true mirror reflection of the scene across the sea plane, for the HIGH water tier.
##
## Renders the world a SECOND time from a camera reflected across the still water line (y = sea_level) into
## a half-resolution SubViewport, sharing the main World3D. OceanRenderer feeds the resulting texture to
## ocean.gdshader (uniform reflection_tex + use_planar), which samples it at the screen position — so hills,
## ships and the sky appear mirrored on the water, rippled by the swell. The water plane itself is culled
## out of the reflection (OceanRenderer puts it on a dedicated visual layer this camera's mask excludes) so
## it can't reflect its own underside.
##
## COST: this is a full second scene render — the heavy, opt-in "for High tier" reflection. It's half-res,
## shadow-free and MSAA-off to soften the hit, and only exists while Water Quality is High. Run Pause →
## Performance → Measure Scene Costs after enabling it (per CLAUDE.md) to record the added GPU-ms.
##
## LIMITATION: the Compatibility renderer has no oblique near-plane clip, so the mirror can include seabed
## just under the waterline near shore. The ripple distortion + the fresnel weighting (the reflection is
## only strong at grazing angles) keep it subtle; tune planar_distort / reflect_strength in the shader.
class_name PlanarReflection
extends Node3D

## Still water line (world Y) the camera mirrors across — set by OceanRenderer before add_child.
var sea_level: float = 0.0
## Cull mask for the reflection camera (all layers except the water plane's) — set before add_child.
var exclude_mask: int = 0xFFFFF
## Reflection render scale relative to the main viewport (half-res keeps the second render affordable).
const RES_SCALE: float = 0.5

var _viewport: SubViewport = null
var _cam: Camera3D = null
var _last_win: Vector2i = Vector2i.ZERO


func _ready() -> void:
	_viewport = SubViewport.new()
	_viewport.name = "ReflectionViewport"
	_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_viewport.transparent_bg = false
	_viewport.msaa_3d = Viewport.MSAA_DISABLED
	_viewport.positional_shadow_atlas_size = 0   # no shadow atlas in the reflection (budget)
	_viewport.own_world_3d = false
	add_child(_viewport)
	_cam = Camera3D.new()
	_cam.name = "ReflectionCamera"
	_cam.cull_mask = exclude_mask
	_cam.current = true                          # the active camera WITHIN this SubViewport
	_viewport.add_child(_cam)
	_resize()


## The reflection render target the ocean shader samples.
func texture() -> Texture2D:
	return _viewport.get_texture() if _viewport != null else null


func _process(_delta: float) -> void:
	var main: Camera3D = get_viewport().get_camera_3d()
	if main == null or _cam == null:
		return
	# Share the main world so the reflection renders the real scene, and keep the target sized to the window.
	var world: World3D = get_world_3d()
	if world != null and _viewport.world_3d != world:
		_viewport.world_3d = world
	_resize()
	# Match the main camera's lens.
	_cam.fov = main.fov
	_cam.near = main.near
	_cam.far = main.far
	_cam.keep_aspect = main.keep_aspect
	# Mirror the main camera across the horizontal sea plane (normal +Y at y = sea_level): position flips in
	# Y about the plane; the look direction + up flip their Y too. A proper look_at basis (not a reflected,
	# handedness-flipped one) avoids inverting backface culling — the shader flips the sample in X instead.
	var t: Transform3D = main.global_transform
	var p: Vector3 = t.origin
	var rp: Vector3 = Vector3(p.x, 2.0 * sea_level - p.y, p.z)
	var fwd: Vector3 = -t.basis.z
	var up: Vector3 = t.basis.y
	var rfwd: Vector3 = Vector3(fwd.x, -fwd.y, fwd.z)
	var rup: Vector3 = Vector3(up.x, -up.y, up.z)
	_cam.global_position = rp
	if rfwd.length() > 0.001 and rup.length() > 0.001 \
			and absf(rfwd.normalized().dot(rup.normalized())) < 0.999:
		_cam.look_at(rp + rfwd, rup)


## Keeps the reflection target at RES_SCALE of the window, re-sizing only when the window actually changes.
func _resize() -> void:
	var rect: Vector2 = get_viewport().get_visible_rect().size
	var win: Vector2i = Vector2i(rect)
	if win == _last_win:
		return
	_last_win = win
	_viewport.size = Vector2i(maxi(2, int(rect.x * RES_SCALE)), maxi(2, int(rect.y * RES_SCALE)))
