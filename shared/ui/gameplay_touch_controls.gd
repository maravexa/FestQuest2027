## Finger-owned, normalized touch regions that drive the same actions as physical devices.
## Axis actions use left/right/up/down order. Button keys are actions and values are labels.
class_name GameplayTouchControls
extends Control

const SafeRegion = preload("res://shared/ui/design/safe_region.gd")
## A named virtual device keeps touch release from clearing a held keyboard/controller input.
const TOUCH_DEVICE := -73

## Optional host-owned GUI hit test in viewport coordinates; existing fingers keep ownership.
var gui_exclusion: Callable
## Opt-in responsive labels; existing game hosts retain their current layout.
var responsive_labels := false
## The overlay is a match-owned sibling of the HUD, not a child of its layout.
var overlay_toggle := false
var controls_shown := true
var _toggle_index := -1
var _published: Dictionary = {}
var _thumb_layout_key := Vector4.ZERO
var _thumb_layout_size := Vector2.ZERO
var _style_cache: StyleBoxFlat

var _move: Array[StringName] = []
var _aim: Array[StringName] = []
var _buttons: Dictionary = {}
var _fingers: Dictionary = {}
var _regions: Array[Dictionary] = []
var _enabled: bool = true
var _strengths: Dictionary = {}

func setup(move_actions: Array, buttons: Dictionary, aim_actions: Array = []) -> void:
	name = "GameplayTouchOverlay"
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
	if not on and _enabled: reset()
	_enabled = on
	visible = on and DisplayServer.is_touchscreen_available()

func reset() -> void:
	_toggle_index = -1
	_fingers.clear()
	_strengths.clear()
	_sync_actions()
	set_process(false)

func _ready() -> void:
	set_process(false)

func _process(_delta: float) -> void:
	if GameplayInputGuard.blocked(self):
		reset()

func _input(event: InputEvent) -> void:
	if not _enabled or not is_visible_in_tree() or size.x <= 0 or size.y <= 0: return
	if event is InputEventScreenTouch:
		var point: Vector2 = get_global_transform_with_canvas().affine_inverse() * event.position
		if event.pressed and not event.canceled:
			if GameplayInputGuard.blocked(self) or (gui_exclusion.is_valid() and gui_exclusion.call(event.position)):
				return
			if overlay_toggle and _toggle_rect().has_point(point):
				if _toggle_index == -1:
					_toggle_index = event.index
					set_process(true)
				get_viewport().set_input_as_handled()
				return
			if not controls_shown: return
			for i: int in _regions.size():
				if (_regions[i].rect as Rect2).has_point(point / size) and not _fingers.values().has(i):
					_fingers[event.index] = i
					_update_region(i, point)
					set_process(true)
					get_viewport().set_input_as_handled()
					break
		elif event.index == _toggle_index:
			_toggle_index = -1
			get_viewport().set_input_as_handled()
			if not event.canceled and _toggle_rect().has_point(point) and not GameplayInputGuard.blocked(self):
				set_controls_shown(not controls_shown)
			set_process(not _fingers.is_empty())
		elif _fingers.has(event.index):
			_release_region(_fingers[event.index])
			_fingers.erase(event.index)
			set_process(not _fingers.is_empty() or _toggle_index != -1)
			get_viewport().set_input_as_handled()
	elif event is InputEventScreenDrag:
		if event.index == _toggle_index:
			get_viewport().set_input_as_handled()
		elif _fingers.has(event.index):
			if GameplayInputGuard.blocked(self):
				reset()
			else:
				_update_region(_fingers[event.index], get_global_transform_with_canvas().affine_inverse() * event.position)
			get_viewport().set_input_as_handled()

func set_controls_shown(on: bool) -> void:
	if controls_shown == on: return
	reset()
	controls_shown = on
	queue_redraw()

