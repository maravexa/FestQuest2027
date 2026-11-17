extends Node
var failures := 0
var view: IAMatchController
func check(ok: bool, label: String) -> void:
	print(("PASS " if ok else "FAIL ")+label)
	if not ok: failures += 1
func frames(n := 4) -> void:
	for i: int in n:
		await get_tree().process_frame
		if view != null and view._pause_overlay != null:
			view._resume_from_pause();view._player_input.set_active(false);view._world.set_physics_process(false)
func physics(n := 2) -> void:
	for i: int in n: await get_tree().physics_frame
func capture(label: String) -> void:
	if DisplayServer.get_name()=="headless": return
	await RenderingServer.frame_post_draw
	var folder := OS.get_environment("TCG_CONFORMANCE_CAPTURE_DIR")
	if folder!="": get_viewport().get_texture().get_image().save_png(folder.path_join(label+".png"))
func _ready() -> void:
	var isolated := OS.get_environment("TCG_CONTRACT_USER_ROOT")
	if isolated.is_empty() or not OS.get_user_data_dir().begins_with(isolated+"/"): get_tree().quit(2);return
	_run.call_deferred()
func _run() -> void:
	ProfileMgr.create_profile("Mara Longname Verification","res://shared/data/decks/s25_starter_decks/imperial_legion.tres")
	var card: CardDefinition=CardDatabase.query([Constants.Season.S25],[],&"").filter(func(c: CardDefinition) -> bool: return c.card_class==Constants.CardClass.ICON and c.model_character_id==&"" and c.model_scene!=null and c.attack_ability!=null)[0]
	CardCollectionMgr.add_card(card.id,"verification");ProfileMgr.set_profile_picture(card.id)
	IconArenaSaveManager.set_deck([card.id]);IconBrawlSaveManager.set_deck([card.id])
	view=load("res://icon_arena/scenes/ia_match.tscn").instantiate();add_child(view);view.setup({"operative_id":card.id})
	await frames(15);view._player_input.set_active(false)
	var world:=view._world;world.set_physics_process(false)
	for p: IAPawn in world.all_pawns(): p.set_physics_process(false)
	await melee(world,world.player_pawn,world.dummies[0],card)
	await sky_and_aim(world)
	await hud(card)
	if DisplayServer.get_name()!="headless": await treatment(world)
	view.queue_free();view=null;await frames()
	print("ARENA SKY COMBAT: PASS (%d failures)"%failures if failures==0 else "ARENA SKY COMBAT: FAIL (%d failures)"%failures)
	AudioMgr.request_quit(0 if failures==0 else 1)
