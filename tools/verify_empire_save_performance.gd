extends Node
const Codec = preload("res://empire_icon/scripts/persistence/ei_world_codec.gd")
const Session = preload("res://empire_icon/scripts/persistence/ei_session_coordinator.gd")
const ContentIdentity = preload("res://empire_icon/scripts/persistence/ei_content_identity.gd")
const Store = preload("res://shared/persistence/active_session_store.gd")
const BuildIdentity = preload("res://shared/persistence/recovery_build_identity.gd")
const MANIFEST := "user://empire_save_performance_fixture.json"
class InvalidCapture extends "res://empire_icon/scripts/persistence/ei_capture_packet.gd":
	func capture(_world: Node) -> Dictionary:
		return {"supported": true, "bytes": PackedByteArray()}

var failures := 0
var stage := "profile"
var _probe_session: RefCounted
var _probe_world: EIWorld
var _probe_ready := false
var _probe_cost := 0
var _probe_main_finished_usec := 0
func _process(_delta: float) -> void:
	if _probe_session == null or _probe_ready: return
	var began := Time.get_ticks_usec()
	_probe_session.poll()
	_probe_main_finished_usec = Time.get_ticks_usec()
	_probe_cost = _probe_main_finished_usec - began
	_probe_world.simulation_enabled = false
	_probe_ready = true

func _ready() -> void:
	var isolated := OS.get_environment("TCG_CONTRACT_USER_ROOT")
	if isolated.is_empty() or not OS.get_user_data_dir().begins_with(isolated + "/"):
		get_tree().quit(2)
		return
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--ei-save-performance="): stage = arg.trim_prefix("--ei-save-performance=")
	_run.call_deferred()

func _check(ok: bool, label: String) -> void:
	print(("PASS " if ok else "FAIL ") + label)
	if not ok: failures += 1

func _identity_phases() -> Dictionary:
	var phases: Dictionary = {}
	var began := Time.get_ticks_usec()
	var source := BuildIdentity.source_identity(Codec.RULES_SOURCES)
	phases.sources_usec = Time.get_ticks_usec() - began
	var values: Array = [Codec.RULES, source, str(Engine.get_version_info().string), Codec._pack(EILibrary.maps())]
	began = Time.get_ticks_usec()
	var count := 0
	for card in CardDatabase.query([Constants.Season.S25], [], &""):
		values.append(Codec._definition(card))
		count += 1
	phases.cards_usec = Time.get_ticks_usec() - began
	phases.cards = count
	began = Time.get_ticks_usec()
	for def in EILibrary.building_defs(): values.append(Codec._definition(def))
	for def in EILibrary.ship_defs(): values.append(Codec._definition(def))
	phases.buildings_ships_usec = Time.get_ticks_usec() - began
	began = Time.get_ticks_usec()
	for faction in EILibrary.editor_faction_ids(): values.append(Codec._definition(EILibrary.faction_def(faction)))
	phases.factions_usec = Time.get_ticks_usec() - began
	began = Time.get_ticks_usec()
	var encoded := JSON.stringify(values)
	phases.json_usec = Time.get_ticks_usec() - began
	began = Time.get_ticks_usec()
	phases.signature = encoded.sha256_text()
	phases.hash_usec = Time.get_ticks_usec() - began
	phases.bytes = encoded.to_utf8_buffer().size()
	return phases

func _config() -> Dictionary:
	return {"map_id": "ei_island_verdant", "player_faction": 0, "enemy_factions": [1, 2, 3, 4, 5], "ai_personalities": [0, 1, 2, 3, 4], "hero_deck": []}

# Unit yaw is decorative look_at facing; it is never read by authority. Preserve
# exact same-world graph parity separately; mask only this proven transform-cache
# leaf for cross-reconstruction next-outcome checks (see ADR 0195).
func _authority(state: Dictionary) -> Dictionary:
	var copy := state.duplicate(true)
	for unit: Dictionary in copy.units: unit.erase("yaw")
	return copy

func _yaw_differences(a: Dictionary, b: Dictionary) -> Array:
	var rows: Array = []
	for i: int in mini(a.units.size(), b.units.size()):
		if not Store.plain_equal(a.units[i].yaw, b.units[i].yaw): rows.append({"id": a.units[i].id, "actual": a.units[i].yaw, "expected": b.units[i].yaw})
	return rows

