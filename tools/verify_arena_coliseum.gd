extends Node
var failures := 0
var captures := 0
var _verification_view: IAMatchController
func check(ok: bool, label: String) -> void:
	print(("PASS " if ok else "FAIL ")+label)
	if not ok: failures += 1
func frames(n := 5) -> void:
	for i: int in n:
		await get_tree().process_frame
		await _restore_fixture_after_external_focus()
func physics(n := 1) -> void:
	for i: int in n:
		await get_tree().physics_frame
		await _restore_fixture_after_external_focus()
## This long physics fixture owns manual motor ticks. External desktop focus loss must not
## remove its bodies midway through those ticks. Product focus/pause behavior is tested elsewhere.
func _restore_fixture_after_external_focus() -> void:
	if not is_instance_valid(_verification_view) or _verification_view._world==null or _verification_view._ended: return
	var world := _verification_view._world
	if world.process_mode!=Node.PROCESS_MODE_DISABLED: return
	var was_processing := world.is_physics_processing()
	await get_tree().process_frame
	await get_tree().process_frame
	if _verification_view._pause_overlay==null: _verification_view._show_pause_menu()
	_verification_view._resume_from_pause()
	_verification_view._player_input.set_active(false)
	world.set_physics_process(was_processing)
	await get_tree().physics_frame
	print("FIXTURE resumed after external desktop focus loss")
func _ready() -> void:
	var isolated := OS.get_environment("TCG_CONTRACT_USER_ROOT")
	if isolated.is_empty() or not OS.get_user_data_dir().begins_with(isolated+"/"):
		get_tree().quit(2); return
	_run.call_deferred()