func fresh(p: IAPawn) -> void: p.cancel_attack();p._fire_cd=0
func melee(w: IAWorld,p: IAPawn,t: IAPawn,card: CardDefinition) -> void:
	var source: CardDefinition=card.duplicate(true);source.attack_ability.attack_type=Constants.AttackType.MELEE
	var weapon:=IAWeapon.from_card_ability(source,false);p.equip_attack_weapon(weapon)
	p.position=Vector3(0,0,20);t.position=Vector3(0,0,18.5);w.dummies[1].position=Vector3(20,0,20)
	t.current_hp=10000;t.current_shield=0;p.set_aim_dir(Vector3.FORWARD);await physics()
	var hp:=t.current_hp;var ammo:=p.active_ammo();var duration:=1.0/weapon.fire_rate
	var counts:={"start":0,"contact":0}
	p.shot_started.connect(func(_weapon: IAWeapon) -> void: counts.start+=1)
	p.fired.connect(func(_origin: Vector3,_dir: Vector3,_weapon: IAWeapon) -> void: counts.contact+=1)
	fresh(p);check(p.fire(),"Production melee begins")
	check(p.active_ammo()==ammo-1 and t.current_hp==hp and counts.start==1 and counts.contact==0,"One ammo/start event and no immediate damage")
	check(p._animator._action_state==HumanoidClipMap.SWORD_A and p._animator.is_action_playing(),"Real sword clip owns the rig")
	var clip:=p._animator.get_player().get_animation(p._animator.clip_for(HumanoidClipMap.SWORD_A))
	check(is_equal_approx(clip.length/p._animator.get_player().speed_scale,duration),"Sword playback matches unchanged card cadence")
	var skeleton:=p._animator.get_skeleton();var hand:=skeleton.find_bone("hand_r");var animation_player:=p._animator.get_player()
	animation_player.seek(clip.length*0.14,true);animation_player.pause();await get_tree().process_frame
	var startup_hand:=skeleton.get_bone_global_pose(hand).origin
	animation_player.play(p._animator.clip_for(HumanoidClipMap.SWORD_A),0.0);animation_player.seek(clip.length*0.52,true);animation_player.pause();await get_tree().process_frame
	var contact_hand:=skeleton.get_bone_global_pose(hand).origin
	check(startup_hand.distance_to(contact_hand)>0.1,"Actual imported sword tracks move the hand through contact")
	animation_player.play(p._animator.clip_for(HumanoidClipMap.SWORD_A),0.0);animation_player.seek(0.0,true)
	check(not p._held_visual.find_children("WeaponAssembly","Node3D",true,false).is_empty(),"Held weapon uses overworld Iron Cutlass assembly")
	p._physics_process(duration*0.2);check(t.current_hp==hp,"Startup does no damage")
	p._physics_process(duration*0.34);check(t.current_hp==hp-weapon.damage and counts.contact==1,"Full active interval crossed in one step hits once")
	p._physics_process(duration*0.1);check(t.current_hp==hp-weapon.damage and not p.can_fire(),"Recovery and per-victim deduplication prevent repeats")
	p._physics_process(duration*0.4);check(p.can_fire(),"Ready again at original cadence")
	fresh(p);p.fire();hp=t.current_hp;w.process_mode=Node.PROCESS_MODE_DISABLED;await physics(4)
	check(p._attack_elapsed==0 and t.current_hp==hp,"Pause freezes pending contact")
	w.process_mode=Node.PROCESS_MODE_INHERIT;p.swap_weapon();p._physics_process(duration);check(t.current_hp==hp,"Swap cancels contact")
	p.swap_weapon();fresh(p);p.fire();p.take_damage(p.max_hp+p.max_shield+1);p._physics_process(duration);check(t.current_hp==hp,"Death cancels contact")
	p.respawn();p.position=Vector3(0,0,20);p.set_aim_dir(Vector3.FORWARD);await physics();p.idle_tick(1.0/60)
	fresh(p);p.fire();check(p.try_roll(Vector3.RIGHT),"Grounded roll takes attack ownership")
	p._physics_process(duration);check(t.current_hp==hp and not p.can_fire(),"Rolling cancels damage and gates fire")
	for i: int in 45: p.idle_tick(1.0/60)
	p.position=Vector3(0,0,20);await physics()
	var wall:=StaticBody3D.new();var col:=CollisionShape3D.new();var box:=BoxShape3D.new();box.size=Vector3(3,3,0.15);col.shape=box;wall.add_child(col);w.add_child(wall);wall.position=Vector3(0,1.5,19.25);await physics()
	fresh(p);p.fire();p._physics_process(duration);check(t.current_hp==hp,"Opaque cover blocks blade volume")
	wall.queue_free();await physics(3);t.position=Vector3(0,0,20-weapon.range-1.0);await physics()
	fresh(p);p.fire();p._physics_process(duration);check(t.current_hp==hp,"Sweep preserves maximum range")
	t.position=Vector3(0,0,19.75);await physics();fresh(p);p.fire();p._physics_process(duration*0.6)
	check(t.current_hp==hp-weapon.damage,"Initial overlap is included once across samples")
	fresh(p)
	p.position=Vector3(0,0,20);t.position=Vector3(-0.2,0,18.5)
	var other:=w.dummies[1];other.position=Vector3(0.2,0,18.5);other.current_hp=10000;other.current_shield=0
	await physics();var combined:=t.current_hp+other.current_hp
	p.fire();p._physics_process(duration*0.6)
	check(combined-t.current_hp-other.current_hp==weapon.damage,"Melee retains one victim damage ceiling")
	fresh(p)
	var fallback:=IAPawn.new();w.add_child(fallback);fallback.setup(null);fallback.equip_from_card(null);fallback.set_physics_process(false);fallback.position=Vector3(15,0,15)
	check(fallback._animator==null and fallback.fire(),"Primitive fallback still uses timed melee");fallback._physics_process(1);fallback.queue_free()
	check(is_equal_approx(p.move_speed,IAPawn.MOVE_SPEED_BASE+maxi(card.speed,1)*IAPawn.MOVE_SPEED_PER_SPEED) and p._motor.sprint_multiplier==5.0,"Movement/card balance is unchanged")
	print("COMBAT cadence_s=",duration," startup_s=",duration*IAPawn.MELEE_START," active_end_s=",duration*IAPawn.MELEE_END," damage=",weapon.damage," range=",weapon.range)
