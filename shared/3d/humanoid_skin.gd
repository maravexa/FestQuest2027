## HumanoidSkin — swaps the body + head SKIN surfaces to the skin_tattoo shader so a baked tattoo texture is
## composited over the skin (character Phase 4). Because the tattoo lives in the skin's UV space, it rides
## morphs + animation for free — the payoff of texture-space painting over Decal nodes. One tattoo texture
## covers BOTH body_v1 and face_v1 (shared UV atlas), so a tattoo spans the neck seam.
##
## It carries the CURRENT skin tint (the cosmetics albedo set by PlayerAvatar._tint_cosmetics) and the
## imported skin texture into the skin_tattoo material, so the skin keeps its colour + toon look and just
## gains the ink. apply_tattoo() stashes the prior surface material so clear_tattoo() restores the plain
## tinted skin exactly. Idempotent (reads the pristine state each call, so re-applying never compounds).
##
## Reusable + autoload-free. Targets the body skin mesh (the one carrying body_v1 region data) and the welded
## head mesh (tagged morph_ns = "face"); within those, only surfaces whose material name reads as skin. No-op
## when neither is present, so it degrades cleanly on the procedural placeholder.
class_name HumanoidSkin
extends RefCounted

const SKIN_SHADER: Shader = preload("res://plugin_api/character/skin_tattoo.gdshader")

## Substrings (lowercased) marking a SKIN surface material (vs hair / eyes / cloth) — so we don't tattoo-shade
## the eyes bundled in a head mesh.
const _SKIN_HINTS: Array[String] = ["skin", "superhero", "body", "face", "head"]

## Per-surface metadata holding the pre-tattoo material so clear_tattoo() restores it. Keyed on the mesh node
## via an array meta (one entry per surface index, null where untouched).
const _ORIG_MATS_META: StringName = &"_humanoid_skin_orig_mats"


## Composites `tattoo_tex` (RGBA, the TattooBaker output) onto every skin surface of the body + head under
## `model_root`. `ink_sheen` (0..1) and an optional `tattoo_normal` add raised-ink relief. Re-applies cleanly.
static func apply_tattoo(model_root: Node3D, tattoo_tex: Texture2D, ink_sheen: float = 0.0, tattoo_normal: Texture2D = null) -> void:
	if model_root == null:
		return
	for mi: MeshInstance3D in _skin_meshes(model_root):
		_ensure_stash(mi)
		for s: int in range(mi.mesh.get_surface_count()):
			if not _is_skin_surface(mi, s):
				continue
			var mat := ShaderMaterial.new()
			mat.shader = SKIN_SHADER
			mat.set_shader_parameter("albedo_color", _base_color(mi, s))
			var base_tex: Texture2D = _base_texture(mi, s)
			if base_tex != null:
				mat.set_shader_parameter("skin_tex", base_tex)
				mat.set_shader_parameter("use_skin_tex", true)
			mat.set_shader_parameter("tattoo_tex", tattoo_tex)
			mat.set_shader_parameter("has_tattoo", tattoo_tex != null)
			mat.set_shader_parameter("ink_sheen", ink_sheen)
			if tattoo_normal != null:
				mat.set_shader_parameter("tattoo_normal", tattoo_normal)
				mat.set_shader_parameter("has_tattoo_normal", true)
			mi.set_surface_override_material(s, mat)


## Fast-path texture swap for live painting: when the skin surfaces are ALREADY on the tattoo shader (from a
## prior apply_tattoo), this just updates the `tattoo_tex` parameter — far cheaper than rebuilding a
## ShaderMaterial per surface on every preview frame. Falls back to a one-time full apply_tattoo when the skin
## is still plain (first stroke). Pass a transparent texture to show "nothing" while keeping the shader bound;
## use clear_tattoo() to fully restore the plain skin.
static func update_tattoo_texture(model_root: Node3D, tattoo_tex: Texture2D) -> void:
	if model_root == null:
		return
	for mi: MeshInstance3D in _skin_meshes(model_root):
		for s: int in range(mi.mesh.get_surface_count()):
			if not _is_skin_surface(mi, s):
				continue
			var mat: ShaderMaterial = mi.get_surface_override_material(s) as ShaderMaterial
			if mat == null or mat.shader != SKIN_SHADER:
				apply_tattoo(model_root, tattoo_tex)  # not yet swapped: do the one-time full apply
				return
			mat.set_shader_parameter("tattoo_tex", tattoo_tex)
			mat.set_shader_parameter("has_tattoo", tattoo_tex != null)


