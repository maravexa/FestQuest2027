## Cell-keyed invariant test for VegetationMultiMeshPool — runnable headless (Phase 2 + Phase 4a):
##   godot --headless --script res://ff27/dev/veg_pool_invariant_test.gd
## Exit code = failure count (0 = PASS). No rendering needed: MultiMesh transform/colour ops are pure
## data, and a species with empty stage_meshes makes the pool fall back to a BoxMesh (no asset deps).
##
## Static reasoning for the invariants (Godot can't be run in the authoring environment):
##  * append() writes into slot = visible_instance_count of its (species,stage,lod,CELL) bucket, then
##    increments it — live slots stay the contiguous range [0,count) PER cell-bucket. remove() swap-removes
##    the last live slot into the freed one and repoints exactly that one moved handle within the SAME
##    bucket. So the two maps stay exact inverses over [0,count) per bucket; no index is orphaned/duplicated;
##    each instance's data travels with its handle.
##  * Because a bucket only ever touches its OWN slots, an op in cell A cannot perturb cell B → cross-cell
##    isolation. A handle never changes cell (static vegetation), so cell_of_handle(h) is invariant.
##  * The public transform API composes/decomposes the cell origin, so a world-space sentinel stored in an
##    instance's origin round-trips exactly through the cell offset. update_transform/update_tint rewrite a
##    live slot in place (handle, cell, and — for update_transform — origin preserved).
##  * Hence after EACH op we assert: (a) live_count == #live handles; (b) verify_integrity (per-bucket
##    inverse bijection); (c) every live handle resolves, its world origin == its sentinel, its cell is
##    unchanged, and its tint matches; (d) update ops took effect (scale, tint).
extends SceneTree

const CELL: float = 96.0
const TINT_EPS: float = 0.02


func _initialize() -> void:
	var failures: int = 0
	failures += _run("append-heavy", 11, 0.78, 0.10)
	failures += _run("balanced", 22, 0.50, 0.18)
	failures += _run("remove-heavy", 33, 0.30, 0.15)
	if failures == 0:
		print("VEG POOL CELL INVARIANT TEST: PASS")
	else:
		push_error("VEG POOL CELL INVARIANT TEST: FAIL (%d failures)" % failures)
		print("VEG POOL CELL INVARIANT TEST: FAIL (%d failures)" % failures)
	quit(failures)


func _run(label: String, seed_value: int, append_bias: float, update_bias: float) -> int:
	var species: VegetationSpecies = VegetationSpecies.new()
	species.id = &"test_species"
	species.base_scale = 1.0
	species.rotation_y_random = false  # no jitter → the world origin sentinel is preserved exactly
	species.scale_jitter = 0.0
	species.tilt_max_deg = 0.0
	var pool: VegetationMultiMeshPool = VegetationMultiMeshPool.new(null, CELL)
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = seed_value
	var jitter_rng: RandomNumberGenerator = RandomNumberGenerator.new()
	var live: Array[int] = []
	var exp_pos: Dictionary = {}     # handle -> Vector3 world
	var exp_cell: Dictionary = {}    # handle -> Vector2i
	var exp_tint: Dictionary = {}    # handle -> Color
	var exp_scaled: Dictionary = {}  # handle -> bool (update_transform'd to scale 2)
	var problems: int = 0
	for step: int in range(2500):
		var roll: float = rng.randf()
		if live.is_empty() or roll < append_bias:
			# Spread positions across many cells (x∈[5,765], z∈[-765,-5]) → ~8x8 cells.
			var pos: Vector3 = Vector3(rng.randf_range(5.0, 765.0), 0.0, -rng.randf_range(5.0, 765.0))
			var tint: Color = Color(rng.randf(), rng.randf(), rng.randf())
			var h: int = pool.append(species, pos, tint, jitter_rng)
			if h <= 0:
				push_error("[%s step %d] append returned invalid handle" % [label, step])
				problems += 1
				break
			live.append(h)
			exp_pos[h] = pos
			exp_cell[h] = Vector2i(floori(pos.x / CELL), floori(pos.z / CELL))
			exp_tint[h] = tint
			exp_scaled[h] = false
		elif roll < append_bias + update_bias:
			# In-place update: rescale at the SAME world origin (static-cell invariant) + recolor.
			var h: int = live[rng.randi_range(0, live.size() - 1)]
			var new_tint: Color = Color(rng.randf(), rng.randf(), rng.randf())
			if not pool.update_transform(h, Transform3D(Basis().scaled(Vector3(2.0, 2.0, 2.0)), exp_pos[h])):
				push_error("[%s step %d] update_transform failed on live handle %d" % [label, step, h])
				problems += 1
				break
			if not pool.update_tint(h, new_tint):
				push_error("[%s step %d] update_tint failed on live handle %d" % [label, step, h])
				problems += 1
				break
			exp_tint[h] = new_tint
			exp_scaled[h] = true
		else:
			var pick: int = rng.randi_range(0, live.size() - 1)
			var h: int = live[pick]
			live.remove_at(pick)
			exp_pos.erase(h)
			exp_cell.erase(h)
			exp_tint.erase(h)
			exp_scaled.erase(h)
			pool.remove(h)
		problems += _check(pool, live, exp_pos, exp_cell, exp_tint, exp_scaled, label, step)
		if problems > 0:
			break
	pool.free()
	return problems


func _check(pool: VegetationMultiMeshPool, live: Array[int], exp_pos: Dictionary, exp_cell: Dictionary, exp_tint: Dictionary, exp_scaled: Dictionary, label: String, step: int) -> int:
	if pool.live_count() != live.size():
		push_error("[%s step %d] live_count %d != expected %d" % [label, step, pool.live_count(), live.size()])
		return 1
	if not pool.verify_integrity():
		push_error("[%s step %d] verify_integrity failed" % [label, step])
		return 1
	for h: int in live:
		if pool.resolve_index(h) < 0:
			push_error("[%s step %d] live handle %d did not resolve" % [label, step, h])
			return 1
		var xform: Transform3D = pool.transform_of_handle(h)
		if not xform.origin.is_equal_approx(exp_pos[h]):
			push_error("[%s step %d] handle %d origin %s != %s — data mis-moved" % [label, step, h, xform.origin, exp_pos[h]])
			return 1
		if pool.cell_of_handle(h) != exp_cell[h]:
			push_error("[%s step %d] handle %d cell %s != %s — cross-cell leak" % [label, step, h, pool.cell_of_handle(h), exp_cell[h]])
			return 1
		if not _color_approx(pool.get_tint(h), exp_tint[h]):
			push_error("[%s step %d] handle %d tint %s != %s" % [label, step, h, pool.get_tint(h), exp_tint[h]])
			return 1
		if bool(exp_scaled[h]) and absf(xform.basis.get_scale().x - 2.0) > 0.01:
			push_error("[%s step %d] handle %d update_transform scale not applied" % [label, step, h])
			return 1
	return 0


func _color_approx(a: Color, b: Color) -> bool:
	return absf(a.r - b.r) <= TINT_EPS and absf(a.g - b.g) <= TINT_EPS and absf(a.b - b.b) <= TINT_EPS