## Move the overlay around the fixed HUD, never the reverse. A field reserve is measured
## from the match bottom edge; the platform cutout and reserve are not added twice.
func layout_thumb_regions(reserved_bottom: float, columns: int = 3) -> void:
	if size.x <= 0 or size.y <= 0: return
	var safe := SafeRegion.insets(self)
	var left := safe.x + 16.0
	var edge := size.x - safe.z - 16.0
	var width := maxf(1.0, edge - left)
	var bottom := maxf(1.0, size.y - maxf(safe.w, reserved_bottom) - 16.0)
	var key := Vector4(left, edge, bottom, safe.y)
	if _thumb_layout_size.is_equal_approx(size) and _thumb_layout_key.is_equal_approx(key): return
	_thumb_layout_size = size
	_thumb_layout_key = key
	var gap := 8.0
	var axes := 1 if _aim.is_empty() else 2
	var button_zone := width * (0.37 if axes == 2 else 0.39)
	var button_width := (button_zone - (columns - 1) * gap) / columns
	var rows := ceili(float(_buttons.size()) / columns)
	var button_height := minf(button_width, maxf(1.0, (bottom - safe.y - 100.0 - (rows - 1) * gap) / maxi(1, rows)))
	var matrix_height := rows * button_height + (rows - 1) * gap
	var stick_height := minf(minf(width * 0.18, size.y * 0.26), maxf(1.0, bottom - safe.y - 100.0))
	if not _regions.is_empty():
		_set_thumb_region(0, Rect2(left, bottom - stick_height, width * 0.25, stick_height))
		if axes == 2:
			_set_thumb_region(1, Rect2(left + width * 0.32, bottom - stick_height, width * 0.25, stick_height))
	for i: int in _buttons.size():
		var position := Vector2(edge - button_zone + (i % columns) * (button_width + gap), bottom - matrix_height + floorf(float(i) / columns) * (button_height + gap))
		_set_thumb_region(i + axes, Rect2(position, Vector2(button_width, button_height)))
	queue_redraw()

func _set_thumb_region(index: int, rect: Rect2) -> void:
	_regions[index].rect = Rect2(rect.position / size, rect.size / size)

func _toggle_rect() -> Rect2:
	var safe := SafeRegion.insets(self)
	var width := minf(size.x, 160.0)
	return Rect2(Vector2(maxf(safe.x, size.x - safe.z - width - 24.0), safe.y + 10.0), Vector2(width, 84.0))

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
	for values: Dictionary in _strengths.values():
		for action: Variant in values:
			if values[action] > 0.0:
				aggregate[action] = maxf(aggregate.get(action, 0.0), values[action])
	for action: StringName in _published:
		if not aggregate.has(action): _publish_action(action, 0.0)
	for action: StringName in aggregate:
		if not is_equal_approx(_published.get(action, 0.0), aggregate[action]):
			_publish_action(action, aggregate[action])
	_published = aggregate

func _publish_action(action: StringName, strength: float) -> void:
	if not InputMap.has_action(action): return
	var event := InputEventAction.new()
	event.device = TOUCH_DEVICE
	event.action = action
	event.pressed = strength > 0.0
	event.strength = strength
	Input.parse_input_event(event)

func _draw() -> void:
	if overlay_toggle:
		_draw_pad(_toggle_rect(), "Hide controls" if controls_shown else "Show controls", false)
	if not controls_shown: return
	for region: Dictionary in _regions:
		var normalized: Rect2 = region.rect
		var rect := Rect2(normalized.position * size, normalized.size * size)
		_draw_pad(rect, region.get("label", "Aim" if region.get("actions", []) == _aim else "Move"), region.has("actions"))

func _draw_pad(rect: Rect2, label: String, axis: bool) -> void:
	draw_style_box(_style(), rect)
	var font := ThemeDB.fallback_font
	var points := UITextStandard.size_for(UITextStandard.Role.BODY, self, 1.0, 26) if responsive_labels else 24
	var width := maxf(1.0, rect.size.x - 12.0)
	var measured := font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, points).x
	if measured > width:
		points = maxi(1, floori(points * width / measured))
	var line := font.get_height(points)
	draw_string(font, rect.position + Vector2(6, (rect.size.y - line) * 0.5 + font.get_ascent(points)), label, HORIZONTAL_ALIGNMENT_CENTER, width, points, Color.WHITE)
	if axis:
		draw_circle(rect.get_center(), minf(rect.size.x, rect.size.y) * 0.4, Color(0.7, 0.8, 1.0, 0.2), false, 2)

func _style() -> StyleBoxFlat:
	if _style_cache == null:
		_style_cache = StyleBoxFlat.new()
		_style_cache.bg_color = Color(0.08, 0.12, 0.18, 0.65)
		_style_cache.set_corner_radius_all(14)
	return _style_cache

func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT: reset()
	if what == NOTIFICATION_RESIZED: queue_redraw()

func _exit_tree() -> void:
	reset()
