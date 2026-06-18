## NeckSeam — the neck_seam_v1 contract that welds any face_v1 head to any body_v1 body (character Phase 3).
##
## The seam is RIG-DERIVED, not a baked metre constant: it sits at the top of the `Neck` bone, so the plane
## is scale-correct on any character / morph (the same trick HumanoidBodyMask uses for the outfit neck-clip).
## The SHIPPED body_v1 is split neck-DOWN by split_head.py (no head to remove at runtime); the face_v1 head —
## which shares the body's seam vertex RING (identical positions + UVs + normals, since both are carved from
## one source) — is welded on by HumanoidHead. (A non-split/full body that still has a head degrades cleanly:
## the assembler folds BodyRegion.HEAD into the hide mask so HumanoidOutfit's region clip drops it.) Continuity
## is therefore solved at BAKE time (shared ring + shared skin-texture region + overlap collar); the runtime
## just attaches, no per-frame cost.
##
## This file is the contract HOLDER + validator: it computes the seam plane from a skeleton, compares two
## seam rings (a modded head's vs the stock body's) for weldability, and reads/writes the checked-in
## snapshots/neck_seam_v1.json the split tool emits (the canonical ring positions + UVs, for reference and
## interop checks). Pure data + FileAccess — runnable headless. Additive-only after freeze (a new topology is
## neck_seam_v2).
class_name NeckSeam

## The checked-in canonical seam ring (positions + UVs), emitted by tools/blender/split_head.py.
const CONTRACT_PATH: String = "res://plugin_api/character/snapshots/neck_seam_v1.json"

## Neck-bone candidates across the supported rigs, in preference order (the seam is at the TOP of this bone).
const SEAM_BONES: Array[String] = ["Neck", "neck_01", "neck01", "neck", "spine_03", "mixamorig:Neck"]

## Two seam rings weld cleanly when every matched vertex agrees within these tolerances (metres / UV units).
const POS_EPSILON: float = 0.001
const UV_EPSILON: float = 0.002


## The seam plane height (local/skeleton-space Y) for `skel`: the TOP of the neck bone — i.e. the child
## (Head) bone's rest origin when present, else the neck bone's own rest origin nudged up by its length.
## Returns NAN when no neck bone resolves, so the caller leaves the body whole rather than guess.
static func seam_y(skel: Skeleton3D) -> float:
	if skel == null:
		return NAN
	var neck: int = _find_bone(skel, SEAM_BONES)
	if neck < 0:
		return NAN
	# The seam is the neck/head boundary = the neck bone's CHILD origin (the head) when we can find it.
	var head: int = skel.find_bone("Head")
	if head != -1 and skel.get_bone_parent(head) == neck:
		return skel.get_bone_global_rest(head).origin.y
	# Fallback: the neck bone origin (the chin/jaw sits a little above; good enough as a cut plane).
	return skel.get_bone_global_rest(neck).origin.y


## Compares a candidate ring against a reference ring for weldability. `a_pos`/`b_pos` are the ordered ring
## vertex positions, `a_uv`/`b_uv` the matching UVs (same order). Returns
##   { ok, reason, max_pos_err, max_uv_err, count }.
## ok=false when the counts differ or any matched pair exceeds POS/UV epsilon. Order-sensitive: the split
## tool emits both rings in the same winding so a modded head and the body line up index-for-index.
static func rings_match(a_pos: PackedVector3Array, b_pos: PackedVector3Array, a_uv: PackedVector2Array, b_uv: PackedVector2Array) -> Dictionary:
	if a_pos.size() != b_pos.size():
		return {"ok": false, "reason": "ring vertex count differs (%d vs %d)" % [a_pos.size(), b_pos.size()], "max_pos_err": INF, "max_uv_err": INF, "count": 0}
	var max_pos: float = 0.0
	var max_uv: float = 0.0
	for i: int in range(a_pos.size()):
		max_pos = maxf(max_pos, a_pos[i].distance_to(b_pos[i]))
		if i < a_uv.size() and i < b_uv.size():
			max_uv = maxf(max_uv, a_uv[i].distance_to(b_uv[i]))
	var ok: bool = max_pos <= POS_EPSILON and max_uv <= UV_EPSILON
	var reason: String = "" if ok else "ring exceeds tolerance (pos %.4f, uv %.4f)" % [max_pos, max_uv]
	return {"ok": ok, "reason": reason, "max_pos_err": max_pos, "max_uv_err": max_uv, "count": a_pos.size()}


## Loads the canonical contract ring from snapshots/neck_seam_v1.json, or {} when absent (the split tool
## hasn't run / the asset isn't shipped). Shape: { "version": 1, "positions": [[x,y,z]…], "uvs": [[u,v]…] }.
static func load_contract() -> Dictionary:
	if not FileAccess.file_exists(CONTRACT_PATH):
		return {}
	var f: FileAccess = FileAccess.open(CONTRACT_PATH, FileAccess.READ)
	if f == null:
		return {}
	var parsed: Variant = JSON.parse_string(f.get_as_text())
	f.close()
	return parsed as Dictionary if parsed is Dictionary else {}


## The canonical ring as (positions, uvs) typed arrays, or empty arrays when no contract is present.
static func contract_ring() -> Array:
	var c: Dictionary = load_contract()
	var pos := PackedVector3Array()
	var uv := PackedVector2Array()
	for p: Variant in c.get("positions", []):
		if p is Array and (p as Array).size() >= 3:
			pos.append(Vector3(float(p[0]), float(p[1]), float(p[2])))
	for u: Variant in c.get("uvs", []):
		if u is Array and (u as Array).size() >= 2:
			uv.append(Vector2(float(u[0]), float(u[1])))
	return [pos, uv]


## Validates a candidate head's seam ring against the checked-in canonical contract (a modder-interop
## check). Passes when no contract is shipped yet (graceful, like the absent body_v1 mesh). Returns the same
## shape as rings_match plus ok=true/"no contract" when there's nothing to check against.
static func validate_against_contract(head_pos: PackedVector3Array, head_uv: PackedVector2Array) -> Dictionary:
	var ring: Array = contract_ring()
	var pos: PackedVector3Array = ring[0]
	if pos.is_empty():
		return {"ok": true, "reason": "no neck_seam_v1 contract shipped — skipped", "max_pos_err": 0.0, "max_uv_err": 0.0, "count": 0}
	return rings_match(head_pos, pos, head_uv, ring[1])


# ── Internal ──────────────────────────────────────────────────────────────────────────────────────────

static func _find_bone(skel: Skeleton3D, candidates: Array) -> int:
	for c: Variant in candidates:
		var idx: int = skel.find_bone(str(c))
		if idx != -1:
			return idx
	for c: Variant in candidates:
		var needle: String = str(c).to_lower()
		for i: int in range(skel.get_bone_count()):
			if skel.get_bone_name(i).to_lower() == needle:
				return i
	return -1
