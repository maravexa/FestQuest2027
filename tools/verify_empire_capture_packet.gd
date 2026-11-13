extends "res://tools/verify_empire_recovery.gd"
const Packet = preload("res://empire_icon/scripts/persistence/ei_capture_packet.gd")
const Store = preload("res://shared/persistence/active_session_store.gd")
class CustomWorld extends EIWorld:
	pass
func _ready() -> void:
	var isolated := OS.get_environment("TCG_CONTRACT_USER_ROOT")
	if isolated.is_empty() or not OS.get_user_data_dir().begins_with(isolated + "/"):
		get_tree().quit(2)
		return
	_run.call_deferred()
func _parity(world: EIWorld, adapter: RefCounted, label: String) -> void:
	var before_units: Array = world._units.duplicate()
	var before_resources: Array = world._resource_nodes.duplicate()
	var result: Dictionary = adapter.capture(world)
	_check(result.supported, label + " packet admitted")
	if not result.supported: return
	var decoded: Dictionary = Packet.resolve(result.bytes)
	_check(decoded.ok and Store.plain_equal(decoded.payload, world.capture_state()), label + " every-field canonical parity")
	_check(world._units == before_units and world._resource_nodes == before_resources, label + " live arrays remain untouched")
func _changed(value: Variant) -> Variant:
	match typeof(value):
		TYPE_INT: return value + 1
		TYPE_FLOAT: return value + 0.125
		TYPE_BOOL: return not value
		TYPE_STRING: return value + " fixture"
		TYPE_STRING_NAME: return StringName(str(value) + "fixture")
		TYPE_VECTOR3: return value + Vector3(0.25, 0, 0)
		TYPE_DICTIONARY:
			var out: Dictionary = value.duplicate(true)
			out[1] = 3.5
			return out
		TYPE_ARRAY:
			var out: Array = value.duplicate(true)
			if value.get_typed_builtin() == TYPE_STRING_NAME: out.append(&"fixture")
			elif not out.is_empty() and value.get_typed_builtin() == TYPE_FLOAT: out[0] += 0.125
			elif not out.is_empty() and value.get_typed_builtin() == TYPE_BOOL: out[0] = not out[0]
			return out
	return value
func _run() -> void:
	ModLoader.set_mod_enabled("example_ei", false)
	ModLoader.set_mod_enabled("example_td", false)
	var world := await fixture()
	var adapter := Packet.new()
	_parity(world, adapter, "initial")
	for field in Codec.UNIT_FIELDS:
		var unit: EIUnit = world._units[0]
		var old: Variant = unit.get(field)
		unit.set(field, _changed(old))
		_parity(world, adapter, "unit " + field)
		unit.set(field, old)
	for field in Codec.BUILDING_FIELDS:
		var building: EIBuilding = world._buildings[0]
		var old: Variant = building.get(field)
		building.set(field, _changed(old))
		_parity(world, adapter, "building " + field)
		building.set(field, old)
	for pair in [[world.player_state(), Codec.FACTION_FIELDS], [world.player_state().civ, Codec.CIV_FIELDS], [world.player_state().god, Codec.GOD_FIELDS], [world._ai_controllers[0], Codec.AI_FIELDS]]:
		for field in pair[1]:
			var old: Variant = pair[0].get(field)
			pair[0].set(field, _changed(old))
			_parity(world, adapter, "faction/civ/god/AI " + field)
			pair[0].set(field, old)
	var stock: Dictionary = world.player_economy()._stock.duplicate(true)
	world.player_economy()._stock[1] += 5
	_parity(world, adapter, "economy and nested queue references")
	world.player_economy()._stock = stock
	var rng_state: int = world._simulation_rng.state
	world._simulation_rng.randf()
	world.tick_index += 1
	world._sim_accumulator += 0.001
	_parity(world, adapter, "owned clock and RNG")
	world._simulation_rng.state = rng_state
	var node: EIResourceNode = world._resource_nodes[0]
	var metadata := [node.sim_id, node.global_position, node.resource_type, node.ore_name, node._visual_cfg.duplicate(true)]
	node.sim_id = world._allocate_entity_id()
	node.global_position += Vector3(0.125, 0, 0)
	node.resource_type = EILibrary.ResourceKind.STONE
	node.ore_name = "Packet changed"
	node._visual_cfg.scale = 1.5
	_parity(world, adapter, "changed resource metadata")
	node.amount -= 0.25
	node._fog_revealed = not node._fog_revealed
	_parity(world, adapter, "live amount/knowledge")
	var captured: Dictionary = adapter.capture(world)
	node.amount += 1.0
	var copied: Dictionary = Packet.resolve(captured.bytes)
	_check(copied.payload.resources[0].fields.amount != world.capture_state().resources[0].fields.amount, "queued packet is detached from later live mutations")
	var clone := EIWorld.new()
	add_child(clone)
	# Restore the valid canonical fixture rather than deliberately inconsistent field mutations.
	node.sim_id = metadata[0]
	node.global_position = metadata[1]
	node.resource_type = metadata[2]
	node.ore_name = metadata[3]
	node._visual_cfg = metadata[4]
	node._fog_revealed = false
	world._update_fog()
	captured = adapter.capture(world)
	copied = Packet.resolve(captured.bytes)
	_check((await clone.restore_state(copied.payload)).ok, "canonical packet graph restores through unchanged codec")
	world.step_simulation()
	clone.step_simulation()
	_check(Store.plain_equal(world.capture_state(), clone.capture_state()), "next authoritative outcome/RNG/order match after packet restoration")
	var custom := CustomWorld.new()
	_check(not Packet.supports(custom), "unknown production-world subclass falls back")
	custom.free()
	var world_script: GDScript = Packet.WorldScript
	var source: String = world_script.source_code
	world_script.source_code = source + "\n# unsaved changed layout guard\n"
	_check(not Packet.supports(world), "same-object world script edit disables exact-layout adapter")
	world_script.source_code = ""
	_check(not OS.has_feature("editor") or not Packet.supports(world), "editor empty live source cannot use packaged admission")
	world_script.source_code = source
	_check(Packet.supports(world), "exact admitted script restored")
	_check(not Packet.resolve(PackedByteArray()).ok and not Packet.resolve(PackedByteArray([1, 2, 3])).ok, "empty/truncated private packet rejected quietly")
	_check(not Packet.resolve(var_to_bytes({"schema": 2})).ok, "malformed private packet shape rejected")
	_check(not Packet.resolve(var_to_bytes({"schema": 1, "core": var_to_bytes({"content": world._content_signature, "resources": []}), "resources": []})).ok, "truncated valid-native core cannot become a recovery payload")
	world.queue_free()
	clone.queue_free()
	await get_tree().process_frame
	for template in UnitModelFactory._cache.values():
		if is_instance_valid(template): template.free()
	UnitModelFactory._cache.clear()
	print("EMPIRE CAPTURE PACKET: %s (%d checks, %d failures)" % ["PASS" if failures == 0 else "FAIL", checks, failures])
	AudioMgr.request_quit(0 if failures == 0 else 1)
