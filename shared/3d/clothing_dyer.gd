## ClothingDyer — recolours and re-finishes a garment's surfaces at equip time from an OutfitItem's
## `material_maps`, so ONE base GLB can ship a dozen palette / finish variants without re-exporting the
## mesh. It is the clothing counterpart of EIFactionPainter (Empire Icon's faction recolour): it walks a
## model's MeshInstance3D surfaces and, for any surface the map names, overrides it with a DUPLICATE of
## the imported material whose albedo / metallic / roughness / emission are tuned to the variant. The
## shared imported material is never mutated (Godot shares a PackedScene's sub-resources between
## instances — mutating one would recolour them all), and tuned materials are cached per (source + spec)
## so a crowd of the same outfit reuses a handful of materials.
##
## THE THREE DYE ROLES — MAIN / ALT / ACCENT — are an EDITOR convenience: the Clothing Editor presents up
## to three colour swatches and assigns each garment surface to a role (auto by material name, hand-
## overridable). At save time the role colours are flattened into a per-surface `material_maps["surfaces"]`
## block, which is ALL the runtime reads. A garment with one surface simply gets MAIN. The optional
## `material_maps["dye"]` block records the role assignment so re-opening a saved variant restores the
## sliders; the runtime ignores it.
##
## Surfaces are keyed by `surface_key()` — the imported material's base name (lower-cased, Blender `.NNN`
## suffix stripped) when it has one, else `surface_<index>`. The editor derives keys the same way, so the
## map the editor writes is the map the equip path reads. Two surfaces sharing a material name share a key
## (and thus a dye) — which is the intended behaviour.
##
## Pure static, autoload-free, no ff27 dependency (it lives beside the other shared/3d/humanoid_* runtime
## helpers and is called from HumanoidOutfit), so the "delete ff27/ and shared still builds" invariant holds.
class_name ClothingDyer
extends RefCounted

## The three dye slots a surface can claim. NONE = leave the surface as the artist authored it.
enum Role { NONE = 0, MAIN = 1, ALT = 2, ACCENT = 3 }

## Convention map: imported material base-name (lower-cased, suffix-stripped) → dye Role. Extend to teach
## the dyer new art sets without touching a call site. Mirrors EIFactionPainter.ROLE_BY_NAME, with a third
## (ACCENT) role and clothing-flavoured synonyms. Unlisted names map to NONE and pass through unchanged.
const ROLE_BY_NAME: Dictionary = {
	"main": Role.MAIN, "base": Role.MAIN, "body": Role.MAIN, "cloth": Role.MAIN,
	"fabric": Role.MAIN, "primary": Role.MAIN,
	"alt": Role.ALT, "secondary": Role.ALT, "trim": Role.ALT, "lining": Role.ALT, "sleeve": Role.ALT,
	"accent": Role.ACCENT, "detail": Role.ACCENT, "banner": Role.ACCENT, "metal": Role.ACCENT,
	"buckle": Role.ACCENT, "belt": Role.ACCENT,
}

## Role → the string key used in the persisted `dye` block + the editor's colour/finish dicts.
const ROLE_KEYS: Dictionary = { Role.MAIN: "main", Role.ALT: "alt", Role.ACCENT: "accent" }
## Display order for the editor's swatch rows.
const ROLE_ORDER: Array[int] = [Role.MAIN, Role.ALT, Role.ACCENT]

## (source-material instance id + ":" + spec hash) → styled Material. Keyed by the spec (not the variant)
## so it is self-correcting across edits and bounded by (distinct garments × distinct dye specs).
static var _cache: Dictionary = {}


# ── Inspection (editor: discover a garment's dyeable surfaces) ───────────────────────────────────────

## The distinct dyeable surfaces under `root`, in discovery order, deduped by key. Each entry:
##   { "key": String, "material_name": String, "base_color": Color, "suggested_role": Role }
## The editor builds its role rows from this and seeds each swatch from `base_color`.
static func inspect(root: Node3D) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if root == null:
		return out
	var seen: Dictionary = {}
	for mi: MeshInstance3D in _meshes(root):
		if mi.mesh == null:
			continue
		for s: int in range(mi.mesh.get_surface_count()):
			var key: String = surface_key(mi, s)
			if seen.has(key):
				continue
			seen[key] = true
			var src: Material = mi.mesh.surface_get_material(s)
			out.append({
				"key": key,
				"material_name": "" if src == null else str(src.resource_name),
				"base_color": _albedo_of(src),
				"suggested_role": role_for_name("" if src == null else str(src.resource_name)),
			})
	return out


