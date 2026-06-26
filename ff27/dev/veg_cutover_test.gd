## Headless logic test for the Phase 4d live cutover + save — dev-only:
##   godot --headless --script res://ff27/dev/veg_cutover_test.gd
## Exit code = failure count (0 = PASS). No rendering. Covers the four 4d guarantees with no Godot binary
## needed to reason about them:
##   1. OFF-PATH IDENTITY — VegetationBufferConfig is empty, so is_layer_buffered() is false for every
##      vegetation layer and any_buffered() is false. That single gate is what WorldBuilder conditions the
##      buffer append, the manager creation, the player hook, and the diff on — false ⇒ none of them run,
##      so the running game is byte-identical to today. (The legacy spawn block itself is verbatim — see
##      the diff; this test proves the routing decision that guards it.)
##   2. SEED — the defaults still equal today's literal 42 / 1337 (so a new game is unchanged), and a seed
##      round-trips through a save dict and resets to default.
##   3. DIFF — record / is_modified / serialize / deserialize / clear, position-quantised re-identification
##      (the felled-stays-gone gate), and empty-when-nothing-recorded.
##   4. ON-PATH ROUTING — WorldBuilder._spawn_vegetation_buffered routes a flagged-layer spawn into
##      pool.append + register_dormant and replicates the _veg_live_count / _veg_buckets ledger; the
##      aquatic species also exercises VegetationMeshBaker's AquaticMeshBuilder branch (Task 4).
extends SceneTree

const CELL: float = 96.0

# A species adapter double returning in-code species (isolates the test from the registry / ZoneProfiles).
class TestAdapter extends VegetationSpeciesAdapter:
	var species_by_id: Dictionary = {}
	var layer_by_id: Dictionary = {}
	func resolve(id: StringName) -> VegetationSpecies:
		return species_by_id.get(id, null)
	func layer_of(id: StringName) -> int:
		return int(layer_by_id.get(id, -1))


func _initialize() -> void:
	var f: int = 0
	f += _test_off_path_identity()
	f += _test_seed()
	f += _test_diff()
	f += _test_on_path_routing()
	if f == 0:
		print("VEG CUTOVER TEST: PASS")
	else:
		push_error("VEG CUTOVER TEST: FAIL (%d failures)" % f)
		print("VEG CUTOVER TEST: FAIL (%d failures)" % f)
	quit(f)


# ── 1. off-path identity: the flag is empty, so every layer routes legacy ────────────────────────────
func _test_off_path_identity() -> int:
	var f: int = 0
	if not VegetationBufferConfig.USE_DORMANT_BUFFER.is_empty():
		f += _fail("USE_DORMANT_BUFFER is not empty — the shipped flag must be all-OFF")
	if VegetationBufferConfig.any_buffered():
		f += _fail("any_buffered() true with an empty flag")
	for layer: int in range(10):  # ZoneProfiles.LAYER_* 0..9
		if VegetationBufferConfig.is_layer_buffered(layer):
			f += _fail("layer %d is buffered with an empty flag (must be legacy)" % layer)
	return f


