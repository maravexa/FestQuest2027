## HumanoidOutfit — the runtime equip path for the character-system clothing pipeline (character Phase 2).
##
## Equips a set of `OutfitItem`s onto an assembled character: it reskins each garment mesh onto the
## character's own `Skeleton3D` by bone name (so it animates), and clips the body's COVERED regions so skin
## can't poke through. It does NOT drive morphs itself — the garment's blendshapes are named to the same
## `MorphRegistry` ids as the body, so `HumanoidBodyShape` (re-applied by the caller after equip) drives body
## AND cloth from one weight set, in lockstep, at near-zero runtime cost. THAT is the whole trick: the
## "fit" was baked at import time (tools/blender/autofit_outfit.py for AUTOFIT, or hand-authored for
## SHIPS_MORPHS); at runtime both are just skinned meshes with morph-id blendshapes.
##
## No cloth physics / simulation — skinned + morph-following only (per the Phase 2 scope guard).
##
## Reusable + autoload-free like the other shared/3d/humanoid_* components. Garment attach reuses
## HumanoidCosmetics (the same name-based skin rebind hair/brows use); body hiding reuses
## SkinnedMeshUtil.clip_by_region against the body_v1 per-vertex region tag (BodyRegionMap). Safe / no-op on
## a body with no skeleton (procedural placeholder) or no region tag (legacy body), so it always degrades
## cleanly.
class_name HumanoidOutfit
extends RefCounted

## Prefix on every worn-garment node, distinct from HumanoidCosmetics' hair/brow prefix and PlayerAvatar's
## legacy WORN_ prefix, so the character-system outfit set clears independently of the others.
const OUTFIT_PREFIX: String = "CharOutfit_"

## Default inward skin offset (metres) when an OutfitItem leaves skin_offset < 0. ~5 mm wins the z-fight at
## a cloth boundary without a visible pinch. Tunable per item (OutfitItem.skin_offset).
const DEFAULT_SKIN_OFFSET: float = 0.005

## Node metadata key holding a body skin's pristine (unclipped) mesh while a hide mask is applied.
const _ORIG_BODY_META: StringName = &"_humanoid_outfit_body_orig"

## Cache: "<orig mesh id>:<hide_mask>:<offset millimetres>" → region-clipped ArrayMesh (shared, read-only).
static var _clip_cache: Dictionary = {}


## Equips `items` onto `model_root`: clears any previously-worn character outfit, reskins each garment onto
## the skeleton (in SlotRegistry layer order, inner → outer), and clips the body regions the items hide
## (combined mask) with the strongest requested inward skin offset. `base_hide` folds in regions hidden for a
## non-outfit reason — notably BodyRegion.HEAD when a separate face_v1 head is welded on (character Phase 3),
## so the body's built-in head is clipped at the neck seam. The caller MUST re-apply HumanoidBodyShape
## afterwards so the freshly-attached garment blendshapes pick up the body's morph weights.
## `palette_by_item` ({ item_id(String) → palette_id(String) }) recolours a base garment with a worn
## ClothingPalette at equip time: when an item has a palette, its surfaces are dyed from the palette's
## Main/Alt/Accent colours (via the item's role map, or auto-roles) instead of the item's own material_maps.
## Empty / no entry = the item renders with its own material_maps (its default look), unchanged.
static func apply(model_root: Node3D, items: Array[OutfitItem], base_hide: int = BodyRegion.NONE, palette_by_item: Dictionary = {}) -> void:
	clear(model_root)
	if model_root == null:
		return
	var skel: Skeleton3D = _find_skeleton(model_root)

	# Inner → outer, so worn parts are added in a deterministic stacking order.
	var sorted: Array[OutfitItem] = items.duplicate()
	sorted.sort_custom(func(a: OutfitItem, b: OutfitItem) -> bool: return a.draw_layer() < b.draw_layer())

	var combined_hide: int = base_hide
	var skin_offset: float = 0.0
	for item: OutfitItem in sorted:
		if item == null:
			continue
		if not item.fits_current_body():
			push_warning("HumanoidOutfit: '%s' targets body %s, not %s — skipping." % [
				item.id, item.target_body_version, CharacterStandard.BODY_VERSION])
			continue
		combined_hide |= item.hide_mask
		skin_offset = maxf(skin_offset, _resolved_offset(item))
		if skel == null:
			continue  # procedural body — garments need a rig; nothing to skin onto.
		var part: int = 0
		for path: String in item.mesh_paths:
			var label: String = "%s_%d" % [str(item.id), part]
			var added: Array[MeshInstance3D] = HumanoidCosmetics.attach(
					skel, path, label, OUTFIT_PREFIX, item.fit_scale)
			# A worn palette (base + colourway) recolours the part from the palette's Main/Alt/Accent;
			# otherwise the item's own material_maps apply (a no-op when empty). Either renders without
			# re-exporting the mesh.
			var maps: Dictionary = item.material_maps
			var pal_id: String = str(palette_by_item.get(str(item.id), ""))
			if pal_id != "":
				var pal: ClothingPalette = ClothingPaletteRegistry.get_palette(StringName(pal_id))
				if pal != null:
					# The base garment's role map AND its multi-region tint recipe (luminance / mask /
					# stripes) feed the palette resolve, so a palette recolours regions, not just flat-tints.
					var dye: Dictionary = ClothingDyer.read_dye(item.material_maps)
					maps = ClothingDyer.palette_material_maps(added, pal.colors_dict(), pal.finish_dict(),
							dye.get("roles", {}), dye.get("tint", {}))
			if not maps.is_empty():
				ClothingDyer.apply_to_meshes(added, maps)
			part += 1

	_apply_hide(model_root, combined_hide, skin_offset)


