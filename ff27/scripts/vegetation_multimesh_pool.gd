## VegetationMultiMeshPool — the DORMANT tier (Phase 2, inert). Holds thousands of plants as cold
## MultiMesh data: one MultiMeshInstance3D bucket per (species, stage, lod) key, with stable handles
## so a future Phase-3 promotion step can find an instance after unrelated removals shuffled indices.
## Nothing in the live pipeline references this — it is exercised only by the dev harness + test.
##
## Correctness crux — add/remove WITHOUT reallocating the buffer per op:
##  * instance_count is the allocated CAPACITY (grown in chunks); visible_instance_count is the live
##    count, so slots 0..count-1 are the contiguous live set. (Re-assigning instance_count clears the
##    buffer — the classic perf trap — so we only do it when capacity is actually exceeded.)
##  * remove() is a SWAP-REMOVE: copy the last live instance into the freed slot, fix the moved
##    instance's back-reference, decrement visible_instance_count.
##  * _handle_to_index (Dictionary) + _index_to_handle (Array[int]) are kept as exact inverses.
##
## NOTE ON THE BACK-REF TYPE: index→handle is an Array[int], NOT a PackedInt32Array. Packed arrays are
## copy-on-write value types, so `var a := bucket.index_to_handle; a[i] = v` would mutate a COPY and the
## swap-remove write would silently not persist (and would be O(n) per op). Array has reference
## semantics → in-place O(1) mutation. The few-hundred-int cost per bucket is negligible.
##
## seed dimension of the bucket key is RESERVED but unused (see Phase-2 notes): with the no-generator
## decision there is exactly one mesh per (species, stage, lod) and variety comes from per-instance
## transform + tint, so seed collapses to a no-op here.
class_name VegetationMultiMeshPool
extends Node3D

## Visibility-range parity with the live veg cull (mirrors WorldBuilder.VEG_VISIBILITY_RANGE /
## VEG_VISIBILITY_MARGIN; kept as local consts so this node stays standalone/inert).
const VEG_VISIBILITY_RANGE: float = 200.0
const VEG_VISIBILITY_MARGIN: float = 20.0

## Capacity is grown in chunks; growth is the only time the buffer is reallocated.
const INITIAL_CAPACITY: int = 256
const GROW_CHUNK: int = 256

var tint_channel: VegetationTintChannel

# bucket_key (String) -> {
#   mmi: MultiMeshInstance3D, mm: MultiMesh, capacity: int,
#   handle_to_index: Dictionary[int,int], index_to_handle: Array[int] }
var _buckets: Dictionary = {}
# handle (int) -> bucket_key (String), so remove(handle) finds its bucket.
var _handle_bucket: Dictionary = {}
var _next_handle: int = 1
# Reusable fallback mesh when a species has no/unloadable GLB, so the buffer still works headless.
static var _fallback_mesh: BoxMesh = null


func _init(p_channel: VegetationTintChannel = null) -> void:
	tint_channel = p_channel if p_channel != null else VegetationTintChannel.new()


# ── public API ─────────────────────────────────────────────────────────────────

## Adds one dormant instance of `species` (stage/lod default mature/0). `position` is the world
## anchor; per-instance jitter (Y-rotation, scale, tilt) is applied here from the species fields.
## Returns a stable handle (> 0), or -1 if the bucket could not be created.
func append(species: VegetationSpecies, position: Vector3, tint: Color, rng: RandomNumberGenerator, stage: int = -1, lod: int = 0) -> int:
	if species == null:
		return -1
	var key: String = _bucket_key(species, stage, lod)
	var bucket: Dictionary = _ensure_bucket(key, species, stage)
	var mm: MultiMesh = bucket.mm
	var idx: int = mm.visible_instance_count
	if idx >= int(bucket.capacity):
		_grow(bucket)
	mm.set_instance_transform(idx, _jittered_transform(species, position, rng))
	tint_channel.set_instance_tint(mm, idx, tint)
	mm.visible_instance_count = idx + 1
	var handle: int = _next_handle
	_next_handle += 1
	var h2i: Dictionary = bucket.handle_to_index
	var i2h: Array[int] = bucket.index_to_handle
	h2i[handle] = idx
	i2h[idx] = handle
	_handle_bucket[handle] = key
	return handle


