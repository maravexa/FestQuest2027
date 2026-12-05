extends Node
## Real title, fresh character, hosted VR return and preexisting Festival save.
## Call with a fresh FQ_CONTRACT_USER_ROOT. Native runs also count rendered frames.

var _gaps: Array[float] = []
var _stalls: Array[String] = []
var _stage_us: Dictionary = {}
var _start_us := 0
var _last_frame_us := 0
var _last_stage := "requested"
var _first_visible_us := 0
var _first_ready_us := 0
var _active_frames := 0
var _moving_frames := 0
var _draws := 0
var _last_angle := NAN
var _revealed_early := false
var _input_leaked := false
var _failures := 0
var _activities: Array[String] = []
var _spawn_count := -1
var _resource_count := -1
var _travel_count := -1
var _bad_progress := false
var _layouts: Dictionary = {}
var _captures: Dictionary = {}
const Navigation := preload("res://ff27/scripts/rochester/rochester_navigation.gd")
const PIPELINE_MONITORS := [Performance.PIPELINE_COMPILATIONS_CANVAS, Performance.PIPELINE_COMPILATIONS_MESH,
	Performance.PIPELINE_COMPILATIONS_SURFACE, Performance.PIPELINE_COMPILATIONS_DRAW,
	Performance.PIPELINE_COMPILATIONS_SPECIALIZATION]

func _pipeline_counts() -> PackedInt64Array:
	var counts := PackedInt64Array()
	for monitor: Performance.Monitor in PIPELINE_MONITORS:
		counts.append(int(Performance.get_monitor(monitor)))
	return counts


func _ready() -> void:
	var root := OS.get_environment("FQ_CONTRACT_USER_ROOT")
	if root.is_empty() or not OS.get_user_data_dir().begins_with(root + "/"):
		get_tree().quit(2)
		return
	process_mode = PROCESS_MODE_ALWAYS
	RenderingServer.frame_post_draw.connect(_on_draw)
	call_deferred("_exercise")


func _on_draw() -> void:
	if _start_us != 0 and is_instance_valid(LoadingScreen.instance) and LoadingScreen.instance.is_active():
		_draws += 1
		var screen := LoadingScreen.instance
		var directory := OS.get_environment("FQ_LOADING_CAPTURE_DIR")
		var root := OS.get_environment("FQ_CONTRACT_USER_ROOT")
		var phase := screen._activity.text
		var name := ""
		if phase == "Building the downtown spawn area" and screen._progress.value >= 3.0:
			name = "loading-tiles"
		elif phase == "Building terrain and road junctions":
			name = "loading-worker"
		elif phase == "Loading destination map assets":
			name = "loading-vr"
		elif phase == "Loading the destination area" and screen._progress.value >= 3.0:
			name = "loading-fast-travel"
		if not name.is_empty() and not _captures.has(name) and directory.begins_with(root + "/"):
			_captures[name] = true
			var image := get_viewport().get_texture().get_image()
			if image != null:
				image.save_png(directory.path_join(name + ".png"))