## Removes every worn character-outfit garment and restores the body to its full (unclipped) mesh. Safe /
## no-op when nothing is equipped. Leaves hair/brows (HumanoidCosmetics default prefix) and the legacy
## PlayerAvatar loadout untouched — independent namespaces.
static func clear(model_root: Node3D) -> void:
	if model_root == null:
		return
	var skel: Skeleton3D = _find_skeleton(model_root)
	if skel != null:
		HumanoidCosmetics.clear(skel, OUTFIT_PREFIX)
	_restore_body(model_root)


# ── Body-region hiding ────────────────────────────────────────────────────────────────────────────────

## Fraction of the body's height (measured up from the feet) that counts as the FOOT. A FEET hide drops
## everything below this line GEOMETRICALLY (mesh AABB), so closed footwear never shows the bare foot
## poking through. Geometry-based on purpose: it never relies on the per-vertex region vertex-colour,
## which some glTF imports drop or quantise (the region-colour clip silently no-ops there) — the bare
## foot is always the lowest part of the body, so a height cut is robust on any import.
const FOOT_CLIP_FRACTION: float = 0.075


## Clips the body skin to drop the regions in `hide_mask` (and shrink the boundary skin inward by
## `skin_offset`). Idempotent: restores first, then re-clips, so changing the worn set re-derives cleanly.
## No-op when there's no body mesh, leaving it whole.
static func _apply_hide(model_root: Node3D, hide_mask: int, skin_offset: float) -> void:
	_restore_body(model_root)
	if hide_mask == BodyRegion.NONE:
		return
	var mi: MeshInstance3D = _body_mesh(model_root)
	if mi == null or mi.mesh == null:
		return
	var orig: Mesh = mi.get_meta(_ORIG_BODY_META) if mi.has_meta(_ORIG_BODY_META) else mi.mesh
	var key: String = "%d:%d:%d" % [orig.get_instance_id(), hide_mask, int(round(skin_offset * 1000.0))]
	var clipped: Mesh = _clip_cache.get(key, null)
	if clipped == null:
		clipped = _clip_body(orig, hide_mask, skin_offset)
		if clipped == null:
			return  # nothing to drop — leave the body whole.
		_clip_cache[key] = clipped
	mi.set_meta(_ORIG_BODY_META, orig)
	mi.mesh = clipped


