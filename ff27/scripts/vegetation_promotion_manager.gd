## VegetationPromotionManager — turns dormant buffer instances into live Harvestable* nodes near an
## observer, and back when far (Phase 4c, inert). The mechanism that makes interactive plants cheap-when-far
## and fully-interactive-when-near; the actual draw-call win lands when 4d wires it into the live frame loop.
## Nothing live drives it this phase (harness/test only). Not an autoload, not in the live scene.
##
## ONE unifying structure: `instance_meta` (per dormant handle) is the single source both promotion AND the
## growth ticker read. Promotion = EXTRACT an instance's data → call the existing `pool.remove` (so the
## Phase-4a swap-remove bijection self-heals) → instance a Harvestable* from the species' `active_scene`.
## Demote = re-append that data to the SAME cell-bucket by world position — UNLESS the player modified it,
## in which case the pristine buffer never re-absorbs it.
##
## Modified-detection is uniform: every vegetation Harvestable emits `interaction_started` (on the
## Interactable base) the moment it is felled/harvested. We connect it on promote and flip `modified`.
class_name VegetationPromotionManager
extends Node

const GROWTH_UNITS_MAX: int = 10
const MODIFIED_SIGNAL: StringName = &"interaction_started"
const CLUMP_RADIUS: float = 1.5     # member scatter radius for CLUMP count-growth
const POOL_TRIM: int = 32           # max recycled nodes kept per active_scene

## Emitted when a promoted instance first becomes player-modified (felled/harvested). The Phase-4d save
## layer consumes this to persist the touched-instance into the sparse diff. INTERFACE ONLY here — no
## persistence is implemented and FF27SaveManager is untouched (Task 5).
signal instance_modified(species_id: StringName, world_xform: Transform3D, kind: StringName)

var pool: VegetationMultiMeshPool
var adapter: VegetationSpeciesAdapter
var profile: VegetationProfile

# handle -> { species_id: StringName, layer: int, growth_units: int, cell: Vector2i, clump_id: int }
var instance_meta: Dictionary = {}
# active_node -> { species_id, world_xform, tint, growth_units, stage, lod, cell, active_scene, modified }
var promoted: Dictionary = {}

# "cx,cz" -> Array[int handle] — dormant handles per cell, so update_active_set scans only near cells.
var _cell_index: Dictionary = {}
# active_scene path -> Array[Node] free list (Task 3 pooling).
var _node_pools: Dictionary = {}
# clump_id -> { species_id, center: Vector3, tint: Color, units: int, members: Array[int] }
var _clumps: Dictionary = {}
var _next_clump_id: int = 1
var _growth_rng: RandomNumberGenerator = RandomNumberGenerator.new()

# ── live drivers (Phase 4d) ──────────────────────────────────────────────────────
## When `observer_group` is set (WorldBuilder sets &"player"), the manager self-drives in _process: it
## throttles update_active_set to every `update_interval_frames` using the group's first node as the
## observer, and lazily attaches its growth clock to the DayNightCycle. EMPTY (the default) ⇒ _process is
## inert — the headless tests drive update_active_set / apply_growth_event directly.
var observer_group: StringName = &""
var update_interval_frames: int = 6
const GROWTH_EVENTS_PER_CYCLE: int = 2
var _frame_accum: int = 0
var _observer: Node3D = null
var _growth_clock_attached: bool = false
var _gc_last_tod: float = -1.0
var _gc_progress: float = 0.0


func configure(p_pool: VegetationMultiMeshPool, p_adapter: VegetationSpeciesAdapter, p_profile: VegetationProfile) -> void:
	pool = p_pool
	adapter = p_adapter
	profile = p_profile


