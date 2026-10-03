## character_phase0_demo.gd — the character-system acceptance demo (Phase 0 render path + Phase 1 morphs).
##
## Loads a CharacterDefinition .tres, assembles a body_v1 character through CharacterAssembler, COMPOSES its
## body.* (master gender + region + comp) and face.* morphs via MorphComposer into blendshape weights, applies
## the normalized skeletal scale, and renders it through BOTH RenderProfiles — "native" and "retro" —
## switchable at runtime (buttons + the 1/2/M keys).
##
## Because the sculpted MakeHuman body_v1 export isn't shipped in-repo yet, the demo registers its OWN body
## builder with the assembler: a skinned single-bone box carrying a few blendshapes named per the
## MorphRegistry ("weight", "shoulder_width", "nose_length"). That proves the whole pipeline — def →
## assemble → compose → render path — end to end with no external asset (blendshapes the box lacks no-op
## cleanly). The real body_v1 drops in later at CharacterStandard.BODY_V1_SCENE.
##
## Attach to a Control (see character_phase0_demo.tscn). Run from the editor, or as the main scene.
extends Control

const DEF_PATH: String = "res://plugin_api/character/demo/demo_character.tres"

var _render: RenderProfile
var _assembler: CharacterAssembler
var _model: Node3D
var _status: Label
var _geometry_psx: bool = false


func _ready() -> void:
	# 1. Inject the demo body builder (Phase 0 has no sculpted body_v1 yet). Signature matches the seam:
	#    Callable(model_root: Node3D, body_version: StringName) -> void.
	CharacterAssembler.register_body_builder(self._build_demo_body)

	# 2. Build the retro/native render path: a SubViewportContainer with its own 3D world.
	_render = RenderProfile.new()
	_render.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(_render)
	var vp: SubViewport = _render.world_root()
	var world := Node3D.new()
	world.name = "CharacterWorld"
	vp.add_child(world)

	# Camera + light inside the render viewport.
	var cam := Camera3D.new()
	cam.transform = Transform3D(Basis(), Vector3(0.0, 1.0, 3.2))
	cam.look_at_from_position(Vector3(0.0, 1.0, 3.2), Vector3(0.0, 0.9, 0.0), Vector3.UP)
	vp.add_child(cam)
	var light := DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-40.0, 35.0, 0.0)
	vp.add_child(light)

	# 3. Assemble the character from the .tres under the render viewport.
	_assembler = CharacterAssembler.new()
	add_child(_assembler)
	var def: CharacterDefinition = load(DEF_PATH) as CharacterDefinition
	if def == null:
		push_warning("character_phase0_demo: could not load '%s'." % DEF_PATH)
		return
	_model = _assembler.assemble(def, world)

	# 4. Keep the existing cosmetics_changed → re-apply propagation intact: re-render on a live edit.
	if Engine.has_singleton("PlayerCharacter") or _has_autoload("PlayerCharacter"):
		PlayerCharacter.cosmetics_changed.connect(_on_cosmetics_changed)

	_build_ui()
	_render.set_profile(RenderProfile.Profile.NATIVE)
	_report_morphs(def)


## The demo body builder: a skinned single-bone box whose ArrayMesh carries the blendshapes the registry
## names, so the assembler's morph pass visibly deforms it.
func _build_demo_body(root: Node3D, _body_version: StringName) -> void:
	var skel := Skeleton3D.new()
	skel.name = "Skeleton3D"
	skel.add_bone("Hips")
	skel.set_bone_rest(0, Transform3D.IDENTITY)
	skel.set_bone_pose_scale(0, Vector3.ONE)
	root.add_child(skel)

	var mi := MeshInstance3D.new()
	mi.name = "BodyV1"
	mi.mesh = _build_body_mesh()
	var skin := Skin.new()
	skin.add_named_bind("Hips", Transform3D.IDENTITY)
	mi.skin = skin
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.82, 0.70, 0.58)
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED  # demo box has unsorted winding; show both sides.
	mi.material_override = mat
	skel.add_child(mi)
	mi.skeleton = NodePath("..")


## A low-poly box "body" (8 corners) skinned to bone 0, with three relative blendshapes:
##   body.weight       → puffs all corners out in X/Z
##   body.shoulder_width → widens the top corners in X
##   face.nose_length  → pushes the upper-front corners forward (-Z)  [stand-in for a face morph]
func _build_body_mesh() -> ArrayMesh:
	var verts := PackedVector3Array([
		Vector3(-0.25, 0.0, -0.15), Vector3(0.25, 0.0, -0.15),
		Vector3(0.25, 0.0, 0.15), Vector3(-0.25, 0.0, 0.15),
		Vector3(-0.25, 1.6, -0.15), Vector3(0.25, 1.6, -0.15),
		Vector3(0.25, 1.6, 0.15), Vector3(-0.25, 1.6, 0.15),
	])
	var normals := PackedVector3Array()
	for v: Vector3 in verts:
		normals.append((v - Vector3(0.0, 0.8, 0.0)).normalized())
	var uvs := PackedVector2Array([
		Vector2(0, 1), Vector2(1, 1), Vector2(1, 1), Vector2(0, 1),
		Vector2(0, 0), Vector2(1, 0), Vector2(1, 0), Vector2(0, 0),
	])
	var bones := PackedInt32Array()
	var weights := PackedFloat32Array()
	for i: int in range(verts.size()):
		bones.append_array([0, 0, 0, 0])
		weights.append_array([1.0, 0.0, 0.0, 0.0])
	var indices := PackedInt32Array([
		0, 1, 2, 0, 2, 3,  # bottom
		4, 6, 5, 4, 7, 6,  # top
		0, 4, 5, 0, 5, 1,  # front (-Z)
		2, 6, 7, 2, 7, 3,  # back (+Z)
		3, 7, 4, 3, 4, 0,  # left (-X)
		1, 5, 6, 1, 6, 2,  # right (+X)
	])

	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_BONES] = bones
	arrays[Mesh.ARRAY_WEIGHTS] = weights
	arrays[Mesh.ARRAY_INDEX] = indices

	var mesh := ArrayMesh.new()
	mesh.blend_shape_mode = Mesh.BLEND_SHAPE_MODE_RELATIVE
	mesh.add_blend_shape("weight")
	mesh.add_blend_shape("shoulder_width")
	mesh.add_blend_shape("nose_length")

	var shapes: Array = [
		_blend_arrays(verts, normals, self._morph_weight),
		_blend_arrays(verts, normals, self._morph_shoulder_width),
		_blend_arrays(verts, normals, self._morph_nose_length),
	]
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, shapes)
	return mesh


