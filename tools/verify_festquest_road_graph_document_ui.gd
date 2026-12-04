## Production menu and Build Mode flow. Save/Reload run through the real panel
## and gate, but the Core fixture deliberately rebinds its root into user://.
extends "res://tools/verify_festquest_rochester.gd"

const Store = preload("res://ff27/scripts/roads/road_graph_document_store.gd")


class PreviewStore extends Store:
	func _init(map_id: String, base_sha256: String, profile := "") -> void:
		super(map_id, base_sha256, profile)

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
	if not ProfileMgr.has_profile():
		ProfileMgr.create_profile("Disposable Road Author", "res://shared/data/decks/s25_starter_decks/imperial_legion.tres")
		DevTools.set_dev_tools_enabled(true)
	var test_store := PreviewStore.new("fq_rochester", panel._source.base_sha256, ProfileMgr.get_profile_dir())
	panel._store = test_store
	panel._reload()
	panel._width.value = 3.7
	panel._paint.selected = 4
	panel._speed.value = 20
	_press(panel, "Preview")
	await tree.process_frame
	_check("the real Preview action changes width and paint on the detached bake",
		is_equal_approx(panel._preview._baked.profiles.matching_legacy.lane_width_m, 3.7)
		and panel._preview._baked.profiles.matching_legacy.mark_kinds.size() == 3
		and panel._preview._baked.profiles.matching_legacy.speed_limit_mph==20)
	_press(panel, "Save My Draft")
	_check("draft save creates no Core record and keeps the driving collision untouched",
		test_store.load_draft().found and not test_store.load_core().found and collision.shape.get_faces() == original_faces)
	_press(panel, "Reload Core")
	_check("ordinary Core loading does not adopt the private draft", is_equal_approx(panel._width.value,3.5) and panel._speed.value==0.0)
	_press(panel, "Load My Draft")
	_check("draft explicitly restored", is_equal_approx(panel._width.value,3.7) and panel._paint.selected == 4 and panel._speed.value==20.0)
	_press(panel, "Save Roads to Core")
	var saved: Dictionary = test_store.load_core()
	_check("real Save to Core action writes the candidate to the disposable Core path",
		saved.ok and saved.found and panel._status.text.contains("applies on next map load"))
	panel._width.value = 4.2
	panel._paint.selected = 0
	_press(panel, "Reload Core")
	_check("real Reload recovers saved width, paint and speed controls", is_equal_approx(panel._width.value, 3.7)
		and panel._paint.selected == 4 and panel._revision == saved.revision and panel._speed.value==20.0)
	var local_rows: Array=map._roads.get("-1,-2",[]).duplicate(true)
	var binding: Script=map.JunctionPatch
	var next:Dictionary=binding.prepare(local_rows,map._deck_height,saved)
	var speed_matches:=0
	for idx:int in next.get("cuts",{}):
		var result:Dictionary=map._speed_policy.for_row(local_rows[idx],30)
		speed_matches+=int(result.mph==20 and result.source=="override")
	_check("Core edits provide a genuine game speed override only on the four bound approaches",speed_matches==4)
	panel._speed.value=3
	_check("invalid small nonzero speed is rejected before saving",not panel._apply_preview())
	panel._reload()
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
	# Route one *real* map re-entry to the same disposable Core directory. The
	# production map receives no altered rows, tests or baked mesh from the test.
	tree.node_added.connect(func(n: Node):
		if n.has_method("road_graph_authoring_source"):
			n._road_core_store = test_store)
	router.load_map(&"fq_rochester")
	await tree.process_frame
	var loaded: Node3D = MapContext.instance.active_map
	var applied: Dictionary = loaded._west_main_patch
	var altered: Array = loaded._roads["-1,-2"].filter(func(r: Array): return r.size() > 10 and r[10] is Dictionary and r[10].has("paint_mode"))
	var new_shape: CollisionShape3D = loaded._loaded[Vector2i(-1,-2)].get_node("RochesterRoadCollider").get_child(0)
	_check("Core reload with DEV TOOLS off rebakes the actual streamed road collider, preserving source topology",
		applied.applied_revision == saved.revision and applied.cuts.size() == 4 and altered.size() == 4
		and new_shape.shape.get_faces() != original_faces)
	var live_limit:Dictionary={}
	for row:Array in altered:
		var p:Vector2=Vector2(row[0],row[1]).lerp(Vector2(row[2],row[3]),0.5)
		var y:float=loaded._deck_height(p,0.0,str(row[7]))
		var at:Dictionary=loaded._street_match(Vector3(p.x,y,p.y))
		if at.get("speed_source","")=="override" and at.get("speed_mph",0)==20:
			live_limit=at
			break
	_check("normal re-entry uses the saved custom speed in the live street lookup",not live_limit.is_empty())
	for row: Array in altered:
		var outer := 1.0 if row[10].from_center else 0.0
		_check("source arm %s receives width/paint and reconnects at original imported width" % row[9],
			is_equal_approx(row[6], 4.4) and row[10].paint_mode == "lane_and_edge_lines"
			and is_equal_approx(loaded.JunctionPatch.half_width_at(row,outer), 4.2))
	# The same load path must reject an internally valid but unsupported topology change.
	DevTools.set_dev_tools_enabled(true)
	var moved: Dictionary = saved.graph.duplicate(true)
	moved.nodes["437631335"].position[0] += 0.5
	_check("test unsupported edit has a valid checksummed document", test_store.save_core(moved, saved.revision).ok)
	router.load_map(&"fq_rochester")
	await tree.process_frame
	var fallback: Node3D = MapContext.instance.active_map
	_check("unsupported Core never partly applies: restored original mesh and four arm semantics",
		fallback._west_main_patch.applied_revision == "" and fallback._loaded[Vector2i(-1,-2)].get_node("RochesterRoadCollider").get_child(0).shape.get_faces() == original_faces)
	tree.quit(0 if _fail == 0 else 1)