## Throttled live driver: promote/demote around the player and tick buffered growth off the day/night
## clock. Inert until `observer_group` is set (so tests, which leave it empty, are unaffected).
func _process(_delta: float) -> void:
	if observer_group == &"":
		return
	if not _growth_clock_attached:
		var dn: Node = get_tree().get_first_node_in_group(&"day_night")
		if dn != null:
			_attach_growth_clock(dn)
			_growth_clock_attached = true
	_frame_accum += 1
	if _frame_accum < update_interval_frames:
		return
	_frame_accum = 0
	if _observer == null or not is_instance_valid(_observer):
		_observer = get_tree().get_first_node_in_group(observer_group) as Node3D
	if _observer != null:
		update_active_set(_observer.global_position)


## Connects apply_growth_event to the DayNightCycle clock, integrated twice per cycle EXACTLY like
## VegetationGrowth (which only ever sees the legacy node plants, so it never double-grows a buffered
## one). Idempotent; a no-op on a map shell without a time signal — buffered growth simply holds.
func _attach_growth_clock(day_night: Node) -> void:
	if day_night.has_signal(&"time_changed") and not day_night.is_connected(&"time_changed", _on_growth_clock):
		day_night.connect(&"time_changed", _on_growth_clock)


func _on_growth_clock(time_of_day: float) -> void:
	if _gc_last_tod < 0.0:
		_gc_last_tod = time_of_day
		return
	_gc_progress += wrapf(time_of_day - _gc_last_tod, 0.0, 1.0)
	_gc_last_tod = time_of_day
	var span: float = 1.0 / float(GROWTH_EVENTS_PER_CYCLE)
	while _gc_progress >= span:
		_gc_progress -= span
		apply_growth_event()


# ── registry (Task 1) ───────────────────────────────────────────────────────────

func make_meta(species_id: StringName, layer: int, growth_units: int, cell: Vector2i, clump_id: int = 0) -> Dictionary:
	return {"species_id": species_id, "layer": layer, "growth_units": growth_units, "cell": cell, "clump_id": clump_id}


func register_dormant(handle: int, meta: Dictionary) -> void:
	instance_meta[handle] = meta
	var ck: String = _cell_key(meta.cell)
	if not _cell_index.has(ck):
		_cell_index[ck] = ([] as Array[int])
	(_cell_index[ck] as Array[int]).append(handle)


func unregister(handle: int) -> void:
	if not instance_meta.has(handle):
		return
	var ck: String = _cell_key(instance_meta[handle].cell)
	if _cell_index.has(ck):
		(_cell_index[ck] as Array[int]).erase(handle)
	instance_meta.erase(handle)


## Convenience used by demote / the harness / the 4d cutover: append a dormant instance, size it to its
## growth level, and register it. Returns the handle (-1 on failure).
func append_dormant(species: VegetationSpecies, world_pos: Vector3, tint: Color, growth_units: int, rng: RandomNumberGenerator, stage: int = -1, lod: int = 0, clump_id: int = 0) -> int:
	if species == null:
		return -1
	var st: int = stage if stage >= 0 else _stage_for(species, growth_units)  # bucket by growth stage
	var h: int = pool.append(species, world_pos, tint, rng, st, lod)
	if h <= 0:
		return -1
	_size_to_units(h, species, growth_units)
	register_dormant(h, make_meta(species.id, species.layer, growth_units, _cell_of(world_pos), clump_id))
	return h


## A CLUMP of `species` centred at `center`: appends the level's member count at scattered positions sharing
## a clump_id, so count-growth (Task 2) can add/remove members. Returns the clump_id.
func append_clump(species: VegetationSpecies, center: Vector3, tint: Color, growth_units: int, rng: RandomNumberGenerator) -> int:
	var cid: int = _next_clump_id
	_next_clump_id += 1
	var members: Array[int] = []
	var target: int = _clump_count(species, growth_units)
	for _i: int in range(target):
		var pos: Vector3 = center + _clump_offset(rng)
		var h: int = append_dormant(species, pos, tint, growth_units, rng, -1, 0, cid)
		if h > 0:
			members.append(h)
	_clumps[cid] = {"species_id": species.id, "center": center, "tint": tint, "units": growth_units, "members": members}
	return cid