func sky_and_aim(w: IAWorld) -> void:
	var material: ShaderMaterial=w.lighting.world_env.environment.sky.sky_material
	for phase: float in [0.25,0.5,0.75,0.0]:
		w.time_of_day=phase;w._update_lighting();var sun: Vector3=material.get_shader_parameter(&"sun_direction")
		check(absf(sun.y)<0.001 if phase in [0.25,0.75] else (sun.y>0.999 if phase==0.5 else sun.y< -0.999),"Orbit aligns with phase "+str(phase))
		if phase==0: check(material.get_shader_parameter(&"star_intensity")>0.99 and material.get_shader_parameter(&"moon_brightness")>1,"Night shows moon and stars")
	var clock: float=material.get_shader_parameter(&"cloud_clock");await physics(3)
	check(is_equal_approx(material.get_shader_parameter(&"cloud_clock"),clock),"Cloud clock pauses with scene")
	check(material.get_shader_parameter(&"cloud_amount")>0,"Clouds are on by default")
	var input:=view._player_input;var rig:=view._rig;input.set_active(true);Input.mouse_mode=Input.MOUSE_MODE_CAPTURED
	var event:=InputEventMouseMotion.new();event.relative=Vector2(1000,1000);event.screen_relative=Vector2(10,20)
	var yaw:=rig._yaw;input._mouse_look(event);check(is_equal_approx(rig._yaw-yaw,-10*rig.LOOK_SENSITIVITY),"Mouse conversion uses unscaled screen motion")
	MiniGameSettings.set_video(&"arena",&"invert_look",true);var pitch:=rig._pitch;input._mouse_look(event);check(rig._pitch<pitch,"Vertical look inversion works")
	MiniGameSettings.set_video(&"arena",&"invert_look",false);input.set_active(false)
	var a:=IATPSCameraRig.new();var b:=IATPSCameraRig.new();add_child(a);add_child(b)
	for i: int in 30: a.follow(Vector3(10,0,0),1.0/30)
	for i: int in 144: b.follow(Vector3(10,0,0),1.0/144)
	check(a.position.distance_to(b.position)<0.001,"30/144 Hz camera convergence agrees");a.queue_free();b.queue_free()