func _exercise() -> void:
	var tree := get_tree()
	await _check_visual_batch_replacement()
	tree.current_scene = null
	tree.change_scene_to_file("res://ff27/scenes/main_menu.tscn")
	await tree.scene_changed
	if not _press(tree.current_scene,"Enter the Overworld"):
		tree.quit(1)
		return
	await tree.scene_changed
	await _size_native_qa(Vector2i(1024,600))
	var start := _find_button(tree.current_scene,"Start Game")
	if not is_instance_valid(start):
		tree.quit(1)
		return
	if not await _observe("title_to_rochester",start.pressed.emit,&"fq_rochester"):
		tree.quit(1)
		return
	_check_origin_and_colliders()
	if OS.get_environment("FQ_LOADING_COLD_ONLY")=="1":
		var sample_seconds:=clampf(float(OS.get_environment("FQ_LOADING_POST_SECONDS")),0.0,12.0)
		if sample_seconds>0.0:
			await _observe_first_play(sample_seconds)
		tree.quit(0 if _failures==0 else 1)
		return

	var shell := tree.current_scene
	var controller := shell.get_node("OverworldController")
	var actor := MapContext.instance.player
	var saved_pose := actor.global_transform
	var build := shell.get_node("BuildModeController")
	_check("build previews are not created at boot", build._thumb_root==null)
	build._toggle_build_mode()
	build._toggle_palette()
	var palette_deadline := Time.get_ticks_msec()+12000
	while build._next_thumbnail==0 and Time.get_ticks_msec()<palette_deadline:
		await tree.process_frame
	_check("opening the same build palette starts real artwork", build._next_thumbnail>0 and build._thumb_textures[0]!=null)
	build._toggle_palette()
	build._toggle_build_mode()
	await _size_native_qa(Vector2i(1024,768))
	controller._open_pause()
	var vr := _find_button(controller._pause_menu,"The Younger Scrolls")
	if not is_instance_valid(vr) or not await _observe("enter_vr",vr.pressed.emit,FestQuestMapLayer.YOUNGER_SCROLLS_ENTRY):
		tree.quit(1)
		return
	controller._open_pause()
	var back := _find_button(controller._pause_menu,"Return to Overworld")
	if not is_instance_valid(back) or not await _observe("vr_to_rochester",back.pressed.emit,&"fq_rochester"):
		tree.quit(1)
		return
	_check("return preserves actor and restores Rochester anchor",
		MapContext.instance.player==actor and actor.global_position.distance_to(saved_pose.origin)<3.0)
	_check_origin_and_colliders()
	await _size_native_qa(Vector2i(1920,1080))
	await _check_fast_travel()
	if _native_layout_qa():
		_check("native window exercised landscape floor, 4:3, and widescreen",
			_layouts.has(Vector2i(1024,600)) and _layouts.has(Vector2i(1024,768)) and _layouts.has(Vector2i(1920,1080)))

	# The special path that avoids an unused Festival copy must not change
	# invalid boot requests and a real selected Festival autosave.
	await _open_title()
	OverworldBootParams.initial_map_id = &"loading_fixture_unknown"
	if not await _observe("invalid_boot",func()->void: LoadingScreen.boot_overworld(tree,"res://ff27/scenes/overworld.tscn"),&"festival"):
		tree.quit(1)
		return
	_check("invalid target leaves Festival playable", MapContext.instance.player.is_input_enabled())
	_check("Festival save actually written",FF27SaveManager.save_game(FF27SaveManager.OVERWORLD_AUTO_SAVE_SLOT))
	await _open_title()
	var continue_btn := _find_button(tree.current_scene,"Continue")
	if not is_instance_valid(continue_btn) or not await _observe("continue_festival",continue_btn.pressed.emit,&"festival"):
		tree.quit(1)
		return
	_check("Festival Continue restores the live Festival", MapContext.instance.player.is_input_enabled())
	_check("Continue identifies reading and save-state restoration in order", _ordered_activities([
		"Reading your saved game", "Restoring your character and world", "Preparing the restored world"]))
	tree.quit(0 if _failures==0 else 1)


func _check_visual_batch_replacement() -> void:
	var parent := Node3D.new()
	add_child(parent)
	var replaced := MeshInstance3D.new()
	var retained := MeshInstance3D.new()
	parent.add_child(replaced)
	parent.add_child(retained)
	var warmer := LoadingScreen.BootVisuals.new()
	var batches := warmer.collect(parent)
	_check("visual warmup stages both initial meshes",not replaced.visible and not retained.visible)
	await get_tree().process_frame
	replaced.free()
	await warmer.present(batches,get_tree(),parent)
	_check("replacing a queued visual does not strand other meshes hidden",retained.visible)
	parent.queue_free()


## Verify that staggering behind the veil did not merely push the expensive
## first view into the opening playable frames.
func _observe_first_play(seconds: float) -> void:
	var start:=Time.get_ticks_usec()
	var until:=start+roundi(seconds*1000000.0)
	var last:=start
	var gaps: Array[float]=[]
	var first:=_pipeline_counts()
	while last<until:
		await get_tree().process_frame
		var now:=Time.get_ticks_usec()
		gaps.append((now-last)*.001)
		last=now
	gaps.sort()
	var max_ms:=gaps[-1]
	var cap:=float(OS.get_environment("FQ_LOADING_POST_MAX_GAP_MS"))
	print("FQ_LOADING first_play frames=%d p95_ms=%.1f max_ms=%.1f demand_draw=%d" % [
		gaps.size(),gaps[floori((gaps.size()-1)*.95)],max_ms,_pipeline_counts()[3]-first[3]])
	if cap>0.0:
		_check("first playable view stays below the same post-reveal stall budget",max_ms<cap)


