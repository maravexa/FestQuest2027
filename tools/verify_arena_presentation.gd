extends Node
var failures := 0
var captures := 0
var _verification_view: IAMatchController
var _scoreboard_requested := false
var _requested_scroll := 0
func check(ok: bool, label: String) -> void:
	print(("PASS " if ok else "FAIL ") + label)
	if not ok: failures += 1
func frames(count := 5) -> void:
	for i: int in count:
		await get_tree().process_frame
		await _restore_after_external_focus()
func physics(count := 1) -> void:
	for i: int in count:
		await get_tree().physics_frame
		await _restore_after_external_focus()
## This fixture manually advances the motor. A real desktop focus loss legitimately disables
## product physics; resume this owned test world before the next manual tick (as coliseum does).
func _restore_after_external_focus() -> void:
	if not is_instance_valid(_verification_view) or _verification_view._world == null: return
	var world := _verification_view._world
	if world.process_mode != Node.PROCESS_MODE_DISABLED: return
	# Notifications freeze immediately but defer constructing Pause. Let that deferral finish.
	if _verification_view._pause_overlay == null: await get_tree().process_frame
	if _verification_view._pause_overlay == null: return # Intentional clock-pause assertions have no overlay.
	var ticking := world.is_physics_processing()
	_verification_view._resume_from_pause()
	_verification_view._player_input.set_active(false)
	world.set_physics_process(ticking)
	await get_tree().physics_frame
	if _scoreboard_requested:
		Input.action_press(&"arena_scoreboard")
		_verification_view._show_scoreboard()
		if _verification_view._score_scroll != null: _verification_view._score_scroll.scroll_vertical = _requested_scroll
	print("FIXTURE resumed owned presentation after external desktop focus loss")

func _ready() -> void:
	# Snapshot/manual-input fixture: do not take desktop focus. Real focus handling is covered by Quick Play.
	if DisplayServer.get_name() != "headless": get_window().unfocusable = true
	var isolated := OS.get_environment("TCG_CONTRACT_USER_ROOT")
	if isolated.is_empty() or not OS.get_user_data_dir().begins_with(isolated + "/"):
		get_tree().quit(2); return
	_run.call_deferred()