func hud(card: CardDefinition) -> void:
	check(view._identity.name_label.text==ProfileMgr.get_username(),"Arena shows account name")
	var brawl: IBMatchController=load("res://icon_brawl/scenes/ib_match.tscn").instantiate();add_child(brawl);brawl.setup({"training":true});await frames(12)
	check(brawl._identities[0].name_label.text==ProfileMgr.get_username(),"Brawl shows same local account")
	var battle: Control=load("res://icons_tcg/scenes/card_battle.tscn").instantiate();add_child(battle);await frames(12)
	var board: GameBoardController=battle._game_board
	print("TCG REFERENCE board=",board.size," identity=",board._player_identity.size);await capture("tcg_reference");battle.queue_free();brawl.visible=false
	for extent: Vector2i in [Vector2i(1024,600),Vector2i(1024,768),Vector2i(1280,720),Vector2i(1920,1080),Vector2i(2560,1080),Vector2i(3840,2160)]:
		if DisplayServer.get_name()!="headless": get_window().size=extent
		for large: bool in [false,true]:
			UITextStandard._min_physical_px_cache=24.0 if large else 12.0;UIThemeMgr.theme_changed.emit(&"arena_play");UIThemeMgr.theme_changed.emit(&"brawl_play")
			view._identity.set_identity(CardDatabase.get_card_texture(card.id),"LocalizedPlayerNameWithoutSpaces And A Long Surname",card.art_focus);await frames(8)
			var a: TextureRect=view._identity.portrait;var b: TextureRect=brawl._identities[0].portrait
			check(a.size.is_equal_approx(b.size) and is_equal_approx(a.size.x,a.size.y),"Shared square size "+str(extent)+str(large))
			check(not view._identity.name_label.clip_text and (view._identity.name_label.get_line_count()>1 or view._identity.name_label.get_theme_font("font").get_string_size(view._identity.name_label.text,HORIZONTAL_ALIGNMENT_LEFT,-1,view._identity.name_label.get_theme_font_size("font_size")).x<=view._identity.name_label.size.x),"Long name wraps without trimming")
			check(view.get_global_rect().encloses(view._identity.get_global_rect()),"Identity stays within screen")
			for type: int in IAWeapon.ammo_types():
				var weapon:=view._world.player_pawn.active_weapon.make_instance();weapon.ammo_type=type;view._world.player_pawn.equip_attack_weapon(weapon);view._refresh_hud();await frames()
				check(view._weapon_icon.texture==Constants.get_attack_type_icon(type) and view._weapon_icon.get_global_rect().end.x<view._ammo_label.get_global_rect().position.x,"Type icon left of weapon")
			await capture("hud_%dx%d_%s"%[extent.x,extent.y,str(large)])
			view.visible=false;brawl.visible=true;await frames();await capture("brawl_%dx%d_%s"%[extent.x,extent.y,str(large)]);brawl.visible=false;view.visible=true
		view._touch.visible=true;view._layout_device_hud();await frames();await capture("touch_"+str(extent));view._touch.visible=false
	UITextStandard._min_physical_px_cache=-1;brawl.queue_free()
