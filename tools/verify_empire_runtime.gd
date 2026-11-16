extends Node

var failures: int = 0

class InputMatch extends EIMatchController:
	var buttons: Array[int] = []
	func _handle_mouse_button(event: InputEventMouseButton, _camera: Camera3D, _local: Vector2) -> void:
		buttons.append(event.button_index)

class CommandMatch extends EIMatchController:
	func _ground_at(_camera: Camera3D, _local: Vector2) -> Vector3:
		return Vector3(12, 0, 18)
	func _pick_target(_camera: Camera3D, _local: Vector2):
		return null

class ResourceProbe extends EIResourceNode:
	var fog_calls: int = 0
	func set_fog_visible(on: bool) -> void:
		fog_calls += 1
		super.set_fog_visible(on)

func _ready() -> void:
	await _verify_hud()
	await _verify_input()
	await _verify_commands()
	await _verify_popups()
	_verify_fog()
	_verify_fog_work()
	_verify_fog_mask_parity()
	print("EMPIRE RUNTIME: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	AudioMgr.request_quit(0 if failures == 0 else 1)

func _check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error(message)

func _verify_hud() -> void:
	var mod_def := EIBuildingDef.new()
	mod_def.id = &"audit_fixture_tower"
	mod_def.display_name = "Fixture Tower"
	EILibrary.register_mod_building(mod_def, "audit_fixture")
	var root := Control.new()
	add_child(root)
	var hud := EIHud.new()
	hud.setup(root, func(_def): pass, func(_slot): pass, func(): pass)
	hud.build()
	_check(hud._build_entries.any(func(entry: Dictionary) -> bool: return entry.def.id == mod_def.id), "registered building is available in normal HUD catalogue")
	for dimensions: Vector2 in [Vector2(1024, 600), Vector2(600, 900), Vector2(1920, 1080)]:
		root.size = dimensions
		await get_tree().process_frame
		await get_tree().process_frame
		_check(hud._tabs.visible == (minf(dimensions.x, get_window().size.x) < 1600), "compact tabs follow viewport width")
		_check(hud.reserved_height == (hud._tabs.size.y if dimensions.x < 1600 else hud._sections.size.y), "HUD reports current reserve height")
		if hud._tabs.visible:
			for tab: int in range(hud._tabs.get_tab_count()):
				hud._tabs.current_tab = tab
				await get_tree().process_frame
				await get_tree().process_frame
				_check(Rect2(Vector2.ZERO, dimensions).encloses(hud._section_nodes[tab].get_global_rect()), "compact section remains inside %s" % dimensions)
		else:
			_check(Rect2(Vector2.ZERO, dimensions).encloses(hud._sections.get_global_rect()), "wide sections remain inside window")
	root.queue_free()
	EILibrary.unregister_mod("audit_fixture")
	await get_tree().process_frame

func _verify_input() -> void:
	var match_node := InputMatch.new()
	add_child(match_node)
	match_node.set_process(false)
	match_node._world = EIWorld.new()
	match_node._rig = RTSCameraRig.new()
	match_node._rig.self_drive = false
	match_node.add_child(match_node._rig)
	match_node._last_mouse_local = Vector2(120, 120)
	match_node._activate_at_cursor(false)
	match_node._activate_at_cursor(true)
	_check(match_node.buttons == [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT], "select and command route through the authoritative handlers")
	Input.action_press("ei_pan_right")
	match_node._drive_device_input(0.1)
	_check(match_node._rig.focus.x > 0.0, "namespaced controller pan moves camera")
	Input.action_release("ei_pan_right")
	match_node._left_dragging = true
	match_node._notification(NOTIFICATION_APPLICATION_FOCUS_OUT)
	_check(not match_node._left_dragging and match_node._pause_overlay != null, "focus loss clears drag and pauses simulation")
	_check(match_node._world.process_mode == Node.PROCESS_MODE_DISABLED, "focus loss disables world simulation")
	var before: Vector3 = match_node._rig.focus
	Input.action_press("ei_pan_right")
	match_node._drive_device_input(0.1)
	_check(match_node._rig.focus == before, "paused camera does not consume held actions")
	Input.action_release("ei_pan_right")
	match_node._world.free()
	match_node._world = null
	match_node.queue_free()
	await get_tree().process_frame

func _verify_fog() -> void:
	var fog := EIFogOfWar.new()
	add_child(fog)
	fog.configure(60.0, func(_x, _z): return 0.0)
	var sight: Array = [{"pos": Vector3.ZERO, "radius": 16.0}]
	fog.update_vision(sight)
	var uploads: int = fog.texture_upload_count
	var generation: int = fog.explored_generation
	fog.update_vision(sight)
	_check(fog.texture_upload_count == uploads and fog.explored_generation == generation, "stationary sight skips duplicate upload")
	_check(fog.is_visible_now(Vector3.ZERO), "current sight remains visible")
	fog.update_vision([])
	_check(not fog.is_visible_now(Vector3.ZERO) and fog.explored_at(Vector3.ZERO), "lost sight retains exploration without leaking current vision")
	_check(fog.texture_upload_count == uploads + 1, "changed sight uploads once")
	fog.queue_free()


func _verify_commands() -> void:
	var match_node := CommandMatch.new()
	add_child(match_node)
	match_node.set_process(false)
	match_node._world = EIWorld.new()
	match_node._rig = RTSCameraRig.new()
	match_node._rig.self_drive = false
	match_node.add_child(match_node._rig)
	match_node._building_panel = EIBuildingPanel.new()
	var unit := EIUnit.new()
	unit.current_hp = 10
	match_node._selection.select_only(unit)
	match_node._activate_at_cursor(true)
	_check(unit.state == EIUnit.State.MOVE and unit.move_target == Vector3(12, 0, 18), "device command reaches real unit movement state")
	match_node._placement.armed_def = EIBuildingDef.new()
	match_node._activate_at_cursor(true)
	_check(not match_node._placement.is_armed(), "device command cancels armed placement before issuing movement")
	match_node._placement.armed_def = EIBuildingDef.new()
	var cancel := InputEventAction.new()
	cancel.action = &"ei_cancel"
	cancel.pressed = true
	match_node._input(cancel)
	Input.action_press("ei_cancel")
	match_node._drive_device_input(0.1)
	_check(not match_node._placement.is_armed() and match_node._pause_overlay == null, "one cancel event closes one interaction despite polling and parent back routes")
	Input.action_release("ei_cancel")
	unit.free()
	match_node._world.free()
	match_node._world = null
	match_node.queue_free()
	await get_tree().process_frame


func _verify_popups() -> void:
	var host := Control.new()
	add_child(host)
	var research := EIResearchPopup.new()
	host.add_child(research)
	research._build()
	research.visible = true
	var panel := EIBuildingPanel.new()
	panel.setup(null, host, func(): return null, func(): pass)
	panel.reserved_height = func(): return 234.0
	panel._panel = PanelContainer.new()
	host.add_child(panel._panel)
	var body := VBoxContainer.new()
	for i: int in range(20):
		var label := Label.new()
		label.text = "Garrison member %d" % i
		body.add_child(label)
	panel._attach_body(body)
	for dimensions: Vector2 in [Vector2(1024, 600), Vector2(600, 900)]:
		host.size = dimensions
		research._resize_popup()
		await get_tree().process_frame
		await get_tree().process_frame
		_check(Rect2(Vector2.ZERO, dimensions).encloses(research._frame.get_global_rect()), "research frame stays contained at %s" % dimensions)
		panel._position(null)
		await get_tree().process_frame
		_check(panel._panel.get_global_rect().end.y <= dimensions.y - 234.0, "tall building popup stays above live HUD reserve")
	panel.close()
	host.queue_free()
	await get_tree().process_frame


func _verify_fog_work() -> void:
	var world := EIWorld.new()
	add_child(world)
	world.set_process(false)
	world._fog = EIFogOfWar.new()
	world.add_child(world._fog)
	world._fog.configure(60.0, func(_x, _z): return 0.0)
	for i: int in range(16000):
		var resource := ResourceProbe.new()
		world.add_child(resource)
		resource.position = Vector3(float(i % 160) * 0.75 - 60.0, 0.0, float(i / 160) * 0.75 - 40.0)
		world._resource_nodes.append(resource)
	world._fog.update_vision([{"pos": Vector3.ZERO, "radius": 16.0}])
	var start: int = Time.get_ticks_usec()
	world._apply_fog_visibility()
	var initial_us: int = Time.get_ticks_usec() - start
	start = Time.get_ticks_usec()
	world._apply_fog_visibility()
	var unchanged_us: int = Time.get_ticks_usec() - start
	_check(world._resource_nodes[0].fog_calls == 1 and world._resource_nodes[-1].fog_calls == 1, "16000 static resources skip unchanged exploration scans")
	world._fog.update_vision([])
	world._apply_fog_visibility()
	_check(world._resource_nodes[0].fog_calls == 1, "lost current vision does not rescan sticky static knowledge")
	world._fog.update_vision([{"pos": Vector3(35, 0, 35), "radius": 16.0}])
	world._apply_fog_visibility()
	_check(world._resource_nodes[0].fog_calls == 2, "new explored cells refresh resource knowledge")
	var sources: Array = []
	for i: int in range(96):
		sources.append({"pos": Vector3(float(i % 12) * 8.0 - 44.0, 0.0, float(i / 12) * 8.0 - 28.0), "radius": 16.0})
	world._fog.update_vision(sources)
	var uploads: int = world._fog.texture_upload_count
	start = Time.get_ticks_usec()
	for _tick: int in range(20): world._fog.update_vision(sources)
	var mean_us: int = (Time.get_ticks_usec() - start) / 20
	_check(world._fog.texture_upload_count == uploads, "96 stationary sight sources perform no redundant texture uploads")
	print("EMPIRE FOG WORK: resources=16000 initial_us=%d unchanged_us=%d sources=96 mean_tick_us=%d" % [initial_us, unchanged_us, mean_us])
	world.queue_free()


func _verify_fog_mask_parity() -> void:
	var fog := EIFogOfWar.new()
	add_child(fog)
	fog.configure(60.0, func(_x, _z): return 0.0)
	var sources: Array = [{"pos": Vector3(-60, 0, -60), "radius": 0.75},
		{"pos": Vector3(60, 0, 60), "radius": 17.333}, {"pos": Vector3.ZERO, "radius": 0.0}]
	var rng := RandomNumberGenerator.new()
	rng.seed = 1492
	for _index: int in range(96):
		sources.append({"pos": Vector3(rng.randf_range(-80, 80), 0, rng.randf_range(-80, 80)), "radius": rng.randf_range(0, 40)})
	var expected := PackedByteArray()
	expected.resize(EIFogOfWar.GRID * EIFogOfWar.GRID)
	for source: Dictionary in sources:
		var ccx: float = (source.pos.x + 60.0) / 120.0 * EIFogOfWar.GRID
		var ccz: float = (source.pos.z + 60.0) / 120.0 * EIFogOfWar.GRID
		var radius: float = float(source.radius) / 120.0 * EIFogOfWar.GRID
		var r_sq: float = radius * radius
		for z: int in range(maxi(int(floor(ccz - radius)), 0), mini(int(ceil(ccz + radius)), EIFogOfWar.GRID - 1) + 1):
			for x: int in range(maxi(int(floor(ccx - radius)), 0), mini(int(ceil(ccx + radius)), EIFogOfWar.GRID - 1) + 1):
				var dx: float = float(x) + 0.5 - ccx
				var dz: float = float(z) + 0.5 - ccz
				if dx * dx + dz * dz <= r_sq: expected[z * EIFogOfWar.GRID + x] = 1
	fog.update_vision(sources)
	_check(fog._current == expected and fog._explored == expected, "optimized row spans preserve full original sight/knowledge masks")
	fog.queue_free()