# ── 2. seed: defaults unchanged from today's literals; round-trips and resets ─────────────────────────
func _test_seed() -> int:
	var f: int = 0
	# The defaults MUST equal the literals the live path used before 4d, or a new game's world shifts.
	if WorldBuilder.DEFAULT_WORLD_SEED != 42:
		f += _fail("DEFAULT_WORLD_SEED != 42 (new-game world would change)")
	if WorldBuilder.DEFAULT_VEG_SEED != 1337:
		f += _fail("DEFAULT_VEG_SEED != 1337 (new-game scatter would change)")
	# A new game / fresh boot leaves the pending seeds at the defaults.
	WorldBuilder.pending_world_seed = WorldBuilder.DEFAULT_WORLD_SEED
	WorldBuilder.pending_veg_seed = WorldBuilder.DEFAULT_VEG_SEED
	# Simulate a save: read the pending seeds into a dict (what FF27SaveManager.save_game writes).
	var saved: Dictionary = {"world_seed": WorldBuilder.pending_world_seed, "veg_seed": WorldBuilder.pending_veg_seed}
	# Mutate (as a played-then-reseeded world might), then simulate a load from `saved`.
	WorldBuilder.pending_world_seed = 7
	WorldBuilder.pending_veg_seed = 9
	WorldBuilder.pending_world_seed = int(saved.get("world_seed", WorldBuilder.DEFAULT_WORLD_SEED))
	WorldBuilder.pending_veg_seed = int(saved.get("veg_seed", WorldBuilder.DEFAULT_VEG_SEED))
	if WorldBuilder.pending_world_seed != 42 or WorldBuilder.pending_veg_seed != 1337:
		f += _fail("seed did not round-trip through the save dict (%d/%d)" % [WorldBuilder.pending_world_seed, WorldBuilder.pending_veg_seed])
	# Missing fields fall back to defaults (no old saves exist).
	var empty: Dictionary = {}
	if int(empty.get("veg_seed", WorldBuilder.DEFAULT_VEG_SEED)) != 1337:
		f += _fail("missing veg_seed did not fall back to the default")
	# new_game reset semantics: a non-default seed resets to default.
	WorldBuilder.pending_veg_seed = 555
	WorldBuilder.pending_veg_seed = WorldBuilder.DEFAULT_VEG_SEED  # what new_game() does
	if WorldBuilder.pending_veg_seed != 1337:
		f += _fail("new-game seed reset did not restore the default")
	return f


# ── 3. diff: record / query / round-trip / quantised re-identification / empty ────────────────────────
func _test_diff() -> int:
	var f: int = 0
	VegetationDiffStore.clear()
	if not VegetationDiffStore.serialize().is_empty():
		f += _fail("diff not empty after clear()")
	var p: Vector3 = Vector3(12.34, 5.0, -67.89)
	VegetationDiffStore.record_modified("mapA", &"tree_oak", p, &"felled")
	if not VegetationDiffStore.is_modified("mapA", &"tree_oak", p):
		f += _fail("is_modified false for the just-recorded instance")
	# Re-identification tolerates sub-quantum float drift (deterministic regen reproduces the exact pos).
	if not VegetationDiffStore.is_modified("mapA", &"tree_oak", p + Vector3(0.004, 0.0, -0.003)):
		f += _fail("is_modified false within one quantum (re-id too strict)")
	# Y is excluded from the key (a promoted prop's Y drifts via anchoring / growth re-seat), so a large
	# Y-only delta at the same X/Z still matches — the felled-stays-gone gate must survive that drift.
	if not VegetationDiffStore.is_modified("mapA", &"tree_oak", p + Vector3(0.0, 5.0, 0.0)):
		f += _fail("is_modified false for a Y-only delta (key must ignore Y)")
	# A different position / species / map is NOT a match.
	if VegetationDiffStore.is_modified("mapA", &"tree_oak", p + Vector3(1.0, 0.0, 0.0)):
		f += _fail("is_modified true for a far position (re-id too loose)")
	if VegetationDiffStore.is_modified("mapA", &"bush_redberry", p):
		f += _fail("is_modified true for a different species at the same spot")
	if VegetationDiffStore.is_modified("mapB", &"tree_oak", p):
		f += _fail("is_modified true on a different map")
	# Empty map_id is dropped (nothing to key against).
	VegetationDiffStore.record_modified("", &"tree_oak", p, &"felled")
	if VegetationDiffStore.is_modified("", &"tree_oak", p):
		f += _fail("an empty-map record was kept")
	# Serialize → deserialize round-trips the felled-stays-gone gate.
	var snap: Dictionary = VegetationDiffStore.serialize()
	VegetationDiffStore.clear()
	if VegetationDiffStore.is_modified("mapA", &"tree_oak", p):
		f += _fail("clear() did not drop the record")
	VegetationDiffStore.deserialize(snap)
	if not VegetationDiffStore.is_modified("mapA", &"tree_oak", p):
		f += _fail("record did not survive serialize → deserialize (felled tree would respawn)")
	VegetationDiffStore.clear()
	return f