func _run() -> void:
	ProfileMgr.create_profile("Coliseum verification","res://shared/data/decks/s25_starter_decks/imperial_legion.tres")
	var icons: Array = CardDatabase.query([Constants.Season.S25],[],&"").filter(func(c: CardDefinition) -> bool: return c.card_class==Constants.CardClass.ICON and c.attack_ability!=null)
	CardCollectionMgr.add_card(icons[0].id,"verification")
	IconArenaSaveManager.set_deck([icons[0].id])
	var view: IAMatchController = load("res://icon_arena/scenes/ia_match.tscn").instantiate()
	_verification_view=view
	add_child(view)
	view.setup({"operative_id":icons[0].id})
	await frames(15)
	if view._pause_overlay!=null: view._resume_from_pause()
	var world := view._world
	world.set_physics_process(false)
	view._player_input.set_active(false)
	var arena := world._coliseum
	var pawn := world.player_pawn
	var editor := IAMapEditor.new()
	var edited_spawns := editor._text_to_vectors(editor._vectors_to_text(world.map.spawns))
	var spawn_roundtrip := edited_spawns.size()==8
	for i: int in edited_spawns.size(): spawn_roundtrip = spawn_roundtrip and edited_spawns[i].distance_to(world.map.spawns[i])<0.02
	check(spawn_roundtrip,"Existing editor round-trips all eight gate spawn positions")
	var edited_cover := editor._text_to_obstacles(editor._obstacles_to_text(world.map.obstacles))
	check(edited_cover==world.map.obstacles,"Existing editor round-trips cover and flank platforms")
	editor.free()
	var resource_path := "user://coliseum_map_roundtrip.tres"
	var saved := ResourceSaver.save(world.map,resource_path)
	var restored := ResourceLoader.load(resource_path,"IAMapDef",ResourceLoader.CACHE_MODE_IGNORE) as IAMapDef
	check(saved==OK and restored!=null and restored.spawns==world.map.spawns and restored.obstacles==world.map.obstacles,"Native map resources retain existing editor serialization")
	check(arena!=null and arena.gates.size()==8 and world.map.spawns.size()==8,"Octagonal production map has eight gate-backed spawn sites")
	check(world.dummies.size()==2,"Eight spawn sites retain two active AI for bounded mobile cost")
	check(arena.wall_bodies.size()==8 and arena.wall_top>=22,"Eight outer facets contain the raised seating")
	var meshes := arena.get_children().filter(func(n: Node) -> bool: return n is MeshInstance3D)
	check(meshes.size()<=9,"Coliseum architecture batches into at most nine opaque/emissive meshes")
	var triangles := 0
	for instance: MeshInstance3D in meshes: triangles += instance.mesh.get_faces().size()/3
	check(triangles<=10000,"Static coliseum geometry stays below ten thousand triangles")
	print("COLISEUM GEOMETRY triangles=",triangles," batches=",meshes.size())
	check(arena.find_children("*","Light3D",true,false).is_empty(),"Seating depth lights allocate no dynamic lights")
	for i: int in world.dummies.size(): world.dummies[i].position=Vector3(-20+i*4,0,0)
	for side: int in 8:
		var normal: Vector3 = arena.normal_for(side)
		var spawn: Vector3 = world.map.spawns[side]
		check(spawn.distance_to(normal*26)<0.001,"Spawn is centred on octagon side %d"%side)
		check(world._spawn_clear(spawn,pawn),"Gate spawn capsule has floor/headroom clearance %d"%side)
		var ray := PhysicsRayQueryParameters3D.create(spawn+Vector3.UP*2.8,spawn+normal*10+Vector3.UP*2.8)
		ray.exclude=[pawn.get_rid()]
		var hit := world.get_world_3d().direct_space_state.intersect_ray(ray)
		check(not hit.is_empty() and hit.collider.get_meta(&"coliseum_kind","")=="Gate","Closed gate collider backs spawn %d"%side)
		var route: PackedVector2Array = world._navigation.route(spawn,world.map.spawns[(side+4)%8])
		var end: Vector2i = world._navigation.nearest_open(world.map.spawns[(side+4)%8])
		check(route.size()>2 and route[route.size()-1].is_equal_approx(Vector2(end)*world._navigation.CELL),"Ground navigation connects opposite gates %d"%side)
	var corner_ray := PhysicsRayQueryParameters3D.create(Vector3(29,1,29),Vector3(29,-2,29))
	check(world.get_world_3d().direct_space_state.intersect_ray(corner_ray).is_empty(),"Octagonal floor removes square corner extensions")
	world.dummies[0].position=world.map.spawns[0]+Vector3(1,0,0)
	world.dummies[1].position=world.map.spawns[1]
	var safe: Vector3 = world._safe_respawn(pawn)
	check(world.map.spawns.has(safe) and safe.distance_to(world.dummies[0].position)>25 and world._spawn_clear(safe,pawn),"Respawn selects a clear gate away from occupied/camped sites")
	world._on_pawn_killed(world.dummies[0],pawn)
	world._respawns[pawn]=0.05
	world.set_physics_process(true)
	await physics(12)
	world.set_physics_process(false)
	check(pawn.is_alive() and world.map.spawns.has(pawn.spawn_point),"Actual timed death/respawn uses the gate pool")
	check(is_equal_approx(view._rig.get_yaw(),pawn.rotation.y),"Player respawn resets camera inward without crossing arena geometry")
	for d: IAPawn in world.dummies: d.position=Vector3(-24,0,-3)
	pawn.position=Vector3(11.5,0,0); pawn.velocity=Vector3.ZERO
	for i: int in 110:
		pawn.step_locomotion(Vector3.LEFT,false,false,false,1.0/60)
		await physics()
	check(pawn.position.y>2.35 and absf(pawn.position.x)<4,"Central platform is reached by walking the ramp without jumping")
	var bot := world.dummies[0]
	bot.position=Vector3(0,0,20); bot.velocity=Vector3.ZERO
	var goal := Vector3(0,0,10)
	for i: int in 260:
		bot.step_locomotion(world._navigation.direction_for(bot,goal,1.0/60),false,false,false,1.0/60)
		await physics()
	check(Vector2(bot.position.x,bot.position.z).distance_to(Vector2(goal.x,goal.z))<1.5,"Real motor follows clearance route around the central wall")
	for index: int in 16:
		var angle := index*TAU/16.0
		var direction := Vector3(sin(angle),0,cos(angle))
		var radial: float = (arena.outer_apothem-0.8)/(1.0 if index%2==0 else cos(PI/8))
		pawn.position=direction*radial+Vector3.UP*arena.BOX_ROOF
		pawn.velocity=Vector3.ZERO
		for i: int in 60:
			pawn.step_locomotion(direction,true,false,i==0,1.0/60)
			await physics()
		check(arena.inside(pawn.position,arena.outer_apothem+0.05),"Elevated sprint/jump contained at outer side/corner %d"%index)
	if DisplayServer.get_name()!="headless":
		get_window().size=Vector2i(1920,1080)
		view._touch.visible=false
		pawn.position=world.map.spawns[0]; pawn.velocity=Vector3.ZERO; world._face_spawn_inward(pawn); pawn.idle_tick(1.0/60)
		world.time_of_day=0.5; world._update_lighting()
		view._rig.reset_to(pawn.position,0)
		await frames(20)
		var gameplay_camera := view._rig.get_camera()
		for fraction: float in [0.1,0.5,0.9]:
			var screen := Vector2(view._vp.size)*Vector2(fraction,0.5)
			var query := PhysicsRayQueryParameters3D.create(gameplay_camera.project_ray_origin(screen),gameplay_camera.project_ray_origin(screen)+gameplay_camera.project_ray_normal(screen)*20)
			query.exclude=[pawn.get_rid()]
			var hit := world.get_world_3d().direct_space_state.intersect_ray(query)
			check(hit.is_empty() or hit.collider.get_meta(&"coliseum_kind","")!="Gate","Spawn camera stays in front of the projecting gate frame")
		await capture("spawn_gameplay")
		var camera := Camera3D.new()
		world.add_child(camera)
		camera.current=true
		camera.fov=68
		camera.position=Vector3(0,38,62);camera.look_at(Vector3(0,5,0))
		await frames(20);await capture("overview_day")
		camera.position=Vector3(47,35,47);camera.look_at(Vector3(0,5,0))
		await frames(20);await capture("octagon_oblique")
		camera.position=Vector3(0,12,-17);camera.look_at(Vector3(0,7,-35))
		await frames(20);await capture("box_seating")
		camera.position=Vector3(22,9,12);camera.look_at(Vector3(31,4,0))
		await frames(20);await capture("tiers_and_gates")
		for time: float in [0.75,0.0]:
			world.time_of_day=time;world._update_lighting()
			camera.position=Vector3(0,38,62);camera.look_at(Vector3(0,5,0))
			await frames(20);await capture("overview_"+str(time))
		camera.current=false;view._rig.get_camera().current=true
		view._rig.reset_to(pawn.position,0)
		MiniGameSettings.set_video(&"arena",&"glow",false)
		MiniGameSettings.set_video(&"arena",&"shadow_quality",0)
		MiniGameSettings.set_video(&"arena",&"object_shadows",false)
		MiniGameSettings.set_video(&"arena",&"particle_quality",0)
		world._update_lighting()
		await frames(30);await capture("low_settings_night")
		pawn.max_hp=10000; pawn.current_hp=10000
		world.set_physics_process(true)
		await frames(60)
		var timings: Array[float]=[]
		var previous := Time.get_ticks_usec()
		for i: int in 120:
			await get_tree().process_frame
			var now := Time.get_ticks_usec();timings.append((now-previous)/1000.0);previous=now
		timings.sort()
		print("COLISEUM PERF active_ai=2 median_ms=",timings[60]," p95_ms=",timings[114]," draws=",Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)," objects=",Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME)," texture_bytes=",Performance.get_monitor(Performance.RENDER_TEXTURE_MEM_USED))
	view.queue_free();await frames()
	print("ARENA COLISEUM: PASS (%d failures; %d captures)"%[failures,captures] if failures==0 else "ARENA COLISEUM: FAIL (%d failures)"%failures)
	AudioMgr.request_quit(0 if failures==0 else 1)
func capture(label: String) -> void:
	await RenderingServer.frame_post_draw
	var folder := OS.get_environment("TCG_CONFORMANCE_CAPTURE_DIR")
	if folder!="":
		get_viewport().get_texture().get_image().save_png(folder.path_join("coliseum_"+label+".png"));captures+=1