func _run() -> void:
	ProfileMgr.create_profile("Arena presentation", "res://shared/data/decks/s25_starter_decks/imperial_legion.tres")
	var flame: CardDefinition = CardDatabase.query([Constants.Season.S25], [], &"").filter(func(card: CardDefinition) -> bool: return card.card_class == Constants.CardClass.ICON and card.model_character_id == &"" and card.model_scene != null and card.attack_ability != null)[0]
	check(flame != null, "Production S25 operative is available")
	CardCollectionMgr.add_card(flame.id, "verification")
	IconArenaSaveManager.set_deck([flame.id])
	var match_view: IAMatchController = load("res://icon_arena/scenes/ia_match.tscn").instantiate()
	_verification_view = match_view
	add_child(match_view)
	match_view.setup({"operative_id": flame.id})
	await frames(20)
	if match_view._pause_overlay != null: match_view._resume_from_pause()
	var world := match_view._world
	world.set_physics_process(false)
	match_view._player_input.set_active(false)
	var pawn := world.player_pawn
	check(pawn._model.get_meta(&"operative_id", &"") == flame.id and pawn._model.get_meta(&"body_version", &"") == CharacterStandard.BODY_VERSION, "Legacy operative uses current body_v1 with its own identity")
	check(count_animators(pawn._model) == 1, "Exactly one animator owns the rig")
	check(HumanoidAnimator.attach(pawn._model) == pawn._animator, "Shared attach reuses the builder animator")
	check(pawn._animator.get_skeleton().find_bone("pelvis") >= 0, "Current overworld skeleton is imported")
	var bone_audit := CharacterBoneMap.for_body_v1().validate_bonemap(pawn._animator.get_skeleton())
	print("BONE MAP AUDIT pre-existing MakeHuman-default mismatch: ",JSON.stringify(bone_audit.missing_on_rig))
	var clip_source := HumanoidAnimator.inspect_glb("res://ff27/assets/characters/animations/UAL1_Standard.glb")
	check(HumanoidAnimator.rig_match_fraction(clip_source.bones, HumanoidAnimator.skeleton_bone_set(pawn._animator.get_skeleton())) >= 0.95, "Actual imported body matches current overworld animation rig")
	for state: StringName in [HumanoidClipMap.IDLE, HumanoidClipMap.WALK, HumanoidClipMap.RUN, HumanoidClipMap.JUMP, HumanoidClipMap.CROUCH_IDLE, HumanoidClipMap.ROLL, HumanoidClipMap.ATTACK, HumanoidClipMap.DEATH]:
		check(pawn._animator.has_state(state), "Imported rig resolves " + String(state))
	check(pawn._back_attachment.name == "Back" and pawn._back_attachment.get_parent() is BoneAttachment3D, "Holster follows the named rig mount")
	if not pawn.is_spell_equipped():
		check(pawn._held_visual != null and pawn._held_visual.get_parent().name == "RightHand", "Held weapon follows the hand mount")
	var ordinary := UnitModelFactory.build(flame)
	check(ordinary.get_meta(&"body_version", &"") == &"", "Other games retain their authored model route")
	ordinary.free()
	var mapped: CardDefinition = flame.duplicate(true)
	mapped.model_character_id = &"villager_fem"
	var identity := UnitModelFactory.build_arena(mapped)
	check(identity.name == "CharacterModel_villager_fem", "Explicit authored operative identity wins over stock migration")
	identity.free()
	await verify_spell_hands(match_view, pawn)
	await verify_lighting(world)
	await verify_walls(world, pawn)
	world.time_of_day = 0.3
	world._update_lighting()
	for d: IAPawn in world.dummies: d.position = Vector3(12, 0, -20)
	pawn.position = Vector3(0, 0, 22)
	pawn.velocity = Vector3.ZERO
	pawn.idle_tick(1.0/60)
	if DisplayServer.get_name() != "headless":
		await verify_avatar_context(match_view, pawn)
		_scoreboard_requested = true; _requested_scroll = 0
		Input.action_press(&"arena_scoreboard")
		match_view._show_scoreboard()
		await frames(10)
		check(match_view._score_scroll.get_v_scroll_bar().max_value <= match_view._score_scroll.size.y, "Standard three-operative board fits without scrolling")
		await capture("scoreboard_sparse")
		_scoreboard_requested = false
		Input.action_release(&"arena_scoreboard")
		await frames()
	# Dense real-art roster is deliberately taller than the smallest viewport.
	for i: int in 13:
		var extra := IAPawn.new()
		extra.definition = flame.duplicate(true)
		extra.definition.card_name = "Localized operative identification with a deliberately long name %02d" % i
		extra.kills = i
		world.add_child(extra)
		world.dummies.append(extra)
	if DisplayServer.get_name() != "headless":
		for dimensions: Vector2i in [Vector2i(1024,600), Vector2i(1024,768), Vector2i(1280,720), Vector2i(1920,1080), Vector2i(2048,1080), Vector2i(2560,1440), Vector2i(2560,1080), Vector2i(3840,2160)]:
			get_window().mode = Window.MODE_FULLSCREEN if dimensions == Vector2i(3840,2160) else Window.MODE_WINDOWED
			get_window().size = dimensions
			for enlarged: bool in [false, true]:
				UITextStandard._min_physical_px_cache = 24.0 if enlarged else 12.0
				UIThemeMgr.theme_changed.emit(&"arena_play")
				await frames(10)
				var label := "%dx%d_%s" % [dimensions.x, dimensions.y, "large" if enlarged else "normal"]
				print("CANVAS ", label, " window=", get_window().size, " canvas=", match_view.size)
				match_view._touch.visible = false
				match_view._layout_device_hud()
				await frames()
				check(absf(match_view._health_bar.size.x / match_view.size.x - 0.25) < 0.005, "Vitals use 25 percent actual canvas width")
				check(match_view._shield_bar.get_global_rect().end.y < match_view._health_bar.get_global_rect().position.y, "Shield sits above health")
				check(match_view._health_value.get_theme_font_size("font_size") == UITextStandard.size_for(UITextStandard.Role.STAT,match_view._health_value,1.0,22), "Vitals refresh real responsive text metrics")
				check(match_view._health_bar.size.y >= 32 and match_view._health_value.size.y >= match_view._health_value.get_theme_font("font").get_height(match_view._health_value.get_theme_font_size("font_size")), "Thick bars contain responsive values")
				check(match_view._health_cluster.global_position.y > match_view.size.y * 0.7, "Desktop vitals remain bottom-left")
				await capture("vitals_" + label)
				_scoreboard_requested = true; _requested_scroll = 0
				Input.action_press(&"arena_scoreboard")
				match_view._show_scoreboard()
				await frames(10)
				var scroll := match_view._score_scroll
				check(match_view.get_global_rect().encloses(scroll.get_global_rect()), "Dense scoreboard body stays inside viewport")
				var rows := scroll.get_child(0)
				check(scroll.get_v_scroll_bar().max_value > scroll.size.y, "Overflow roster scrolls within bounded panel")
				for row: Control in rows.get_children():
					check(row.size.x <= scroll.size.x + 1, "Real art and long names fit scoreboard width")
					var portrait: TextureRect = row.get_child(0).get_child(0)
					check(portrait.texture != null and portrait.size.is_equal_approx(Vector2(80,80)), "Real portrait keeps bounded square dimensions")
				await capture("scoreboard_" + label)
				if dimensions == Vector2i(1920,1080) and not enlarged:
					get_window().size = Vector2i(2048,1080)
					await frames(10)
					check(match_view.get_global_rect().encloses(scroll.get_global_rect()), "Scoreboard reflows during held-Tab aspect change")
					get_window().size = dimensions
					await frames(10)
				scroll = match_view._score_scroll
				_requested_scroll = 100000
				scroll.scroll_vertical = _requested_scroll
				await frames()
				scroll = match_view._score_scroll
				rows = scroll.get_child(0)
				check(scroll.get_global_rect().intersects((rows.get_child(rows.get_child_count()-1) as Control).get_global_rect()), "Last score row is reachable")
				_scoreboard_requested = false
				Input.action_release(&"arena_scoreboard")
				await frames()
				check(match_view._scoreboard == null, "Scoreboard dismisses on release")
				match_view._touch.visible = true
				match_view._layout_device_hud()
				await frames()
				for region: Dictionary in match_view._touch._regions:
					var rect := Rect2(region.rect.position * match_view.size, region.rect.size * match_view.size)
					check(not rect.intersects(match_view._health_cluster.get_global_rect()) and not rect.intersects(match_view._ammo_label.get_global_rect()), "Touch controls clear lower-left vitals and ammo")
				await capture("touch_" + label)
		get_window().mode = Window.MODE_WINDOWED
		get_window().size = Vector2i(1920,1080)
		await frames(10)
		match_view._touch.visible = false
		for d: IAPawn in world.dummies:
			if d._model != null: d.position = Vector3(10,0,10)
		var camera := Camera3D.new()
		world.add_child(camera)
		camera.position = Vector3(0, 6, 27)
		camera.look_at(Vector3(0, 0.8, 17))
		camera.current = true
		MiniGameSettings.set_video(&"arena", &"glow", false)
		MiniGameSettings.set_video(&"arena", &"particle_quality", 0)
		for element: int in Constants.ElementType.size():
			var weapon := IAWeapon.from_card_ability(flame, false)
			weapon.element = element
			var orb := IAPickup.make_ability(IAPickup.Kind.ATTACK, weapon)
			orb.position = Vector3((element%5-2)*1.2, 0, 16 + (element/5)*2)
			world.add_child(orb)
			orb.set_process(false)
			var ammo := IAPickup.make_ammo(Constants.AttackType.SPELL, 10, element)
			ammo.position = orb.position + Vector3(0,0,0.7)
			world.add_child(ammo)
			ammo.set_process(false)
			var badge: MeshInstance3D = ammo._bob.get_node("AmmoType")
			check(is_equal_approx(badge.mesh.size.x, IAPickup.ORB_RADIUS * 1.5) and badge.material_override.get_shader_parameter(&"tint") == ElementPalette.for_element(element).core_color(), "Ammo glyph has bounded size and element hue")
		for time: float in [0.25,0.5,0.75,0.0]:
			world.time_of_day = time
			world._update_lighting()
			await frames(20)
			check(world.lighting.sun_light.global_transform.basis.z.y >= 0, "Single directional light follows visible sun or moon")
			await capture("elements_phase_" + str(time))
			print("RENDER METRICS phase=",time," objects=",Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME)," draws=",Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)," texture_bytes=",Performance.get_monitor(Performance.RENDER_TEXTURE_MEM_USED)," frame_s=",Performance.get_monitor(Performance.TIME_PROCESS))
		await frames(60)
		var times: Array[float] = []
		var previous := Time.get_ticks_usec()
		for i: int in 120:
			await get_tree().process_frame
			var now := Time.get_ticks_usec()
			times.append((now-previous)/1000.0)
			previous = now
		times.sort()
		print("STEADY FRAME ms median=",times[60]," p95=",times[114]," captures_disabled=true window=",get_window().size)
	UITextStandard._min_physical_px_cache = -1
	match_view.queue_free()
	await frames()
	print("ARENA PRESENTATION: PASS (%d failures; %d captures)" % [failures,captures] if failures == 0 else "ARENA PRESENTATION: FAIL (%d failures)" % failures)
	AudioMgr.request_quit(0 if failures == 0 else 1)