## Removes the instance for `handle` via swap-remove. No-op (false) for an unknown/dead handle.
func remove(handle: int) -> bool:
	if not _handle_bucket.has(handle):
		return false
	var bucket: Dictionary = _buckets[_handle_bucket[handle]]
	var mm: MultiMesh = bucket.mm
	var h2i: Dictionary = bucket.handle_to_index    # Dictionary: reference semantics, writes persist
	var i2h: Array[int] = bucket.index_to_handle    # Array: reference semantics, writes persist
	var idx: int = h2i[handle]
	var last: int = mm.visible_instance_count - 1
	if idx != last:
		# Copy the last live instance into the freed slot, then repoint its handle.
		mm.set_instance_transform(idx, mm.get_instance_transform(last))
		tint_channel.set_instance_tint(mm, idx, tint_channel.get_instance_tint(mm, last))
		var moved: int = i2h[last]
		h2i[moved] = idx
		i2h[idx] = moved
	mm.visible_instance_count = last
	i2h[last] = 0  # slot now beyond the live set; 0 = empty (handles start at 1)
	h2i.erase(handle)
	_handle_bucket.erase(handle)
	return true


## Frees all buckets (used by the harness when switching tint channel). Handles are invalidated.
func clear() -> void:
	for key: String in _buckets:
		var mmi: MultiMeshInstance3D = (_buckets[key] as Dictionary).mmi
		if is_instance_valid(mmi):
			mmi.queue_free()
	_buckets.clear()
	_handle_bucket.clear()


# ── queries (for the harness + invariant test) ─────────────────────────────────

func is_live(handle: int) -> bool:
	return _handle_bucket.has(handle)


## Resolves a handle to its current slot index within its bucket, or -1.
func resolve_index(handle: int) -> int:
	if not _handle_bucket.has(handle):
		return -1
	return (_buckets[_handle_bucket[handle]] as Dictionary).handle_to_index[handle]


func get_transform(handle: int) -> Transform3D:
	if not _handle_bucket.has(handle):
		return Transform3D.IDENTITY
	var bucket: Dictionary = _buckets[_handle_bucket[handle]]
	return (bucket.mm as MultiMesh).get_instance_transform(bucket.handle_to_index[handle])


func get_tint(handle: int) -> Color:
	if not _handle_bucket.has(handle):
		return Color.BLACK
	var bucket: Dictionary = _buckets[_handle_bucket[handle]]
	return tint_channel.get_instance_tint(bucket.mm, bucket.handle_to_index[handle])


## Total live instances across all buckets.
func live_count() -> int:
	var n: int = 0
	for key: String in _buckets:
		n += (_buckets[key] as Dictionary).mm.visible_instance_count
	return n


## Number of buckets == number of MultiMeshInstance3D draw-call sources.
func bucket_count() -> int:
	return _buckets.size()


## Self-check that every bucket's handle<->index maps are exact inverse bijections over the live set.
## Returns true if consistent; pushes an error describing the first failure otherwise.
func verify_integrity() -> bool:
	for key: String in _buckets:
		var bucket: Dictionary = _buckets[key]
		var mm: MultiMesh = bucket.mm
		var h2i: Dictionary = bucket.handle_to_index
		var i2h: Array[int] = bucket.index_to_handle
		var count: int = mm.visible_instance_count
		if h2i.size() != count:
			push_error("VegetationMultiMeshPool: bucket '%s' handle_to_index size %d != visible %d" % [key, h2i.size(), count])
			return false
		var seen: Dictionary = {}
		for h: int in h2i:
			var idx: int = h2i[h]
			if idx < 0 or idx >= count:
				push_error("VegetationMultiMeshPool: handle %d index %d out of [0,%d)" % [h, idx, count])
				return false
			if seen.has(idx):
				push_error("VegetationMultiMeshPool: duplicate index %d in bucket '%s'" % [idx, key])
				return false
			seen[idx] = true
			if i2h[idx] != h:
				push_error("VegetationMultiMeshPool: index_to_handle[%d]=%d != handle %d" % [idx, i2h[idx], h])
				return false
	return true