## The dye Role suggested for an imported material name, or Role.NONE when nothing matches.
static func role_for_name(mat_name: String) -> int:
	return int(ROLE_BY_NAME.get(_base_name(mat_name), Role.NONE))


## The persisted key for surface `s` of `mi`: the imported material's base name when it has one, else
## `surface_<index>`. Editor and runtime BOTH derive keys through here so they always agree.
static func surface_key(mi: MeshInstance3D, s: int) -> String:
	if mi == null or mi.mesh == null:
		return "surface_%d" % s
	var src: Material = mi.mesh.surface_get_material(s)
	var base: String = "" if src == null else _base_name(str(src.resource_name))
	return base if base != "" else "surface_%d" % s


# ── Build (editor: role assignment → persisted material_maps) ────────────────────────────────────────

## Flattens the editor's role state into a persisted `material_maps`. `roles` is { surface_key: Role };
## `colors` is { "main"/"alt"/"accent": Color }; `finish` is { role_key: { metallic, roughness, emission
## (Color), emission_energy } } (any field optional). Produces { "surfaces": {…}, "dye": {…} } — the
## `surfaces` block is what the runtime applies; `dye` lets the editor reconstruct the sliders later.
## `tint` ({ surface_key: { mode, …params } }) opts a surface into the multi-region garment_tint shader
## (luminance / mask / stripes) instead of a flat albedo multiply — so the WHOLE palette (Main+Alt+Accent)
## recolours regions WITHIN that one surface (e.g. white cloth → Main, black trim → Alt). A surface absent
## from `tint` keeps the flat per-role albedo path.
static func build_material_maps(roles: Dictionary, colors: Dictionary, finish: Dictionary, tint: Dictionary = {}) -> Dictionary:
	var surfaces: Dictionary = {}
	for key: Variant in roles:
		var skey: String = String(key)
		# Tint-mode surface: carries the mode + ALL three palette colours (the shader picks per region).
		if tint.has(skey):
			surfaces[skey] = _tint_spec(tint[skey], colors)
			continue
		var role: int = int(roles[key])
		var rk: String = String(ROLE_KEYS.get(role, ""))
		if rk == "":
			continue  # Role.NONE — surface left as authored.
		var entry: Dictionary = {}
		if colors.has(rk):
			entry["albedo"] = _color_to_hex(colors[rk])
		var f: Dictionary = finish.get(rk, {})
		if f.has("metallic"):
			entry["metallic"] = clampf(float(f["metallic"]), 0.0, 1.0)
		if f.has("roughness"):
			entry["roughness"] = clampf(float(f["roughness"]), 0.0, 1.0)
		if f.has("emission_energy") and float(f["emission_energy"]) > 0.0:
			entry["emission"] = _color_to_hex(f.get("emission", Color.BLACK))
			entry["emission_energy"] = float(f["emission_energy"])
		if not entry.is_empty():
			surfaces[skey] = entry
	return {
		"surfaces": surfaces,
		"dye": {
			"roles": _roles_to_strings(roles),
			"colors": _colors_to_hex(colors),
			"finish": _finish_to_plain(finish),
			"tint": tint.duplicate(true),
		},
	}


## A runtime tint-mode surface spec: the mode + structural params from `recipe`, plus the three role colours
## (Main/Alt/Accent) the garment_tint shader recolours regions with. `_styled` builds a ShaderMaterial from it.
static func _tint_spec(recipe: Dictionary, colors: Dictionary) -> Dictionary:
	var t: Dictionary = {
		"tint_mode": String(recipe.get("mode", "luminance")),
		"main": _color_to_hex(colors.get("main", Color.WHITE)),
		"alt": _color_to_hex(colors.get("alt", Color.WHITE)),
		"accent": _color_to_hex(colors.get("accent", Color.WHITE)),
	}
	for k: String in ["split_lo", "split_hi", "mask_path", "stripe_count", "stripe_axis", "stripe_width", "stripe_role_count"]:
		if recipe.has(k):
			t[k] = recipe[k]
	return t


