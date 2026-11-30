extends Node
## Production menu/input/physics/settlement, with controlled aiming and lane positioning.
var failures := 0
var menu: IAMainController
var collected := 0
var ai_shots := 0
var terminal := 0
var heard: Array[StringName] = []

func check(ok: bool, label: String) -> void:
	print(("PASS " if ok else "FAIL ") + label)
	if not ok: failures += 1

func frames(count: int = 4) -> void:
	for i: int in count: await get_tree().physics_frame

func _ready() -> void:
	var isolated := OS.get_environment("TCG_CONTRACT_USER_ROOT")
	if isolated.is_empty() or not OS.get_user_data_dir().begins_with(isolated + "/"):
		get_tree().quit(2)
		return
	_run.call_deferred()

func _run() -> void:
	AudioMgr.sfx_started.connect(func(id: StringName, _stream: AudioStream, _voice: AudioStreamPlayer) -> void: heard.append(id))
	ProfileMgr.create_profile("Arena smoke", "res://shared/data/decks/s25_starter_decks/imperial_legion.tres")
	CardCollectionMgr.reset_for_new_profile("")
	IconArenaSaveManager.set_deck([])
	menu = load("res://icon_arena/scenes/ia_main.tscn").instantiate()
	add_child(menu)
	menu.setup({})
	menu._quickplay.pressed.emit()
	check(menu._setup.visible and menu._start.disabled, "Empty roster stays in Quick Play")
	check(IconArenaSaveManager._runs.is_empty() and menu._match_instance == null, "No receipt or match for empty roster")
	var icons: Array = CardDatabase.query([Constants.Season.S25], [], &"").filter(func(c: CardDefinition) -> bool: return c.card_class == Constants.CardClass.ICON and c.attack_ability != null)
	var ranged: Array = icons.filter(func(c: CardDefinition) -> bool: return c.attack_ability.attack_type == Constants.AttackType.RANGED)
	ranged.sort_custom(func(a: CardDefinition, b: CardDefinition) -> bool: return a.attack > b.attack)
	icons.sort_custom(func(a: CardDefinition, b: CardDefinition) -> bool: return a.hp + a.defense < b.hp + b.defense)
	check(not ranged.is_empty() and not icons.is_empty(), "Real S25 fixture cards available")
	if ranged.is_empty() or icons.is_empty(): await finish(); return
	var player_card: CardDefinition = ranged[0]
	CardCollectionMgr.add_card(player_card.id, "verification")
	CardCollectionMgr.add_card(icons[0].id, "verification")
	IconArenaSaveManager.set_deck([player_card.id])
	menu._refresh_operatives()
	menu._select_view(1)
	await frames()
	await capture("quickplay")
	menu._start.pressed.emit()
	await frames(8)
	var match_view: IAMatchController = menu._match_instance
	check(match_view != null and match_view._world != null, "Start enters production match")
	if match_view == null or match_view._world == null: await finish(); return
	var world: IAWorld = match_view._world
	var player := world.player_pawn
	check(world.dummies.size() == 2 and player.definition.id == player_card.id, "Selected operative and two live AI spawn")
	check(match_view._view_mode == IATPSCameraRig.ViewMode.FIRST_PERSON, "Quick Play view selection reaches camera")
	world.match_ended.connect(func(_won: bool) -> void: terminal += 1)
	var opening: IAPickup
	for child: Node in world.get_children():
		if child is IAPickup: opening = child
	check(opening != null, "Authored starting orb exists")
	var lifetime_before := opening._remaining
	check(IAPickup.ORB_RADIUS == 0.15 and IAPickup.SPIN_SPEED < 0.5, "Pickup is small with slow rotation")
	check(opening._tint().is_equal_approx(ElementPalette.for_element(opening.weapon.element).core_color()), "Pickup glow comes from its element")
	match_view._notification(NOTIFICATION_APPLICATION_FOCUS_OUT)
	await frames(12)
	check(is_equal_approx(opening._remaining, lifetime_before), "Pause freezes pickup lifetime")
	match_view._resume_from_pause()
	world.pickup_collected.connect(func(_orb: IAPickup, pawn: IAPawn) -> void:
		if pawn.is_player: collected += 1)
	for bot: IAPawn in world.dummies:
		bot.shot_started.connect(func(_w: IAWeapon) -> void: ai_shots += 1)
	var origin := world.dummies[0].position
	Input.action_press(&"arena_move_forward")
	await frames(24)
	Input.action_release(&"arena_move_forward")
	check(collected == 1 and match_view._presenter.pickups >= 1, "Movement collects starting weapon through Area3D once")
	check(player.attack_weapon.source_card_id != &"" and player.active_ammo() > 0, "Collected weapon retains card provenance and usable ammo")
	check(world.dummies[0].position.distance_squared_to(origin) > 0.01, "AI moves through production locomotion")
	await controls_contract(match_view)
	# Cover must stop a real input-driven shot before target damage.
	player.position = Vector3(0, 0, 18)
	world.dummies[0].position = Vector3(0, 0, 10)
	world.dummies[1].position = Vector3(-26, 0, -26)
	var protected_health := world.dummies[0].current_hp + world.dummies[0].current_shield
	match_view._rig.add_look(Vector2(match_view._rig._yaw, -match_view._rig._pitch) / IATPSCameraRig.LOOK_SENSITIVITY)
	await frames(8)
	mouse_button(MOUSE_BUTTON_LEFT, true)
	await frames(20)
	mouse_button(MOUSE_BUTTON_LEFT, false)
	check(world.dummies[0].current_hp + world.dummies[0].current_shield == protected_health, "Cover blocks actual hitscan damage")
	# Controlled lane setup avoids measuring aim skill or pathfinding in this smoke.
	player.position = Vector3(10, 0, 20)
	player.spawn_point = player.position
	for i: int in world.dummies.size():
		world.dummies[i].position = Vector3(10 + i * 3, 0, 12)
		world.dummies[i].spawn_point = world.dummies[i].position
	# This interaction smoke keeps the respawn pool in its controlled clear firing lane.
	# The coliseum fixture separately exercises all eight production gate sites.
	world.map.spawns = [player.spawn_point,world.dummies[0].spawn_point,world.dummies[1].spawn_point]
	await frames(20)
	check(ai_shots > 0, "AI fires real weapons")
	# Fail the first terminal write without altering simulation or the settled outcome.
	var save_blocker := ProfileMgr.get_profile_path(IconArenaSaveManager.file_name()) + ".tmp"
	DirAccess.make_dir_recursive_absolute(save_blocker)
	# Controlled survivability isolates the interaction pipeline from bot/player balance.
	# Damage, hit detection, AI, respawns, ammunition and the ten-kill rule remain live.
	player.max_hp = 10000
	player.current_hp = player.max_hp
	MiniGameSettings.set_video(&"arena", &"particle_quality", 0)
	var ammo_before := player.active_ammo()
	var deadline := Time.get_ticks_msec() + 100000
	while not match_view._ended and Time.get_ticks_msec() < deadline:
		if match_view._pause_overlay != null: match_view._resume_from_pause()
		var target: IAPawn = null
		for bot: IAPawn in world.dummies:
			if bot.is_alive() and (target == null or player.position.distance_squared_to(bot.position) < player.position.distance_squared_to(target.position)): target = bot
		if target != null and player.is_alive():
			var rig := match_view._rig
			var direction := target.global_position + Vector3(0, 1.0, 0) - rig.get_camera_position()
			var yaw := atan2(-direction.x, -direction.z)
			var pitch := -atan2(direction.y, Vector2(direction.x, direction.z).length())
			rig.add_look(Vector2(-wrapf(yaw - rig._yaw, -PI, PI), pitch - rig._pitch) / rig.LOOK_SENSITIVITY)
			mouse_button(MOUSE_BUTTON_LEFT, true)
		else: mouse_button(MOUSE_BUTTON_LEFT, false)
		await frames(1)
	mouse_button(MOUSE_BUTTON_LEFT, false)
	check(match_view._presenter.shots > 0 and match_view._presenter.hits > 0, "Real input spends ammunition and resolves hits")
	check(player.active_ammo() < ammo_before or player.deaths > 0, "Firing consumes ammunition")
	print("Arena score evidence: player=%d deaths=%d bots=%s" % [player.kills, player.deaths, world.dummies.map(func(p: IAPawn): return p.kills)])
	check(world.dummies.any(func(p: IAPawn) -> bool: return p.deaths > 0), "Actual hitscan kills AI")
	check(match_view._ended and match_view._ended_won and player.kills == IAModeDeathmatch.KILL_TARGET, "Normal ten-kill threshold produces victory")
	check(terminal == 1 and match_view._presenter.outcomes == 1 and world.process_mode == Node.PROCESS_MODE_DISABLED, "One terminal event freezes world and presents outcome")
	check(not match_view._settlement.get("saved", false) and IconArenaSaveManager.get_wins() == 0, "Failed terminal save leaves progress unchanged")
	DirAccess.remove_absolute(save_blocker)
	if match_view._end_overlay != null: match_view._end_overlay.retry_requested.emit()
	await frames()
	check(match_view._settlement.get("saved", false) and IconArenaSaveManager.get_wins() == 1, "Retry durably saves the same victory once")
	check(heard.has(&"ui_confirm") and heard.has(&"creature_death") and heard.has(&"victory"), "Registered pickup, death and victory cues are played")
	check(world.find_children("*", "CPUParticles3D", true, false).is_empty(), "Effects Off omits cosmetic emitters during combat")
	check(not world.find_children("ArenaHitMarker*", "MeshInstance3D", true, false).is_empty(), "Effects Off retains hit confirmation")
	await capture("victory")
	if match_view._end_overlay != null:
		match_view._end_overlay.continue_requested.emit()
	await frames()
	check(menu._match_instance == null and menu._menu.visible, "Result returns to production title")
	check(IconArenaSaveManager.get_wins() == 1 and IconArenaSaveManager._runs.is_empty(), "Navigation does not settle twice")
	await capture("main")
	# Duplicate overlap is a separate guard assertion, not the main collection path.
	var guard_world := Node3D.new()
	add_child(guard_world)
	var guard := IAPawn.new()
	guard_world.add_child(guard)
	guard.setup(null)
	var orb := IAPickup.make_ammo(Constants.AttackType.RANGED, 5)
	guard_world.add_child(orb)
	var before := guard.ammo_for(Constants.AttackType.RANGED)
	orb._on_body_entered(guard)
	orb._on_body_entered(guard)
	check(guard.ammo_for(Constants.AttackType.RANGED) == before + 5, "Deferred deletion cannot grant a pickup twice")
	guard_world.queue_free()
	menu._quickplay.pressed.emit()
	menu._start.pressed.emit()
	await frames()
	check(menu._match_instance != null, "A second match launches without stale state")
	menu._match_instance._show_pause_menu()
	check(not Input.is_action_pressed(&"arena_fire"), "Pause clears held fire")
	menu._match_instance._emit_finished(false)
	await frames()
	check(menu._match_instance == null and IconArenaSaveManager.get_wins() == 1, "Forfeit returns once without replaying victory")
	await finish()

