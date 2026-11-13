extends Node
const Codec = preload("res://empire_icon/scripts/persistence/ei_world_codec.gd")
var failures := 0
var checks := 0

func _check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		push_error(message)

func _ready() -> void:
	var isolated := OS.get_environment("TCG_CONTRACT_USER_ROOT")
	if isolated.is_empty() or not OS.get_user_data_dir().begins_with(isolated + "/"):
		get_tree().quit(2)
		return
	ModLoader.set_mod_enabled(&"example_ei", false)
	ModLoader.set_mod_enabled(&"example_td", false)
	await _verify()
	_check(checks >= 30, "World fixture reaches its complete verification path")
	print("EMPIRE RECOVERY: %s (%d checks, %d failures)" % ["PASS" if failures == 0 else "FAIL", checks, failures])
	for template in UnitModelFactory._cache.values():
		if is_instance_valid(template): template.free()
	UnitModelFactory._cache.clear()
	AudioMgr.request_quit(0 if failures == 0 else 1)

func fixture() -> EIWorld:
	var world := EIWorld.new()
	add_child(world)
	var map: Dictionary = EILibrary.maps()[0].duplicate(true)
	await world.build_match(map, 0, [3], [], [Constants.AIPersonalityMode.ATTRITION], true)
	world._setup_faction(0, true, [], Vector3(-20, 0, -20))
	world._setup_faction(3, false, [], Vector3(20, 0, 20))
	var ai := EIAIController.new()
	ai.setup(world.faction_state(3), world, Constants.AIPersonalityMode.ATTRITION)
	world._ai_controllers.append(ai)
	# Add a fractional harvest target and worker order; exercises non-unit references.
	world._instantiate_node({"res": 1, "x": -12.0, "z": -12.0, "amount": 123, "visual": {}})
	world._resource_nodes.back().amount = 122.75
	var tree_entry := {"res": EILibrary.ResourceKind.WOOD, "x": -16.0, "z": -14.0, "amount": 120, "visual": EILibrary.large_resource_visual(EILibrary.ResourceKind.WOOD)}
	var missing_tree_entry := {"res": EILibrary.ResourceKind.WOOD, "x": -18.0, "z": -14.0, "amount": 120, "visual": {"tree": true, "tree_scene": EILibrary.TERRAIN_BASE + "absent_recovery_fixture.glb", "foliage_color": Color.DARK_GREEN}}
	world._forest.build_from_plan([tree_entry, missing_tree_entry])
	world._instantiate_node(tree_entry)
	world._instantiate_node(missing_tree_entry)
	world._units[0].command_gather(world._resource_nodes[0])
	world._units[0].carried[1] = 2.5
	world._units[0]._harvest_frac = 0.45
	world._units[0]._xp_frac = "0000000000000080".hex_decode().decode_double(0)
	world._units[0]._attack_cd = 1.206889304477838e-14
	world._units[0]._aggro_cd = 100000000000.125
	var fs := world.player_state()
	for kind in range(4): fs.economy._stock[kind] = 1000
	var farm := world.place_building(EILibrary.building_def(&"farm"), 0, true, Vector3(-30, 0, -25), true)
	farm.garrison(world._units[2])
	farm._food_cycle = maxf(0.0, farm._effective_harvest_interval() - 0.03)
	var house := world.place_building(EILibrary.building_def(&"tent"), 0, true, Vector3(-12, 0, -30))
	house.add_build_progress(3.75)
	house.register_builder(world._units[1])
	world._units[1].command_build(house)
	var ship := world.spawn_ship(EILibrary.ship_defs()[0], 0, true, world.nearest_water(Vector3(-60, 0, -60)))
	ship._fire._accum = 0.25
	ship.fish_point = ship.global_position
	ship.state = EIUnit.State.FISH
	var enemy := world.faction_state(3)
	var research = enemy.next_research_item()
	if research != null and enemy.try_research_item(research): enemy.civ.research_remaining = 0.08
	if not fs.god._cooldown.is_empty(): fs.god._cooldown[0] = 0.09
	fs.try_spawn_villager()
	fs.hq._produce_remaining = 0.05
	fs.hq._produce_total = 3.0
	fs.hq.alias = "Retained HQ"
	world._hero_respawns.append({"faction": 3, "card": world.faction_state(3)._hero_deck[0], "remaining": 0.08})
	world._units[1].global_position = Vector3(-5, 0, -5)
	# Coincident live units use stable match IDs, independent of process instance IDs.
	var extra := world.spawn_unit(fs.villager_card(), 0, true, world._units[1].global_position)
	fs.economy.add_pop_used(extra.pop_cost)
	world._units[1]._aggro_cd = 0.013
	# A real travelling bolt must not apply damage before arrival.
	world.spawn_projectile(world._units[3].global_position + Vector3(1.5, 0.6, 0), world._units[3], 2, Color.RED, world._units[1])
	world._projectiles.back()._life = 1.5
	world._update_fog()
	world._fog_t = 0.12
	world._sim_accumulator = 0.005
	return world

