## ModelMeshBuilder — dresses an instantiated prop scene with a GLB art model at runtime, replacing
## the scene's primitive placeholder meshes. Mirrors RockMeshBuilder / AquaticMeshBuilder: every
## standard spawn seam (WorldBuilder._spawn_vegetation / _spawn_mushroom, ChunkManager._spawn_row,
## BuildModeController's instantiate / thumbnail paths) calls dress() on every asset; it is a
## NO-OP unless the catalogue entry carries a "model" GLB path, so it is safe to call on everything.
##
## Why dressing (and not pointing the registry `scene` straight at the GLB): the `.tscn` carries the
## StaticBody3D root, the collider, the harvest script and the hard-named harvest containers
## (Berries / Blossom / Mushrooms) the gameplay relies on. dress() keeps all of that and swaps only
## the *visual*: it hides the placeholder body MeshInstance3Ds and parents an instanced GLB under a
## child named "Model". Because both the procedural scatter and the dev build menu route through these
## same seams, one "model" field on a registry entry flows the GLB to BOTH with no other code change.
##
## Fallback-safe: a missing / unloadable GLB (cached so it is not retried) leaves the placeholder
## visible, so the world still renders and harvests before the art is dropped in — the same philosophy
## as CharacterRoster / PlayerAvatar's GLB-or-placeholder body build. GLBs keep their own authored
## (textured) materials; the world's toon look is not re-applied to them.
class_name ModelMeshBuilder
extends RefCounted

## Registry-entry field marking an asset as GLB-dressable: the res:// path to its model.
const MODEL_FLAG: StringName = &"model"
## Name given to the instanced-GLB child so dress() is idempotent and other code can find it.
const MODEL_NODE: StringName = &"Model"

## Optional per-entry placement corrections (all default to "no change"):
##   model_height       float  — target world height (units) the GLB is uniform-scaled to fit, via its
##                               native AABB. Lets us size models we cannot eyeball without Godot.
##   model_size         float  — like model_height but fits the GLB's LARGEST AABB dimension to the
##                               target. Use for flat / compact items (path tiles, coins, books) whose
##                               height is near zero, where a height fit would blow up the footprint.
##   model_scale        float  — extra uniform multiplier (applied on top of any fit). Default 1.
##   model_y            float  — local Y offset (pre-instance-scale) to seat the model on its origin.
##   model_yaw          float  — local Y rotation (degrees), e.g. to face a laid-out item the right way.
##   model_keep_overlay bool   — keep the procedural meshes inside a harvest container (Berries /
##                               Blossom / Mushrooms) visible OVER the GLB body. Used by fruit trees,
##                               berry bushes and the palm's coconuts, whose pickable fruit/berries have
##                               no GLB of their own — so the new tree/bush body shows the procedural
##                               fruit as a gameplay-readable overlay.
const HEIGHT_FIELD: StringName = &"model_height"
const SIZE_FIELD: StringName = &"model_size"
const SCALE_FIELD: StringName = &"model_scale"
const Y_FIELD: StringName = &"model_y"
const YAW_FIELD: StringName = &"model_yaw"
const KEEP_OVERLAY_FIELD: StringName = &"model_keep_overlay"

## Harvest containers whose contents are spared when model_keep_overlay is set (see above).
const KEEP_CONTAINERS: Array[StringName] = [&"Berries", &"Blossom", &"Mushrooms"]

## PackedScene by path (a failed load is cached as null so a missing GLB is not retried every spawn).
static var _packed_cache: Dictionary = {}
## Native (pre-scale) merged mesh AABB by path, computed once for the fit.
static var _aabb_cache: Dictionary = {}


## Dresses one instantiated prop scene from its catalogue `entry`: hides the placeholder body meshes
## and parents the entry's GLB under a "Model" child, scaled / offset per the optional fields above.
## A no-op for entries without a "model" path, so spawners can call it on every asset. Idempotent: an
## instance already carrying a "Model" child is left alone.
static func dress(inst: Node3D, entry: Dictionary) -> void:
	if inst == null:
		return
	var path: String = String(entry.get(MODEL_FLAG, ""))
	if path == "":
		return
	if inst.has_node(NodePath(String(MODEL_NODE))):
		return
	var model: Node3D = build_fitted(path,
			float(entry.get(HEIGHT_FIELD, 0.0)),
			float(entry.get(SIZE_FIELD, 0.0)),
			float(entry.get(SCALE_FIELD, 1.0)))
	if model == null:
		return
	model.name = String(MODEL_NODE)
	# Hide the placeholder primitives (the GLB is not a child yet, so its own meshes survive).
	_hide_placeholders(inst, bool(entry.get(KEEP_OVERLAY_FIELD, false)))
	model.position = Vector3(0.0, float(entry.get(Y_FIELD, 0.0)), 0.0)
	model.rotation_degrees = Vector3(0.0, float(entry.get(YAW_FIELD, 0.0)), 0.0)
	inst.add_child(model)