func verify_avatar_context(view: IAMatchController, pawn: IAPawn) -> void:
	await frames(20)
	await capture("avatar_idle")
	pawn.step_locomotion(Vector3.ZERO,false,true,false,1.0/60)
	await frames(20)
	check(pawn._motor.crouch_node == null and pawn._model.scale.is_equal_approx(Vector3.ONE), "Crouch animates without squashing the authored body")
	await capture("avatar_crouch")
	pawn.step_locomotion(Vector3.ZERO,false,false,false,1.0/60)
	check(pawn.try_roll(Vector3.FORWARD), "Current rig accepts real motor roll")
	for i: int in 8:
		pawn.idle_tick(1.0/60)
		await physics()
	await capture("avatar_roll")
	for i: int in 45:
		pawn.idle_tick(1.0/60)
		await physics()
	pawn._fire_cd = 0
	check(pawn.fire(), "Mounted weapon participates in actual firing path")
	await frames(8)
	await capture("avatar_attack")
	pawn.take_damage(pawn.max_hp + pawn.max_shield + 1)
	await frames(75)
	check(not pawn.is_alive() and pawn._animator._dead, "Death holds the imported rig pose")
	await capture("avatar_death")
	pawn.respawn()
	pawn.idle_tick(1.0/60)
	await frames(20)
	check(pawn.is_alive() and not pawn._animator._dead, "Respawn restores rig and card-derived vitals")
	await capture("avatar_respawn")
	view._view_mode = IATPSCameraRig.ViewMode.FIRST_PERSON
	view._apply_view_mode()
	view._rig._pitch = 0
	view._rig.follow(pawn.position,1)
	await frames(20)
	await capture("firstperson_forward")
	view._rig._pitch = IATPSCameraRig.PITCH_MAX
	view._rig.follow(pawn.position,1)
	await frames(20)
	await capture("firstperson_down")
	view._view_mode = IATPSCameraRig.ViewMode.THIRD_PERSON
	view._apply_view_mode()
	view._rig._pitch = 0.12
	view._rig.follow(pawn.position,1)
	pawn.velocity = Vector3.ZERO
	pawn.idle_tick(1.0/60)