func treatment(w: IAWorld) -> void:
	get_window().size=Vector2i(1920,1080);view._touch.visible=false
	w.player_pawn.position=Vector3(0,0,19)
	w.time_of_day=0.35;w._update_lighting()
	for p: IAPawn in w.dummies: p.position=Vector3(5,0,12)
	var p:=w.player_pawn
	p.equip_attack_weapon(IAWeapon.from_card_ability(null,false));p.rotation.y=0;p.set_aim_dir(Vector3.FORWARD)
	view._rig.reset_to(p.position,0)
	fresh(p);p.fire()
	var animator:=p._animator;var player:=animator.get_player()
	var clip:=player.get_animation(animator.clip_for(HumanoidClipMap.SWORD_A))
	for fraction: float in [0.14,0.4,0.8]:
		player.play(animator.clip_for(HumanoidClipMap.SWORD_A),0.0);player.seek(clip.length*fraction,true);player.pause();await frames();await capture("cutlass_phase_"+str(fraction))
	check(p.active_weapon.ammo_type==Constants.AttackType.MELEE and not p._held_visual.find_children("WeaponAssembly","Node3D",true,false).is_empty(),"Rendered swing retains cutlass without collecting opening ranged orb")
	view._view_mode=IATPSCameraRig.ViewMode.FIRST_PERSON;view._apply_view_mode();fresh(p);p.fire();await frames(12);await capture("cutlass_firstperson")
	view._view_mode=IATPSCameraRig.ViewMode.THIRD_PERSON;view._apply_view_mode()
	fresh(p)
	var camera:=Camera3D.new();w.add_child(camera);camera.position=Vector3(0,3,25);camera.look_at(Vector3(0,10,0));camera.current=true
	MiniGameSettings.set_video(&"arena",&"particle_quality",0)
	RenderingServer.viewport_set_measure_render_time(view._vp.get_viewport_rid(),true)
	RenderingServer.viewport_set_measure_render_time(get_viewport().get_viewport_rid(),true)
	for element: int in Constants.ElementType.size():
		var weapon:=IAWeapon.from_card_ability(null,false);weapon.element=element;weapon.ammo_type=element%3
		var orb:=IAPickup.make_ability(IAPickup.Kind.ATTACK,weapon);orb.collision_mask=0;w.add_child(orb);orb.set_process(false);orb.position=Vector3((element%5-2)*1.4,0,17+(element/5)*1.5)
		var ammo:=IAPickup.make_ammo(weapon.ammo_type,10,element);ammo.collision_mask=0;w.add_child(ammo);ammo.set_process(false);ammo.position=orb.position+Vector3(0,0,0.6)
	var unknown:=ShaderMaterial.new();unknown.shader=Shader.new();unknown.shader.code="shader_type spatial; void fragment(){ALBEDO=vec3(0.2,0.7,0.4);}"
	check(w._black_sun._variant(unknown,0.9)==null,"Unknown custom shader keeps original appearance")
	check(w._black_sun._bindings.size()>8,"Reviewed environment/body material variants are present")
	for binding: Dictionary in w._black_sun._bindings: print("FALSE IR MATERIAL ",binding.mesh.get_ref().name," tone=",binding.variant.get_shader_parameter(&"infrared_tone"))
	for phase: float in [0.35,0.5,0.75,0.0]:
		w.time_of_day=phase
		for mode: int in [0,2,0]:
			MiniGameSettings.set_video(&"arena",&"black_sun",mode);w._update_lighting();await frames(20);await capture("sky_%s_mode_%d"%[phase,mode])
			var sky: ShaderMaterial=w.lighting.world_env.environment.sky.sky_material
			var direction: Vector3=sky.get_shader_parameter(&"moon_direction" if phase==0.0 else &"sun_direction")
			var previous_transform:=camera.transform
			camera.position=Vector3(0,2,0);camera.look_at(camera.position+direction,Vector3.FORWARD if absf(direction.y)>0.99 else Vector3.UP)
			await frames();await capture("celestial_%s_mode_%d"%[phase,mode]);camera.transform=previous_transform
			var times: Array[float]=[];var gpu: Array[float]=[];var cpu: Array[float]=[];var previous:=Time.get_ticks_usec()
			for i: int in 120:
				camera.position=Vector3(sin(float(i)/120.0*TAU)*4,3,25+cos(float(i)/120.0*TAU)*2);camera.look_at(Vector3(0,10,0))
				await frames(1);var now:=Time.get_ticks_usec();times.append((now-previous)/1000.0);previous=now
				gpu.append(RenderingServer.viewport_get_measured_render_time_gpu(view._vp.get_viewport_rid())+RenderingServer.viewport_get_measured_render_time_gpu(get_viewport().get_viewport_rid()))
				cpu.append(RenderingServer.viewport_get_measured_render_time_cpu(view._vp.get_viewport_rid())+RenderingServer.viewport_get_measured_render_time_cpu(get_viewport().get_viewport_rid()))
			times.sort();gpu.sort();cpu.sort();print("TREATMENT PERF phase=",phase," black_sun=",mode," median_ms=",times[60]," p95_ms=",times[114]," p99_ms=",times[118]," gpu_median_ms=",gpu[60]," gpu_p95_ms=",gpu[114]," gpu_p99_ms=",gpu[118]," render_cpu_median_ms=",cpu[60]," draws=",Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)," primitives=",Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)," texture_bytes=",Performance.get_monitor(Performance.RENDER_TEXTURE_MEM_USED))
			if mode==0: check(w._black_sun._bindings.all(func(x: Dictionary) -> bool: return x.mesh.get_ref().material_override==x.original if x.surface<0 else x.mesh.get_ref().get_surface_override_material(x.surface)==x.original),"Off restores exact originals")
	camera.queue_free()
