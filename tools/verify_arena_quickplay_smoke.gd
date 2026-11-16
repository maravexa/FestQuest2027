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
	menu._view_opt.select(1)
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
	# Cover must stop a real input-driven shot before target damage.
	player.position = Vector3(0, 0, 18)
	world.dummies[0].position = Vector3(0, 0, 10)
	world.dummies[1].position = Vector3(-26, 0, -26)
	var protected_health := world.dummies[0].current_hp + world.dummies[0].current_shield
	match_view._rig.add_look(Vector2(match_view._rig._yaw, -match_view._rig._pitch) / IATPSCameraRig.LOOK_SENSITIVITY)
	await frames(8)
	Input.action_press(&"arena_fire")
	await frames(20)
	Input.action_release(&"arena_fire")
	check(world.dummies[0].current_hp + world.dummies[0].current_shield == protected_health, "Cover blocks actual hitscan damage")
	# Controlled lane setup avoids measuring aim skill or pathfinding in this smoke.
	player.position = Vector3(10, 0, 20)
	player.spawn_point = player.position
	for i: int in world.dummies.size():
		world.dummies[i].position = Vector3(10 + i * 3, 0, 12)
		world.dummies[i].spawn_point = world.dummies[i].position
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
			Input.action_press(&"arena_fire")
		else: Input.action_release(&"arena_fire")
		await frames(1)
	Input.action_release(&"arena_fire")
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
	Input.action_release(&"arena_fire")
	Input.action_release(&"arena_move_forward")
	if is_instance_valid(menu): menu.queue_free()
	await frames()
	# Shared primitive templates are process caches, as in the Empire/Brawl fixtures.
	for template: Node in UnitModelFactory._cache.values(): template.free()
	UnitModelFactory._cache.clear()
	print("ARENA QUICKPLAY SMOKE: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	AudioMgr.request_quit(0 if failures == 0 else 1)