func _open_title() -> void:
	get_tree().change_scene_to_file("res://ff27/scenes/main_menu.tscn")
	await get_tree().scene_changed


func _observe(label: String, launch: Callable, target: StringName) -> bool:
	_reset_progress_checks()
	_gaps.clear()
	_stalls.clear()
	_stage_us.clear()
	_last_stage = "requested"
	_first_visible_us = 0
	_first_ready_us = 0
	_active_frames = 0
	_moving_frames = 0
	_draws = 0
	_last_angle = NAN
	_revealed_early = false
	_input_leaked = false
	var elected: LoadingScreen
	_start_us = Time.get_ticks_usec()
	_last_frame_us = _start_us
	launch.call()
	var tree := get_tree()
	var trace := OS.get_environment("FQ_LOADING_TRACE")=="1"
	var previous_pipelines := _pipeline_counts() if trace else PackedInt64Array()
	while Time.get_ticks_usec()-_start_us < 120000000:
		var now := Time.get_ticks_usec()
		var veil := LoadingScreen.instance
		var context := MapContext.instance
		var map: OverworldMap = context.active_map if context else null
		var shell := tree.current_scene
		var controller := shell.get_node_or_null("OverworldController") if is_instance_valid(shell) else null
		var ready := is_instance_valid(map) and map.map_id == target and map.is_content_ready()
		var stage := str(map.map_id) if is_instance_valid(map) else ("shell" if controller != null else "before_shell")
		if stage=="fq_rochester":
			stage += "/"+str(map.get("_initial_phase"))
		elif stage in ["shell","before_shell"] and is_instance_valid(veil):
			stage += "/"+veil._boot_stage
		var active := is_instance_valid(veil) and veil.is_active()
		if active:
			if _first_visible_us==0:
				_first_visible_us = now
				elected = veil
			elif elected!=veil:
				_check(label+": same active veil instance across the swap",false)
			_active_frames += 1
			_sample_progress(veil, map)
			var angle: float = veil._spinner._angle
			if not is_nan(_last_angle) and not is_equal_approx(_last_angle,angle):
				_moving_frames += 1
			_last_angle = angle
			if controller!=null and context!=null and context.player!=null and context.player.is_input_enabled():
				_input_leaked = true
			if not ready and stage.begins_with("fq_rochester/") and target==&"fq_rochester" and veil._alpha<0.99:
				_revealed_early = true
		var gap := (now-_last_frame_us)*0.001
		_gaps.append(gap)
		_stage_us[_last_stage] = int(_stage_us.get(_last_stage,0))+(now-_last_frame_us)
		if gap>35.0:
			_stalls.append("%.1fms %s → %s" % [gap,_last_stage,stage])
		if trace:
			var next_pipelines := _pipeline_counts()
			if gap>500.0:
				var delta := PackedInt64Array()
				for i in next_pipelines.size():
					delta.append(next_pipelines[i]-previous_pipelines[i])
				print("FQ_LOADING frame_gap_ms=%.1f %s → %s (pipeline delta canvas/mesh/surface/draw/specialization: %s)" %
					[gap,_last_stage,stage,delta])
			previous_pipelines = next_pipelines
		_last_frame_us = now
		_last_stage = stage
		if ready and _first_ready_us==0:
			_first_ready_us = now
		if ready and not active and controller!=null and not controller.is_map_booting() and not controller._vr_transitioning:
			var max_ms := _percentile(1.0)
			print("FQ_LOADING %s first_visible_ms=%.1f map_ready_ms=%.1f reveal_ms=%.1f active_frames=%d moving_frames=%d rendered_frames=%d p95_ms=%.1f max_ms=%.1f" % [
				label,(_first_visible_us-_start_us)*0.001,(_first_ready_us-_start_us)*0.001,(now-_start_us)*0.001,
				_active_frames,_moving_frames,_draws,_percentile(0.95),max_ms])
			print("FQ_LOADING ",label," stalls ",str(_stalls.slice(0,30)))
			if OS.get_environment("FQ_LOADING_TRACE")=="1":
				var stages: Array[String]=[]
				for key: String in _stage_us:
					stages.append("%s=%.1f"%[key,float(_stage_us[key])*0.001])
				print("FQ_LOADING ",label," stage_wall_ms ",", ".join(stages))
			_check(label+": spinner updated while scene was loading",_active_frames>=6 and _moving_frames>=_active_frames*0.80)
			if label=="title_to_rochester" or label=="vr_to_rochester":
				_check(label+": no input leak or reveal before colliders",not _input_leaked and not _revealed_early)
				# Correctness is renderer/hardware-independent. Set this explicit
				# timing budget on controlled performance rigs; don't hide a miss.
				var budget := float(OS.get_environment("FQ_LOADING_MAX_GAP_MS"))
				if budget>0.0:
					_check(label+": respects configured max frame-gap budget",max_ms<budget)
			_check(label+": an unmeasurable phase never inherits a count", not _bad_progress)
			if label=="title_to_rochester":
				_check("complete shell dependencies are counted", _resource_count >= 2)
				# Workers may perform several internal sub-phases between two
				# rendered frames. The initial worker phase and the explicit
				# presentation milestones still must appear in order.
				var ordered := _ordered_activities(["Loading game assets", "Opening the game world",
					"Reading Rochester survey and street data", "Building the downtown spawn area",
					"Preparing the sedan", "Preparing the motorcycle", "Preparing the map and HUD",
					"Preparing the first view"])
				if not ordered or _spawn_count != 9:
					print("FQ_LOADING observed_activities=",_activities," tiles=",_spawn_count)
				_check("boot names worker, actual tile, vehicle and map readiness in order",ordered and _spawn_count == 9)
				_check("opaque veil exists before shell attach",_first_visible_us>0 and (_first_visible_us-_start_us)<125000)
				if DisplayServer.get_name()!="headless":
					_check("real renderer presented a live loading screen",_draws>20)
			_start_us = 0
			return true
		await tree.process_frame
	_check(label+": actual scene finished booting",false)
	return false