func count_animators(node: Node) -> int:
	var count := 1 if node is HumanoidAnimator else 0
	for child: Node in node.get_children(): count += count_animators(child)
	return count
func verify_spell_hands(match_view: IAMatchController, pawn: IAPawn) -> void:
	for operative: IAPawn in match_view._world.all_pawns():
		var profile := IconUnitProfile.from_card(operative.definition)
		check(operative.max_hp == profile.hp * 10 and operative.current_hp == operative.max_hp
			and operative.max_shield == profile.shield_base and operative.current_shield == operative.max_shield,
			"Player and AI start with ten times card HP and card shield")
		check(operative.attack_weapon.damage == maxi(profile.attack, 1) * 2
			and operative.defense_weapon.damage == maxi(profile.shield_base, 1) * 2,
			"Player and AI attack and defense weapons use double card damage")

	var previous := pawn.active_weapon
	var spell := previous.make_instance()
	spell.ammo_type = Constants.AttackType.SPELL
	spell.element = Constants.ElementType.FIRE
	var rig := match_view._rig
	var saved_spawn := pawn.spawn_point
	var saved_position := pawn.position
	var saved_rotation := pawn.rotation
	var saved_pitch := rig._pitch
	pawn.position = Vector3(0, 0, 19)
	pawn.rotation.y = 0.0
	pawn.equip_attack_weapon(spell)
	rig._pitch = 0.12
	rig.reset_to(pawn.position, 0.0)
	await frames()
	var mounts := pawn._hand_mounts
	var energy := pawn._spell_energy.duplicate()
	check(pawn.has_spell_arm_pose() and pawn._spell_pose.active and energy.size() == 2
		and energy[0].get_parent() == mounts[&"LeftHand"] and energy[1].get_parent() == mounts[&"RightHand"],
		"Spell cores are carried by distinct wrist bones on the operative’s rig")
	if DisplayServer.get_name() != "headless":
		await capture("spell_third_person")

	match_view._toggle_view_mode()
	rig.reset_to(pawn.position, 0.0)
	await frames(8)
	var camera := rig.get_camera()
	var canvas := camera.get_viewport().get_visible_rect()
	check(match_view._view_weapon == null and match_view._view_spell_fallback == null
		and pawn._spell_pose.view_camera == camera and pawn._model.visible,
		"First person poses the same live rig without a camera weapon mesh")
	for effect: Node3D in energy:
		check(effect.is_visible_in_tree() and not camera.is_position_behind(effect.global_position)
			and canvas.has_point(camera.unproject_position(effect.global_position)),
			"First-person hip view frames a real palm and its glow")
	if DisplayServer.get_name() != "headless":
		await capture("spell_first_person")

	match_view._player_input.set_physics_process(false)
	rig.set_zoom_fov(25.0)
	await frames()
	check(energy.all(func(effect: Node3D) -> bool: return not effect.is_visible_in_tree()), "First-person spell stays clear of the scope")
	rig.set_zoom_fov(0.0)
	match_view._player_input.set_physics_process(true)
	await frames()
	var ammo_before := pawn.active_ammo()
	check(pawn.fire() and pawn.active_ammo() == ammo_before - 1, "Spell stance fires through the equipped weapon normally")
	await physics(4)
	check(pawn._spell_pose.extension > 0.0, "Live arms move through a cast while retaining both wrist effects")
	pawn.take_damage(pawn.max_hp + pawn.max_shield)
	check(not pawn._spell_pose.active and energy.all(func(effect: Node3D) -> bool: return not effect.is_visible_in_tree()),
		"Death clears live hand effects and releases the casting pose")
	pawn.respawn()
	check(pawn.current_hp == pawn.max_hp and pawn._spell_pose.active
		and energy.all(func(effect: Node3D) -> bool: return effect.is_visible_in_tree()),
		"Respawn restores full health and the equipped spell")
	pawn.swap_weapon()
	check(energy.all(func(effect: Node3D) -> bool: return not effect.is_visible_in_tree()), "Swap removes the old spell effects immediately")
	pawn.swap_weapon()
	pawn.equip_attack_weapon(previous)
	match_view._toggle_view_mode()
	pawn.spawn_point = saved_spawn
	pawn.position = saved_position
	pawn.rotation = saved_rotation
	rig._pitch = saved_pitch
	rig.reset_to(pawn.position, pawn.rotation.y)

	var primitive := IAPawn.new()
	match_view._world.add_child(primitive)
	primitive.setup(null)
	primitive.equip_attack_weapon(spell)
	check(primitive.max_hp == 10 and primitive._spell_energy.size() == 2
		and not primitive.has_spell_hand_mounts() and primitive._held_visual == null,
		"Primitive pawn has minimum scaled HP and energy-only spell presentation")
	primitive.queue_free()