# ── promote / demote (Task 2) ────────────────────────────────────────────────────

## Dormant handle → live Harvestable* node. Extracts data, removes the dormant instance (swap-remove
## self-heals), instances the active_scene prop at the world transform. Returns null if the species is
## decorative (no active_scene) or unresolvable — the instance then stays dormant.
func promote(handle: int) -> Node:
	if not instance_meta.has(handle):
		return null
	var meta: Dictionary = instance_meta[handle]
	var sp: VegetationSpecies = adapter.resolve(meta.species_id)
	if sp == null or sp.active_scene == "":
		return null
	var xform: Transform3D = pool.transform_of_handle(handle)
	var tint: Color = pool.get_tint(handle)
	var units: int = int(meta.growth_units)
	var cell: Vector2i = meta.cell
	# Acquire the live node FIRST: if it fails (unloadable active_scene), the instance stays dormant rather
	# than being dropped from the pool — promotion is atomic (fully promotes or no-ops).
	var node: Node = _acquire_node(sp.active_scene)
	if node == null:
		return null
	pool.remove(handle)
	unregister(handle)
	if node is Node3D:
		(node as Node3D).transform = xform
	promoted[node] = {
		"species_id": meta.species_id, "world_xform": xform, "tint": tint,
		"growth_units": units, "stage": _stage_for(sp, units), "lod": 0,
		"cell": cell, "active_scene": sp.active_scene, "modified": false,
	}
	_connect_modified(node)
	return node


## Live node → dormant (if pristine) or left live (if modified). Pristine re-appends to the SAME cell-bucket
## by world position; modified emits the save hook and is NOT re-absorbed.
func demote(active_node: Node) -> void:
	if not promoted.has(active_node):
		return
	var rec: Dictionary = promoted[active_node]
	promoted.erase(active_node)
	_disconnect_modified(active_node)
	if bool(rec.modified):
		# Player-modified: the pristine buffer never re-absorbs it. The save hook already fired when the
		# interaction_started signal flipped `modified`. Leave the node live; do not repool a modified node.
		return
	var sp: VegetationSpecies = adapter.resolve(rec.species_id)
	if sp != null:
		var pos: Vector3 = (rec.world_xform as Transform3D).origin
		var rng: RandomNumberGenerator = RandomNumberGenerator.new()
		var h: int = pool.append(sp, pos, rec.tint, rng, int(rec.stage), int(rec.lod))
		if h > 0:
			_size_to_units(h, sp, int(rec.growth_units))
			register_dormant(h, make_meta(rec.species_id, sp.layer, int(rec.growth_units), _cell_of(pos)))
	_release_node(active_node, String(rec.active_scene))


## Promote dormant instances within promotion_radius; demote promoted nodes outside it. Scans ONLY the
## cells near the observer (bounded by promotion_radius / cell_size) — never the whole field.
func update_active_set(observer_pos: Vector3) -> void:
	var r: float = _promotion_radius()
	var r_sq: float = r * r
	for cell: Vector2i in _near_cells(observer_pos, r):
		var ck: String = _cell_key(cell)
		if not _cell_index.has(ck):
			continue
		for handle: int in (_cell_index[ck] as Array[int]).duplicate():  # promote mutates _cell_index
			if not instance_meta.has(handle):
				continue
			if observer_pos.distance_squared_to(pool.transform_of_handle(handle).origin) <= r_sq:
				promote(handle)
	for node: Node in promoted.keys():  # keys() is a snapshot → safe while demote erases
		if observer_pos.distance_squared_to((promoted[node].world_xform as Transform3D).origin) > r_sq:
			demote(node)


# ── growth (Task 2) ──────────────────────────────────────────────────────────────

