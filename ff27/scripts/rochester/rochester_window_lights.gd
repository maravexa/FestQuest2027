## Draw-only evening glass shared by the detailed Rochester facade and landmark kits.
## One colored MultiMesh per owner, no fixture nodes, collision or realtime illumination.
extends MultiMeshInstance3D

const NAME := "EveningWindowLights"
const COLORS: Array[Color] = [
	Color("#ffd39b"), # warm interiors
	Color("#b7d8fa"), # cooler commercial/office panes
	Color("#ff83a0"), Color("#86e6b4"), Color("#9396ff"), # deliberately rare RGB accents
]
const WINDOW_SHADER := """
shader_type spatial;
render_mode cull_disabled;
void fragment() {
	ALBEDO = COLOR.rgb * 0.20;
	EMISSION = COLOR.rgb * 1.12;
	ROUGHNESS = 0.85;
}
"""

static var _mesh: QuadMesh
static var _surface: ShaderMaterial

var _clock: DayNightCycle


## Occupancy and tint are stable by building, side, floor, and bay, independent
## of draw order, tile reload, player proximity, or other RNG consumers.
static func tint_index(seed: int, face: int, floor_number: int, bay: int, lit_pct: int) -> int:
	var key := (seed ^ ((face + 1) * 0x9e3779b9) ^ ((floor_number + 1) * 0x85ebca6b)
		^ ((bay + 1) * 0xc2b2ae35)) & 0xffffffff
	key = (((key >> 16) ^ key) * 0x45d9f3b) & 0xffffffff
	key = (((key >> 16) ^ key) * 0x45d9f3b) & 0xffffffff
	key = (key >> 16) ^ key
	if key % 100 >= clampi(lit_pct, 0, 100):
		return -1
	var tone := (key >> 8) % 100
	if tone < 61:
		return 0
	if tone < 97:
		return 1
	return 2 + (key >> 16) % 3


static func place(panes: Array, face: Basis, center: Vector3, width: float, height: float,
		tint: int) -> void:
	if tint < 0:
		return
	var transform_ := Transform3D(face.scaled_local(Vector3(width*0.93, height*0.93, 1.0)), center)
	panes.append([transform_, tint])


static func mount(host: Node3D, panes: Array) -> void:
	if panes.is_empty():
		return
	if _mesh == null:
		_mesh = QuadMesh.new()
		var shader := Shader.new()
		shader.code = WINDOW_SHADER
		_surface = ShaderMaterial.new()
		_surface.shader = shader
	var batch := MultiMesh.new()
	batch.transform_format = MultiMesh.TRANSFORM_3D
	batch.use_colors = true
	batch.mesh = _mesh
	batch.instance_count = panes.size()
	var counts := PackedInt32Array([0, 0, 0, 0, 0])
	for i in panes.size():
		var tint: int = panes[i][1]
		batch.set_instance_transform(i, panes[i][0])
		batch.set_instance_color(i, COLORS[tint])
		counts[tint] += 1
	var instance: MultiMeshInstance3D = load("res://ff27/scripts/rochester/rochester_window_lights.gd").new()
	instance.name = NAME
	instance.multimesh = batch
	instance.material_override = _surface
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	instance.visibility_range_end = 850.0
	instance.set_meta("window_tint_counts", counts)
	instance.hide()
	host.add_child(instance)


func _ready() -> void:
	if not _bind_clock():
		call_deferred("_bind_clock")


func _bind_clock() -> bool:
	if is_instance_valid(_clock):
		return true
	_clock = get_tree().get_first_node_in_group("day_night") as DayNightCycle
	if not is_instance_valid(_clock):
		return false
	_clock.phase_changed.connect(_on_phase)
	_on_phase(_clock._get_phase_name())
	return true


func _on_phase(phase: String) -> void:
	visible = phase in ["dusk", "night"]
