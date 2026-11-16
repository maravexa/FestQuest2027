## Finger-owned, normalized touch regions that drive the same actions as physical devices.
## Axis actions use left/right/up/down order. Button keys are actions and values are labels.
class_name GameplayTouchControls
extends Control

## Optional host-owned GUI hit test in viewport coordinates; existing fingers keep ownership.
var gui_exclusion: Callable
## Opt-in responsive labels; existing game hosts retain their current layout.
var responsive_labels := false

var _move: Array[StringName] = []
var _aim: Array[StringName] = []
var _buttons: Dictionary = {}
var _fingers: Dictionary = {}
var _regions: Array[Dictionary] = []
var _enabled: bool = true
var _strengths: Dictionary = {}

func setup(move_actions: Array, buttons: Dictionary, aim_actions: Array = []) -> void:
	_move.assign(move_actions)
	_aim.assign(aim_actions)
	_buttons = buttons
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	visible = DisplayServer.is_touchscreen_available()
	_regions = [{"rect": Rect2(0.02, 0.58, 0.27, 0.38), "actions": _move}]
	if not _aim.is_empty():
		_regions.append({"rect": Rect2(0.34, 0.58, 0.27, 0.38), "actions": _aim})
	var i := 0
	for action: Variant in _buttons:
		_regions.append({"rect": Rect2(0.65 + float(i % 3) * 0.115, 0.36 + float(i / 3) * 0.15, 0.105, 0.14), "action": StringName(action), "label": str(_buttons[action])})
		i += 1
	visibility_changed.connect(func() -> void:
		if not is_visible_in_tree(): reset())
	queue_redraw()

func set_enabled(on: bool) -> void:
	_enabled = on
	if not on: reset()
	visible = on and DisplayServer.is_touchscreen_available()

func reset() -> void:
	for region: Dictionary in _regions:
		if region.has("action"):
			Input.action_release(region.action)
		for action: StringName in region.get("actions", []):
			Input.action_release(action)
	_fingers.clear()
	_strengths.clear()

func _input(event: InputEvent) -> void:
	if not _enabled or not is_visible_in_tree() or size.x <= 0 or size.y <= 0: return
	if event is InputEventScreenTouch:
		if event.pressed:
			if gui_exclusion.is_valid() and gui_exclusion.call(event.position): return
			for i: int in _regions.size():
				if (_regions[i].rect as Rect2).has_point((get_global_transform_with_canvas().affine_inverse() * event.position) / size) and not _fingers.values().has(i):
					_fingers[event.index] = i
					_update_region(i, get_global_transform_with_canvas().affine_inverse() * event.position)
					get_viewport().set_input_as_handled()
					break
		elif _fingers.has(event.index):
			_release_region(_fingers[event.index])
			_fingers.erase(event.index)
			get_viewport().set_input_as_handled()
	elif event is InputEventScreenDrag and _fingers.has(event.index):
		_update_region(_fingers[event.index], get_global_transform_with_canvas().affine_inverse() * event.position)
		get_viewport().set_input_as_handled()

func _release_region(index: int) -> void:
	_strengths.erase(index)
	_sync_actions()

func _update_region(index: int, point: Vector2) -> void:
	var r: Dictionary = _regions[index]
	var values: Dictionary = {}
	if r.has("action"):
		values[r.action] = 1.0
	else:
		var rect: Rect2 = r.rect
		var axis: Vector2 = ((point / size - rect.get_center()) / (rect.size * 0.5)).limit_length()
		var actions: Array = r.actions
		if actions.size() == 4:
			for i: int in 4:
				var strength: float = maxf(0.0, [-axis.x, axis.x, -axis.y, axis.y][i])
				values[actions[i]] = strength if strength > 0.15 else 0.0
	_strengths[index] = values
	_sync_actions()

func _sync_actions() -> void:
	var aggregate: Dictionary = {}
	for r: Dictionary in _regions:
		if r.has("action"): aggregate[r.action] = 0.0
		for action: StringName in r.get("actions", []): aggregate[action] = 0.0
	for values: Dictionary in _strengths.values():
		for action: Variant in values: aggregate[action] = maxf(aggregate.get(action, 0.0), values[action])
	for action: Variant in aggregate:
		if aggregate[action] > 0.0: Input.action_press(action, aggregate[action])
		else: Input.action_release(action)

func _draw() -> void:
	for r: Dictionary in _regions:
		var rect: Rect2 = Rect2(r.rect.position * size, r.rect.size * size)
		draw_style_box(_style(), rect)
		var label: String = r.get("label", "Aim" if r.get("actions", []) == _aim else "Move")
		var points := UITextStandard.size_for(UITextStandard.Role.BODY, self, 1.0, 22) if responsive_labels else 16
		draw_string(ThemeDB.fallback_font, rect.position + Vector2(8, points + 10), label, HORIZONTAL_ALIGNMENT_LEFT, rect.size.x - 16, points, Color.WHITE)

func _style() -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = Color(0.08, 0.12, 0.18, 0.65)
	s.set_corner_radius_all(14)
	return s

func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT: reset()
	if what == NOTIFICATION_RESIZED: queue_redraw()

func _exit_tree() -> void:
	reset()
