## Headless coverage/override test for VegetationSpeciesAdapter — Phase 4b, dev-only:
##   godot --headless --script res://ff27/dev/veg_species_adapter_test.gd
## Exit code = failure count (0 = PASS). No rendering — pure data resolution (registry + ZoneProfiles +
## ResourceLoader.exists/load of authored .tres). Requires the project's class cache (run in an imported
## project, as for any --script run that uses class_name globals).
##
## Static reasoning for what this proves: resolve() is (authored .tres wins) → (synthesize from the
## registry entry; layer via ZoneProfiles defaults; archetype via LAYER_ARCHETYPE) → (null for out-of-scope).
## So we assert: (1) every in-scope asset resolves to a non-null species whose layer is bufferable and whose
## archetype matches LAYER_ARCHETYPE[layer], with active_scene set wherever the registry has a scene and the
## growth arrays empty-but-valid; (2) the 3 authored ids override synthesis (tree_oak keeps its 4-colour
## palette + 4 source ids that synthesis never produces); (3) a synthesized species has the expected
## single-stage shape + empty palette; (4) minerals/vines resolve to null without crashing; (5) resolve()
## is cached (same instance on repeat).
extends SceneTree


func _initialize() -> void:
	var f: int = 0
	var a: VegetationSpeciesAdapter = VegetationSpeciesAdapter.new()

	# 1. Full in-scope coverage.
	var all: Dictionary = a.resolve_all()
	if all.size() < 50:
		f += _fail("resolve_all returned only %d species (expected ~66 in-scope)" % all.size())
	for aid: StringName in all:
		var sp: VegetationSpecies = all[aid]
		if sp == null:
			f += _fail("null species for in-scope '%s'" % aid)
			continue
		if sp.id != aid:
			f += _fail("'%s' resolved to id '%s'" % [aid, sp.id])
		if not VegetationSpeciesAdapter.LAYER_ARCHETYPE.has(sp.layer):
			f += _fail("'%s' has non-bufferable layer %d" % [aid, sp.layer])
		elif sp.growth_archetype != int(VegetationSpeciesAdapter.LAYER_ARCHETYPE[sp.layer]):
			f += _fail("'%s' archetype %d != layer %d's archetype" % [aid, sp.growth_archetype, sp.layer])
		var entry: Dictionary = SceneAssetRegistry.get_entry(aid)
		if String(entry.get("scene", "")) != "" and sp.active_scene == "":
			f += _fail("'%s' has a registry scene but empty active_scene" % aid)
		if sp.growth_scale_by_level.size() != 0 and sp.growth_scale_by_level.size() != 10:
			f += _fail("'%s' growth_scale_by_level invalid size %d" % [aid, sp.growth_scale_by_level.size()])

	# 2. Authored-override precedence: tree_oak.tres ships a 4-colour palette + 4 source ids; synthesis would
	#    produce an empty palette and a single source id.
	var oak: VegetationSpecies = a.resolve(&"tree_oak")
	if oak == null or oak.tint_palette.size() != 4 or oak.source_asset_ids.size() != 4:
		f += _fail("authored override did not win for tree_oak (palette=%d, sources=%d)" % [
			0 if oak == null else oak.tint_palette.size(), 0 if oak == null else oak.source_asset_ids.size()])
	if oak != null and oak.active_scene == "":
		f += _fail("authored tree_oak missing active_scene")

	# 3. A synthesized species (no authored .tres) has the expected single-stage shape.
	var pine: VegetationSpecies = a.resolve(&"tree_pine")
	if pine == null:
		f += _fail("tree_pine did not resolve")
	else:
		if pine.growth_archetype != int(VegetationEnums.Archetype.TREE):
			f += _fail("tree_pine archetype %d != TREE" % pine.growth_archetype)
		if pine.stage_meshes.size() != 1:
			f += _fail("tree_pine stage_meshes size %d != 1 (single-stage)" % pine.stage_meshes.size())
		if pine.active_scene == "":
			f += _fail("tree_pine missing active_scene")
		if not pine.tint_palette.is_empty():
			f += _fail("synthesized tree_pine should have an empty tint_palette")

	# 4. Out-of-scope → null (no crash): minerals (layer 8), vine (no registry entry).
	for oos: StringName in [&"rock", &"rock_ore_iron", &"vine"]:
		if a.resolve(oos) != null:
			f += _fail("out-of-scope '%s' did not resolve to null" % oos)

	# 5. Cache identity: same instance on repeat resolve.
	if a.resolve(&"tree_pine") != a.resolve(&"tree_pine"):
		f += _fail("resolve() not cached (different instances)")

	if f == 0:
		print("VEG SPECIES ADAPTER TEST: PASS (in-scope %d)" % all.size())
	else:
		push_error("VEG SPECIES ADAPTER TEST: FAIL (%d failures)" % f)
		print("VEG SPECIES ADAPTER TEST: FAIL (%d failures)" % f)
	quit(f)


func _fail(msg: String) -> int:
	push_error("  x " + msg)
	return 1
