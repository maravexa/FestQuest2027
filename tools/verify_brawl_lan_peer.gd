extends Node
## Injected input in independent processes. The first guest joins through UDP
## discovery and the actual browser. Further guests use the same session path.

const SpellVisual = preload("res://icon_brawl/scripts/render/ib_spell_visual.gd")
const Session = preload("res://icon_brawl/scripts/net/ib_lan_session.gd")
const IDS := [&"tf_slippin_cyd", &"mg_arch_mage_mara", &"il_empress_rachel", &"il_royal_general_daniel"]

var _main: IBMainController
var _index := 0
var _count := 2
var _drop := false
var _failures := 0
var _ending := false


func _ready() -> void:
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--seat="):
			_index = int(arg.get_slice("=", 1))
		elif arg.begins_with("--players="):
			_count = int(arg.get_slice("=", 1))
		elif arg == "--disconnect":
			_drop = true
	var profile_root := OS.get_environment("TCG_CONTRACT_USER_ROOT")
	if profile_root.is_empty() or not OS.get_user_data_dir().begins_with(profile_root + "/"):
		push_error("Disposable profile required")
		get_tree().quit(2)
		return
	get_tree().create_timer(36.0).timeout.connect(func() -> void:
		var state := int(_main._lan.state) if is_instance_valid(_main) else -1
		_complete(false, "LAN test deadline in session state %d" % state))
	await get_tree().process_frame
	ProfileMgr.create_profile("Brawl LAN fixture", "res://shared/data/decks/s25_starter_decks/trashfighters.tres")
	var id: StringName = IDS[_index]
	CardCollectionMgr.add_card(id, "verification")
	_check(IconBrawlSaveManager.set_deck([id]), "Selected core Icon is locally rostered")
	_main = load("res://icon_brawl/scenes/ib_main.tscn").instantiate()
	add_child(_main)
	var session := _main._lan
	if _index < 2:
		_main._main_buttons[2].pressed.emit()
		_check(_main._lan_lobby is MultiplayerBrowserController, "Production Brawl opens the IconsTCG LAN browser")
		var lobby := _main._lan_lobby
		if _index == 0:
			lobby._stage.select(1)
			lobby._rules.select(1)
			lobby._host_btn.pressed.emit()
			_check(session.state == Session.State.HOSTING, "Host listening")
			session._advertiser._targets = PackedStringArray(["127.0.0.1"])
			if session.state == Session.State.HOSTING:
				print("BRAWL LAN HOST LISTENING")
			while session.lobby_cards.size() != _count:
				await get_tree().process_frame
			lobby._start.pressed.emit()
		else:
			while lobby._servers.is_empty():
				await get_tree().process_frame
			var discovered: Dictionary = lobby._servers[0]
			_check(discovered.address == "127.0.0.1" and discovered.port == Session.PORT and discovered.max_players == 4, "Shared UDP discovery reports Brawl's address, game port and capacity")
			lobby._server_list.select(0)
			lobby._on_item_selected(0)
			_check(not lobby._join_btn.disabled, "Discovered room is joinable through the shared browser")
			lobby._join_btn.pressed.emit()
	else:
		session.join("127.0.0.1", String(id))
	while session.state != Session.State.PLAYING:
		await get_tree().process_frame

	var fight: IBMatchController = _main._match_instance
	var local := fight._lan_seat
	_check(fight._stage_id() == &"ib_flatform" and fight._stocks.size() == _count and fight._stocks.count(1) == _count, "All seats start with host's stage and Quick stocks")
	_check(fight._fighters[local].definition.id == id, "Assigned seat owns the offered fighter")
	_check(fight._fighters[0].is_physics_processing() == (_index == 0) and fight._resolver.is_physics_processing() == (_index == 0), "Only the host simulates the round")
	_check(fight._run.is_empty(), "LAN creates no progression receipt")

	if _drop and _index == 1:
		await _frames(18)
		fight._emit_finished(false)
		await _frames(3)
		_complete(_main._match_instance == null and session.state == Session.State.CLOSED, "Guest returns to menu")
		return
	if _drop and _count == 2:
		while not fight._lan_interrupted:
			await get_tree().physics_frame
		_complete(is_instance_valid(fight._end_overlay) and not fight._ended_won, "Two-player guest departure interrupts the round")
		return

	if _index == 0:
		await _host_assertions(fight)
	else:
		await _guest_assertions(fight, local)


func _seat(fight: IBMatchController, id: StringName) -> int:
	for i: int in fight._fighters.size():
		if fight._fighters[i].definition.id == id:
			return i
	return -1