func _reset_progress_checks() -> void:
	_activities.clear()
	_spawn_count = -1
	_resource_count = -1
	_travel_count = -1
	_bad_progress = false


func _ordered_activities(required: Array) -> bool:
	var next := 0
	for activity in _activities:
		if next < required.size() and activity == required[next]:
			next += 1
	return next == required.size()


func _sample_progress(veil: LoadingScreen, map: OverworldMap) -> void:
	var phase := veil._activity.text
	if _activities.is_empty() or _activities.back() != phase:
		_activities.append(phase)
	var progress := veil._progress
	var measured := progress.modulate.a > 0.99
	var value := roundi(progress.value)
	var total := roundi(progress.max_value)
	var counter := veil._count.text
	if phase == "Loading game assets":
		_bad_progress = _bad_progress or not measured or total < 2 or total > 3 or value < _resource_count or value > total 			or counter != "%d / %d assets ready" % [value,total]
		_resource_count = value
	elif phase == "Building the downtown spawn area":
		var ready_tiles: Dictionary = map.get("_loaded")
		_bad_progress = _bad_progress or not measured or total != 9 or value < _spawn_count or value > 9 			or value != ready_tiles.size() or counter != "%d / 9 tiles ready" % value
		_spawn_count = value
	elif phase == "Loading the destination area":
		_bad_progress = _bad_progress or not measured or total != 9 or value < _travel_count or value > 9 			or counter != "%d / 9 tiles ready" % value
		_travel_count = value
	else:
		_bad_progress = _bad_progress or measured or not counter.is_empty()

	var window := get_window().size
	# Wait for the real container tree to settle after a resize.
	if not _layouts.has(window) and measured and value >= 3 and veil._column.size.x > 130.0:
		_layouts[window] = true
		var bounds := get_viewport().get_visible_rect()
		var previous := Rect2()
		var fit := bounds.encloses(veil._column.get_global_rect()) and veil._column.size.x <= 420.0
		var rects: Array[Rect2] = []
		for node: Control in veil._column.get_children():
			var rect := node.get_global_rect()
			rects.append(rect)
			fit = fit and rect.has_area() and bounds.encloses(rect) and not rect.intersects(previous)
			previous = rect
		fit = fit and veil._activity.get_line_count() <= 2
		_check("loading layout is bounded with separate spinner, heading, phase, bar, and count",fit)
		print("FQ_LOADING layout window=",window," canvas=",bounds.size," stack=",veil._column.size)
		if not fit:
			print("FQ_LOADING component rects: ", rects)


func _native_layout_qa() -> bool:
	return DisplayServer.get_name() != "headless" and OS.get_environment("FQ_LOADING_LAYOUT_QA") == "1"