## Builds the clipped body mesh: the FEET region is removed GEOMETRICALLY (below the ankle line, robust to
## a missing region colour); every OTHER hidden region goes through the per-vertex region-colour clip.
## Returns null when nothing was dropped.
static func _clip_body(orig: Mesh, hide_mask: int, skin_offset: float) -> Mesh:
	var result: Mesh = orig
	if (hide_mask & BodyRegion.FEET) != 0:
		var aabb: AABB = orig.get_aabb()
		var cut_y: float = aabb.position.y + FOOT_CLIP_FRACTION * aabb.size.y
		var feet_clipped: ArrayMesh = SkinnedMeshUtil.clip_below_y(result, cut_y)
		if feet_clipped != null:
			result = feet_clipped
	var region_mask: int = hide_mask & ~BodyRegion.FEET
	if region_mask != BodyRegion.NONE:
		var region_clipped: ArrayMesh = SkinnedMeshUtil.clip_by_region(result, region_mask, skin_offset)
		if region_clipped != null:
			result = region_clipped
	return result if result != orig else null


## Swaps the stashed pristine body mesh back (per-instance, so it never touches another character built from
## the same shared body resource). No-op when nothing is clipped.
static func _restore_body(model_root: Node3D) -> void:
	for mi: MeshInstance3D in _all_meshes(model_root):
		if mi.has_meta(_ORIG_BODY_META):
			mi.mesh = mi.get_meta(_ORIG_BODY_META)
			mi.remove_meta(_ORIG_BODY_META)


# ── Internal ──────────────────────────────────────────────────────────────────────────────────────────

static func _resolved_offset(item: OutfitItem) -> float:
	return DEFAULT_SKIN_OFFSET if item.skin_offset < 0.0 else item.skin_offset


## The body skin MeshInstance3D. Prefers the one carrying the body_v1 per-vertex region tag, but falls
## back to the NON-worn mesh with the most vertices (the body dwarfs any garment) — so the body is still
## found, and the geometric FEET clip still fires, even when a glTF import drops the region vertex-colour.
static func _body_mesh(model_root: Node3D) -> MeshInstance3D:
	var best: MeshInstance3D = null
	var best_verts: int = -1
	for mi: MeshInstance3D in _all_meshes(model_root):
		# A previously-clipped instance stashes the ORIGINAL on meta; read that so detection is stable
		# whether or not we're mid-clip.
		var m: Mesh = mi.get_meta(_ORIG_BODY_META, mi.mesh) if mi.has_meta(_ORIG_BODY_META) else mi.mesh
		if m == null:
			continue
		if BodyRegionMap.has_region_data(m):
			return mi  # the tagged body — definitive
		if _is_worn(mi):
			continue  # a garment / hair, never the body
		var vc: int = _total_verts(m)
		if vc > best_verts:
			best_verts = vc
			best = mi
	return best


## True when `mi` is a worn garment / cosmetic attachment (its node or an ancestor carries OUTFIT_PREFIX
## or HumanoidCosmetics' prefix) rather than the base body.
static func _is_worn(mi: Node) -> bool:
	var n: Node = mi
	while n != null:
		var nm: String = n.name
		if nm.begins_with(OUTFIT_PREFIX) or nm.begins_with(HumanoidCosmetics.COSMETIC_PREFIX):
			return true
		n = n.get_parent()
	return false


static func _total_verts(mesh: Mesh) -> int:
	var n: int = 0
	for s: int in range(mesh.get_surface_count()):
		var arrays: Array = mesh.surface_get_arrays(s)
		var verts: Variant = arrays[Mesh.ARRAY_VERTEX] if arrays.size() > Mesh.ARRAY_VERTEX else null
		if verts is PackedVector3Array:
			n += (verts as PackedVector3Array).size()
	return n


static func _all_meshes(model_root: Node3D) -> Array[MeshInstance3D]:
	var out: Array[MeshInstance3D] = []
	for n: Node in model_root.find_children("*", "MeshInstance3D", true, false):
		out.append(n as MeshInstance3D)
	return out


static func _find_skeleton(model_root: Node3D) -> Skeleton3D:
	var found: Array[Node] = model_root.find_children("*", "Skeleton3D", true, false)
	return found[0] as Skeleton3D if not found.is_empty() else null
