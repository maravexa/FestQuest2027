## VegetationMultiMeshPool — the DORMANT tier (Phase 2 + Phase 4a, inert). Holds thousands of plants as
## cold MultiMesh data: one MultiMeshInstance3D bucket per (species, stage, lod, CELL) key. The spatial
## CELL (Phase 4a) is the fix for the Phase-2 map-spanning bucket: a MultiMesh has no per-instance
## distance cull, so without cells one species was one map-wide MMI that never left visibility_range and
## rendered every instance every frame. Now each cell is its own MMI covering a local region, so
## visibility_range culls distant cell-buckets as units. Stable handles let a future Phase-4c promotion
## step find an instance after unrelated removals shuffled indices. Nothing live references this.
##
## Correctness crux — add/remove WITHOUT reallocating the buffer per op (unchanged from Phase 2, now per
## cell-bucket): instance_count = allocated CAPACITY (chunked grow); visible_instance_count = live count,
## so slots 0..count-1 are the contiguous live set; remove() swap-removes the last live slot into the
## freed one; _handle_to_index (Dictionary) + _index_to_handle (Array[int], reference semantics, NOT a
## copy-on-write PackedInt32Array) are exact inverses.
##
## Cell geometry: each cell-bucket's MMI is POSITIONED at the cell origin and instances are stored
## CELL-LOCAL (world − cell_origin). This (a) keeps instance coords small on the infinite map (vine_link's
## "park root, local coords" precedent), and (b) makes visibility_range correct whether Godot measures
## from the node origin or the AABB. A local custom_aabb pins the culling bounds to the cell. The PUBLIC
## API stays world-space (append/get_transform/update_transform compose/decompose the cell origin).
##
## Static-vegetation invariant: an instance never changes cell during its life. Growth rescales in place
## (update_transform); promotion later removes/re-appends to the SAME cell-bucket. seed dimension of the
## key is reserved/unused (one mesh per species/stage/lod under the no-generator decision).
class_name VegetationMultiMeshPool
extends Node3D

## Visibility-range parity with the live veg cull (mirrors WorldBuilder.VEG_VISIBILITY_RANGE / MARGIN).
const VEG_VISIBILITY_RANGE: float = 200.0
const VEG_VISIBILITY_MARGIN: float = 20.0

## Default spatial render-cell size (world units). 96 = half the 192-unit ChunkManager grid (a chunk =
## 2x2 cells), a clean future tie-in to chunk streaming. Tunable via VegetationProfile.spatial_cell_size.
const DEFAULT_CELL_SIZE: float = 96.0
## Local cell AABB Y bounds — must contain a fully-grown tree (~35 u) plus ground margin.
const CELL_AABB_Y_MIN: float = -2.0
const CELL_AABB_Y_SPAN: float = 42.0

## Capacity is grown in chunks; growth is the only time a bucket's buffer is reallocated.
const INITIAL_CAPACITY: int = 256
const GROW_CHUNK: int = 256

var tint_channel: VegetationTintChannel
var _cell_size: float = DEFAULT_CELL_SIZE

# bucket_key (String "species|stage|lod|cx,cz") -> {
#   mmi: MultiMeshInstance3D, mm: MultiMesh, capacity: int, origin: Vector3 (cell min corner),
#   handle_to_index: Dictionary[int,int], index_to_handle: Array[int] }
var _buckets: Dictionary = {}
# handle (int) -> bucket_key (String), so remove(handle) finds its bucket.
var _handle_bucket: Dictionary = {}
var _next_handle: int = 1
static var _fallback_mesh: BoxMesh = null


func _init(p_channel: VegetationTintChannel = null, p_cell_size: float = DEFAULT_CELL_SIZE) -> void:
	tint_channel = p_channel if p_channel != null else VegetationTintChannel.new()
	_cell_size = maxf(1.0, p_cell_size)


func cell_size() -> float:
	return _cell_size


# ── public API (world-space) ───────────────────────────────────────────────────

## Adds one dormant instance of `species` at world `position` (stage/lod default mature/0). Per-instance
## jitter is applied from the species fields. Returns a stable handle (> 0), or -1 on failure.
func append(species: VegetationSpecies, position: Vector3, tint: Color, rng: RandomNumberGenerator, stage: int = -1, lod: int = 0) -> int:
	if species == null:
		return -1
	var cell: Vector2i = _cell_of(position)
	var key: String = _bucket_key(species, stage, lod, cell)
	var bucket: Dictionary = _ensure_bucket(key, species, stage, cell)
	var mm: MultiMesh = bucket.mm
	var idx: int = mm.visible_instance_count
	if idx >= int(bucket.capacity):
		_grow(bucket)
	var local_pos: Vector3 = position - (bucket.origin as Vector3)
	mm.set_instance_transform(idx, _jittered_transform(species, local_pos, rng))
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