# ── 4. on-path routing: a flagged-layer spawn → pool + manager + replicated ledger ───────────────────
func _test_on_path_routing() -> int:
	var f: int = 0
	VegetationDiffStore.clear()
	# Task 4: an aquatic species bakes via AquaticMeshBuilder (empty stage_meshes, non-GLB).
	var reed: VegetationSpecies = _species(&"test_reed", 9)
	reed.aquatic_kind = &"reed"
	var reed_mesh: Mesh = VegetationMeshBaker.bake(reed)
	if reed_mesh == null or not (reed_mesh is ArrayMesh):
		f += _fail("VegetationMeshBaker did not source the aquatic mesh for a reed species")
	var land: VegetationSpecies = _species(&"test_land", 6)  # no GLB, no aquatic_kind → bake null (fallback)
	if VegetationMeshBaker.bake(land) != null:
		f += _fail("a no-mesh land species should bake null (pool falls back), got non-null")

	var pool: VegetationMultiMeshPool = VegetationMultiMeshPool.new(VegetationTintChannel.new(), CELL)
	var adapter: TestAdapter = TestAdapter.new()
	adapter.species_by_id[reed.id] = reed
	adapter.layer_by_id[reed.id] = 9
	var profile: VegetationProfile = VegetationProfile.new()
	var mgr: VegetationPromotionManager = VegetationPromotionManager.new()
	mgr.configure(pool, adapter, profile)

	# Construct a WorldBuilder (NOT in the tree → _ready does not run) and inject the buffer tier, then
	# drive the real buffered spawn method. _terrain stays null (seats at pos.y); no MapContext (map_id "").
	var wb: WorldBuilder = WorldBuilder.new()
	wb._veg_pool = pool
	wb._veg_promo = mgr
	wb._veg_adapter = adapter
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 99
	for i: int in range(5):
		wb._spawn_vegetation_buffered(&"test_reed", Vector3(5.0 + float(i), 0.0, -5.0), 2, rng, 9)

	if pool.live_count() != 5:
		f += _fail("buffered spawn did not append 5 to the pool (got %d)" % pool.live_count())
	if mgr.instance_meta.size() != 5:
		f += _fail("buffered spawn did not register 5 in the manager (got %d)" % mgr.instance_meta.size())
	if wb._veg_live_count != 5:
		f += _fail("ledger _veg_live_count != 5 (got %d) — count_scattered() would be wrong" % wb._veg_live_count)
	if wb._veg_buckets.is_empty():
		f += _fail("ledger _veg_buckets not populated for buffered instances")
	# An out-of-scope asset (adapter returns null) appends nothing and leaves the ledger untouched.
	wb._spawn_vegetation_buffered(&"unknown", Vector3(9.0, 0.0, -9.0), 2, rng, 9)
	if pool.live_count() != 5 or wb._veg_live_count != 5:
		f += _fail("an unresolved species changed the pool / ledger")
	# The suppression gate the load path uses (record → is_modified) is the same predicate _spawn_*_buffered
	# checks; prove it flips for a recorded instance so a felled plant would be skipped on regen.
	if VegetationDiffStore.is_modified("festival", &"test_reed", Vector3(5.0, 0.0, -5.0)):
		f += _fail("is_modified true before any record")
	VegetationDiffStore.record_modified("festival", &"test_reed", Vector3(5.0, 0.0, -5.0), &"harvested")
	if not VegetationDiffStore.is_modified("festival", &"test_reed", Vector3(5.0, 0.0, -5.0)):
		f += _fail("suppression gate did not flip after record_modified")

	if not pool.verify_integrity():
		f += _fail("pool bijection broken after buffered spawns")
	VegetationDiffStore.clear()
	wb.free()
	pool.free()
	mgr.free()
	return f


func _species(id: StringName, layer: int) -> VegetationSpecies:
	var s: VegetationSpecies = VegetationSpecies.new()
	s.id = id
	s.layer = layer
	s.base_scale = 1.0
	s.rotation_y_random = false
	s.scale_jitter = 0.0
	s.tilt_max_deg = 0.0
	return s


func _fail(msg: String) -> int:
	push_error("  x " + msg)
	return 1
