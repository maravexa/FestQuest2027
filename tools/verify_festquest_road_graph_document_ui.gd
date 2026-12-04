## Production menu and Build Mode flow. Save/Reload run through the real panel
## and gate, but the Core fixture deliberately rebinds its root into user://.
extends "res://tools/verify_festquest_rochester.gd"

const Store = preload("res://ff27/scripts/roads/road_graph_document_store.gd")


class PreviewStore extends Store:
	func _init(map_id: String, base_sha256: String) -> void:
		super(map_id, base_sha256)

	func _core_path() -> String:
		return "user://road_contract_panel/" + _map_id + SUFFIX


func _exercise() -> void:
	var tree := get_tree()
	var boot := Time.get_ticks_msec()
	tree.current_scene = null
	tree.change_scene_to_file("res://ff27/scenes/main_menu.tscn")
	await tree.scene_changed
	_press(tree.current_scene, "Enter the Overworld")
	await tree.scene_changed
	_press(tree.current_scene, "Start Game")
	await tree.scene_changed
	var shell := tree.current_scene
	var router := shell.get_node("MapRouter") as MapRouter
	while router.current_map_id != &"fq_rochester" or router._transitioning:
		if Time.get_ticks_msec() - boot > 35_000:
			_check("real menu reached Rochester", false)
			tree.quit(1)
			return
		await tree.process_frame
	var map: Node3D = MapContext.instance.active_map
	var collision: CollisionShape3D = map._loaded[Vector2i(-1, -2)].get_node("RochesterRoadCollider").get_child(0)
	var original_faces: PackedVector3Array = collision.shape.get_faces()
	var controller := shell.get_node("OverworldController")
	for i in range(160):
		if not controller._booting and not controller._loading_screen.is_active():
			break
		await tree.process_frame
	var build := shell.get_node("BuildModeController")
	var panel: VBoxContainer = build._road_authoring_panel
	var tabs: TabContainer = build._road_tabs
	var tab_index := panel.get_index()
	DevTools.set_dev_tools_enabled(false)
	await _key(KEY_B)
	await _key(KEY_TAB)
	_check("actual B / Tab opens Build Mode but hidden DEV TOOLS cannot show Roads",
		build.active and build._palette_layer.visible and tabs.is_tab_hidden(tab_index))
	await _key(KEY_TAB)
	DevTools.set_dev_tools_enabled(true)
	await _key(KEY_TAB)
	_check("real DEV TOOLS selection reveals only this supported map’s Roads tab",
		build._palette_layer.visible and not tabs.is_tab_hidden(tab_index))
	tabs.current_tab = tab_index
	await tree.process_frame
	await tree.process_frame
	_check("selecting Roads reads the real West Main asset and boots a detached preview",
		panel.has_source() and panel._title.text == "West Main × Fitzhugh"
		and panel._source.graph.nodes.size() == 5 and panel._preview._baked.segments.size() == 4
		and panel._source.graph.map_id == "fq_rochester" and panel._source.base_sha256.length() == 64)
	if not panel.has_source():
		tree.quit(1)
		return
	var test_store := PreviewStore.new("fq_rochester", panel._source.base_sha256)
	panel._store = test_store
	panel._reload()
	panel._width.value = 3.7
	panel._paint.selected = 4
	_press(panel, "Preview")
	await tree.process_frame
	_check("the real Preview action changes width and paint on the detached bake",
		is_equal_approx(panel._preview._baked.profiles.matching_legacy.lane_width_m, 3.7)
		and panel._preview._baked.profiles.matching_legacy.mark_kinds.size() == 3)
	_press(panel, "Save Roads to Core")
	var saved: Dictionary = test_store.load_core()
	_check("real Save to Core action writes the candidate to the disposable Core path",
		saved.ok and saved.found and panel._status.text.contains("Live roads are unchanged"))
	panel._width.value = 4.2
	panel._paint.selected = 0
	_press(panel, "Reload")
	_check("real Reload recovers saved width and paint controls", is_equal_approx(panel._width.value, 3.7)
		and panel._paint.selected == 4 and panel._revision == saved.revision)
	var render_size := OS.get_environment("FQ_ROAD_UI_RENDER_SIZE")
	var windows := [Vector2i(1920, 1080), Vector2i(1024, 600), Vector2i(1024, 768)]
	if not render_size.is_empty():
		var dimensions := render_size.split("x")
		windows = [Vector2i(int(dimensions[0]), int(dimensions[1]))]
	for window: Vector2i in windows:
		get_window().size = window
		await tree.process_frame
		await tree.process_frame
		if not render_size.is_empty():
			await RenderingServer.frame_post_draw
			await RenderingServer.frame_post_draw
			var capture := get_viewport().get_texture().get_image()
			var pixels := capture.get_size()
			var logical := get_viewport().get_visible_rect().size
			# The shipping keep-height policy can letterbox shorter or taller
			# windows. Verify the renderer's real content, not padded bars.
			_check("full Dev Roads palette renders at %s (content %s)" % [get_window().size, pixels],
				get_window().size == window and pixels.x > 0 and pixels.y > 0
				and pixels.x <= window.x and pixels.y <= window.y and (pixels.x == window.x or pixels.y == window.y)
				and absf(float(pixels.x) / pixels.y - logical.x / logical.y) < 0.004
				and capture.save_png(OS.get_environment("FQ_CONTRACT_USER_ROOT") + "/dev-roads.png") == OK)
		var view := get_viewport().get_visible_rect()
		var inside := bool(view.encloses(panel.get_global_rect()) and panel.get_global_rect().encloses(panel._preview.get_global_rect()))
		var controls: Array[Node] = panel._width.get_parent().get_children()
		for i in range(controls.size()):
			var rect: Rect2 = controls[i].get_global_rect()
			inside = inside and panel.get_global_rect().encloses(rect)
			for j in range(i):
				inside = inside and not rect.intersects(controls[j].get_global_rect())
		for button in panel._save.get_parent().get_children():
			inside = inside and panel.get_global_rect().encloses(button.get_global_rect())
		_check("existing Dev panel holds the preview and every control at %s (logical %s)" % [window, view.size], inside)
	_check("saving/reloading authoring data cannot change actual top road collision",
		collision.shape.get_faces() == original_faces and map._west_main_patch.authoring_seed.profiles.matching_legacy.lane_width_m == 3.5)
	DevTools.set_dev_tools_enabled(false)
	await _key(KEY_TAB)
	await _key(KEY_TAB)
	_check("turning DEV TOOLS off hides Roads again and the normal Build palette still opens",
		tabs.is_tab_hidden(tab_index) and tabs.current_tab != tab_index and build._palette_layer.visible)
	tree.quit(0 if _fail == 0 else 1)
