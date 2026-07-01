## OceanFog — drifting marine fog patches over the ocean surface.
##
## The Compatibility / GL3.3 renderer has NO volumetric FogVolume, and the Environment's exponential depth
## fog is uniform — it can't make the patchy, low-lying banks that read as sea fog. So this fakes them with
## a handful of large, soft, near-transparent camera-following billboards (CPUParticles3D, the same
## budget-safe idiom as WeatherSystem's rain/snow) that hang just above the water line and drift slowly on
## the wind. World-space particles: they persist and slide past as the emitter tracks the player.
##
## Marine-only: emission is gated to when there's actually water near the player, so the banks hug the sea
## and don't fog the player when they run inland. Spawned + owned by OceanRenderer on OCEAN-mode maps.
class_name OceanFog
extends Node3D

## Height of the fog band above the still water line (the banks sit low on the water).
const FOG_HEIGHT: float = 2.4
## Half-extent of the (flat, wide) emission patch the banks spawn within, centred on the player.
const PATCH_HALF: float = 130.0
## Distant banks cull out into the horizon haze past this range.
const CULL_RANGE: float = 220.0
## How often (seconds) the water-proximity gate is re-checked (cheap; the fog doesn't need per-frame).
const GATE_INTERVAL: float = 0.5

## The still water line (world Y) — set by OceanRenderer before add_child.
var sea_level: float = 0.0
## A soft off-white marine tint (a touch of cold blue). Kept low-alpha so banks read as haze, not walls.
var tint: Color = Color(0.80, 0.85, 0.90, 0.14)

var _particles: CPUParticles3D = null
var _player: Node3D = null
var _gate_accum: float = 0.0

static var _soft_tex: Texture2D = null


func _ready() -> void:
	add_to_group(ProfilerGroups.PARTICLES)
	_particles = _build_particles()
	add_child(_particles)


## The drifting fog-bank emitter: a few big soft billboards, long-lived, low-alpha, gently wind-blown.
func _build_particles() -> CPUParticles3D:
	var pa: CPUParticles3D = CPUParticles3D.new()
	pa.name = "FogBanks"
	pa.emitting = false
	pa.amount = 16
	pa.lifetime = 26.0
	pa.preprocess = 13.0            # start with a field of banks already drifting (no fade-in on spawn)
	pa.local_coords = false         # world space: banks persist + slide past as the emitter follows us
	pa.randomness = 1.0
	pa.fixed_fps = 12               # cheap: fog doesn't need per-frame simulation
	pa.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	pa.emission_box_extents = Vector3(PATCH_HALF, 0.5, PATCH_HALF)
	pa.direction = Vector3(1.0, 0.0, 0.35)
	pa.spread = 25.0
	pa.gravity = Vector3.ZERO
	pa.initial_velocity_min = 0.6   # slow wind drift
	pa.initial_velocity_max = 1.6
	pa.scale_amount_min = 16.0      # big soft banks
	pa.scale_amount_max = 34.0
	# Fade each bank in and back out over its life so they don't pop.
	var ramp: Curve = Curve.new()
	ramp.add_point(Vector2(0.0, 0.0))
	ramp.add_point(Vector2(0.25, 1.0))
	ramp.add_point(Vector2(0.7, 1.0))
	ramp.add_point(Vector2(1.0, 0.0))
	pa.scale_amount_curve = ramp
	var quad: QuadMesh = QuadMesh.new()
	quad.size = Vector2(1.0, 1.0)
	pa.mesh = quad
	pa.material_override = _fog_material(tint)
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
	# Follow the player, banks riding just above the water line.
	var pos: Vector3 = _player.global_position
	global_position = Vector3(pos.x, sea_level + FOG_HEIGHT, pos.z)
	# Only fog when there's actually sea near the player (so the banks stay marine, off the inland maps).
	_gate_accum += delta
	if _gate_accum >= GATE_INTERVAL:
		_gate_accum = 0.0
		# Marine fog only over water — and cleared entirely by the `clearsky` cheat.
		_particles.emitting = not CheatState.fog_disabled \
			and WaterSurface.has_water(WaterSurface.base_level_at(pos.x, pos.z))


## Unshaded, soft, billboarded, depth-test-soft fog material — the banks blend without a hard edge.
func _fog_material(color: Color) -> StandardMaterial3D:
	var mat: StandardMaterial3D = StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_MIX
	mat.albedo_color = color
	mat.albedo_texture = OceanFog.soft_circle_texture()
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	mat.billboard_keep_scale = true
	mat.disable_receive_shadows = true
	mat.disable_fog = true          # the banks ARE the fog; don't double-fog them with the depth fog
	# Soft particles would need the depth buffer (not on Compatibility); the radial-alpha texture + the
	# low overall alpha keep the edges soft enough without it.
	return mat


## A shared 64² radial soft-alpha white sprite (built once) — the soft blob the fog + foam billboards use.
static func soft_circle_texture() -> Texture2D:
	if _soft_tex != null:
		return _soft_tex
	var n: int = 64
	var img: Image = Image.create(n, n, false, Image.FORMAT_RGBA8)
	var c: float = float(n - 1) * 0.5
	for y in range(n):
		for x in range(n):
			var dx: float = (float(x) - c) / c
			var dy: float = (float(y) - c) / c
			var r: float = sqrt(dx * dx + dy * dy)
			var a: float = clampf(1.0 - smoothstep(0.35, 1.0, r), 0.0, 1.0)
			img.set_pixel(x, y, Color(1.0, 1.0, 1.0, a))
	_soft_tex = ImageTexture.create_from_image(img)
	return _soft_tex
