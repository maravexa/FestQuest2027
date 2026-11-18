extends Node
## Runs in two independent Godot processes against the production Multiplayer route.

const Session = preload("res://icon_brawl/scripts/net/ib_lan_session.gd")

var _main: IBMainController
var _host := false
var _disconnect := false
var _failures := 0
var _ending := false


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	_host = "--host" in args
	_disconnect = "--disconnect" in args
	var profile_root := OS.get_environment("TCG_CONTRACT_USER_ROOT")
	if profile_root.is_empty() or not OS.get_user_data_dir().begins_with(profile_root + "/"):
		push_error("Disposable profile required")
		get_tree().quit(2)
		return
	get_tree().create_timer(23.0).timeout.connect(func() -> void: _complete(false, "LAN test deadline"))
	await get_tree().process_frame
	ProfileMgr.create_profile("Brawl LAN fixture", "res://shared/data/decks/s25_starter_decks/trashfighters.tres")
	var id := &"tf_slippin_cyd" if _host else &"mg_arch_mage_mara"
	CardCollectionMgr.add_card(id, "verification")
	_check(IconBrawlSaveManager.set_deck([id]), "Selected core Icon is locally rostered")
	_main = load("res://icon_brawl/scenes/ib_main.tscn").instantiate()
	add_child(_main)
	_main._main_buttons[2].pressed.emit()
	_check(_main._lan_lobby != null, "Production Multiplayer opens the LAN lobby")
	var lobby := _main._lan_lobby
	var session := _main._lan
	if _host:
		lobby._stage.selected = 1
		lobby._rules.selected = 1
		lobby._host.pressed.emit()
		_check(session.state == Session.State.HOSTING, "Host listening")
		if session.state == Session.State.HOSTING: print("BRAWL LAN HOST LISTENING")
		while session.state != Session.State.LOBBY:
			await get_tree().process_frame
		lobby._start.pressed.emit()
	else:
		lobby._address.text = "127.0.0.1"
		lobby._address.text_changed.emit(lobby._address.text)
		lobby._join.pressed.emit()
	while session.state != Session.State.PLAYING:
		await get_tree().process_frame
	var fight: IBMatchController = _main._match_instance
	var host_fighter := fight._fighters[0]
	var guest_fighter := fight._fighters[1]
	_check(fight._stage_id() == &"ib_flatform" and fight._stocks == [1, 1], "Host stage and Quick rules agree")
	_check(host_fighter.definition.id == &"tf_slippin_cyd" and guest_fighter.definition.id == &"mg_arch_mage_mara", "Independent roster choices agree")
	_check(host_fighter.is_physics_processing() == _host and fight._resolver.is_physics_processing() == _host, "Only the host simulates combat")
	_check(fight._run.is_empty(), "LAN does not create a progression receipt")
	if _disconnect:
		if not _host:
			# Exercise the actual match exit and transport teardown.
			fight._show_pause_menu()
			fight._emit_finished(false)
			await _frames(4)
			_complete(_main._match_instance == null and session.state == Session.State.CLOSED, "Guest returns to menu")
			return
		while not fight._lan_interrupted:
			await get_tree().physics_frame
		_complete(is_instance_valid(fight._end_overlay) and not fight._ended_won, "Host receives a disconnected result")
		return
	if _host:
		await _host_assertions(fight, host_fighter, guest_fighter)
	else:
		await _guest_assertions(fight, host_fighter, guest_fighter)


func _host_assertions(fight: IBMatchController, host_fighter: IBFighter, guest_fighter: IBFighter) -> void:
	var starting_x := guest_fighter.global_position.x
	while host_fighter.damage_model.damage_percent <= 0.0:
		await get_tree().physics_frame
	_check(guest_fighter.global_position.x < starting_x - 0.5, "Guest controls drive the authoritative fighter")
	var before := fight._seconds_left
	fight._show_pause_menu()
	await _frames(7)
	_check(fight._seconds_left < before, "Host menu leaves the authoritative timer running")
	fight._resume_from_pause()
	# A host-owned stage KO must settle both views with the same final state.
	host_fighter.global_position.y = fight.stage_def.blast_min.y - 1.0
	while fight._end_overlay == null:
		await get_tree().physics_frame
	_check(fight._stocks == [0, 1] and not fight._ended_won, "Host adjudicates its own final KO")
	await _frames(20)
	_complete(true, "Host match complete")


func _guest_assertions(fight: IBMatchController, host_fighter: IBFighter, guest_fighter: IBFighter) -> void:
	await _frames(30)
	var x := guest_fighter.global_position.x
	Input.action_press(&"brawl_move_left")
	await _frames(31)
	Input.action_release(&"brawl_move_left")
	_check(guest_fighter.global_position.x < x - 0.5, "Guest view follows authoritative movement")
	for attempt: int in 4:
		if fight._end_overlay != null:
			break
		Input.action_press(&"brawl_attack_weak")
		await _frames(2)
		Input.action_release(&"brawl_attack_weak")
		await _frames(15)
	while fight._end_overlay == null:
		await get_tree().physics_frame
	_check(host_fighter.damage_model.damage_percent > 0.0, "Guest receives authoritative hit damage")
	_complete(fight._stocks == [0, 1] and fight._ended_won, "Guest receives terminal stock and victory")


func _frames(count: int) -> void:
	for _i: int in count:
		await get_tree().physics_frame


func _check(value: bool, label: String) -> void:
	if not value:
		_failures += 1
		push_error(label)


func _complete(value: bool, label: String) -> void:
	if _ending:
		return
	_ending = true
	_check(value, label)
	print("BRAWL LAN %s: %d failures" % ["HOST" if _host else "GUEST", _failures])
	for template: Node in UnitModelFactory._cache.values():
		template.free()
	UnitModelFactory._cache.clear()
	AudioMgr.request_quit.call_deferred(0 if _failures == 0 else 1)
