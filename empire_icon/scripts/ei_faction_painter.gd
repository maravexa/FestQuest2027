## EIFactionPainter — paints a building's (or any model's) authored GLB with its FACTION colors at load
## time, so ONE saved model serves every faction instead of shipping a recolored GLB per faction.
##
## How it works: it walks the model's MeshInstance3D surfaces and, for any surface whose imported
## material NAME maps to a color ROLE (PRIMARY / SECONDARY), overrides that surface with an albedo-tinted
## DUPLICATE of the source material. The shared, imported material is never mutated, so two instances of
## the same GLB under different factions stay independent (Godot shares a PackedScene's sub-resources
## between instances — mutating one in place would recolor them all). Tinted materials are cached per
## (target color + source material) so a field of buildings reuses a handful of materials, not one each.
##
## The CONVENTION (the "standard" a mod adheres to): name a recolorable material `Main` (or `Primary` /
## `Roof`) to take the faction's PRIMARY color, and `Secondary` (or `Accent` / `Trim` / `Banner`) to take
## its SECONDARY color. EVERY OTHER material (Stone, Wood, Metal, …) is left exactly as the artist
## authored it. Matching is case-insensitive and ignores Blender's `.001` / `.005` duplicate suffixes, so
## a merged or duplicated GLB still recolors. Drop a building GLB that follows this convention into a mod
## and it is faction-painted automatically — no script required.
##
## Mirrors the proven PlayerAvatar._tint_cosmetics() approach (match by imported material name → tinted
## surface override) and RockMeshBuilder's per-color material cache. Empire-Icon-local: colors come from
## EILibrary.faction_*_color (the EIFactionDef overrides), never Constants directly, so a faction recolor
## in the Faction Editor stays inside Empire Icon.
class_name EIFactionPainter
extends RefCounted

## The two faction-driven color slots a material name can claim. NONE = leave the material as authored.
enum Role { NONE = 0, PRIMARY = 1, SECONDARY = 2 }

## Convention map: imported material base-name (lower-cased, suffix-stripped) -> color Role. Extend this
## to teach the painter new art sets without touching any call site.
const ROLE_BY_NAME: Dictionary = {
	"main": Role.PRIMARY,
	"primary": Role.PRIMARY,
	"roof": Role.PRIMARY,
	"secondary": Role.SECONDARY,
	"accent": Role.SECONDARY,
	"trim": Role.SECONDARY,
	"banner": Role.SECONDARY,
}

## (target color html + ":" + source-material instance id) -> tinted Material. Keyed by COLOR (not
## faction) so it is self-correcting: after the Faction Editor changes a color the new color yields a new
## key and a fresh tint, with no stale cache and no reload hook. Bounded (factions × distinct building
## materials), so it never grows with the number of placed buildings.
static var _cache: Dictionary = {}


## Paint every convention-named surface under `root` with `faction`'s primary / secondary colors (from
## the EIFactionDef overrides). A no-op for a model with no convention-named materials, so it is always
## safe to call — primitives, ships and un-themed props simply pass through unchanged.
static func paint(root: Node3D, faction: int) -> void:
	paint_with(root, EILibrary.faction_fill_color(faction), EILibrary.faction_secondary_color(faction))


## Lower-level: paint with explicit primary / secondary colors. Used by the Faction Editor preview, which
## must reflect UNSAVED color edits (the live EIFactionDef) rather than the persisted faction color.
static func paint_with(root: Node3D, primary: Color, secondary: Color) -> void:
	if root == null:
		return
	for m: Node in root.find_children("*", "MeshInstance3D", true, false):
		var mi: MeshInstance3D = m as MeshInstance3D
		if mi == null or mi.mesh == null:
			continue
		for s: int in range(mi.mesh.get_surface_count()):
			# Read the PRISTINE imported material off the (shared) mesh — not get_active_material, which
			# would return a prior override on re-apply. This keeps the source name + base color stable
			# across repeated applies and gives instances one shared source to key the cache on.
			var src: Material = mi.mesh.surface_get_material(s)
			if src == null:
				continue
			var role: int = _role_for(str(src.resource_name))
			if role == Role.NONE:
				continue
			var col: Color = primary if role == Role.PRIMARY else secondary
			mi.set_surface_override_material(s, _tinted(src, col))


## The color Role for an imported material name (case-insensitive, Blender `.NNN` dedup suffix stripped).
static func _role_for(mat_name: String) -> int:
	return int(ROLE_BY_NAME.get(_base_name(mat_name), Role.NONE))


## Strip Blender's auto-dedup suffix (".001", ".005", …) and lower-case, so "Main.005" -> "main".
static func _base_name(mat_name: String) -> String:
	var n: String = mat_name
	var dot: int = n.rfind(".")
	if dot > 0 and n.substr(dot + 1).is_valid_int():
		n = n.substr(0, dot)
	return n.to_lower()


## A cached, albedo-tinted DUPLICATE of `src`. Duplicating (rather than building a fresh material) keeps
## the source material's other properties — textures, roughness, metallic — and only repaints albedo, so
## a textured `Main` recolors without losing its texture. Cached by (color, source) so all instances of
## the same building+faction reuse one material instance.
static func _tinted(src: Material, col: Color) -> Material:
	var key: String = "%s:%d" % [col.to_html(true), src.get_instance_id()]
	if _cache.has(key):
		return _cache[key] as Material
	var dup: Material = src.duplicate() as Material
	_set_albedo(dup, col)
	_cache[key] = dup
	return dup


## Sets a material's albedo, supporting both the glTF StandardMaterial3D / ORMMaterial3D and a toon
## ShaderMaterial (so a future toon-shaded art set recolors through the same path).
static func _set_albedo(mat: Material, col: Color) -> void:
	if mat is BaseMaterial3D:
		(mat as BaseMaterial3D).albedo_color = col
	elif mat is ShaderMaterial:
		(mat as ShaderMaterial).set_shader_parameter("albedo_color", col)
