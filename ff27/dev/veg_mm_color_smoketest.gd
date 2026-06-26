## Veg MultiMesh per-instance colour smoke test — THROWAWAY dev scene (Phase 1, inert).
##
## Phase 0 found zero in-repo evidence that per-instance MultiMesh colour works under the
## Compatibility renderer (OpenGL 3.3, Godot 4.6). The dormant-buffer tier and the tint variety
## strategy both depend on it, so this scene lets a developer confirm it by eye. Nothing in the game
## references this file.
##
## ## How to run
##   1. Open ff27/dev/veg_mm_color_smoketest.tscn in the Godot 4.6 editor (Compatibility renderer).
##   2. Run the current scene (F6).
##   3. Three labelled 8×8 grids (A, B, C) appear side by side — 64 boxes each, coloured by a hue ramp.
##
## ## Pass / fail (the DEVELOPER decides — this script asserts nothing)
##   PASS for a block: its 64 boxes show 64 DISTINCT colours (a smooth rainbow ramp).
##   FAIL for a block: every box is the same colour, all-white, or all-black.
##     A = StandardMaterial3D (vertex_color_use_as_albedo) + multimesh.use_colors      + set_instance_color()
##     B = ShaderMaterial (ALBEDO = COLOR.rgb)             + multimesh.use_colors      + set_instance_color()
##     C = ShaderMaterial (ALBEDO = INSTANCE_CUSTOM.rgb)   + multimesh.use_custom_data + set_instance_custom_data()
##   Record which of A/B/C pass; that decides the Phase-2 tint strategy (prefer a passing A/B; rely on
##   C only if it passes).
extends Node3D

const GRID: int = 8
const COUNT: int = GRID * GRID
const SPACING: float = 1.3
const BLOCK_GAP: float = 4.0


func _ready() -> void:
	var block_w: float = float(GRID - 1) * SPACING
	var stride: float = block_w + BLOCK_GAP
	_build_block(0.0, _standard_material(), false)        # A
	_build_block(stride, _shader_color(), false)          # B
	_build_block(stride * 2.0, _shader_custom(), true)    # C
	_add_camera(stride)
	_add_light()
	_add_label()


## Builds one 8×8 MultiMesh block at x_offset. use_custom routes colour through INSTANCE_CUSTOM
## (use_custom_data); otherwise through the per-instance colour buffer (use_colors).
func _build_block(x_offset: float, mat: Material, use_custom: bool) -> void:
	var mesh: BoxMesh = BoxMesh.new()
	mesh.size = Vector3.ONE
	mesh.material = mat
	var mm: MultiMesh = MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	if use_custom:
		mm.use_custom_data = true
	else:
		mm.use_colors = true
	mm.mesh = mesh
	mm.instance_count = COUNT
	var i: int = 0
	for row in GRID:
		for col in GRID:
			var pos: Vector3 = Vector3(x_offset + float(col) * SPACING, float(row) * SPACING, 0.0)
			mm.set_instance_transform(i, Transform3D(Basis(), pos))
			var c: Color = Color.from_hsv(float(i) / float(COUNT), 0.85, 0.95)
			if use_custom:
				mm.set_instance_custom_data(i, c)
			else:
				mm.set_instance_color(i, c)
			i += 1
	var mmi: MultiMeshInstance3D = MultiMeshInstance3D.new()
	mmi.multimesh = mm
	add_child(mmi)


func _standard_material() -> StandardMaterial3D:
	var m: StandardMaterial3D = StandardMaterial3D.new()
	m.vertex_color_use_as_albedo = true
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	return m


func _shader_color() -> ShaderMaterial:
	var sh: Shader = Shader.new()
	sh.code = "shader_type spatial;\nrender_mode unshaded;\nvoid fragment() {\n\tALBEDO = COLOR.rgb;\n}\n"
	var m: ShaderMaterial = ShaderMaterial.new()
	m.shader = sh
	return m


func _shader_custom() -> ShaderMaterial:
	var sh: Shader = Shader.new()
	sh.code = "shader_type spatial;\nrender_mode unshaded;\nvarying vec4 inst_custom;\nvoid vertex() {\n\tinst_custom = INSTANCE_CUSTOM;\n}\nvoid fragment() {\n\tALBEDO = inst_custom.rgb;\n}\n"
	var m: ShaderMaterial = ShaderMaterial.new()
	m.shader = sh
	return m


func _add_camera(stride: float) -> void:
	var center_x: float = stride
	var center_y: float = float(GRID) * SPACING * 0.5
	var cam: Camera3D = Camera3D.new()
	cam.position = Vector3(center_x, center_y, 26.0)
	add_child(cam)
	cam.look_at(Vector3(center_x, center_y, 0.0), Vector3.UP)


func _add_light() -> void:
	var light: DirectionalLight3D = DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-50.0, -30.0, 0.0)
	add_child(light)


func _add_label() -> void:
	var layer: CanvasLayer = CanvasLayer.new()
	var label: Label = Label.new()
	label.position = Vector2(16.0, 12.0)
	label.text = "A: StandardMaterial3D (use_colors)     B: Shader COLOR (use_colors)     C: Shader INSTANCE_CUSTOM (use_custom_data)\nPASS = 64 distinct colours per block.   FAIL = all one colour / white / black."
	layer.add_child(label)
	add_child(layer)
