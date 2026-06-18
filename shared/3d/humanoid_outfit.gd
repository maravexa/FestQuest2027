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
static func apply(model_root: Node3D, items: Array[OutfitItem], base_hide: int = BodyRegion.NONE) -> void:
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
			HumanoidCosmetics.attach(skel, path, label, OUTFIT_PREFIX)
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

## Clips the body skin to drop the regions in `hide_mask` (and shrink the boundary skin inward by
## `skin_offset`). Idempotent: restores first, then re-clips, so changing the worn set re-derives cleanly.
## No-op when there's no body mesh with region data (legacy / placeholder body), leaving it whole.
static func _apply_hide(model_root: Node3D, hide_mask: int, skin_offset: float) -> void:
	_restore_body(model_root)
	if hide_mask == BodyRegion.NONE:
		return
	var mi: MeshInstance3D = _body_mesh(model_root)
	if mi == null or mi.mesh == null:
		return
	var orig: Mesh = mi.mesh
	var key: String = "%d:%d:%d" % [orig.get_instance_id(), hide_mask, int(round(skin_offset * 1000.0))]
	var clipped: ArrayMesh = _clip_cache.get(key, null)
	if clipped == null:
		clipped = SkinnedMeshUtil.clip_by_region(orig, hide_mask, skin_offset)
		if clipped == null:
			return  # couldn't safely clip — leave the body whole rather than risk a hole.
		_clip_cache[key] = clipped
	mi.set_meta(_ORIG_BODY_META, orig)
	mi.mesh = clipped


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


## The body skin MeshInstance3D — the one carrying the body_v1 per-vertex region tag. Falls back to null
## (no hiding) when no tagged body is present.
static func _body_mesh(model_root: Node3D) -> MeshInstance3D:
	for mi: MeshInstance3D in _all_meshes(model_root):
		# A previously-clipped instance stashes the ORIGINAL on meta; read that so detection is stable
		# whether or not we're mid-clip.
		var m: Mesh = mi.get_meta(_ORIG_BODY_META, mi.mesh) if mi.has_meta(_ORIG_BODY_META) else mi.mesh
		if m != null and BodyRegionMap.has_region_data(m):
			return mi
	return null


static func _all_meshes(model_root: Node3D) -> Array[MeshInstance3D]:
	var out: Array[MeshInstance3D] = []
	for n: Node in model_root.find_children("*", "MeshInstance3D", true, false):
		out.append(n as MeshInstance3D)
	return out


static func _find_skeleton(model_root: Node3D) -> Skeleton3D:
	var found: Array[Node] = model_root.find_children("*", "Skeleton3D", true, false)
	return found[0] as Skeleton3D if not found.is_empty() else null