func _size_native_qa(size: Vector2i) -> void:
	if not _native_layout_qa():
		return
	get_window().size = size
	for i in range(12):
		await get_tree().process_frame


func _check_fast_travel() -> void:
	var tree := get_tree()
	var map: OverworldMap = MapContext.instance.active_map
	var actor := MapContext.instance.player
	var build := tree.current_scene.get_node("BuildModeController")
	build._toggle_build_mode()
	var nav: Node = map.get("_navigation")
	nav.open_map()
	var landing := Navigation.LIGHT_PILOT
	var original := actor.global_position
	_check("fast-travel check starts with a cold destination tile", not map.ready_for_motion(Vector3(landing.x,0,landing.y)))
	_reset_progress_checks()
	_start_us = Time.get_ticks_usec()
	var result: Array[String] = []
	var run := func() -> void:
		result.append(await map.fast_travel_dev_on_foot(landing,true))
	run.call()
	var input_leaked := false
	var moved_before_safe := false
	while result.is_empty() and Time.get_ticks_usec() - _start_us < 45000000:
		var veil := LoadingScreen.instance
		if is_instance_valid(veil) and veil.is_active():
			_sample_progress(veil,map)
			input_leaked = input_leaked or actor.is_input_enabled() or actor.is_physics_processing()
			if veil._activity.text != "Preparing the first view":
				moved_before_safe = moved_before_safe or original.distance_to(actor.global_position) > 0.1
		await tree.process_frame
	_start_us = 0
	_check("fast travel names the destination load and safe landing, with actual counts",
		not _bad_progress and _travel_count == 9 and _ordered_activities(["Preparing the fast-travel destination",
			"Loading the destination area", "Checking for a safe landing", "Preparing the first view"]))
	_check("fast travel freezes motion and input until safe reveal and restores controls on the upper deck",
		not input_leaked and not moved_before_safe and not result.is_empty() and result[0].is_empty() 		and Vector2(actor.global_position.x,actor.global_position.z).distance_to(landing) < 3.0 		and actor.is_input_enabled() and actor.is_physics_processing() and not tree.paused)
	nav.open_map()
	await tree.process_frame
	_check("the map can reopen and pause normally immediately after travel", nav.is_map_open() and tree.paused)
	nav.close_map()
	build._toggle_build_mode()


func _check_origin_and_colliders() -> void:
	var map: Node3D = MapContext.instance.active_map
	var actor := MapContext.instance.player
	_check("revealed game has the real 3×3 warm neighborhood and both rides",
		map.is_content_ready() and map._loaded.size()>=9 and map.has_node("Sedan") and map.has_node("Motorcycle"))
	var from := actor.global_position+Vector3.UP
	var hit := actor.get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(from,from-Vector3.UP*8.0,1,[actor.get_rid()]))
	_check("revealed player is above actual ground and controls were restored",not hit.is_empty() and actor.is_input_enabled())
	if RenderingServer.get_current_rendering_method()=="forward_plus" and VideoSettings.rochester_rendering()==2:
		var clock:=get_tree().get_first_node_in_group("day_night") as DayNightCycle
		var env:=clock.world_env.environment if clock!=null and clock.world_env!=null else null
		if is_instance_valid(env):
			print("FQ_LOADING High render profile msaa=%d ssao=%s ssil=%s tonemap=%d"%
				[get_viewport().msaa_3d,env.ssao_enabled,env.ssil_enabled,env.tonemap_mode])
		_check("Forward+ High retained configured AA, SSAO, SSIL and AgX",
			is_instance_valid(env) and env.ssao_enabled and env.ssil_enabled
			and env.tonemap_mode==Environment.TONE_MAPPER_AGX and get_viewport().msaa_3d>=Viewport.MSAA_2X)


func _percentile(p: float) -> float:
	var sorted := _gaps.duplicate()
	sorted.sort()
	return sorted[clampi(ceili(sorted.size()*p)-1,0,sorted.size()-1)]


func _find_button(root: Node,label: String) -> Button:
	for node: Node in root.find_children("*","Button",true,false):
		var button := node as Button
		if button.text==label and button.visible and not button.disabled:
			return button
	return null


func _press(root: Node,label: String) -> bool:
	var button := _find_button(root,label)
	if not is_instance_valid(button):
		return false
	button.pressed.emit()
	return true


func _check(label: String,result: bool) -> void:
	print("FQ_LOADING ", "PASS " if result else "FAIL ",label)
	if not result:
		_failures += 1