func _host_assertions(fight: IBMatchController) -> void:
	var start: Array = fight._fighters.map(func(fighter: IBFighter) -> float: return fighter.global_position.x)
	var exit_seat := _seat(fight, IDS[1]) if _drop else -1
	var waiting: Array[int] = []
	for seat: int in range(1, _count):
		if seat != exit_seat:
			waiting.append(seat)
	# Independent native processes can enter PLAYING several frames apart. Wait for
	# the actual authoritative movement before the fixture advances to its forced KOs.
	var input_deadline := Time.get_ticks_msec() + Session.CONNECTION_MS
	while not waiting.is_empty() and fight._end_overlay == null and Time.get_ticks_msec() < input_deadline:
		for seat: int in waiting.duplicate():
			if fight._fighters[seat].global_position.x > float(start[seat]) + 0.55:
				waiting.erase(seat)
		if not waiting.is_empty():
			await get_tree().physics_frame
	for seat: int in waiting:
		_check(false, "Host timed out waiting for independent movement from seat %d" % seat)
	await _frames(28)
	if _drop:
		_check(exit_seat > 0, "Departing guest has its own seat")
		var deadline := Time.get_ticks_msec() + Session.CONNECTION_MS
		while exit_seat > 0 and fight._stocks[exit_seat] > 0 and fight._end_overlay == null and Time.get_ticks_msec() < deadline:
			await get_tree().physics_frame
		_check(exit_seat > 0 and fight._stocks[exit_seat] == 0 and fight._end_overlay == null, "Dropping one of four retires only that guest and leaves the round running")
	var target_seat := 1 if exit_seat != 1 else 2
	var holder := fight._fighters[0]
	var target := fight._fighters[target_seat]
	if _count == 2 and not _drop:
		var ward_deadline := Time.get_ticks_msec() + 2800
		while target.special.ward == 0 and Time.get_ticks_msec() < ward_deadline:
			await get_tree().physics_frame
		_check(target.special.ward == 1, "Remote Down Special casts the Greater Ward on the host")
		fight.spawn_spell_field(target, SpellVisual.BARRIER, Vector3(8, 1, 0),
			{"element": 4, "radius": 1.3}, 7.0, false)
	holder._iframe_time = 0.0
	target._iframe_time = 0.0
	holder.on_grab_connect(target)
	_check(target._held_by == holder and target.damage_model.damage_percent == 0.0, "Host creates a non-damaging grab hold")
	await _frames(18)
	holder.release_grab()
	var before := fight._seconds_left
	fight._show_pause_menu()
	await _frames(7)
	_check(fight._seconds_left < before, "Host menu leaves the authoritative timer running")
	fight._resume_from_pause()
	if _count == 2 and not _drop:
		target.on_grab_connect(holder)
		_check(holder._held_by == target, "The guest owns a real hold on the host")
		var throw_deadline := Time.get_ticks_msec() + 2000
		while holder._held_by == target and Time.get_ticks_msec() < throw_deadline:
			await get_tree().physics_frame
		_check(holder._held_by == null and holder.velocity.y > 0.0 and holder.damage_model.damage_percent > 0.0,
			"The guest's Up input alone is applied as an authoritative upward throw")
	var winner := _count - 1 if exit_seat != _count - 1 else _count - 2
	for i: int in _count:
		if i != winner and fight._stocks[i] > 0:
			fight._fighters[i].global_position.y = fight.stage_def.blast_min.y - 1.0
	while fight._end_overlay == null:
		await get_tree().physics_frame
	_check(fight._lan_winner == winner and fight._stocks.count(0) == _count - 1, "Host settles a single winner after simultaneous KOs")
	await _frames(22)
	_complete(true, "Host match complete")


func _guest_assertions(fight: IBMatchController, local: int) -> void:
	await _frames(18)
	var start := fight._fighters[local].global_position.x
	Input.action_press(&"brawl_move_right")
	await _frames(24)
	Input.action_release(&"brawl_move_right")
	if _count == 2 and not _drop:
		await _frames(2)
		Input.action_press(&"brawl_drop")
		Input.action_press(&"brawl_special")
		await _frames(3)
		Input.action_release(&"brawl_special")
		Input.action_release(&"brawl_drop")
	_check(fight._fighters[local].global_position.x > start + 0.55, "Guest receives its own authoritative movement")
	var saw_hold := false
	var saw_field := false
	var saw_ward := false
	var chose_throw := false
	while fight._end_overlay == null:
		await get_tree().physics_frame
		saw_hold = saw_hold or fight._fighters[0].net_grab_status == 2
		saw_field = saw_field or not fight._lan_view._field_nodes.is_empty()
		saw_ward = saw_ward or fight._fighters[local].special._auras.has(SpellVisual.GREATER)
		if _count == 2 and not _drop and not chose_throw and fight._fighters[local].net_grab_status == 2:
			chose_throw = true
			Input.action_press(&"brawl_aim_up")
			await _frames(4)
			Input.action_release(&"brawl_aim_up")
	if _count == 2 and not _drop:
		_check(chose_throw, "The guest sees its hold and chooses Up without another Grab")
		_check(saw_field and saw_ward, "The guest sees the host's stationary barrier and ward aura")
	_check(saw_hold, "Guest receives the host's hold presentation")
	_check(fight._stocks.count(0) == _count - 1 and fight._ended_won == (fight._lan_winner == local), "Guest receives identical terminal stocks and seat-relative outcome")
	_complete(true, "Guest match complete")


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
	print("BRAWL LAN %d: %d failures" % [_index, _failures])
	for template: Node in UnitModelFactory._cache.values():
		template.free()
	UnitModelFactory._cache.clear()
	AudioMgr.request_quit.call_deferred(0 if _failures == 0 else 1)