## Event-driven (called by the future ticker; harness/test drives it here). Advances each instance one
## growth unit: dormant singles rescale in place (update_transform); CLUMPs change member count; promoted
## instances update the live node + record (incl. stage-change-while-promoted, so demote routes correctly).
func apply_growth_event() -> void:
	# 1. CLUMPs: advance units, resize member count via append/remove, rescale members.
	for cid: int in _clumps.keys():
		_grow_clump(cid)
	# 2. Non-clump dormant singles: advance units + rescale (clump members handled above → skip them).
	for handle: int in instance_meta.keys():
		if not instance_meta.has(handle):
			continue
		var meta: Dictionary = instance_meta[handle]
		if int(meta.clump_id) != 0:
			continue
		var sp: VegetationSpecies = adapter.resolve(meta.species_id)
		if sp == null or int(meta.growth_units) >= GROWTH_UNITS_MAX:
			continue
		meta.growth_units = int(meta.growth_units) + 1
		_size_to_units(handle, sp, int(meta.growth_units))
	# 3. Promoted: update node scale + record (so a later demote re-appends at the new size/stage).
	for node: Node in promoted.keys():
		_grow_promoted(node)


func _grow_clump(cid: int) -> void:
	var clump: Dictionary = _clumps[cid]
	var sp: VegetationSpecies = adapter.resolve(clump.species_id)
	if sp == null:
		return
	if int(clump.units) < GROWTH_UNITS_MAX:
		clump.units = int(clump.units) + 1
	var target: int = _clump_count(sp, int(clump.units))
	var members: Array = clump.members
	while members.size() < target:
		var pos: Vector3 = (clump.center as Vector3) + _clump_offset(_growth_rng)
		var h: int = append_dormant(sp, pos, clump.tint, int(clump.units), _growth_rng, -1, 0, cid)
		if h <= 0:
			break
		members.append(h)
	while members.size() > target:
		var h: int = members.pop_back()
		unregister(h)
		pool.remove(h)
	for m: int in members:
		if instance_meta.has(m):
			instance_meta[m].growth_units = int(clump.units)
			_size_to_units(m, sp, int(clump.units))


func _grow_promoted(node: Node) -> void:
	var rec: Dictionary = promoted[node]
	var sp: VegetationSpecies = adapter.resolve(rec.species_id)
	if sp == null or int(rec.growth_units) >= GROWTH_UNITS_MAX:
		return
	rec.growth_units = int(rec.growth_units) + 1
	var gm: float = _growth_scale(sp, int(rec.growth_units))
	if node is Node3D:
		var t: Transform3D = (node as Node3D).transform
		var sized: Transform3D = Transform3D(t.basis.orthonormalized().scaled(Vector3(gm, gm, gm)), t.origin)
		(node as Node3D).transform = sized
		rec.world_xform = sized
	var new_stage: int = _stage_for(sp, int(rec.growth_units))
	if new_stage != int(rec.stage):
		rec.stage = new_stage  # demote will route to the (species, new_stage, lod) bucket
		_swap_node_stage(node, sp, new_stage)


# ── node pooling (Task 3) ────────────────────────────────────────────────────────

func _acquire_node(active_scene: String) -> Node:
	if active_scene == "":
		return null
	var free: Array = _node_pools.get(active_scene, [])
	var node: Node = null
	if not free.is_empty():
		node = free.pop_back()
	else:
		var packed: PackedScene = load(active_scene) as PackedScene
		if packed == null:
			push_warning("VegetationPromotionManager: cannot load active_scene '%s'" % active_scene)
			return null
		node = packed.instantiate()
	if node.get_parent() == null:
		add_child(node)
	if node is Node3D:
		(node as Node3D).visible = true
	node.set_process(true)
	node.set_physics_process(true)
	return node


func _release_node(node: Node, active_scene: String) -> void:
	if node is Node3D:
		(node as Node3D).visible = false
	node.set_process(false)
	node.set_physics_process(false)
	var free: Array = _node_pools.get(active_scene, [])
	if active_scene != "" and free.size() < POOL_TRIM:
		free.append(node)
		_node_pools[active_scene] = free
	else:
		node.queue_free()


