## EIRadialProgress — a small billboarded circular progress bar that floats over a building (the
## farm's 60 s harvest timer). A single camera-facing quad with an inline shader draws a donut ring
## that fills clockwise from the top; cheap and Compatibility-renderer friendly (one draw call, no
## SubViewport). Drop it under a Node3D, position it above the building, and call set_progress().
class_name EIRadialProgress
extends Node3D

const SIZE: float = 1.6

## The unified in-world progress-circle palette (one color per timed task type), shared by every
## producer/harvester so the donut reads the same everywhere:
##   HARVEST (green)    — farm food cycle AND a light boat's fishing fill
##   PRODUCTION (grey)  — unit/ship production (the count of queued units shows in the hole)
##   RESEARCH (blue)    — a command center researching a gear node
##   BUILD (orange)     — a building under construction OR being repaired
##   LEVEL (purple)     — a building (or the command center's civilization) levelling up
const COLOR_HARVEST: Color = Color(0.45, 0.95, 0.45, 0.95)
const COLOR_PRODUCTION: Color = Color(0.72, 0.74, 0.78, 0.95)
const COLOR_RESEARCH: Color = Color(0.35, 0.62, 1.0, 0.95)
const COLOR_BUILD: Color = Color(1.0, 0.6, 0.2, 0.95)
const COLOR_LEVEL: Color = Color(0.72, 0.42, 1.0, 0.95)

var _mesh_inst: MeshInstance3D = null
var _mat: ShaderMaterial = null
## Optional billboarded number drawn in the donut's hole (e.g. the queued-action count). Lazily made.
var _center_label: Label3D = null


func _ready() -> void:
	var quad := QuadMesh.new()
	quad.size = Vector2(SIZE, SIZE)
	_mesh_inst = MeshInstance3D.new()
	_mesh_inst.mesh = quad
	_mesh_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_mat = _make_material()
	_mesh_inst.material_override = _mat
	add_child(_mesh_inst)


func set_progress(frac: float) -> void:
	if _mat != null:
		_mat.set_shader_parameter("progress", clampf(frac, 0.0, 1.0))


## Show a number centred in the donut's hole (the count of queued actions); "" hides it. The label
## is world-sized (not fixed_size) so it scales with the donut and stays inside the 0.30-radius hole.
func set_center_text(text: String) -> void:
	if text == "":
		if _center_label != null:
			_center_label.visible = false
		return
	if _center_label == null:
		_center_label = Label3D.new()
		_center_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		_center_label.font_size = 64
		_center_label.pixel_size = 0.011  # 64 * 0.011 ≈ 0.7 world units — fits inside the donut's hole
		_center_label.outline_size = 14
		_center_label.modulate = Color(1.0, 1.0, 1.0)
		_center_label.outline_modulate = Color(0.0, 0.0, 0.0, 0.85)
		_center_label.no_depth_test = true
		_center_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_center_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		add_child(_center_label)
	_center_label.visible = true
	_center_label.text = text


## Recolor the filled arc (e.g. cyan for unit production vs the farm's green harvest timer).
func set_fill_color(color: Color) -> void:
	if _mat != null:
		_mat.set_shader_parameter("fill_color", color)


func set_visible_bar(v: bool) -> void:
	visible = v


func _make_material() -> ShaderMaterial:
	var shader := Shader.new()
	shader.code = _SHADER_CODE
	var mat := ShaderMaterial.new()
	mat.shader = shader
	mat.set_shader_parameter("progress", 0.0)
	mat.set_shader_parameter("fill_color", Color(0.45, 0.95, 0.45, 0.95))
	mat.set_shader_parameter("track_color", Color(0.08, 0.08, 0.1, 0.7))
	return mat


# Camera-facing donut whose filled arc grows clockwise from 12 o'clock with `progress`.
const _SHADER_CODE := """shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;

uniform float progress = 0.0;
uniform vec4 fill_color : source_color = vec4(0.45, 0.95, 0.45, 0.95);
uniform vec4 track_color : source_color = vec4(0.08, 0.08, 0.1, 0.7);

void vertex() {
	// Billboard: keep world position (MODEL_MATRIX column 3) but face the camera.
	MODELVIEW_MATRIX = VIEW_MATRIX * mat4(
		INV_VIEW_MATRIX[0],
		INV_VIEW_MATRIX[1],
		INV_VIEW_MATRIX[2],
		MODEL_MATRIX[3]);
}

void fragment() {
	vec2 p = UV - vec2(0.5);
	float r = length(p);
	if (r > 0.5 || r < 0.30) {
		ALPHA = 0.0;
	} else {
		float ang = atan(p.x, -p.y) / (2.0 * PI);  // 0 at top, clockwise
		ang = fract(ang);
		if (ang <= progress) {
			ALBEDO = fill_color.rgb;
			ALPHA = fill_color.a;
		} else {
			ALBEDO = track_color.rgb;
			ALPHA = track_color.a;
		}
	}
}
"""
