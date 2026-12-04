## OceanFoamSpray — the High-tier foam-spray particles reserved by the water-quality plumbing.
##
## Fine white spray/whitecap flecks kicked up off the sea surface around the player: a light mist of
## droplets rising off the swell and falling back, so the open water reads as churning rather than a flat
## sheet. Camera-following, world-space CPUParticles3D (the Compatibility / integrated-GPU budget idiom,
## same as WeatherSystem) — GPU particles are avoided on purpose.
##
## Gated to the HIGH water-quality tier (VideoSettings.water_quality() == 2) and to actually being near the
## sea, so it costs nothing on Low/Mid or inland. Spawned + owned by OceanRenderer on OCEAN-mode maps.
class_name OceanFoamSpray
extends Node3D

## Height above the still water line the spray patch emits from.
const SPRAY_HEIGHT: float = 0.2
## Half-extent of the (flat, wide) emission patch around the player.
const PATCH_HALF: float = 34.0
## Spray flecks cull out past this range (they're small — no need to draw far ones).
const CULL_RANGE: float = 60.0
const GATE_INTERVAL: float = 0.4

## The still water line (world Y) — set by OceanRenderer before add_child.
var sea_level: float = 0.0

var _particles: CPUParticles3D = null
var _player: Node3D = null
var _gate_accum: float = 0.0


func _ready() -> void:
	add_to_group(ProfilerGroups.PARTICLES)
	_particles = make_surface_spray()
	add_child(_particles)
	if not VideoSettings.changed.is_connected(_on_video_setting_changed):
		VideoSettings.changed.connect(_on_video_setting_changed)


## Shared with the Rochester waterfall. Defaults are the original sea spray;
## fixed water features may change the size/rate on their own unparented node.
static func make_surface_spray() -> CPUParticles3D:
	var pa: CPUParticles3D = CPUParticles3D.new()
	pa.name = "FoamSpray"
	pa.emitting = false
	pa.amount = 130
	pa.lifetime = 1.1
	pa.local_coords = false          # world space: flecks arc naturally while the patch follows us
	pa.randomness = 1.0
	pa.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	pa.emission_box_extents = Vector3(PATCH_HALF, 0.1, PATCH_HALF)
	pa.direction = Vector3(0.0, 1.0, 0.0)
	pa.spread = 55.0
	pa.gravity = Vector3(0.0, -6.5, 0.0)    # rise, then fall back to the surface
	pa.initial_velocity_min = 1.2
	pa.initial_velocity_max = 3.2
	pa.scale_amount_min = 0.04
	pa.scale_amount_max = 0.11
	# Fade each fleck out over its life so it dissolves rather than blinking off.
	var ramp: Curve = Curve.new()
	ramp.add_point(Vector2(0.0, 1.0))
	ramp.add_point(Vector2(1.0, 0.0))
	pa.scale_amount_curve = ramp
	var quad: QuadMesh = QuadMesh.new()
	quad.size = Vector2(1.0, 1.0)
	pa.mesh = quad
	pa.material_override = _spray_material()
	pa.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	pa.visibility_range_end = CULL_RANGE
	return pa


func _process(delta: float) -> void:
	if _particles == null:
		return
	if _player == null or not is_instance_valid(_player):
		_player = MapContext.instance.player if MapContext.instance else null
		if _player == null:
			return
	var pos: Vector3 = _player.global_position
	global_position = Vector3(pos.x, sea_level + SPRAY_HEIGHT, pos.z)
	_gate_accum += delta
	if _gate_accum >= GATE_INTERVAL:
		_gate_accum = 0.0
		# Only spray on the HIGH tier AND when there's sea near the player.
		var want: bool = VideoSettings.water_quality() >= 2 \
			and WaterSurface.has_water(WaterSurface.base_level_at(pos.x, pos.z))
		_particles.emitting = want


## Re-evaluate emission the instant Water Quality is toggled (so turning it off/on takes effect at once).
func _on_video_setting_changed(key: StringName) -> void:
	if key != &"" and key != &"water_quality":
		return
	_gate_accum = GATE_INTERVAL   # force a re-gate next frame


## Soft, unshaded, billboarded white spray material (reuses the shared soft-blob sprite).
static func _spray_material() -> StandardMaterial3D:
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = Color(0.96, 0.98, 1.0, 0.8)
	mat.albedo_texture = OceanFog.soft_circle_texture()
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	mat.billboard_keep_scale = true
	mat.disable_receive_shadows = true
	mat.disable_fog = true
	return mat
