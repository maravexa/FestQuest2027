extends Node
## Whole production screens; desktop simulated fingers use the shipped touch input owner.
## The subclass only overrides hardware detection so desktop screenshots show the controls.
class SimulatedTouchControls extends GameplayTouchControls:
	func set_enabled(on: bool) -> void:
		_enabled = on
		visible = on

var failures := 0
var checks := 0
var contexts_completed := 0
var _menu: EIMainController
var _match: EIMatchController
var _touch: SimulatedTouchControls

func _check(ok: bool, message: String) -> void:
	checks += 1
	print(("PASS " if ok else "FAIL ") + message)
	if not ok: failures += 1

func _ready() -> void:
	var isolated := OS.get_environment("TCG_CONTRACT_USER_ROOT")
	if isolated.is_empty() or not OS.get_user_data_dir().begins_with(isolated + "/") or DisplayServer.get_name() == "headless":
		get_tree().quit(2)
		return
	_run.call_deferred()

func _frames(count: int = 3) -> void:
	for i in count: await get_tree().process_frame

func _shot(name: String) -> void:
	var directory := OS.get_environment("TCG_CONFORMANCE_CAPTURE_DIR")
	_check(not directory.is_empty(), "capture directory supplied for " + name)
	if directory.is_empty(): return
	DirAccess.make_dir_recursive_absolute(directory)
	await RenderingServer.frame_post_draw
	var capture := get_viewport().get_texture().get_image()
	_check(capture.save_png(directory.path_join(name + ".png")) == OK, "whole-screen capture saved: " + name)

func _point(action: StringName) -> Vector2:
	for region: Dictionary in _touch._regions:
		if region.get("action") == action:
			return _touch.global_position + (region.rect as Rect2).get_center() * _touch.size
	return Vector2.ZERO

func _axis(aim: bool, direction: Vector2) -> Vector2:
	var region: Dictionary = _touch._regions[1 if aim else 0]
	var rect: Rect2 = region.rect
	return _touch.global_position + (rect.get_center() + direction * rect.size * 0.5) * _touch.size

func _finger(index: int, position: Vector2, pressed: bool) -> void:
	var event := InputEventScreenTouch.new()
	event.index = index
	event.position = position
	event.pressed = pressed
	get_viewport().push_input(event, true)
	Input.flush_buffered_events()

func _release_focus() -> void:
	var focus: Control = get_viewport().gui_get_focus_owner()
	if focus != null: focus.release_focus()

func _drive(delta: float) -> void:
	_match._drive_device_input(delta)

func _ready_controls() -> void:
	_touch.reset()
	_match._require_neutral = false
	_release_focus()
	_drive(0.0)

func _run() -> void:
	ModLoader.set_mod_enabled("example_ei", false)
	ModLoader.set_mod_enabled("example_td", false)
	ProfileMgr.create_profile("Empire rendered disposable", "res://shared/data/decks/s25_starter_decks/imperial_legion.tres")
	get_window().size = Vector2i(1280, 720)
	get_window().content_scale_size = Vector2i(1280, 720)
	_menu = load("res://empire_icon/scenes/ei_main.tscn").instantiate() as EIMainController
	add_child(_menu)
	await _frames()
	_menu._show_setup()
	_menu._map_opt.selected = 4 # Normal authored Fastest8 uses the production scatter/build path.
	_menu._on_play_pressed()
	var deadline := Time.get_ticks_msec() + 90000
	while Time.get_ticks_msec() < deadline:
		if is_instance_valid(_menu._match_instance):
			_match = _menu._match_instance as EIMatchController
			if not _match._building and _match._session != null: break
		await get_tree().process_frame
	_check(is_instance_valid(_match) and not _match._building and _match._session != null, "existing Play route builds and durably admits the production match")
	if not is_instance_valid(_match) or _match._building or _match._session == null:
		_finish()
		return
	_match.set_process(false)
	_match._world.simulation_enabled = false # Fixture owns gesture time; authoritative world stays real.
	_match._world.step_simulation() # Complete real visibility/metadata work before rendered evidence.
	_match._notification(NOTIFICATION_APPLICATION_FOCUS_IN)
	if is_instance_valid(_match._pause_overlay): _match._resume_from_pause()
	_match._world.simulation_enabled = false
	var previous: Control = _match._touch_controls
	_touch = SimulatedTouchControls.new()
	_touch.gui_exclusion = previous.gui_exclusion
	_touch.setup(previous._move, previous._buttons, previous._aim)
	previous.queue_free()
	_match.add_child(_touch)
	_match._touch_controls = _touch
	_match._layout_touch_controls()
	await _frames()
	for dimensions: Vector2i in [Vector2i(1920, 1080), Vector2i(1280, 720), Vector2i(1024, 768), Vector2i(1024, 600)]:
		get_window().size = dimensions
		get_window().content_scale_size = dimensions
		await _frames(8)
		_match._layout_touch_controls()
		await _gestures(dimensions)
	_menu.queue_free()
	await _frames()
	_finish()