func _verify() -> void:
	var world := await fixture()
	var snapshot: Dictionary = world.capture_state()
	var valid: Dictionary = Codec.validate(snapshot)
	_check(valid.ok, "Captured actual world validates: " + str(valid.get("error", "")))
	var text := JSON.stringify(snapshot, "", true, true)
	var decoded: Dictionary = JSON.parse_string(text)
	var clone := EIWorld.new()
	add_child(clone)
	var restored: Dictionary = await clone.restore_state(decoded)
	_check(restored.ok, "JSON authoritative world restores: " + str(restored.get("error", "")))
	if not restored.ok:
		world.queue_free()
		clone.queue_free()
		return
	_check(_equal(clone.capture_state(), snapshot), "Full authoritative capture survives JSON + reconstruction exactly")
	_check(clone._buildings[0]._construct_mat == null and (clone._buildings[0]._skin == null or clone._buildings[0]._skin.scale.y == 1.0), "Finished building art is restored without construction ghost or population grants")
	var tree: EIResourceNode = clone._resource_nodes[1]
	_check(tree.visible and (tree._forest_handle.is_empty() or tree._fog_revealed), "Explored tree is revealed in the rebuilt forest")
	if ResourceLoader.exists(str(tree._visual_cfg.tree_scene)):
		_check(not tree._forest_handle.is_empty(), "Imported tree fixture exercises the batched forest")
		if not tree._forest_handle.is_empty():
			var group: Dictionary = clone._forest._groups[tree._forest_handle.path]
			_check(group.mmis[0].multimesh.get_instance_transform(int(tree._forest_handle.idx)) != EIForest.HIDDEN, "Restored explored tree has a visible MultiMesh transform")
	else:
		print("EMPIRE RECOVERY: tree asset unavailable; procedural fallback exercised")
	_check(clone.player_economy().get_amount(1) == world.player_economy().get_amount(1) and clone._units[0].carried_amount(1) == 2.5, "JSON enum keys remain queryable as integer economy and carried keys")
	var stock: int = clone.player_economy().get_amount(1)
	_check(clone.player_economy().spend({1: 3}), "Restored integer-key stock spends through real owner")
	clone.deposit(0, 1, 3)
	_check(clone.player_economy().get_amount(1) == stock, "Restored integer-key stock deposits through real owner")
	var fallback_tree: EIResourceNode = clone._resource_nodes[2]
	_check(fallback_tree._forest_handle.is_empty() and fallback_tree._model != null and fallback_tree._model.get_child_count() >= 2, "Absent tree GLB restores through procedural fallback without loading a missing asset")
	_check(fallback_tree.amount == world._resource_nodes[2].amount and fallback_tree.resource_type == world._resource_nodes[2].resource_type and fallback_tree.visible, "Missing optional visual preserves resource amount/type/explored visibility")
	var before_hp: int = clone._units[3].current_hp
	world.step_simulation()
	clone.step_simulation()
	_check(clone._units[3].current_hp == before_hp, "Homing projectile retains pre-arrival delay")
	_check(_equal(world.capture_state(), clone.capture_state()), "Next owned tick and RNG outcome match")
	for i in range(120):
		world.step_simulation()
		clone.step_simulation()
	_check(_equal(world.capture_state(), clone.capture_state()), "Two seconds of AI/production/respawn/gather/combat continuation match")
	_check(clone._projectiles.is_empty(), "Travelling projectile resolves once")
	_check(clone.tick_index == 121, "Owned tick count survives restore")
	_check(clone._sim_accumulator == 0.005, "Fractional simulation time is retained")
	for sample in ["0000000000000080".hex_decode().decode_double(0), 1.206889304477838e-14, 100000000000.125]:
		var frozen: Dictionary = Codec._freeze_floats({"number": sample})
		var transported: Dictionary = JSON.parse_string(JSON.stringify(frozen, "", true, true))
		_check(Codec._freeze_floats(Codec._thaw_floats(transported)) == frozen, "IEEE754 transport retains exact tiny/large finite/negative-zero bits")
	var bad := snapshot.duplicate(true)
	bad.units[0].refs.gather_node = bad.units[1].id
	_check(not Codec.validate(bad).ok, "Wrong-kind entity reference rejected")
	bad = snapshot.duplicate(true)
	bad.units[0].fields.current_hp = "10"
	_check(not Codec.validate(bad).ok, "Numeric strings rejected")
	bad = snapshot.duplicate(true)
	bad.units[0].id = bad.buildings[0].id
	_check(not Codec.validate(bad).ok, "Duplicate stable IDs rejected")
	bad = snapshot.duplicate(true)
	bad.units[0].card = "removed-card"
	_check(not Codec.validate(bad).ok, "Missing installed content rejected")
	bad = snapshot.duplicate(true)
	bad.units[0].hosted = [bad.units[1].id]
	bad.units[1].refs = "wrong-shape"
	_check(not Codec.validate(bad).ok, "Forward hosted references reject malformed later rows without script errors")
	bad = snapshot.duplicate(true)
	bad.units[0].fields.garrisoned = true
	bad.units[0].refs.garrison_building = bad.units[1].id
	_check(not Codec.validate(bad).ok, "Occupants cannot claim a non-host unit")
	bad = snapshot.duplicate(true)
	bad.map.dictionary[0][1] = "changed-map"
	_check(not Codec.validate(bad).ok, "Saved map contract cannot inject altered map values")
	bad = snapshot.duplicate(true)
	bad.units[0].fields._xp_frac = {"float64": "000000000000f87f"}
	_check(not Codec.validate(bad).ok, "Nonfinite IEEE754 transport rejected")
	bad = snapshot.duplicate(true)
	bad.units[0].fields._xp_frac = {"float64": "zzzzzzzzzzzzzzzz"}
	_check(not Codec.validate(bad).ok, "Malformed IEEE754 hex rejected")
	bad = snapshot.duplicate(true)
	bad.units[0].fields._xp_frac = {"float64": "0000000000000000", "extra": 1}
	_check(not Codec.validate(bad).ok, "Colliding float64 wrapper rejected")
	for key in ["tick", "player", "next_id"]:
		bad = snapshot.duplicate(true)
		bad[key] = Codec._freeze_floats(float(bad[key]))
		var candidate := EIWorld.new()
		add_child(candidate)
		_check(not (await candidate.restore_state(bad)).ok and candidate._content_root == null, "Wrapped integer/control identity rejected before mutation: " + key)
		candidate.queue_free()
	bad = snapshot.duplicate(true)
	bad.units[0].id = Codec._freeze_floats(float(bad.units[0].id))
	_check(not Codec.validate(bad).ok, "Wrapped entity identity rejected")
	bad = snapshot.duplicate(true)
	bad.units[0].fields.faction = Codec._freeze_floats(float(bad.units[0].fields.faction))
	_check(not Codec.validate(bad).ok, "Wrapped field faction rejected")
	bad = snapshot.duplicate(true)
	bad.factions[0].stock.dictionary[0][0] = Codec._freeze_floats(float(bad.factions[0].stock.dictionary[0][0]))
	_check(not Codec.validate(bad).ok, "Wrapped stock enum key rejected before adoption")
	bad = snapshot.duplicate(true)
	bad.units[0].fields.carried.dictionary[0][0] = Codec._freeze_floats(float(bad.units[0].fields.carried.dictionary[0][0]))
	_check(not Codec.validate(bad).ok, "Wrapped carried enum key rejected before adoption")
	bad = snapshot.duplicate(true)
	bad.rng = 12
	_check(not Codec.validate(bad).ok, "RNG must be a canonical decimal string")
	bad = snapshot.duplicate(true)
	bad.fog.current = Marshalls.raw_to_base64(PackedByteArray([1]))
	_check(not Codec.validate(bad).ok, "Truncated fog knowledge rejected")
	bad = snapshot.duplicate(true)
	bad.map.dictionary.append(["half_size", 600])
	_check(not Codec.validate(bad).ok, "Duplicate encoded dictionary keys rejected")
	var empty := EIWorld.new()
	add_child(empty)
	bad = snapshot.duplicate(true)
	bad.rules = "future-rules"
	_check(not (await empty.restore_state(bad)).ok and empty._content_root == null, "Validation fails before mutating candidate world")
	# Rendering, SFX, and global random draws must not consume gameplay RNG.
	var plain := EIWorld.new()
	add_child(plain)
	_check((await plain.restore_state(snapshot)).ok, "Second comparison world restores")
	var decorated := EIWorld.new()
	add_child(decorated)
	_check((await decorated.restore_state(snapshot)).ok, "Presentation comparison world restores")
	var presenter = load("res://empire_icon/scripts/ui/ei_battle_presenter.gd").new()
	decorated._content_root.add_child(presenter)
	presenter.configure(decorated)
	decorated.presenter = presenter
	MiniGameSettings.set_video(&"empire", &"particle_quality", 0)
	for i in range(60):
		randf()
		plain.step_simulation()
		decorated.step_simulation()
	_check(_equal(plain.capture_state(), decorated.capture_state()), "Effects Off + audio/presenter/global randomness preserve authoritative continuation")
	# A quality change cannot alter the terrain sampler, placement, or next order outcome.
	var original_density := VideoSettings.terrain_density()
	VideoSettings.set_value(&"terrain_density", (original_density + 1) % 3)
	var terrain_clone := EIWorld.new()
	add_child(terrain_clone)
	_check((await terrain_clone.restore_state(snapshot)).ok, "Restore admits different display density")
	_check(terrain_clone._terrain._elev == plain._terrain._elev and terrain_clone._terrain.res == plain._terrain.res, "Display density leaves authoritative terrain samples unchanged")
	terrain_clone.queue_free()
	VideoSettings.set_value(&"terrain_density", original_density)
	# Synchronous depletion/clear removes ownership before deferred visual freeing.
	var depleted: EIResourceNode = plain._resource_nodes[0]
	var depleted_id: int = depleted.sim_id
	depleted.harvest(depleted.amount)
	_check(not plain._resource_nodes.has(depleted) and plain.nodes_near(depleted.global_position, 1).is_empty(), "Depletion immediately removes resource/grid ownership")
	var cleared: EIResourceNode = plain._resource_nodes[0]
	plain._clear_vegetation_at(cleared.global_position, 1.0)
	_check(not plain._resource_nodes.has(cleared), "Cleared vegetation immediately leaves authoritative roster")
	plain._instantiate_node({"res": EILibrary.ResourceKind.STONE, "x": -50.0, "z": -50.0, "amount": 3, "visual": {}})
	var stone: EIResourceNode = plain._resource_nodes.back()
	stone.harvest(3)
	_check(not plain._blocking_nodes.has(stone), "Depleted stone stops blocking placement before deferred free")
	var after_depletion: Dictionary = plain.capture_state()
	_check(Codec.validate(after_depletion).ok and after_depletion.resources.all(func(e): return e.id != depleted_id), "Checkpoint before frame-end cannot resurrect depleted/cleared resources")
	var mutable := await fixture()
	var changed_node: EIResourceNode = mutable._resource_nodes[0]
	changed_node._visual_cfg.mineral_color = Color(0.0, 0.1, 0.2, 1.0)
	var positive_zero: Dictionary = mutable.capture_state()
	var signed_zero: float = "0000000000000080".hex_decode().decode_double(0)
	changed_node._visual_cfg.mineral_color = Color(signed_zero, 0.1, 0.2, 1.0)
	var negative_zero: Dictionary = mutable.capture_state()
	_check(positive_zero.resources[0].fields._visual_cfg != negative_zero.resources[0].fields._visual_cfg, "Metadata cache preserves signed-zero bit changes that numeric equality hides")
	var detached: Dictionary = mutable.capture_state()
	changed_node.sim_id = mutable._allocate_entity_id()
	changed_node.global_position += Vector3(1.25, 0.0, 0.0)
	changed_node.resource_type = EILibrary.ResourceKind.STONE
	changed_node.ore_name = "Changed resource"
	changed_node._visual_cfg.scale = 1.75
	var changed: Dictionary = mutable.capture_state()
	_check(detached.resources[0].id != changed.resources[0].id and detached.resources[0].position != changed.resources[0].position, "Resource metadata cache invalidates moved/changed stable identity")
	_check(changed.resources[0].fields.resource_type == EILibrary.ResourceKind.STONE and changed.resources[0].fields.ore_name == "Changed resource" and Codec._unpack(changed.resources[0].fields._visual_cfg).scale == 1.75, "Resource cache invalidates mutable type/name/nested visual config")
	var mutation_clone := EIWorld.new()
	add_child(mutation_clone)
	_check((await mutation_clone.restore_state(changed)).ok and mutation_clone._resource_nodes[0].ore_name == "Changed resource" and mutation_clone._resource_nodes[0].global_position == changed_node.global_position, "Changed resource metadata restores from the next checkpoint")
	var supplied := {"scale": 1.25}
	changed_node.setup(EILibrary.ResourceKind.STONE, 20, supplied)
	supplied.scale = 2.0
	_check(changed_node._visual_cfg.scale == 1.25 and changed_node._recovery_cache.is_empty(), "Resource setup detaches caller config and invalidates cache")
	mutable.queue_free()
	mutation_clone.queue_free()
	var backlog := EIWorld.new()
	add_child(backlog)
	_check((await backlog.restore_state(snapshot)).ok, "Backlog fixture restores")
	backlog.simulation_enabled = true
	backlog._physics_process(0.5)
	_check(backlog.tick_index == 8 and backlog._sim_accumulator > 0.36, "Step budget retains all unprocessed simulation time")
	world.queue_free()
	clone.queue_free()
	empty.queue_free()
	plain.queue_free()
	decorated.queue_free()
	backlog.queue_free()
	await get_tree().process_frame


func _equal(left: Dictionary, right: Dictionary) -> bool:
	if not preload("res://shared/persistence/active_session_store.gd").plain_equal(left, right):
		FileAccess.open("/tmp/ei-diff-left.json", FileAccess.WRITE).store_string(JSON.stringify(left, "  ", true, true))
		FileAccess.open("/tmp/ei-diff-right.json", FileAccess.WRITE).store_string(JSON.stringify(right, "  ", true, true))
		return false
	return true
