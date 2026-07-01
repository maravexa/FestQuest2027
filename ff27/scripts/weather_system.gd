## WeatherSystem — fixed per-biome weather for the overworld.
##
## A first pass ahead of a real weather simulation: the Bog always rains, the Frost
## Mountain always snows, and everywhere else is clear. Two CPUParticles3D emitters (rain
## and snow) hang above the player and follow them around; whichever the current biome calls
## for is switched on (or both off) as the player crosses biome borders. CPUParticles3D
## (not GPU) keeps this working on the Compatibility renderer; particles emit in world space
## so they fall naturally while the emitter box tracks the player.
##
## Biome is read from ZoneManager.territory_changed (which samples the painted/biome
## territory under the player on both the finite and infinite maps), with an initial sample
## so weather is correct from spawn. Lives in the persistent shell so it survives map swaps.
class_name WeatherSystem
extends Node3D

## Emitter height above the player; particles fall this far to reach the ground around them. The
## emitter tracks the player's Y (see _process), so this is height ABOVE the rider — raised so the
## column always starts well overhead, even after climbing a hill (the old fixed Y=0 emitter let the
## player walk up above the rain).
const EMIT_HEIGHT: float = 36.0
## Half-extents of the emission box (a square patch following the player). Widened so the weather
## reads as falling across the surrounding view, not just a tight patch underfoot.
const PATCH_HALF: float = 34.0

var _player: CharacterBody3D = null
var _rain: CPUParticles3D = null
var _snow: CPUParticles3D = null
var _zone_mgr: Node = null


func _ready() -> void:
	add_to_group(ProfilerGroups.PARTICLES)
	_rain = _build_rain()
	_snow = _build_snow()
	add_child(_rain)
	add_child(_snow)
	_connect_zone_manager()
	# Re-bind to the next map's zone manager and re-sample weather after a map swap.
	if MapContext.instance:
		MapContext.instance.map_changed.connect(_on_map_changed)
	# Honour the "Weather" video setting (and react to runtime toggles).
	VideoSettings.changed.connect(_on_video_setting_changed)
	call_deferred("_initial_sample")


func _connect_zone_manager() -> void:
	_zone_mgr = get_tree().get_first_node_in_group("zone_manager")
	if _zone_mgr and _zone_mgr.has_signal("territory_changed") \
			and not _zone_mgr.territory_changed.is_connected(_on_territory_changed):
		_zone_mgr.territory_changed.connect(_on_territory_changed)


func _on_map_changed() -> void:
	_connect_zone_manager()
	call_deferred("_initial_sample")


## Samples the territory under the player once on startup so the weather is right before the
## first border crossing fires territory_changed.
func _initial_sample() -> void:
	if _player == null:
		_player = MapContext.instance.player if MapContext.instance else get_tree().get_first_node_in_group("player") as CharacterBody3D
	if _player:
		_apply_for_territory(ZoneData.territory_at(_player.global_position))


func _on_territory_changed(_old: int, new_territory: int) -> void:
	_apply_for_territory(new_territory)


## The biome under the player, remembered so a runtime Weather toggle can re-apply the right
## emitter without waiting for the next border crossing.
var _current_territory: int = -1


## Switches emitters to match the biome: rain in the Bog, snow on the Frost Mountain, clear (both
## off) everywhere else — unless the "Weather" video setting is off, which forces both off.
func _apply_for_territory(territory: int) -> void:
	_current_territory = territory
	if not VideoSettings.is_weather_enabled():
		_rain.emitting = false
		_snow.emitting = false
		return
	var raining: bool = territory == ZoneData.Territory.MURKWATER_MARSH
	var snowing: bool = territory == ZoneData.Territory.PINEFROST_MOUNTAIN
	_rain.emitting = raining
	_snow.emitting = snowing


func _on_video_setting_changed(key: StringName) -> void:
	if key == &"weather" or key == &"":
		_apply_for_territory(_current_territory)


func _process(_delta: float) -> void:
	if _player == null or not is_instance_valid(_player):
		_player = MapContext.instance.player if MapContext.instance else get_tree().get_first_node_in_group("player") as CharacterBody3D
		if _player == null:
			return
	# Track the player in ALL three axes (not just X/Z): the emitter sits EMIT_HEIGHT above the
	# rider's own elevation, so climbing a hill carries the weather column up with the player
	# instead of leaving them standing over the top of a sea-level emitter.
	global_position = _player.global_position


func _build_rain() -> CPUParticles3D:
	var pa := CPUParticles3D.new()
	pa.name = "Rain"
	pa.emitting = false
	pa.amount = 380
	pa.lifetime = 1.4
	pa.local_coords = false
	pa.position = Vector3(0.0, EMIT_HEIGHT, 0.0)
	pa.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	pa.emission_box_extents = Vector3(PATCH_HALF, 0.5, PATCH_HALF)
	pa.direction = Vector3(0.0, -1.0, 0.0)
	pa.spread = 2.0
	pa.gravity = Vector3(0.0, -28.0, 0.0)
	pa.initial_velocity_min = 14.0
	pa.initial_velocity_max = 18.0
	var streak := BoxMesh.new()
	streak.size = Vector3(0.03, 0.5, 0.03)
	streak.material = _particle_material(Color(0.6, 0.7, 0.85, 0.55))
	pa.mesh = streak
	pa.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return pa


func _build_snow() -> CPUParticles3D:
	var pa := CPUParticles3D.new()
	pa.name = "Snow"
	pa.emitting = false
	pa.amount = 300
	pa.lifetime = 7.0
	pa.local_coords = false
	pa.position = Vector3(0.0, EMIT_HEIGHT, 0.0)
	pa.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	pa.emission_box_extents = Vector3(PATCH_HALF, 0.5, PATCH_HALF)
	pa.direction = Vector3(0.0, -1.0, 0.0)
	pa.spread = 25.0   # gentle drift
	pa.gravity = Vector3(0.0, -1.6, 0.0)
	pa.initial_velocity_min = 1.5
	pa.initial_velocity_max = 3.0
	pa.angular_velocity_min = -40.0
	pa.angular_velocity_max = 40.0
	var flake := SphereMesh.new()
	flake.radial_segments = 6
	flake.rings = 3
	flake.radius = 0.07
	flake.height = 0.14
	flake.material = _particle_material(Color(0.96, 0.97, 1.0, 0.85))
	pa.mesh = flake
	pa.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return pa


## A cheap unshaded, alpha-blended material for the particle mesh.
func _particle_material(color: Color) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = color
	mat.disable_fog = true
	return mat