# ── modified-detection (Task 0) ─────────────────────────────────────────────────

func _connect_modified(node: Node) -> void:
	if node.has_signal(MODIFIED_SIGNAL) and not node.is_connected(MODIFIED_SIGNAL, _on_node_modified):
		node.connect(MODIFIED_SIGNAL, _on_node_modified)


func _disconnect_modified(node: Node) -> void:
	if node.has_signal(MODIFIED_SIGNAL) and node.is_connected(MODIFIED_SIGNAL, _on_node_modified):
		node.disconnect(MODIFIED_SIGNAL, _on_node_modified)


## interaction_started passes the emitting node. First modification flips `modified` + fires the save hook.
func _on_node_modified(node: Node) -> void:
	if not promoted.has(node):
		return
	var rec: Dictionary = promoted[node]
	if not bool(rec.modified):
		rec.modified = true
		instance_modified.emit(rec.species_id, rec.world_xform, &"harvested")


## Stub for 4d: swap a promoted node's mesh to a new structural stage. The active node is a full
## GLB-dressed Harvestable, so the mesh swap is a 4d refinement; record.stage already routes demote.
func _swap_node_stage(_node: Node, _species: VegetationSpecies, _stage: int) -> void:
	pass


# ── helpers ──────────────────────────────────────────────────────────────────────

func _size_to_units(handle: int, species: VegetationSpecies, units: int) -> void:
	var t: Transform3D = pool.transform_of_handle(handle)
	var gm: float = _growth_scale(species, units)
	pool.update_transform(handle, Transform3D(t.basis.orthonormalized().scaled(Vector3(gm, gm, gm)), t.origin))


## Absolute scale for a growth level: base_scale × (authored growth_scale_by_level | legacy 0.5*level).
func _growth_scale(species: VegetationSpecies, units: int) -> float:
	var u: int = clampi(units, 1, GROWTH_UNITS_MAX)
	if species.growth_scale_by_level.size() == GROWTH_UNITS_MAX:
		return species.base_scale * species.growth_scale_by_level[u - 1]
	return species.base_scale * VegetationSpecies.legacy_scale(u)


## Member count for a CLUMP at a level: clump_count_by_level | 1 (null-safe single instance).
func _clump_count(species: VegetationSpecies, units: int) -> int:
	var u: int = clampi(units, 1, GROWTH_UNITS_MAX)
	if species.clump_count_by_level.size() == GROWTH_UNITS_MAX:
		return maxi(1, species.clump_count_by_level[u - 1])
	return 1


## Structural stage index from growth_stage_thresholds (empty ⇒ single stage 0).
func _stage_for(species: VegetationSpecies, units: int) -> int:
	var stage: int = 0
	for t: int in species.growth_stage_thresholds:
		if units >= t:
			stage += 1
	return stage


func _clump_offset(rng: RandomNumberGenerator) -> Vector3:
	var a: float = rng.randf() * TAU
	var d: float = rng.randf() * CLUMP_RADIUS
	return Vector3(cos(a) * d, 0.0, sin(a) * d)


func _cell_of(pos: Vector3) -> Vector2i:
	var cs: float = pool.cell_size()
	return Vector2i(floori(pos.x / cs), floori(pos.z / cs))


func _cell_key(cell: Vector2i) -> String:
	return "%d,%d" % [cell.x, cell.y]


## The cells within promotion range of the observer (bounded by promotion_radius / cell_size).
func _near_cells(observer_pos: Vector3, r: float) -> Array:
	var cs: float = pool.cell_size()
	var center: Vector2i = _cell_of(observer_pos)
	var span: int = int(ceil(r / cs)) + 1
	var out: Array = []
	for dx: int in range(-span, span + 1):
		for dz: int in range(-span, span + 1):
			out.append(Vector2i(center.x + dx, center.y + dz))
	return out


func _promotion_radius() -> float:
	return profile.promotion_radius if profile != null else 30.0