## Removes the instance for `handle` via swap-remove within its cell-bucket. No-op (false) for unknown.
func remove(handle: int) -> bool:
	if not _handle_bucket.has(handle):
		return false
	var bucket: Dictionary = _buckets[_handle_bucket[handle]]
	var mm: MultiMesh = bucket.mm
	var h2i: Dictionary = bucket.handle_to_index    # reference semantics → writes persist
	var i2h: Array[int] = bucket.index_to_handle    # reference semantics → writes persist
	var idx: int = h2i[handle]
	var last: int = mm.visible_instance_count - 1
	if idx != last:
		mm.set_instance_transform(idx, mm.get_instance_transform(last))
		tint_channel.set_instance_tint(mm, idx, tint_channel.get_instance_tint(mm, last))
		var moved: int = i2h[last]
		h2i[moved] = idx
		i2h[idx] = moved
	mm.visible_instance_count = last
	i2h[last] = 0
	h2i.erase(handle)
	_handle_bucket.erase(handle)
	return true


## Rewrites a live instance's transform in place (world-space). Null-safe. Primitive for event-driven
## scale-growth (Phase 4d); not wired to anything live here.
func update_transform(handle: int, transform: Transform3D) -> bool:
	if not _handle_bucket.has(handle):
		push_warning("VegetationMultiMeshPool.update_transform: unknown handle %d" % handle)
		return false
	var bucket: Dictionary = _buckets[_handle_bucket[handle]]
	var local: Transform3D = Transform3D(transform.basis, transform.origin - (bucket.origin as Vector3))
	(bucket.mm as MultiMesh).set_instance_transform(bucket.handle_to_index[handle], local)
	return true


## Rewrites a live instance's tint in place. Null-safe. Primitive for recolor-on-growth (Phase 4d).
func update_tint(handle: int, tint: Color) -> bool:
	if not _handle_bucket.has(handle):
		push_warning("VegetationMultiMeshPool.update_tint: unknown handle %d" % handle)
		return false
	var bucket: Dictionary = _buckets[_handle_bucket[handle]]
	tint_channel.set_instance_tint(bucket.mm, bucket.handle_to_index[handle], tint)
	return true


## Frees all buckets (used by the harness when switching tint channel / cell size). Handles invalidated.
func clear() -> void:
	for key: String in _buckets:
		var mmi: MultiMeshInstance3D = (_buckets[key] as Dictionary).mmi
		if is_instance_valid(mmi):
			mmi.queue_free()
	_buckets.clear()
	_handle_bucket.clear()


# ── queries ────────────────────────────────────────────────────────────────────

func is_live(handle: int) -> bool:
	return _handle_bucket.has(handle)


## Slot index within the handle's cell-bucket, or -1.
func resolve_index(handle: int) -> int:
	if not _handle_bucket.has(handle):
		return -1
	return (_buckets[_handle_bucket[handle]] as Dictionary).handle_to_index[handle]


## The handle's cell coordinate, or Vector2i.ZERO for a dead handle (pair with is_live).
func cell_of_handle(handle: int) -> Vector2i:
	if not _handle_bucket.has(handle):
		return Vector2i.ZERO
	var parts: PackedStringArray = String(_handle_bucket[handle]).rsplit("|", true, 1)
	var cc: PackedStringArray = parts[parts.size() - 1].split(",")
	return Vector2i(int(cc[0]), int(cc[1]))


## World-space transform of a live instance (composes the cell origin back in).
func transform_of_handle(handle: int) -> Transform3D:
	if not _handle_bucket.has(handle):
		return Transform3D.IDENTITY
	var bucket: Dictionary = _buckets[_handle_bucket[handle]]
	var local: Transform3D = (bucket.mm as MultiMesh).get_instance_transform(bucket.handle_to_index[handle])
	return Transform3D(local.basis, local.origin + (bucket.origin as Vector3))


func get_tint(handle: int) -> Color:
	if not _handle_bucket.has(handle):
		return Color.BLACK
	var bucket: Dictionary = _buckets[_handle_bucket[handle]]
	return tint_channel.get_instance_tint(bucket.mm, bucket.handle_to_index[handle])


## Total live instances across all cell-buckets.
func live_count() -> int:
	var n: int = 0
	for key: String in _buckets:
		n += (_buckets[key] as Dictionary).mm.visible_instance_count
	return n


## Number of cell-buckets == number of MultiMeshInstance3D draw-call sources.
func bucket_count() -> int:
	return _buckets.size()


## A COMPUTED estimate of what visibility_range culls from `cam_pos`: cell-buckets (and their instances)
## whose world cell-AABB is within VEG_VISIBILITY_RANGE+MARGIN. For the harness readout — the actual GPU
## cull is the developer's visual confirmation. Returns { "buckets": int, "instances": int }.
func count_visible(cam_pos: Vector3) -> Dictionary:
	var limit: float = VEG_VISIBILITY_RANGE + VEG_VISIBILITY_MARGIN
	var limit_sq: float = limit * limit
	var vis_b: int = 0
	var vis_i: int = 0
	for key: String in _buckets:
		var bucket: Dictionary = _buckets[key]
		var origin: Vector3 = bucket.origin
		var aabb: AABB = AABB(origin + Vector3(0.0, CELL_AABB_Y_MIN, 0.0), Vector3(_cell_size, CELL_AABB_Y_SPAN, _cell_size))
		if _aabb_point_dist_sq(aabb, cam_pos) <= limit_sq:
			vis_b += 1
			vis_i += (bucket.mm as MultiMesh).visible_instance_count
	return {"buckets": vis_b, "instances": vis_i}