## Builds material_maps for `meshes` from a PALETTE's colours / finish (the same `colors` + `finish` shape
## build_material_maps takes). Each surface's role comes from `base_roles` (surface_key → Role) when the base
## garment supplies one, else is auto-assigned by the imported material name, defaulting any unmatched
## surface to MAIN so a single-surface garment always colours. This is how a worn palette recolours a base
## garment at equip time (base geometry + roles, palette colours).
## `base_tint` ({ surface_key: recipe }) carries the base garment's multi-region tint mode (luminance / mask
## / stripes), so a worn palette recolours regions WITHIN a surface, not just flat-tints it.
static func palette_material_maps(meshes: Array[MeshInstance3D], colors: Dictionary, finish: Dictionary, base_roles: Dictionary = {}, base_tint: Dictionary = {}) -> Dictionary:
	var roles: Dictionary = {}
	for mi: MeshInstance3D in meshes:
		if mi == null or mi.mesh == null:
			continue
		for s: int in range(mi.mesh.get_surface_count()):
			var key: String = surface_key(mi, s)
			if roles.has(key):
				continue
			if base_roles.has(key):
				roles[key] = int(base_roles[key])
			else:
				var src: Material = mi.mesh.surface_get_material(s)
				var r: int = role_for_name("" if src == null else str(src.resource_name))
				roles[key] = r if r != Role.NONE else Role.MAIN
	return build_material_maps(roles, colors, finish, base_tint)


## Reverses build_material_maps' `dye` block into { "roles": { key: Role }, "colors": { rk: Color },
## "finish": { rk: { metallic, roughness, emission: Color, emission_energy } } } so the editor can
## repopulate when a saved variant is re-opened. Empty dicts when there's no `dye` block.
static func read_dye(material_maps: Dictionary) -> Dictionary:
	var dye: Dictionary = material_maps.get("dye", {})
	var roles: Dictionary = {}
	for key: Variant in dye.get("roles", {}):
		roles[String(key)] = _role_from_string(str(dye["roles"][key]))
	var colors: Dictionary = {}
	for rk: Variant in dye.get("colors", {}):
		colors[String(rk)] = _color_from_hex(str(dye["colors"][rk]))
	var finish: Dictionary = {}
	for rk: Variant in dye.get("finish", {}):
		var f: Dictionary = dye["finish"][rk]
		finish[String(rk)] = {
			"metallic": float(f.get("metallic", 0.0)),
			"roughness": float(f.get("roughness", 1.0)),
			"emission": _color_from_hex(str(f.get("emission", "#000000"))),
			"emission_energy": float(f.get("emission_energy", 0.0)),
		}
	return { "roles": roles, "colors": colors, "finish": finish, "tint": dye.get("tint", {}) }


# ── Apply (runtime + editor preview) ─────────────────────────────────────────────────────────────────

## Applies `material_maps` to every dyeable surface under `root`. Safe / no-op for an empty map or a model
## with no matching surfaces. Used by the editor's live preview (re-derives + re-applies on every edit).
static func apply_to_root(root: Node3D, material_maps: Dictionary) -> void:
	if root == null:
		return
	apply_to_meshes(_meshes(root), material_maps)


## Applies `material_maps` to a specific set of meshes — the array HumanoidCosmetics.attach() returns for a
## freshly-equipped garment, so the equip path can dye exactly the parts it just added. Each surface is set
## to its styled override when the map names it, else explicitly cleared (override → null) so the editor's
## live re-apply reverts a surface whose role was cleared back to its imported material.
static func apply_to_meshes(meshes: Array[MeshInstance3D], material_maps: Dictionary) -> void:
	var surfaces: Dictionary = material_maps.get("surfaces", {})
	for mi: MeshInstance3D in meshes:
		if mi == null or mi.mesh == null:
			continue
		for s: int in range(mi.mesh.get_surface_count()):
			var spec: Variant = surfaces.get(surface_key(mi, s), null)
			if spec is Dictionary:
				mi.set_surface_override_material(s, _styled(mi.mesh.surface_get_material(s), spec))
			else:
				mi.set_surface_override_material(s, null)