func _gestures(dimensions: Vector2i) -> void:
	var world: EIWorld = _match._world
	_match._rig.yaw = 0.0
	_match._rig.set_focus(world.player_state().hq.global_position)
	_match._selection.clear()
	_match._building_panel.close()
	_match._disarm_placement()
	_ready_controls()
	await _frames()
	var screen := Rect2(Vector2.ZERO, Vector2(dimensions))
	_check(screen.encloses(_match._hud_component._tabs.get_global_rect()), "production command bar is contained at " + str(dimensions))
	_check(_touch.get_global_rect().end.y <= dimensions.y - _match._hud_component.reserved_height + 1.0, "touch regions exclude the actual command-bar reserve")
	var action_regions: Array[Rect2] = []
	var targets_fit := true
	for region: Dictionary in _touch._regions:
		if not region.has("action"): continue
		var rect := Rect2((region.rect as Rect2).position * _touch.size, (region.rect as Rect2).size * _touch.size)
		targets_fit = targets_fit and rect.size.x >= 44.0 and rect.size.y >= 44.0 and Rect2(Vector2.ZERO, _touch.size).encloses(rect)
		for previous: Rect2 in action_regions: targets_fit = targets_fit and not previous.intersects(rect)
		action_regions.append(rect)
	_check(targets_fit, "action touch targets are at least 44px, nonoverlapping and contained above HUD")
	var labels_contained := true
	for entry: Dictionary in _match._hud_component._build_entries:
		var button: Button = entry.button
		var label: Label = entry.name_label
		labels_contained = labels_contained and button.get_global_rect().encloses(label.get_global_rect()) and screen.encloses(label.get_global_rect())
	_check(labels_contained, "every production build-name label fits inside its button and viewport")
	# The actual HQ popup keeps every existing command reachable above the live HUD.
	_match._building_panel.open_building(world.player_state().hq)
	await _frames(8)
	var popup := _match._building_panel
	_check(popup._panel.find_children("*", "ScrollContainer", true, false).is_empty(), "production HQ actions never scroll")
	for page in popup._pager._pages.size():
		popup._position(world.player_state().hq)
		await _frames(3)
		_check(popup._panel.get_global_rect().end.y <= dimensions.y - _match._hud_component.reserved_height, "HQ page stays above production command bar")
		for button: Button in popup._panel.find_children("*", "Button", true, false):
			if button.is_visible_in_tree():
				_check(screen.encloses(button.get_global_rect()), "production HQ action stays reachable: " + button.text)
		_touch.reset()
		_finger(17, popup._panel.get_global_rect().get_center(), true)
		_check(_touch._fingers.is_empty(), "touch on an entity action panel cannot start a field gesture")
		_finger(17, popup._panel.get_global_rect().get_center(), false)
		popup._close_rename()
		await _frames()
		await _shot("empire-%dx%d-hq-page-%d" % [dimensions.x, dimensions.y, page + 1])
		if page + 1 < popup._pager._pages.size(): popup._pager._next.pressed.emit()
	popup.close()
	await _frames()
	var camera := _match._rig.get_camera()
	var units: Array = world.get_units(world.player_faction)
	var visible_units := 0
	var playable := Rect2(Vector2(0, EIMatchController.COMBAT_LOG_BAR_HEIGHT), Vector2(dimensions.x, dimensions.y - _match._hud_component.reserved_height - EIMatchController.COMBAT_LOG_BAR_HEIGHT)).grow(-20.0)
	var lower := Vector2(INF, INF)
	var upper := Vector2(-INF, -INF)
	for unit in units:
		var point: Vector2 = camera.unproject_position(unit.global_position + Vector3(0, 0.6, 0))
		if not playable.has_point(point): continue
		visible_units += 1
		lower = lower.min(point)
		upper = upper.max(point)
	lower -= Vector2(18, 18)
	upper += Vector2(18, 18)
	_check(visible_units >= 2 and lower.y >= EIMatchController.COMBAT_LOG_BAR_HEIGHT and upper.y < dimensions.y - _match._hud_component.reserved_height, "a selectable starting group is visible inside the playable field")
	_match._controller_cursor = true
	_match._last_mouse_local = lower
	var select_point := _point(&"ei_select")
	_finger(10, select_point, true)
	_drive(0.0)
	var direction := (upper - lower).normalized()
	var aim_point := _axis(true, direction)
	_finger(11, aim_point, true)
	_check(_touch._fingers.size() == 2 and Input.is_action_pressed("ei_select"), "Select and Aim have independent live finger owners")
	var axis := Input.get_vector("ei_cursor_left", "ei_cursor_right", "ei_cursor_up", "ei_cursor_down")
	_drive((upper - lower).length() / (500.0 * maxf(0.01, axis.length())))
	_check(_match._left_dragging and _match._selection.marquee_active and _match._marquee.active, "held Select plus Aim drives the real mouse marquee")
	await _shot("empire-%dx%d-marquee" % [dimensions.x, dimensions.y])
	_finger(11, aim_point, false)
	_drive(0.0)
	_check(_touch._fingers.size() == 1 and Input.is_action_pressed("ei_select") and _match._left_dragging, "releasing Aim leaves the independent Select gesture held")
	_finger(10, select_point, false)
	_drive(0.0)
	_check(_match._selection.selected.size() >= 2 and not _match._left_dragging and not _match._selection.marquee_active, "Select release commits a group through production selection")
	await _shot("empire-%dx%d-group" % [dimensions.x, dimensions.y])
	# HUD touch must never acquire world-control ownership or move the field cursor.
	var old_cursor: Vector2 = _match._last_mouse_local
	var hud_point := Vector2(dimensions.x * 0.5, dimensions.y - 12.0)
	_finger(12, hud_point, true)
	_drive(0.0)
	_check(_touch._fingers.is_empty() and _match._last_mouse_local == old_cursor, "command-bar touches do not claim a world finger or move its cursor")
	_finger(12, hud_point, false)
	_match._building_panel.close()
	_match._research_popup.close()
	_ready_controls()
	var rotate_point := _point(&"ei_rotate_left")
	var yaw: float = _match._rig.yaw
	_finger(13, rotate_point, true)
	_drive(0.25)
	_check(_match._rig.yaw != yaw and Input.is_action_pressed("ei_rotate_left"), "touch rotation moves the production camera")
	_finger(13, rotate_point, false)
	yaw = _match._rig.yaw
	_drive(0.25)
	_check(_match._rig.yaw == yaw and not Input.is_action_pressed("ei_rotate_left"), "rotation release stops without a stuck axis")
	# Invalid placement owns Select; it must not start a selection drag or issue a unit order.
	for kind in range(4): world.player_economy()._stock[kind] = 0
	_match._arm_building(EILibrary.building_def(&"tent"))
	var before_buildings: int = world._buildings.size()
	_finger(14, select_point, true)
	_drive(0.0)
	_finger(14, select_point, false)
	_drive(0.0)
	_check(_match._placement.is_armed() and not _match._left_dragging and world._buildings.size() == before_buildings and not _match._status_label.text.is_empty(), "placement takes precedence over Select and preserves invalid-site validation")
	var command_point := _point(&"ei_command")
	_finger(15, command_point, true)
	_drive(0.0)
	_finger(15, command_point, false)
	_drive(0.0)
	_check(not _match._placement.is_armed() and not _match._left_dragging, "Command cancels placement before any movement order")
	_match._arm_building(EILibrary.building_def(&"tent"))
	var cancel_point := _point(&"ei_cancel")
	_finger(20, cancel_point, true)
	_drive(0.0)
	await _frames(1)
	_finger(20, cancel_point, false)
	_drive(0.0)
	_check(not _match._placement.is_armed() and _match._pause_overlay == null, "Cancel touch closes only the armed placement before pause")
	# Camera pan remains bounded even for a long held touch.
	_ready_controls()
	var move_point := _axis(false, Vector2(1, -1).normalized())
	_finger(16, move_point, true)
	_drive(100.0)
	_finger(16, move_point, false)
	_drive(0.0)
	_check(absf(_match._rig.focus.x) <= world.half_size and absf(_match._rig.focus.z) <= world.half_size, "held touch pan respects production world bounds")
	_match._rig.set_focus(world.player_state().hq.global_position)
	_match._rig.yaw = 0.0
	_match._rig.rotate_yaw(0.0)
	_ready_controls()
	_finger(17, select_point, true)
	_drive(0.0)
	_finger(18, rotate_point, true)
	_drive(0.1)
	_match._notification(NOTIFICATION_APPLICATION_FOCUS_OUT)
	_check(_touch._fingers.is_empty() and not _match._left_dragging and not _match._device_select_dragging and not Input.is_action_pressed("ei_rotate_left") and not world.simulation_enabled, "focus loss releases every finger, selection drag and rotation axis and stops the world")
	var paused_focus: Vector3 = _match._rig.focus
	var paused_yaw: float = _match._rig.yaw
	_finger(19, _axis(false, Vector2.RIGHT), true)
	_drive(0.2)
	_check(_touch._fingers.is_empty() and _match._rig.focus == paused_focus and _match._rig.yaw == paused_yaw, "pause modal excludes world touch and camera input")
	_finger(19, _axis(false, Vector2.RIGHT), false)
	await _shot("empire-%dx%d-paused" % [dimensions.x, dimensions.y])
	_match._notification(NOTIFICATION_APPLICATION_FOCUS_IN)
	_match._resume_from_pause()
	world.simulation_enabled = false
	_ready_controls()
	_finger(17, select_point, false)
	_finger(18, rotate_point, false)
	_drive(0.0)
	_check(_touch._fingers.is_empty() and not _match._left_dragging and not Input.is_action_pressed("ei_select"), "late releases after focus recovery cannot restart a gesture")
	await _frames()
	contexts_completed += 1

func _finish() -> void:
	_check(contexts_completed == 4 and checks >= 100, "rendered fixture completed all four production viewport contexts")
	print("EMPIRE RENDERED: %s (%d failures)" % ["PASS" if failures == 0 else "FAIL", failures])
	AudioMgr.request_quit(0 if failures == 0 else 1)