## Self-check: every cell-bucket's handle<->index maps are exact inverse bijections over its live set.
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

func _cell_of(pos: Vector3) -> Vector2i:
	return Vector2i(floori(pos.x / _cell_size), floori(pos.z / _cell_size))


func _bucket_key(species: VegetationSpecies, stage: int, lod: int, cell: Vector2i) -> String:
	var st: int = stage if stage >= 0 else species.stage_meshes.size() - 1
	return "%s|%d|%d|%d,%d" % [String(species.id), st, lod, cell.x, cell.y]


func _ensure_bucket(key: String, species: VegetationSpecies, stage: int, cell: Vector2i) -> Dictionary:
	if _buckets.has(key):
		return _buckets[key]
	var mesh: Mesh = VegetationMeshBaker.bake(species, stage)
	if mesh == null:
		mesh = _get_fallback_mesh()
	var mm: MultiMesh = MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	tint_channel.configure_multimesh(mm)  # use_colors / use_custom_data BEFORE instance_count
	mm.mesh = mesh
	mm.instance_count = INITIAL_CAPACITY
	mm.visible_instance_count = 0
	var origin: Vector3 = Vector3(float(cell.x) * _cell_size, 0.0, float(cell.y) * _cell_size)
	var mmi: MultiMeshInstance3D = MultiMeshInstance3D.new()
	mmi.multimesh = mm
	mmi.material_override = tint_channel.make_material()
	mmi.position = origin  # instances are stored cell-local; the MMI carries the cell offset
	# Local custom_aabb pins culling to this cell. Required: unused pre-allocated slots sit at local
	# origin, so the auto-AABB is unreliable across renderers; an explicit AABB makes culling deterministic.
	mmi.custom_aabb = AABB(Vector3(0.0, CELL_AABB_Y_MIN, 0.0), Vector3(_cell_size, CELL_AABB_Y_SPAN, _cell_size))
	mmi.visibility_range_end = VEG_VISIBILITY_RANGE
	mmi.visibility_range_end_margin = VEG_VISIBILITY_MARGIN
	mmi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_DISABLED
	mmi.add_to_group(ProfilerGroups.VEGETATION)
	add_child(mmi)
	var i2h: Array[int] = []
	i2h.resize(INITIAL_CAPACITY)  # fills with 0 (empty; handles start at 1)
	var bucket: Dictionary = {
		"mmi": mmi, "mm": mm, "capacity": INITIAL_CAPACITY, "origin": origin,
		"handle_to_index": {}, "index_to_handle": i2h,
	}
	_buckets[key] = bucket
	return bucket


## Grows a bucket's capacity by GROW_CHUNK. Reassigning instance_count CLEARS the buffer, so snapshot the
## live (cell-local) instances, reallocate, rewrite. Rare (chunked).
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
	mm.instance_count = new_cap
	for i: int in range(count):
		mm.set_instance_transform(i, xs[i])
		tint_channel.set_instance_tint(mm, i, cs[i])
	mm.visible_instance_count = count
	var i2h: Array[int] = bucket.index_to_handle  # Array reference → resize mutates in place
	i2h.resize(new_cap)
	bucket.capacity = new_cap


## Per-instance transform jitter from the species variety fields, anchored at the CELL-LOCAL `local_pos`.
func _jittered_transform(species: VegetationSpecies, local_pos: Vector3, rng: RandomNumberGenerator) -> Transform3D:
	var xform_basis: Basis = Basis()
	if species.rotation_y_random:
		xform_basis = xform_basis.rotated(Vector3.UP, rng.randf() * TAU)
	if species.tilt_max_deg > 0.0:
		var axis: Vector3 = Vector3(rng.randf() * 2.0 - 1.0, 0.0, rng.randf() * 2.0 - 1.0)
		if axis.length() > 0.001:
			xform_basis = Basis(axis.normalized(), deg_to_rad(rng.randf() * species.tilt_max_deg)) * xform_basis
	var s: float = species.base_scale
	if species.scale_jitter > 0.0:
		s *= 1.0 + rng.randf_range(-species.scale_jitter, species.scale_jitter)
	xform_basis = xform_basis.scaled(Vector3(s, s, s))
	return Transform3D(xform_basis, local_pos)


## Squared distance from point `p` to the closest point on `aabb`.
func _aabb_point_dist_sq(aabb: AABB, p: Vector3) -> float:
	var mn: Vector3 = aabb.position
	var mx: Vector3 = aabb.position + aabb.size
	var dx: float = p.x - clampf(p.x, mn.x, mx.x)
	var dy: float = p.y - clampf(p.y, mn.y, mx.y)
	var dz: float = p.z - clampf(p.z, mn.z, mx.z)
	return dx * dx + dy * dy + dz * dz


static func _get_fallback_mesh() -> BoxMesh:
	if _fallback_mesh == null:
		_fallback_mesh = BoxMesh.new()
		_fallback_mesh.size = Vector3.ONE
	return _fallback_mesh
