## SkyClouds — a cheap drifting cloud layer for the overworld sky.
##
## A fixed pool of flattened, unshaded cloud puffs parked high above the player. The whole
## layer follows the player horizontally (so the sky is always populated on the infinite
## map) while each puff drifts slowly and wraps within a tile region, giving endless motion
## from a handful of meshes. The puffs are tinted to the current fog colour every frame, so
## the clouds always belong to whatever sky/weather the DayNightCycle is painting.
##
## Performance: POOL flattened spheres at low tessellation (8×4), unshaded (no lighting),
## distance-independent (always overhead). Lives in the persistent shell so it survives map
## swaps. Tagged with the PROPS profiler group so the Performance panel attributes its cost.
class_name SkyClouds
extends Node3D

## How many cloud puffs populate the layer.
const POOL: int = 16
## Clearance above the map’s cloud-height datum. Legacy sea-level maps use zero.
const ALTITUDE: float = 140.0
## Side length of the wrap region the puffs drift through (centred on the player).
const REGION: float = 520.0
## Horizontal drift speed (world units / second).
const DRIFT_SPEED: float = 4.0
## Puff size range (flattened spheres).
const PUFF_MIN: float = 28.0
const PUFF_MAX: float = 64.0

var _player: CharacterBody3D = null
var _day_night: Node = null
var _puffs: Array[MeshInstance3D] = []
var _base: PackedVector2Array = PackedVector2Array()   # per-puff (x, z) home within the region
var _material: StandardMaterial3D = null
var _drift: float = 0.0
var _map_cloud_datum: float = 0.0


func _ready() -> void:
	add_to_group(ProfilerGroups.PROPS)
	# Respect the player's "Clouds" video setting, and react if it's toggled at runtime.
	VideoSettings.changed.connect(_on_video_setting_changed)
	_material = StandardMaterial3D.new()
	_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_material.albedo_color = Color(0.9, 0.9, 0.92, 0.7)
	# Clouds never write depth against each other (cheap soft overlap) and ignore fog so the
	# tint we apply is the only thing colouring them.
	_material.disable_fog = true

	var rng := RandomNumberGenerator.new()
	rng.seed = 0x0157A11  # stable layout across launches
	for i in range(POOL):
		var puff := MeshInstance3D.new()
		var mesh := SphereMesh.new()
		mesh.radial_segments = 8
		mesh.rings = 4
		var r: float = rng.randf_range(PUFF_MIN, PUFF_MAX)
		mesh.radius = r
		mesh.height = r * rng.randf_range(0.3, 0.5)   # flattened
		puff.mesh = mesh
		puff.material_override = _material
		puff.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(puff)
		_puffs.append(puff)
		_base.append(Vector2(rng.randf() * REGION, rng.randf_range(-REGION * 0.5, REGION * 0.5)))

	if MapContext.instance:
		MapContext.instance.map_changed.connect(_sync_map_datum)
		_sync_map_datum()
	_apply_clouds_enabled()


## Keep driving, flying and jumping independent of sky altitude. GIS-based maps can
## declare their own ground ceiling in world metres; legacy maps keep their sky unchanged.
func _sync_map_datum() -> void:
	var active := MapContext.instance.active_map if MapContext.instance else null
	_map_cloud_datum = float(active.get_meta(&"sky_cloud_ground_ceiling_m", 0.0)) if active else 0.0


## Shows/hides the low-poly puff layer and skips _process while it is hidden (no drift / tint work
## when there are no visible clouds). The puffs are the FALLBACK cloud look: they show only when
## clouds are enabled AND "Volumetric Clouds" is off — with volumetric clouds on, the sky shader
## draws the realistic layered cover instead and these puffs stand down.
func _apply_clouds_enabled() -> void:
	var enabled: bool = VideoSettings.is_clouds_enabled() and not VideoSettings.is_volumetric_clouds_enabled()
	visible = enabled
	set_process(enabled)


func _on_video_setting_changed(key: StringName) -> void:
	if key == &"clouds" or key == &"volumetric_clouds" or key == &"":
		_apply_clouds_enabled()


func _process(delta: float) -> void:
	if _player == null or not is_instance_valid(_player):
		_player = MapContext.instance.player if MapContext.instance else get_tree().get_first_node_in_group("player") as CharacterBody3D
		if _player == null:
			return
	if _day_night == null or not is_instance_valid(_day_night):
		_day_night = get_tree().get_first_node_in_group("day_night")

	var p: Vector3 = _player.global_position
	global_position = Vector3(p.x, _map_cloud_datum, p.z)
	_drift += DRIFT_SPEED * delta
	for i in range(_puffs.size()):
		var lx: float = fposmod(_base[i].x + _drift, REGION) - REGION * 0.5
		_puffs[i].position = Vector3(lx, ALTITUDE, _base[i].y)

	_apply_fog_tint()


## Tints the clouds toward the current fog colour (lightened a touch so they read against the
## sky rather than vanishing into the haze). Falls back to a pale tint when no fog is found.
func _apply_fog_tint() -> void:
	var fog: Color = Color(0.85, 0.86, 0.9)
	if _day_night and _day_night.get("world_env"):
		var we: WorldEnvironment = _day_night.get("world_env")
		if we and we.environment and we.environment.fog_enabled:
			fog = we.environment.fog_light_color
	var tint: Color = fog.lerp(Color.WHITE, 0.2)
	tint.a = _material.albedo_color.a
	_material.albedo_color = tint