# ── Material construction ────────────────────────────────────────────────────────────────────────────

## Path to the multi-region garment tint shader (luminance / mask / stripes), loaded lazily on first use.
const _TINT_SHADER_PATH: String = "res://shared/3d/garment_tint.gdshader"
static var _tint_shader: Shader = null


## A cached, styled material per the spec dict. A flat spec DUPLICATES the source (keeping textures / normal
## map and only repainting albedo/finish — the multiply tint). A spec with a `tint_mode` instead builds a
## garment_tint ShaderMaterial that recolours texture REGIONS by the palette's Main/Alt/Accent (so a black
## trim or a stripe recolours independently). Cached per (source + spec).
static func _styled(src: Material, spec: Dictionary) -> Material:
	var src_id: int = src.get_instance_id() if src != null else 0
	var key: String = "%d:%s" % [src_id, _spec_hash(spec)]
	if _cache.has(key):
		return _cache[key] as Material
	var mat: Material
	if spec.has("tint_mode"):
		mat = _tint_material(src, spec)
	else:
		mat = src.duplicate() as Material if src != null else StandardMaterial3D.new()
		_apply_spec(mat, spec)
	_cache[key] = mat
	return mat


## Builds a garment_tint ShaderMaterial from a tint-mode spec: carries the source's albedo texture + normal
## map (for shading detail), the three palette colours, the mode, and that mode's params.
static func _tint_material(src: Material, spec: Dictionary) -> ShaderMaterial:
	if _tint_shader == null:
		_tint_shader = load(_TINT_SHADER_PATH)
	var sm := ShaderMaterial.new()
	sm.shader = _tint_shader
	if src is BaseMaterial3D:
		var bm: BaseMaterial3D = src as BaseMaterial3D
		sm.set_shader_parameter("base_color", bm.albedo_color)
		if bm.albedo_texture != null:
			sm.set_shader_parameter("base_tex", bm.albedo_texture)
			sm.set_shader_parameter("use_base_tex", true)
		if bm.normal_enabled and bm.normal_texture != null:
			sm.set_shader_parameter("normal_tex", bm.normal_texture)
			sm.set_shader_parameter("use_normal", true)
	sm.set_shader_parameter("tint_main", _color_from_hex(str(spec.get("main", "#ffffff"))))
	sm.set_shader_parameter("tint_alt", _color_from_hex(str(spec.get("alt", "#ffffff"))))
	sm.set_shader_parameter("tint_accent", _color_from_hex(str(spec.get("accent", "#ffffff"))))
	var mode: String = str(spec.get("tint_mode", "luminance"))
	sm.set_shader_parameter("tint_mode", _TINT_MODE_INT.get(mode, 1))
	if spec.has("split_lo"):
		sm.set_shader_parameter("split_lo", float(spec["split_lo"]))
	if spec.has("split_hi"):
		sm.set_shader_parameter("split_hi", float(spec["split_hi"]))
	if mode == "mask" and spec.has("mask_path"):
		var tex: Resource = load(str(spec["mask_path"]))
		if tex is Texture2D:
			sm.set_shader_parameter("mask_tex", tex)
			sm.set_shader_parameter("use_mask", true)
	if mode == "stripes":
		sm.set_shader_parameter("stripe_count", float(spec.get("stripe_count", 6.0)))
		sm.set_shader_parameter("stripe_axis", int(spec.get("stripe_axis", 0)))
		sm.set_shader_parameter("stripe_width", float(spec.get("stripe_width", 0.5)))
		sm.set_shader_parameter("stripe_role_count", int(spec.get("stripe_role_count", 2)))
	return sm


const _TINT_MODE_INT: Dictionary = {"off": 0, "luminance": 1, "mask": 2, "stripes": 3}