## "weight": puff all corners out in X/Z.
func _morph_weight(v: Vector3) -> Vector3:
	return v + Vector3(signf(v.x) * 0.14, 0.0, signf(v.z) * 0.14)


## "shoulder_width": widen the top corners in X.
func _morph_shoulder_width(v: Vector3) -> Vector3:
	return v + (Vector3(signf(v.x) * 0.18, 0.0, 0.0) if v.y > 0.8 else Vector3.ZERO)


## "nose_length": push the upper-front corners forward (-Z). Stand-in for a face morph.
func _morph_nose_length(v: Vector3) -> Vector3:
	return v + (Vector3(0.0, 0.0, -0.22) if (v.y > 0.8 and v.z < 0.0) else Vector3.ZERO)


## Builds a blendshape array (ARRAY_MAX-sized, VERTEX + NORMAL set) by mapping each base vertex through
## `morph`. Relative mode stores absolute morphed positions; the engine derives the per-vertex delta.
func _blend_arrays(verts: PackedVector3Array, normals: PackedVector3Array, morph: Callable) -> Array:
	var out: Array = []
	out.resize(Mesh.ARRAY_MAX)
	var moved := PackedVector3Array()
	for v: Vector3 in verts:
		moved.append(morph.call(v))
	out[Mesh.ARRAY_VERTEX] = moved
	out[Mesh.ARRAY_NORMAL] = normals
	return out


# ── UI / runtime switching ────────────────────────────────────────────────────────────────────────────

func _build_ui() -> void:
	var panel := VBoxContainer.new()
	panel.set_anchors_preset(Control.PRESET_TOP_LEFT)
	panel.add_theme_constant_override("separation", 6)
	add_child(panel)

	var title := Label.new()
	title.text = "Character Phase 0 — RenderProfile demo"
	panel.add_child(title)

	var row := HBoxContainer.new()
	panel.add_child(row)
	row.add_child(_make_button("Native (1)", func() -> void: _set_profile(RenderProfile.Profile.NATIVE)))
	row.add_child(_make_button("Retro (2)", func() -> void: _set_profile(RenderProfile.Profile.RETRO)))
	row.add_child(_make_button("Toggle PSX geometry (M)", self._toggle_geometry_psx))

	_status = Label.new()
	panel.add_child(_status)


func _make_button(text: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.pressed.connect(cb)
	return b


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		match (event as InputEventKey).keycode:
			KEY_1: _set_profile(RenderProfile.Profile.NATIVE)
			KEY_2: _set_profile(RenderProfile.Profile.RETRO)
			KEY_M: _toggle_geometry_psx()


func _set_profile(p: int) -> void:
	_render.set_profile(p)
	# A slightly punchier retro read for the demo (see report-back on per-context tuning).
	if p == RenderProfile.Profile.RETRO:
		_render.set_retro_params(24.0, 0.6)
	_update_status()


func _toggle_geometry_psx() -> void:
	_geometry_psx = not _geometry_psx
	if _model != null:
		_render.set_geometry_psx(_model, _geometry_psx)
	_update_status()


func _update_status() -> void:
	if _status == null:
		return
	var prof: String = "RETRO" if _render.get_profile() == RenderProfile.Profile.RETRO else "NATIVE"
	_status.text = "Profile: %s    PSX geometry: %s    Viewport: %s" % [
		prof, ("ON" if _geometry_psx else "off"), str(_render.world_root().size)]


func _on_cosmetics_changed(id: StringName) -> void:
	# Demonstrates the assembler tapping the existing cosmetics_changed flow without breaking it.
	if _assembler != null and _has_autoload("PlayerCharacter"):
		_assembler.reapply_skin(PlayerCharacter.get_cosmetics(id))


# ── Reporting ───────────────────────────────────────────────────────────────────────────────────────

## Logs the morph weights that were applied (a body.* and a face.* channel), satisfying the acceptance
## "applies at least one body.* and one face.* morph".
func _report_morphs(def: CharacterDefinition) -> void:
	var merged: Dictionary = _assembler.resolved_morphs()
	DebugLog.character("[CHARSTD] demo assembled '%s': %d morph channels applied." % [def.id, merged.size()])
	for id: Variant in merged:
		DebugLog.character("[CHARSTD]   %s = %.2f" % [id, float(merged[id])])


func _has_autoload(name: String) -> bool:
	var root: Node = get_tree().root
	return root != null and root.has_node(NodePath(name))
