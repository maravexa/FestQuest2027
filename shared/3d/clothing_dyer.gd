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
static func build_material_maps(roles: Dictionary, colors: Dictionary, finish: Dictionary) -> Dictionary:
	var surfaces: Dictionary = {}
	for key: Variant in roles:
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
			surfaces[String(key)] = entry
	return {
		"surfaces": surfaces,
		"dye": {
			"roles": _roles_to_strings(roles),
			"colors": _colors_to_hex(colors),
			"finish": _finish_to_plain(finish),
		},
	}


## Builds material_maps for `meshes` from a PALETTE's colours / finish (the same `colors` + `finish` shape
## build_material_maps takes). Each surface's role comes from `base_roles` (surface_key → Role) when the base
## garment supplies one, else is auto-assigned by the imported material name, defaulting any unmatched
## surface to MAIN so a single-surface garment always colours. This is how a worn palette recolours a base
## garment at equip time (base geometry + roles, palette colours).
static func palette_material_maps(meshes: Array[MeshInstance3D], colors: Dictionary, finish: Dictionary, base_roles: Dictionary = {}) -> Dictionary:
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
	return build_material_maps(roles, colors, finish)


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
	return { "roles": roles, "colors": colors, "finish": finish }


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

## A cached, styled DUPLICATE of `src` per the spec dict. Duplicating keeps the source's textures / normal
## map / other params and only repaints the fields the spec names, so a textured garment recolours without
## losing its texture (albedo_color multiplies the albedo texture, exactly like EIFactionPainter).
static func _styled(src: Material, spec: Dictionary) -> Material:
	var src_id: int = src.get_instance_id() if src != null else 0
	var key: String = "%d:%s" % [src_id, _spec_hash(spec)]
	if _cache.has(key):
		return _cache[key] as Material
	var dup: Material = src.duplicate() as Material if src != null else StandardMaterial3D.new()
	_apply_spec(dup, spec)
	_cache[key] = dup
	return dup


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

## A stable hash string for a spec dict, so two equal specs share one cached material regardless of key
## insertion order.
static func _spec_hash(spec: Dictionary) -> String:
	return "%s|%s|%s|%s|%s" % [
		str(spec.get("albedo", "")), str(spec.get("metallic", "")),
		str(spec.get("roughness", "")), str(spec.get("emission", "")),
		str(spec.get("emission_energy", "")),
	]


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