## Writes a spec's fields onto a material. Supports the glTF StandardMaterial3D / ORMMaterial3D path and a
## toon ShaderMaterial (best-effort shader params), so a future toon art set dyes through the same call.
static func _apply_spec(mat: Material, spec: Dictionary) -> void:
	if mat is BaseMaterial3D:
		var bm: BaseMaterial3D = mat as BaseMaterial3D
		if spec.has("albedo"):
			bm.albedo_color = _color_from_hex(str(spec["albedo"]))
		if spec.has("metallic"):
			bm.metallic = clampf(float(spec["metallic"]), 0.0, 1.0)
		if spec.has("roughness"):
			bm.roughness = clampf(float(spec["roughness"]), 0.0, 1.0)
		if spec.has("emission_energy") and float(spec["emission_energy"]) > 0.0:
			bm.emission_enabled = true
			bm.emission = _color_from_hex(str(spec.get("emission", "#000000")))
			bm.emission_energy_multiplier = float(spec["emission_energy"])
	elif mat is ShaderMaterial:
		var sm: ShaderMaterial = mat as ShaderMaterial
		if spec.has("albedo"):
			sm.set_shader_parameter("albedo_color", _color_from_hex(str(spec["albedo"])))
		if spec.has("metallic"):
			sm.set_shader_parameter("metallic", float(spec["metallic"]))
		if spec.has("roughness"):
			sm.set_shader_parameter("roughness", float(spec["roughness"]))


## The imported albedo of a material (for seeding an editor swatch), or white when it has none.
static func _albedo_of(mat: Material) -> Color:
	if mat is BaseMaterial3D:
		return (mat as BaseMaterial3D).albedo_color
	if mat is ShaderMaterial:
		var v: Variant = (mat as ShaderMaterial).get_shader_parameter("albedo_color")
		if v is Color:
			return v
	return Color.WHITE


# ── Small helpers ────────────────────────────────────────────────────────────────────────────────────

## A stable hash string for a spec dict (a flat dye OR a tint-mode recipe), so two equal specs share one
## cached material. JSON of the whole spec covers every field (albedo / finish / tint_mode / params); specs
## built the same way stringify identically, and a worst-case mismatch is only a harmless extra cache entry.
static func _spec_hash(spec: Dictionary) -> String:
	return JSON.stringify(spec)


## Strip Blender's auto-dedup suffix (".001", …) and lower-case, so "Trim.003" → "trim".
static func _base_name(mat_name: String) -> String:
	var n: String = mat_name
	var dot: int = n.rfind(".")
	if dot > 0 and n.substr(dot + 1).is_valid_int():
		n = n.substr(0, dot)
	return n.to_lower()


static func _color_to_hex(c: Variant) -> String:
	return (c as Color).to_html(true) if c is Color else str(c)


static func _color_from_hex(hex: String) -> Color:
	return Color.html(hex) if Color.html_is_valid(hex) else Color.WHITE


static func _roles_to_strings(roles: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	for key: Variant in roles:
		out[String(key)] = String(ROLE_KEYS.get(int(roles[key]), "none"))
	return out


static func _role_from_string(s: String) -> int:
	match s:
		"main": return Role.MAIN
		"alt": return Role.ALT
		"accent": return Role.ACCENT
		_: return Role.NONE


static func _colors_to_hex(colors: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	for rk: Variant in colors:
		out[String(rk)] = _color_to_hex(colors[rk])
	return out


static func _finish_to_plain(finish: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	for rk: Variant in finish:
		var f: Dictionary = finish[rk]
		out[String(rk)] = {
			"metallic": float(f.get("metallic", 0.0)),
			"roughness": float(f.get("roughness", 1.0)),
			"emission": _color_to_hex(f.get("emission", Color.BLACK)),
			"emission_energy": float(f.get("emission_energy", 0.0)),
		}
	return out


## Every MeshInstance3D at or below `root` (including root itself).
static func _meshes(root: Node3D) -> Array[MeshInstance3D]:
	var out: Array[MeshInstance3D] = []
	if root is MeshInstance3D:
		out.append(root as MeshInstance3D)
	for n: Node in root.find_children("*", "MeshInstance3D", true, false):
		out.append(n as MeshInstance3D)
	return out