## Loads a GLB and returns it as a Node3D uniform-scaled to fit `height` (its Y extent) OR `size` (its
## largest extent), times `extra_scale`. Returns null for an empty / unloadable path. Shared by dress()
## and by PlayerAvatar's worn-gear visuals, so both size GLBs the same way without per-asset authoring.
static func build_fitted(path: String, height: float = 0.0, size: float = 0.0, extra_scale: float = 1.0) -> Node3D:
	if path == "":
		return null
	var packed: PackedScene = _load(path)
	if packed == null:
		return null
	var model: Node3D = packed.instantiate() as Node3D
	if model == null:
		push_warning("ModelMeshBuilder: '%s' did not instance a Node3D; using placeholder." % path)
		return null
	var s: float = extra_scale
	if height > 0.0 or size > 0.0:
		var native: AABB = _native_aabb(path, packed)
		if height > 0.0 and native.size.y > 0.0001:
			s *= height / native.size.y
		elif size > 0.0:
			var largest: float = maxf(native.size.x, maxf(native.size.y, native.size.z))
			if largest > 0.0001:
				s *= size / largest
	model.scale = Vector3.ONE * s
	return model


## Uniform-scales an ALREADY-BUILT node tree to fit `height` (its Y extent) OR `size` (its largest
## extent), times `extra_scale` — the in-place counterpart of build_fitted, for content composed at
## runtime (e.g. a WeaponAssembler weapon root) rather than loaded from one GLB. Mirrors build_fitted's
## fit maths so an assembled weapon sizes exactly like a one-piece weapon GLB. No-op for a null node.
static func fit_node(node: Node3D, height: float = 0.0, size: float = 0.0, extra_scale: float = 1.0) -> void:
	if node == null:
		return
	var s: float = extra_scale
	if height > 0.0 or size > 0.0:
		var native: AABB = _merged_aabb(node)
		if height > 0.0 and native.size.y > 0.0001:
			s *= height / native.size.y
		elif size > 0.0:
			var largest: float = maxf(native.size.x, maxf(native.size.y, native.size.z))
			if largest > 0.0001:
				s *= size / largest
	node.scale = Vector3.ONE * s


## The merged AABB (root-local) of every MeshInstance3D under `root` — public wrapper of _merged_aabb,
## used by WeaponAssembler to size the procedural grip sleeve to the shaft it wraps.
static func merged_aabb(root: Node3D) -> AABB:
	return _merged_aabb(root)


## Hides every placeholder MeshInstance3D under `inst`. When `keep_overlay`, meshes inside a harvest
## container (Berries / Blossom / Mushrooms) stay visible so the procedural fruit / berries read over
## the GLB body.
static func _hide_placeholders(inst: Node3D, keep_overlay: bool) -> void:
	for mi: MeshInstance3D in _collect_meshes(inst):
		if keep_overlay and _under_keep_container(mi, inst):
			continue
		mi.visible = false


## True when `node` sits at or below a harvest-container Node3D (by name) on the way up to `stop`.
static func _under_keep_container(node: Node, stop: Node) -> bool:
	var n: Node = node
	while n != null and n != stop:
		if n is Node3D and KEEP_CONTAINERS.has(StringName(n.name)):
			return true
		n = n.get_parent()
	return false


## Every MeshInstance3D at or below `node`.
static func _collect_meshes(node: Node) -> Array[MeshInstance3D]:
	var out: Array[MeshInstance3D] = []
	if node is MeshInstance3D:
		out.append(node)
	for c: Node in node.get_children():
		out.append_array(_collect_meshes(c))
	return out


## Cached PackedScene load — guards on ResourceLoader.exists so a not-yet-imported GLB is a clean
## fallback, and caches the (possibly null) result so a missing model is not re-probed per spawn.
static func _load(path: String) -> PackedScene:
	if _packed_cache.has(path):
		return _packed_cache[path]
	var packed: PackedScene = null
	if ResourceLoader.exists(path):
		packed = load(path) as PackedScene
	if packed == null:
		push_warning("ModelMeshBuilder: could not load model '%s'; using placeholder." % path)
	_packed_cache[path] = packed
	return packed


## Native (pre-scale) merged mesh AABB for a GLB, measured once per path from a throwaway instance so
## the fit needs no in-editor authoring of each model's size.
static func _native_aabb(path: String, packed: PackedScene) -> AABB:
	if _aabb_cache.has(path):
		return _aabb_cache[path]
	var ab: AABB = AABB()
	var probe: Node3D = packed.instantiate() as Node3D
	if probe != null:
		ab = _merged_aabb(probe)
		probe.free()
	_aabb_cache[path] = ab
	return ab


## Merged AABB of all MeshInstance3D descendants of `root`, in root-local space.
static func _merged_aabb(root: Node3D) -> AABB:
	var bounds: AABB = AABB()
	var have: bool = false
	for mi: MeshInstance3D in _collect_meshes(root):
		if mi.mesh == null:
			continue
		var local: AABB = _relative_xform(root, mi) * mi.get_aabb()
		if have:
			bounds = bounds.merge(local)
		else:
			bounds = local
			have = true
	return bounds


## Transform mapping `descendant`'s local space into `root`'s, accumulating transforms up to (not
## including) root — so a mesh nested under extra GLB Node3D layers is measured correctly.
static func _relative_xform(root: Node3D, descendant: Node3D) -> Transform3D:
	var x: Transform3D = Transform3D.IDENTITY
	var n: Node3D = descendant
	while n != null and n != root:
		x = n.transform * x
		n = n.get_parent() as Node3D
	return x
