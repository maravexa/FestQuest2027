## Headless logic test for VegetationPromotionManager — Phase 4c, dev-only:
##   godot --headless --script res://ff27/dev/veg_promotion_test.gd
## Exit code = failure count (0 = PASS). No rendering: promotion is pure data + a trivial test-double prop
## (veg_test_harvestable.tscn) that carries the common `interaction_started` signal. A TestAdapter returns
## in-code species so the test is isolated from the real registry/ZoneProfiles.
##
## Static reasoning: promote = extract data → pool.remove (swap-remove self-heals) → instance the prop;
## demote = re-append to the SAME cell for pristine, skip for modified. update_active_set scans only the
## cells near the observer. apply_growth_event advances each instance one unit (dormant rescale; CLUMP count
## via append/remove; promoted node+record, incl. stage-change). We assert each of those below.
extends SceneTree

const CELL: float = 96.0
const DOUBLE: String = "res://ff27/dev/veg_test_harvestable.tscn"

# A species adapter double returning in-code species (isolates the test from the registry).
class TestAdapter extends VegetationSpeciesAdapter:
	var species_by_id: Dictionary = {}
	func resolve(id: StringName) -> VegetationSpecies:
		return species_by_id.get(id, null)

var _mod_fired: int = 0


func _initialize() -> void:
	var f: int = 0
	# Free-floating (no SceneTree needed): MultiMesh ops + signals work without being in the tree, and the
	# manager parents promoted props under itself. Mirrors the Phase-2/4a headless tests.
	var pool: VegetationMultiMeshPool = VegetationMultiMeshPool.new(null, CELL)
	var adapter: TestAdapter = TestAdapter.new()
	var profile: VegetationProfile = VegetationProfile.new()
	profile.promotion_radius = 30.0
	var mgr: VegetationPromotionManager = VegetationPromotionManager.new()
	mgr.configure(pool, adapter, profile)
	mgr.instance_modified.connect(_on_mod)

	var tree: VegetationSpecies = _species(&"test_tree", 0, 2, DOUBLE)  # TREE, promotable (active_scene)
	tree.growth_stage_thresholds = PackedInt32Array([5])               # stage 0 (<5), stage 1 (>=5)
	tree.stage_meshes = Array[String](["res://__none_a.glb", "res://__none_b.glb"])  # dummy → baker fallback
	var clump: VegetationSpecies = _species(&"test_clump", 6, 0, "")   # CLUMP, decorative (never promotes)
	clump.clump_count_by_level = PackedInt32Array([1, 2, 3, 4, 5, 6, 7, 8, 9, 10])  # count == level
	adapter.species_by_id[tree.id] = tree
	adapter.species_by_id[clump.id] = clump
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 4242

	# ── 1. membership: near promoted, far stays dormant ──────────────────────────
	var near: Array[int] = []
	for i: int in range(8):
		near.append(mgr.append_dormant(tree, Vector3(5.0 + float(i), 0.0, -5.0), Color.WHITE, 2, rng))
	var far_h: int = mgr.append_dormant(tree, Vector3(500.0, 0.0, -500.0), Color.WHITE, 2, rng)
	mgr.update_active_set(Vector3(8.0, 0.0, -5.0))
	if mgr.promoted.size() != 8:
		f += _fail("expected 8 promoted, got %d" % mgr.promoted.size())
	if not mgr.instance_meta.has(far_h):
		f += _fail("far instance was promoted (should stay dormant)")
	for h: int in near:
		if mgr.instance_meta.has(h):
			f += _fail("near instance %d not promoted" % h)
	# 2. bijection intact + unrelated dormant handle still resolves
	if not pool.verify_integrity():
		f += _fail("pool bijection broken after promotions")
	if pool.resolve_index(far_h) < 0:
		f += _fail("far dormant handle no longer resolves")

	# ── 3. demote pristine → re-append to the same cell ──────────────────────────
	var before: int = mgr.instance_meta.size()
	mgr.update_active_set(Vector3(2000.0, 0.0, -2000.0))  # all promoted now far → demote
	if mgr.promoted.size() != 0:
		f += _fail("promoted not emptied (%d left)" % mgr.promoted.size())
	if mgr.instance_meta.size() != before + 8:
		f += _fail("pristine demote did not re-append 8 (dormant=%d, expected %d)" % [mgr.instance_meta.size(), before + 8])
	if not pool.verify_integrity():
		f += _fail("bijection broken after demotes")

	# ── 4. a MODIFIED promoted instance does NOT demote back ─────────────────────
	for i: int in range(3):
		mgr.append_dormant(tree, Vector3(3.0 + float(i), 0.0, -3.0), Color.WHITE, 2, rng)
	mgr.update_active_set(Vector3(3.0, 0.0, -3.0))
	var dormant_before: int = mgr.instance_meta.size()
	var promoted_before: int = mgr.promoted.size()
	var some_node: Node = mgr.promoted.keys()[0]
	_mod_fired = 0
	some_node.emit_signal(&"interaction_started", some_node)
	if _mod_fired != 1:
		f += _fail("instance_modified hook did not fire once (%d)" % _mod_fired)
	if not bool(mgr.promoted[some_node].modified):
		f += _fail("record.modified not set after interaction_started")
	mgr.update_active_set(Vector3(5000.0, 0.0, -5000.0))  # all far → demote; modified one must NOT re-append
	if mgr.instance_meta.size() != dormant_before + (promoted_before - 1):
		f += _fail("modified instance re-absorbed (dormant=%d, expected %d)" % [mgr.instance_meta.size(), dormant_before + (promoted_before - 1)])

	# ── 5a. dormant scale growth via update_transform ────────────────────────────
	var gh: int = mgr.append_dormant(tree, Vector3(1000.0, 0.0, -1000.0), Color.WHITE, 2, rng)
	var s0: float = pool.transform_of_handle(gh).basis.get_scale().x
	mgr.apply_growth_event()
	var s1: float = pool.transform_of_handle(gh).basis.get_scale().x
	if s1 <= s0 + 0.01:
		f += _fail("dormant scale did not grow (%f -> %f)" % [s0, s1])

	# ── 5b. CLUMP count growth via append/remove ─────────────────────────────────
	var cid: int = mgr.append_clump(clump, Vector3(2000.0, 0.0, -1000.0), Color.WHITE, 1, rng)
	var c_before: int = (mgr._clumps[cid].members as Array).size()
	mgr.apply_growth_event()
	var c_after: int = (mgr._clumps[cid].members as Array).size()
	if c_after <= c_before:
		f += _fail("CLUMP member count did not grow (%d -> %d)" % [c_before, c_after])

	# ── 6. stage change while promoted, then demote routes to the new stage ──────
	var sh: int = mgr.append_dormant(tree, Vector3(10.0, 0.0, -10.0), Color.WHITE, 4, rng)  # units 4 → stage 0
	mgr.update_active_set(Vector3(10.0, 0.0, -10.0))
	var snode: Node = null
	for n: Node in mgr.promoted.keys():
		if int(mgr.promoted[n].growth_units) == 4:
			snode = n
			break
	if snode == null:
		f += _fail("stage-test instance not promoted")
	else:
		if int(mgr.promoted[snode].stage) != 0:
			f += _fail("initial promoted stage != 0")
		mgr.apply_growth_event()  # units 4 -> 5 → stage 1
		if int(mgr.promoted[snode].stage) != 1:
			f += _fail("stage did not advance to 1 while promoted")
		var d_before: int = mgr.instance_meta.size()
		mgr.update_active_set(Vector3(9000.0, 0.0, -9000.0))  # demote (pristine) → re-append at stage 1
		if mgr.instance_meta.size() <= d_before:
			f += _fail("stage-test demote did not re-append")
		if mgr._stage_for(tree, 5) != 1:
			f += _fail("_stage_for(units=5) != 1 (mature-stage routing)")

	# ── 7. near-cell bound: a very distant instance is never promoted by a near update ──
	var distant: int = mgr.append_dormant(tree, Vector3(50000.0, 0.0, -50000.0), Color.WHITE, 2, rng)
	mgr.update_active_set(Vector3.ZERO)
	if not mgr.instance_meta.has(distant):
		f += _fail("distant instance promoted by a near update (scan not bounded to near cells)")

	if f == 0:
		print("VEG PROMOTION TEST: PASS")
	else:
		push_error("VEG PROMOTION TEST: FAIL (%d failures)" % f)
		print("VEG PROMOTION TEST: FAIL (%d failures)" % f)
	quit(f)


func _on_mod(_species_id: StringName, _world_xform: Transform3D, _kind: StringName) -> void:
	_mod_fired += 1


func _species(id: StringName, layer: int, archetype: int, active_scene: String) -> VegetationSpecies:
	var s: VegetationSpecies = VegetationSpecies.new()
	s.id = id
	s.layer = layer
	s.growth_archetype = archetype
	s.base_scale = 1.0
	s.active_scene = active_scene
	s.rotation_y_random = false
	s.scale_jitter = 0.0
	s.tilt_max_deg = 0.0
	return s


func _fail(msg: String) -> int:
	push_error("  x " + msg)
	return 1
