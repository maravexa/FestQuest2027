## Swap-remove invariant test for VegetationMultiMeshPool — runnable headless (Phase 2, dev-only):
##   godot --headless --script res://ff27/dev/veg_pool_invariant_test.gd
## Exit code = failure count (0 = PASS). No rendering needed: MultiMesh transform/colour ops are pure
## data, and a species with empty stage_meshes makes the pool fall back to a BoxMesh (no asset deps).
##
## Static reasoning for the invariants (since Godot can't be run in the authoring environment):
##  * append() writes into slot = visible_instance_count, then increments it — so the live slots are
##    always the contiguous range [0, count). handle_to_index and index_to_handle each gain one entry.
##  * remove() swap-removes: it copies the LAST live slot's transform+tint into the freed slot and
##    repoints exactly that one moved handle, then decrements visible_instance_count. So after every op
##    the two maps remain exact inverses over [0, count); no index is orphaned or duplicated; and each
##    instance's DATA travels with its handle.
##  * Hence we can assert, after EACH op: (a) visible_instance_count == number of live handles;
##    (b)+(c) the maps are an exact inverse bijection over [0,count) (verify_integrity); and
##    (d) the unique sentinel stored in each instance's position.x still resolves through its handle —
##    proving no data was lost, duplicated, or mis-moved by the swaps.
extends SceneTree


func _initialize() -> void:
	var failures: int = 0
	failures += _run("append-heavy", 11, 0.80)
	failures += _run("balanced", 22, 0.50)
	failures += _run("remove-heavy", 33, 0.28)
	if failures == 0:
		print("VEG POOL INVARIANT TEST: PASS")
	else:
		push_error("VEG POOL INVARIANT TEST: FAIL (%d failures)" % failures)
		print("VEG POOL INVARIANT TEST: FAIL (%d failures)" % failures)
	quit(failures)


func _run(label: String, seed_value: int, append_bias: float) -> int:
	var species: VegetationSpecies = VegetationSpecies.new()
	species.id = &"test_species"
	species.base_scale = 1.0
	species.rotation_y_random = false  # no jitter → the position.x sentinel is preserved exactly
	species.scale_jitter = 0.0
	species.tilt_max_deg = 0.0
	# stage_meshes left empty → pool uses its fallback BoxMesh (no GLB / asset dependency).
	var pool: VegetationMultiMeshPool = VegetationMultiMeshPool.new()
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = seed_value
	var jitter_rng: RandomNumberGenerator = RandomNumberGenerator.new()
	var live: Array[int] = []
	var expect_x: Dictionary = {}  # handle -> sentinel float
	var seq: int = 0
	var problems: int = 0
	for step: int in range(2500):
		if live.is_empty() or rng.randf() < append_bias:
			var sentinel: float = float(seq)
			seq += 1
			var h: int = pool.append(species, Vector3(sentinel, 0.0, 0.0), Color(0.5, 0.5, 0.5), jitter_rng)
			if h <= 0:
				push_error("[%s step %d] append returned invalid handle" % [label, step])
				problems += 1
				break
			live.append(h)
			expect_x[h] = sentinel
		else:
			var pick: int = rng.randi_range(0, live.size() - 1)
			var h: int = live[pick]
			live.remove_at(pick)
			expect_x.erase(h)
			pool.remove(h)
		problems += _check(pool, live, expect_x, label, step)
		if problems > 0:
			break
	pool.free()
	return problems


func _check(pool: VegetationMultiMeshPool, live: Array[int], expect_x: Dictionary, label: String, step: int) -> int:
	if pool.live_count() != live.size():
		push_error("[%s step %d] live_count %d != expected %d" % [label, step, pool.live_count(), live.size()])
		return 1
	if not pool.verify_integrity():
		push_error("[%s step %d] verify_integrity failed" % [label, step])
		return 1
	for h: int in live:
		var idx: int = pool.resolve_index(h)
		if idx < 0:
			push_error("[%s step %d] live handle %d did not resolve" % [label, step, h])
			return 1
		var got: float = pool.get_transform(h).origin.x
		if not is_equal_approx(got, float(expect_x[h])):
			push_error("[%s step %d] handle %d sentinel %f != %f — data mis-moved" % [label, step, h, got, float(expect_x[h])])
			return 1
	return 0