## Restores the plain (pre-tattoo) skin material on every surface HumanoidSkin previously swapped. Safe /
## no-op when no tattoo was applied.
static func clear_tattoo(model_root: Node3D) -> void:
	if model_root == null:
		return
	for mi: MeshInstance3D in _all_meshes(model_root):
		if not mi.has_meta(_ORIG_MATS_META):
			continue
		var orig: Array = mi.get_meta(_ORIG_MATS_META)
		for s: int in range(mini(orig.size(), mi.mesh.get_surface_count())):
			mi.set_surface_override_material(s, orig[s])
		mi.remove_meta(_ORIG_MATS_META)


# ── Internal ────────────────────────────────────────────────────────────────────────────────────────

## Stashes the current per-surface override materials once, so clear can restore them. Idempotent.
static func _ensure_stash(mi: MeshInstance3D) -> void:
	if mi.has_meta(_ORIG_MATS_META) or mi.mesh == null:
		return
	var orig: Array = []
	for s: int in range(mi.mesh.get_surface_count()):
		orig.append(mi.get_surface_override_material(s))
	mi.set_meta(_ORIG_MATS_META, orig)


## The body skin mesh (body_v1 region data) + the welded head mesh (morph_ns == "face").
static func _skin_meshes(model_root: Node3D) -> Array[MeshInstance3D]:
	var out: Array[MeshInstance3D] = []
	for mi: MeshInstance3D in _all_meshes(model_root):
		if mi.mesh == null:
			continue
		var is_body: bool = BodyRegionMap.has_region_data(mi.mesh)
		var is_head: bool = str(mi.get_meta(HumanoidBodyShape.MORPH_NS_META, "")) == "face"
		if is_body or is_head:
			out.append(mi)
	return out


## True when surface `s` of `mi` is skin (by imported material name), or — when no surface on the mesh names a
## skin hint — true for all surfaces (a single-material body whose skin material is unnamed).
static func _is_skin_surface(mi: MeshInstance3D, s: int) -> bool:
	var any_named: bool = false
	for i: int in range(mi.mesh.get_surface_count()):
		if _name_is_skin(mi.mesh.surface_get_material(i)):
			any_named = true
			break
	if not any_named:
		return true
	return _name_is_skin(mi.mesh.surface_get_material(s))


static func _name_is_skin(mat: Material) -> bool:
	if mat == null:
		return false
	var n: String = str(mat.resource_name).to_lower()
	for hint: String in _SKIN_HINTS:
		if n.contains(hint):
			return true
	return false


## The skin tint to carry forward: the current override's albedo (the cosmetics tint) when present, else the
## imported material's albedo, else white.
static func _base_color(mi: MeshInstance3D, s: int) -> Color:
	var cur: Material = mi.get_surface_override_material(s)
	var col: Variant = _albedo_of(cur)
	if col is Color:
		return col
	col = _albedo_of(mi.mesh.surface_get_material(s))
	return col if col is Color else Color.WHITE


static func _albedo_of(mat: Material) -> Variant:
	if mat is BaseMaterial3D:
		return (mat as BaseMaterial3D).albedo_color
	if mat is ShaderMaterial:
		var v: Variant = (mat as ShaderMaterial).get_shader_parameter("albedo_color")
		if v is Color:
			return v
	return null


## The imported skin texture (so the composite keeps any painted skin detail), or null.
static func _base_texture(mi: MeshInstance3D, s: int) -> Texture2D:
	var mat: Material = mi.mesh.surface_get_material(s)
	if mat is BaseMaterial3D:
		return (mat as BaseMaterial3D).albedo_texture
	return null


static func _all_meshes(model_root: Node3D) -> Array[MeshInstance3D]:
	var out: Array[MeshInstance3D] = []
	for n: Node in model_root.find_children("*", "MeshInstance3D", true, false):
		out.append(n as MeshInstance3D)
	return out