func verify_lighting(world: IAWorld) -> void:
	var adapter := DayNightCycle.new()
	var sun := DirectionalLight3D.new()
	var environment := WorldEnvironment.new()
	environment.environment = Environment.new()
	add_child(sun)
	add_child(environment)
	adapter.sun_light = sun
	adapter.world_env = environment
	adapter._apply_static_environment()
	var signals := [0]
	adapter.time_changed.connect(func(_time: float) -> void: signals[0] += 1)
	for time: float in [0.0,0.125,0.25,0.375,0.5,0.625,0.75,0.875,0.999]:
		adapter._jump_to(time)
		world.time_of_day = time
		world._update_lighting()
		check(is_equal_approx(sun.light_energy, world.lighting.sun_light.light_energy) and sun.light_color.is_equal_approx(world.lighting.sun_light.light_color), "Overworld adapter and Arena share phase rendering")
	check(signals[0] == 9, "Overworld time control retains time_changed signals")
	adapter._zone_fog_tint = Color(0.4,0.7,0.9)
	adapter._zone_fog_density_scale = 2
	adapter._jump_to(0.5)
	check(is_equal_approx(environment.environment.fog_density, 0.0025 * 2 * (2.2 if VideoSettings.is_volumetric_fog_enabled() else 1.0)), "Overworld zone density survives extraction")
	adapter._apply_interior_environment()
	check(environment.environment.background_mode == Environment.BG_COLOR and sun.light_energy == 0, "Overworld interior remains dark and sunless")
	var before := environment.environment.duplicate(true)
	MiniGameSettings.set_video(&"arena", &"fog", false)
	MiniGameSettings.set_video(&"arena", &"glow", false)
	world._update_lighting()
	check(not world.lighting.world_env.environment.fog_enabled and not world.lighting.world_env.environment.glow_enabled, "Cycle respects disabled Arena fog and glow")
	check(environment.environment.background_color == before.background_color and sun.light_energy == 0, "Arena lighting leaves overworld references untouched")
	world.set_physics_process(true)
	var running_clock := world.time_of_day
	await physics(3)
	check(world.time_of_day > running_clock, "Arena clock advances during ordinary physics ticks")
	var clock := world.time_of_day
	world.process_mode = Node.PROCESS_MODE_DISABLED
	await physics(3)
	check(world.time_of_day == clock, "Pausing world freezes its clock")
	world.process_mode = Node.PROCESS_MODE_INHERIT
	world.set_physics_process(false)
	adapter.free()
	sun.queue_free()
	environment.queue_free()