# ── internals ──────────────────────────────────────────────────────────────────

func _bucket_key(species: VegetationSpecies, stage: int, lod: int) -> String:
	# seed dimension reserved but omitted: one mesh per (species, stage, lod) under the no-generator
	# decision, so adding seed here would only create empty duplicate buckets.
	var st: int = stage if stage >= 0 else species.stage_meshes.size() - 1
	return "%s|%d|%d" % [String(species.id), st, lod]


func _ensure_bucket(key: String, species: VegetationSpecies, stage: int) -> Dictionary:
	if _buckets.has(key):
		return _buckets[key]
	var mesh: Mesh = VegetationMeshBaker.bake(species, stage)
	if mesh == null:
		mesh = _get_fallback_mesh()  # keep the buffer functional even with a missing GLB
	var mm: MultiMesh = MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	tint_channel.configure_multimesh(mm)  # use_colors / use_custom_data BEFORE instance_count
	mm.mesh = mesh
	mm.instance_count = INITIAL_CAPACITY
	mm.visible_instance_count = 0
	var mmi: MultiMeshInstance3D = MultiMeshInstance3D.new()
	mmi.multimesh = mm
	mmi.material_override = tint_channel.make_material()
	mmi.visibility_range_end = VEG_VISIBILITY_RANGE
	mmi.visibility_range_end_margin = VEG_VISIBILITY_MARGIN
	mmi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_DISABLED
	mmi.add_to_group(ProfilerGroups.VEGETATION)
	add_child(mmi)
	var i2h: Array[int] = []
	i2h.resize(INITIAL_CAPACITY)  # fills with 0 (empty; handles start at 1)
	var bucket: Dictionary = {
		"mmi": mmi, "mm": mm, "capacity": INITIAL_CAPACITY,
		"handle_to_index": {}, "index_to_handle": i2h,
	}
	_buckets[key] = bucket
	return bucket


## Grows capacity by GROW_CHUNK. Reassigning instance_count CLEARS the buffer, so we snapshot the
## live instances, reallocate, then rewrite them. Rare (chunked), so the cost is amortised.
func _grow(bucket: Dictionary) -> void:
	var mm: MultiMesh = bucket.mm
	var count: int = mm.visible_instance_count
	var xs: Array[Transform3D] = []
	var cs: Array[Color] = []
	xs.resize(count)
	cs.resize(count)
	for i: int in range(count):
		xs[i] = mm.get_instance_transform(i)
		cs[i] = tint_channel.get_instance_tint(mm, i)
	var new_cap: int = int(bucket.capacity) + GROW_CHUNK
	mm.instance_count = new_cap  # reallocates + clears
	for i: int in range(count):
		mm.set_instance_transform(i, xs[i])
		tint_channel.set_instance_tint(mm, i, cs[i])
	mm.visible_instance_count = count
	var i2h: Array[int] = bucket.index_to_handle  # Array reference → resize mutates in place
	i2h.resize(new_cap)
	bucket.capacity = new_cap


## Per-instance transform jitter from the species variety fields, anchored at `position`.
func _jittered_transform(species: VegetationSpecies, position: Vector3, rng: RandomNumberGenerator) -> Transform3D:
	var basis: Basis = Basis()
	if species.rotation_y_random:
		basis = basis.rotated(Vector3.UP, rng.randf() * TAU)
	if species.tilt_max_deg > 0.0:
		var axis: Vector3 = Vector3(rng.randf() * 2.0 - 1.0, 0.0, rng.randf() * 2.0 - 1.0)
		if axis.length() > 0.001:
			basis = Basis(axis.normalized(), deg_to_rad(rng.randf() * species.tilt_max_deg)) * basis
	var s: float = species.base_scale
	if species.scale_jitter > 0.0:
		s *= 1.0 + rng.randf_range(-species.scale_jitter, species.scale_jitter)
	basis = basis.scaled(Vector3(s, s, s))
	return Transform3D(basis, position)


static func _get_fallback_mesh() -> BoxMesh:
	if _fallback_mesh == null:
		_fallback_mesh = BoxMesh.new()
		_fallback_mesh.size = Vector3.ONE
	return _fallback_mesh