func capture(label: String) -> void:
	if DisplayServer.get_name() == "headless": return
	await RenderingServer.frame_post_draw
	var destination := OS.get_environment("TCG_CONFORMANCE_CAPTURE_DIR")
	if destination != "": get_viewport().get_texture().get_image().save_png(destination.path_join("arena_" + label + ".png"))

func finish() -> void:
	mouse_button(MOUSE_BUTTON_LEFT, false)
	Input.action_release(&"arena_move_forward")
	if is_instance_valid(menu): menu.queue_free()
	await frames()
	# Shared primitive templates are process caches, as in the Empire/Brawl fixtures.
	for template: Node in UnitModelFactory._cache.values(): template.free()
	UnitModelFactory._cache.clear()
	print("ARENA QUICKPLAY SMOKE: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	AudioMgr.request_quit(0 if failures == 0 else 1)

func mouse_button(button: MouseButton, pressed: bool) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = button
	event.pressed = pressed
	Input.parse_input_event(event)

func controls_contract(match_view: IAMatchController) -> void:
	var pawn := match_view._world.player_pawn
	var rig := match_view._rig
	var original := pawn.attack_weapon
	var world := match_view._world
	world.set_physics_process(false)
	var before := pawn.active_ammo()
	mouse_button(MOUSE_BUTTON_LEFT, true)
	await get_tree().create_timer(0.10).timeout
	mouse_button(MOUSE_BUTTON_LEFT, false)
	check(pawn.active_ammo() < before, "Actual left mouse event fires the bound action")
	for type: int in IAWeapon.ammo_types():
		match_view._player_input.set_active(true)
		var card := pawn.definition.duplicate(true) as CardDefinition
		card.attack_ability = card.attack_ability.duplicate(true)
		card.attack_ability.attack_type = type
		card.attack_ability.element = Constants.ElementType.FIRE
		card.attack_ability.cast_sound_id = &""
		card.attack_ability.sound_effect_id = &""
		card.attack_ability.impact_particle_id = &""
		var weapon := IAWeapon.from_card_ability(card, false)
		pawn.equip_attack_weapon(weapon)
		await frames(2)
		if type == Constants.AttackType.SPELL:
			check(pawn._spell_energy.size() == 2 and pawn._held_visual == null, "Active spell has two elemental effects")
		else:
			check(pawn._held_visual != null and pawn._held_visual.weapon == weapon, "Held visual tracks active weapon")
		mouse_button(MOUSE_BUTTON_RIGHT, true)
		await frames(2)
		var initial := rig._current_fov
		mouse_button(MOUSE_BUTTON_WHEEL_UP, true)
		mouse_button(MOUSE_BUTTON_WHEEL_UP, false)
		await frames(2)
		if type == Constants.AttackType.MELEE:
			check(not rig.is_zoomed() and weapon.range == 2.5 and weapon.pellets == 1, "Sword is short range with no scope or shotgun spread")
		else:
			check(rig._current_fov < initial and weapon.range == IAWeapon.DISTANCE_RANGE, "Wheel tightens applicable zoom without extending reach")
			check(initial == (45.0 if type == Constants.AttackType.RANGED else 25.0), "Bow medium zoom and spell sniper zoom")
			for i: int in 12:
				mouse_button(MOUSE_BUTTON_WHEEL_UP, true); mouse_button(MOUSE_BUTTON_WHEEL_UP, false)
			await frames(2)
			check(rig._current_fov == weapon.zoom_levels().back(), "Zoom clamps at supported maximum")
		mouse_button(MOUSE_BUTTON_RIGHT, false)
		await frames(2)
		check(not rig.is_zoomed(), "Releasing right mouse restores hip FOV")
		# Actual resolved rays stop at each weapon's own reach; no damage beyond it.
		match_view._player_input.set_active(false)
		pawn.position = Vector3(28, 0, 12)
		var target: IAPawn = world.dummies[0]
		world.dummies[1].position = Vector3(-25, 0, -25)
		target.current_hp = 10000
		target.current_shield = 0
		for inside: bool in [false, true]:
			target.position = pawn.position + Vector3(-(weapon.range - 1.0 if inside else weapon.range + 2.0), 0, 0)
			await frames(2)
			var hp := target.current_hp
			pawn._fire_cd = 0
			pawn.set_aim_dir(Vector3.LEFT)
			# The same pawn.fire and world physics ray used by the input-driven victory.
			pawn.fire()
			if type == Constants.AttackType.MELEE:
				await get_tree().create_timer(1.0/weapon.fire_rate+0.03).timeout
			check((target.current_hp < hp) == inside, "Actual strike respects %s range boundary" % weapon.style_label())
		if type == Constants.AttackType.SPELL:
			check(heard.has(&"attack_fire"), "Shared elemental sound fallback dispatches")
			check(world.get_children().any(func(n: Node) -> bool: return n is CPUParticles3D), "Shared elemental particle presentation emits")
			weapon.cast_sound_id = &"__none__"
			weapon.sound_effect_id = &"__none__"
			weapon.impact_particle_id = &"__none__"
			var sound_count := heard.size()
			pawn._fire_cd = 0
			pawn.fire()
			check(heard.size() == sound_count, "Explicit authored silence is preserved")
		if type == Constants.AttackType.MELEE:
			match_view._player_input.set_active(true)
			match_view._view_mode = IATPSCameraRig.ViewMode.THIRD_PERSON
			match_view._apply_view_mode()
			target.position = pawn.position + Vector3(0, 0, -1.8)
			rig._yaw = 0.0
			rig._pitch = 0.02
			rig.follow(pawn.position, 1.0)
			await frames(4)
			var hp := target.current_hp
			pawn._fire_cd = 0
			mouse_button(MOUSE_BUTTON_LEFT, true)
			await get_tree().create_timer(0.3).timeout
			mouse_button(MOUSE_BUTTON_LEFT, false)
			check(target.current_hp < hp, "Third-person left click sword converges ahead of the pawn")
			match_view._view_mode = IATPSCameraRig.ViewMode.FIRST_PERSON
			match_view._apply_view_mode()
		target.current_hp = target.max_hp
		target.current_shield = target.max_shield
	match_view._player_input.set_active(true)
	pawn.equip_attack_weapon(original)
	pawn._fire_cd = 0
	# Real controller trigger events and synthetic touch regions feed the same zoom action.
	var trigger := InputEventJoypadMotion.new()
	trigger.axis = JOY_AXIS_TRIGGER_LEFT
	trigger.axis_value = 1.0
	Input.parse_input_event(trigger)
	await frames(2)
	check(rig.is_zoomed(), "Controller left trigger holds zoom")
	trigger = InputEventJoypadMotion.new()
	trigger.axis = JOY_AXIS_TRIGGER_LEFT
	trigger.axis_value = 0.0
	Input.parse_input_event(trigger)
	await frames(2)
	check(not rig.is_zoomed(), "Controller trigger release clears zoom")
	match_view._touch.visible = true
	match_view._layout_device_hud()
	var vitals: Rect2 = match_view._identity.get_global_rect()
	var weapon: Rect2 = match_view._weapon_row.get_global_rect()
	match_view._touch.set_controls_shown(false)
	match_view._layout_device_hud()
	check(vitals == match_view._identity.get_global_rect() and weapon == match_view._weapon_row.get_global_rect(), "Touch hide does not reposition Arena HUD")
	match_view._touch.set_controls_shown(true)
	for region: Dictionary in match_view._touch._regions:
		var rect := Rect2(region.rect.position * match_view._touch.size, region.rect.size * match_view._touch.size)
		check(not rect.intersects(vitals) and not rect.intersects(weapon), "Arena pad stays clear of fixed HUD")
	match_view._show_scoreboard()
	check(match_view._touch.gui_exclusion.call(Vector2.ZERO) and match_view._scoreboard.get_index() > match_view._touch.get_index(), "Scoreboard stays above and owns new touch input")
	match_view._hide_scoreboard()
	await frames(2)
	# Run the engine's actual touch-to-mouse ordering, not just one GUI callback.
	var emulation := Input.emulate_mouse_from_touch
	Input.emulate_mouse_from_touch = true
	var toggle: Rect2 = match_view._touch._toggle_rect()
	var touch_px := get_viewport().get_final_transform() * toggle.get_center()
	var shots_before: int = match_view._presenter.shots
	for pressed in [true, false]:
		var tap := InputEventScreenTouch.new()
		tap.index = 0
		tap.position = touch_px
		tap.pressed = pressed
		Input.parse_input_event(tap)
		Input.flush_buffered_events()
		await frames(2)
		check(match_view._presenter.shots == shots_before, "Arena controls toggle cannot fire via touch-to-mouse")
	check(not match_view._touch.controls_shown, "Engine-native touch is routed to the overlay toggle")
	Input.emulate_mouse_from_touch = emulation
	match_view._touch.set_controls_shown(true)
	for i: int in match_view._touch._regions.size():
		if match_view._touch._regions[i].get("action", &"") == &"arena_zoom": match_view._touch._update_region(i, Vector2.ZERO)
	Input.flush_buffered_events()
	await frames(2)
	check(rig.is_zoomed(), "Touch Zoom holds the same action")
	match_view._touch.reset()
	match_view._touch.visible = false
	await frames(2)
	check(not rig.is_zoomed(), "Touch release clears zoom")
	mouse_button(MOUSE_BUTTON_RIGHT, true)
	await frames(2)
	pawn._alive = false
	await frames(2)
	check(not rig.is_zoomed(), "Death clears zoom FOV")
	pawn._alive = true
	mouse_button(MOUSE_BUTTON_RIGHT, false)
	world.set_physics_process(true)
	mouse_button(MOUSE_BUTTON_RIGHT, true)
	await frames(2)
	match_view._notification(NOTIFICATION_APPLICATION_FOCUS_OUT)
	await frames(2)
	check(not rig.is_zoomed() and not Input.is_action_pressed(&"arena_zoom"), "Focus loss clears zoom intent and FOV")
	match_view._resume_from_pause()