func verify_walls(world: IAWorld, pawn: IAPawn) -> void:
	var walls: Array = world._coliseum.wall_bodies
	check(walls.size() == 8 and world.wall_height >= world.required_wall_height()*3, "Eight visible collidable walls exceed triple escape envelope")
	pawn.position = Vector3(20,0,20)
	await physics(2)
	for i: int in 4:
		pawn.step_locomotion(Vector3.ZERO,false,false,false,1.0/60)
		await physics()
	var base := pawn.position.y
	var highest := base
	for i: int in 100:
		pawn.step_locomotion(Vector3.ZERO,false,false,i==0,1.0/60)
		highest = maxf(highest,pawn.position.y)
		await physics()
	print("MEASURE jump_rise=",highest-base," wall_height=",world.wall_height," required=",world.required_wall_height())
	check(highest-base > 1.3 and highest-base < 1.57, "Measured actual shared-motor jump matches conservative bound")
	for direction: Vector3 in [Vector3.RIGHT,Vector3.LEFT,Vector3.FORWARD,Vector3.BACK,Vector3(1,0,1).normalized(),Vector3(-1,0,-1).normalized()]:
		pawn.position = direction*28 + Vector3.UP*3
		pawn.velocity = Vector3.ZERO
		for i: int in 100:
			pawn.step_locomotion(direction,true,false,i==25,1.0/60)
			await physics()
		check(world._coliseum.inside(pawn.position,world._coliseum.apothem), "Elevated sprint/jump stays in the lower arena at walls/corners")
	var kills := pawn.kills
	pawn.position = Vector3(50,-8,50)
	world._physics_process(0)
	check(world.map.spawns.has(pawn.position) and pawn.kills == kills, "Out-of-bounds recovery does not award kills")
func capture(label: String) -> void:
	await RenderingServer.frame_post_draw
	var folder := OS.get_environment("TCG_CONFORMANCE_CAPTURE_DIR")
	if folder != "":
		get_viewport().get_texture().get_image().save_png(folder.path_join("arena_presentation_"+label+".png"))
		captures += 1