func _run() -> void:
	ModLoader.set_mod_enabled("example_ei", false)
	ModLoader.set_mod_enabled("example_td", false)
	if stage == "canonical-yaw":
		var manifest: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(MANIFEST))
		var legacy: GDScript = load(OS.get_environment("EI_LEGACY_COORDINATOR"))
		var loaded: Dictionary = legacy.read_current()
		_check(legacy.validate_loaded(loaded).ok, "original 07a save is accepted without any packet call")
		var world := EIWorld.new()
		var clone := EIWorld.new()
		add_child(world)
		add_child(clone)
		_check((await world.restore_state(loaded.session.payload)).ok, "original 07a codec reconstructs original checkpoint")
		world.step_simulation()
		var saved: Dictionary = world.capture_state()
		_check(Store.plain_equal(saved, manifest.next), "canonical original next state remains bit exact")
		_check((await clone.restore_state(saved)).ok, "canonical capture restores directly without packet/writer/coordinator")
		_check(Store.plain_equal(clone.capture_state(), saved), "canonical direct restored state remains bit exact")
		world.step_simulation()
		clone.step_simulation()
		var uninterrupted: Dictionary = world.capture_state()
		var restored: Dictionary = clone.capture_state()
		print("EMPIRE CANONICAL YAW DIAGNOSTIC: " + JSON.stringify({"differences": _yaw_differences(restored, uninterrupted), "whole_graph_equal": Store.plain_equal(restored, uninterrupted), "authority_equal": Store.plain_equal(_authority(restored), _authority(uninterrupted))}))
		_check(Store.plain_equal(_authority(restored), _authority(uninterrupted)), "original codec next authority is equal with only unit yaw masked")
		world.queue_free()
		clone.queue_free()
	elif stage == "legacy-verify":
		var legacy_path := OS.get_environment("EI_LEGACY_COORDINATOR")
		var legacy: GDScript = load(legacy_path) if not legacy_path.is_empty() else null
		_check(legacy != null, "exact retained baseline coordinator loads")
		if legacy != null:
			var manifest: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(MANIFEST))
			var loaded: Dictionary = legacy.read_current()
			_check(legacy.validate_loaded(loaded).ok, "original 07a coordinator accepts current packet-written checkpoint")
			var world := EIWorld.new()
			add_child(world)
			_check((await world.restore_state(loaded.session.payload)).ok, "unchanged original codec restores current packet-written graph")
			_check(Store.plain_equal(world.capture_state(), manifest.next), "new write remains exact to original uninterrupted state")
			world.step_simulation()
			var continued: Dictionary = world.capture_state()
			print("EMPIRE COMPAT YAW DIAGNOSTIC: " + JSON.stringify({"differences": _yaw_differences(continued, manifest.current_next), "whole_graph_equal": Store.plain_equal(continued, manifest.current_next)}))
			_check(Store.plain_equal(_authority(continued), _authority(manifest.current_next)), "old coordinator/new writer fresh-process next authority is exact with only unit yaw masked")
			world.queue_free()
	elif stage == "continue":
		var manifest: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(MANIFEST))
		var loaded: Dictionary = Session.read_current()
		_check(Session.validate_loaded(loaded).ok, "legacy runtime session context remains compatible")
		var world := EIWorld.new()
		add_child(world)
		var restored: Dictionary = await world.restore_state(loaded.session.payload)
		_check(restored.ok, "legacy runtime real world reconstructs")
		if restored.ok:
			_check(Store.plain_equal(world.capture_state(), loaded.session.payload), "legacy checkpoint state is exact")
			world.step_simulation()
			_check(Store.plain_equal(world.capture_state(), manifest.next), "legacy uninterrupted next outcome and RNG are exact")
			var adopted: Dictionary = EmpireIconSaveManager.adopt_session_receipt(loaded.session.context.receipt)
			_check(adopted.ok, "validated legacy receipt remains owned")
			var session := Session.new()
			_check(session.attach(world, loaded.session.context.config, loaded.session.context.receipt, loaded), "current coordinator attaches legacy session")
			_check(session.checkpoint(), "current coordinator durably continues legacy session")
			session._last_tick = world.tick_index - Session.AUTOSAVE_TICKS
			world.simulation_enabled = true
			session.poll()
			world.simulation_enabled = false
			_check(session.last_autosave_timings_usec.get("packet") == true, "legacy continuation selects the guarded packet path")
			while session._writer.has_work() and not session._writer.is_ready(): await get_tree().process_frame
			_check(session.drain(), "legacy continuation packet is durable")
			world.step_simulation()
			manifest.current_next = world.capture_state()
			var output := FileAccess.open(MANIFEST, FileAccess.WRITE)
			output.store_string(JSON.stringify(manifest, "", true, true))
			output.close()
			session.close()
		world.queue_free()
	else:
		ProfileMgr.create_profile("Empire save performance", "res://shared/data/decks/s25_starter_decks/imperial_legion.tres")
		var config := _config()
		var world := EIWorld.new()
		add_child(world)
		await world.build_match(EILibrary.maps()[0], 0, config.enemy_factions, [], config.ai_personalities)
		world.step_simulation()
		var receipt: Dictionary = EmpireIconSaveManager.begin_run(&"ei_island_verdant", false)
		var session := Session.new()
		_check(session.attach(world, config, receipt), "real production coordinator attaches six-faction world")
		var barrier_began := Time.get_ticks_usec()
		_check(session.checkpoint(), "initial checkpoint is durable")
		var initial_barrier_usec := Time.get_ticks_usec() - barrier_began
		var snapshot: Dictionary = world.capture_state()
		world.step_simulation()
		var file := FileAccess.open(MANIFEST, FileAccess.WRITE)
		file.store_string(JSON.stringify({"next": world.capture_state(), "profile": str(ProfileMgr.get_profile_id())}, "", true, true))
		file.close()
		if stage == "profile":
			var identity := _identity_phases()
			_check(identity.signature == EIWorld.recovery_content_signature(), "phase reconstruction retains exact existing signature bytes")
			print("EMPIRE SAVE IDENTITY PHASES: " + JSON.stringify(identity))
			var identity_adapter = load("res://empire_icon/scripts/persistence/ei_content_identity.gd")
			var adapter_began := Time.get_ticks_usec()
			var adapter_signature: String = identity_adapter.content_signature()
			print("EMPIRE IDENTITY ADAPTER: " + JSON.stringify({"usec": Time.get_ticks_usec() - adapter_began, "layouts": identity_adapter._layouts.size(), "equal": adapter_signature == identity.signature}))
			_check(adapter_signature == identity.signature, "descriptor identity adapter is byte-compatible")
			var began := Time.get_ticks_usec()
			var state: Dictionary = world.capture_state()
			var capture := Time.get_ticks_usec() - began
			began = Time.get_ticks_usec()
			var payload: Dictionary = session._capture()
			var coordinator_capture := Time.get_ticks_usec() - began
			began = Time.get_ticks_usec()
			var accepted: int = session._writer.submit_captured_receipt(session.session_id, payload, session.context, session.revision) if session._writer.has_method("submit_captured_receipt") else session._writer.submit_receipt(session.session_id, payload, session.context, session.revision)
			var submit := Time.get_ticks_usec() - began
			_check(accepted == OK, "detached save submits")
			while session._writer.has_work() and not session._writer.is_ready(): await get_tree().process_frame
			_check(session.drain(), "detached save completes durably")
			world.tick_index += Session.AUTOSAVE_TICKS
			world.simulation_enabled = true
			began = Time.get_ticks_usec()
			session.poll()
			var poll_main := Time.get_ticks_usec() - began
			world.simulation_enabled = false
			_check(session._writer.has_work(), "actual coordinator autosave poll queues a detached job")
			_check(session.last_autosave_timings_usec.get("packet") == true, "production autosave selects guarded packet fast path")
			while session._writer.has_work() and not session._writer.is_ready(): await get_tree().process_frame
			_check(session.drain(), "actual autosave poll completes durably")
			var frame_samples: Array = []
			for sample in range(5):
				session._last_tick = world.tick_index - Session.AUTOSAVE_TICKS
				_probe_session = session
				_probe_world = world
				_probe_ready = false
				world.simulation_enabled = true
				while not _probe_ready: await get_tree().process_frame
				_probe_session = null
				var worker_began := _probe_main_finished_usec
				while session._writer.has_work() and not session._writer.is_ready(): await get_tree().process_frame
				var worker_observed := Time.get_ticks_usec() - worker_began
				_check(session.drain(), "frame-loop autosave is durably completed")
				_check(session.last_autosave_timings_usec.get("packet") == true, "frame-loop autosave retains guarded packet fast path")
				frame_samples.append({"callback_main_usec": _probe_cost, "worker_observed_usec": worker_observed, "phases": session.last_autosave_timings_usec.duplicate(true)})
			print("EMPIRE SAVE FRAME SAMPLES: " + JSON.stringify(frame_samples))
			barrier_began = Time.get_ticks_usec()
			_check(session.checkpoint(), "explicit latest-state barrier remains durable")
			var latest_barrier_usec := Time.get_ticks_usec() - barrier_began
			_check(ContentIdentity.last_signature_phases.get("typed_definitions", 0) > 0, "explicit checkpoint selects exact typed content identity")
			_check(session._last_capture_used_packet, "warm explicit checkpoint uses guarded world capture and validated reconstruction")
			print("EMPIRE EXPLICIT IDENTITY PHASES: " + JSON.stringify(ContentIdentity.last_signature_phases))
			print("EMPIRE EXPLICIT STORE PHASES: " + JSON.stringify(session._writer._worker_store.last_timings_us))
			print("EMPIRE SAVE BARRIERS: " + JSON.stringify({"initial_main_usec": initial_barrier_usec, "latest_main_usec": latest_barrier_usec}))
			print("EMPIRE SAVE PROFILE: " + JSON.stringify({"resources": world._resource_nodes.size(), "capture_usec": capture, "coordinator_capture_usec": coordinator_capture, "actual_poll_main_usec": poll_main, "poll_phases": session.last_autosave_timings_usec, "submit_main_usec": submit, "payload_bytes": JSON.stringify(state, "", true, true).to_utf8_buffer().size()}))
			var durable := Store.new(str(ProfileMgr.get_profile_id()), ProfileMgr.get_profile_dir(), "empire_icon")
			var prior_bytes := [FileAccess.get_file_as_bytes(durable._path(0)), FileAccess.get_file_as_bytes(durable._path(1))]
			var valid_capture = session._capture_packet
			session._capture_packet = InvalidCapture.new()
			_check(not session.checkpoint() and not session.last_error.is_empty(), "malformed explicit capture refuses before Store publication")
			_check(prior_bytes == [FileAccess.get_file_as_bytes(durable._path(0)), FileAccess.get_file_as_bytes(durable._path(1))], "malformed explicit capture preserves both generation bytes")
			session._capture_packet = valid_capture
			_check(session.checkpoint(), "valid explicit capture can retry after malformed handoff refusal")
			var card: CardDefinition = CardDatabase.query([Constants.Season.S25], [], &"")[0]
			var attack := card.attack
			card.attack += 1
			session._last_tick = world.tick_index - Session.AUTOSAVE_TICKS
			world.simulation_enabled = true
			session.poll()
			world.simulation_enabled = false
			_check(session._writer.has_work(), "direct live content edit is freshly captured for admission")
			while session._writer.has_work() and not session._writer.is_ready(): await get_tree().process_frame
			_check(not session.drain() and not session.last_error.is_empty(), "worker refuses changed mutable content before publication")
			_check(prior_bytes == [FileAccess.get_file_as_bytes(durable._path(0)), FileAccess.get_file_as_bytes(durable._path(1))], "changed content preserves both durable generation bytes")
			card.attack = attack
		session.close()
		world.queue_free()
	await get_tree().process_frame
	for template in UnitModelFactory._cache.values():
		if is_instance_valid(template): template.free()
	UnitModelFactory._cache.clear()
	print("EMPIRE SAVE PERFORMANCE: %s [%s] (%d failures)" % ["PASS" if failures == 0 else "FAIL", stage, failures])
	AudioMgr.request_quit(0 if failures == 0 else 1)
