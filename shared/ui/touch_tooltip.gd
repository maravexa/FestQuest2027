## TouchTooltip — the global long-press tooltip layer for touchscreen environments, plus the
## "no OS pointer on a touch-only device" rule. Registered as an autoload so every screen in
## every layer gets both without per-scene wiring; on a mouse-driven desktop it disables its
## own input processing in _ready and does nothing at all.
##
## Godot never shows native tooltips on a touchscreen (they are hover-driven), and the text
## legibility audit found dozens of info-bearing `tooltip_text` sites — battle stat popups,
## deck pillar strips, filter toggles. Rather than rebuilding each site, this layer makes ALL
## of them reachable by one gesture: press-and-hold over any Control whose tooltip_text (or an
## ancestor's) is non-empty pops the text in a floating panel by the finger.
##
## Interplay with the tiles' own long-press (HandCard / CardSlot map it to right-click): those
## tiles carry no tooltip_text, so the two gestures never both produce UI for one hold.
extends CanvasLayer

## Loaded by path, not by class_name — autoloads must not reference class_name globals (they
## compile before the global class cache is applied under --script tool runs).
const UITouchLib := preload("res://shared/ui/touch_input.gd")
const UIText := preload("res://shared/ui/text/ui_text_standard.gd")

## Seconds a shown tooltip stays up before auto-hiding (a finger can't "hover away").
const SHOW_SECONDS: float = 6.0
## Widest the tooltip panel may grow, in canvas px.
const MAX_WIDTH: float = 560.0
## Gap between the press point and the panel.
const FINGER_OFFSET: float = 28.0

var _panel: PanelContainer = null
var _label: Label = null
var _pressed: bool = false
var _press_pos: Vector2 = Vector2.ZERO
## Invalidates pending hold / auto-hide timers when the gesture or tooltip they belong to ends.
var _token: int = 0

func _ready() -> void:
	preload("res://shared/ui/overlay_host.gd").watch_inspection(self)
	layer = 120
	if UITouchLib.should_hide_cursor():
		Input.mouse_mode = Input.MOUSE_MODE_HIDDEN
	if not UITouchLib.is_touch_device():
		set_process_input(false)

func _input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb: InputEventMouseButton = event as InputEventMouseButton
		if mb.button_index != MOUSE_BUTTON_LEFT:
			return
		if mb.pressed:
			# Any new press dismisses a visible tooltip and arms a fresh hold.
			_hide_panel()
			_pressed = true
			_press_pos = mb.global_position
			_token += 1
			var my_token: int = _token
			get_tree().create_timer(UITouchLib.LONG_PRESS_SECONDS).timeout.connect(
				func() -> void: _on_hold_deadline(my_token))
		else:
			_pressed = false
			_token += 1
	elif event is InputEventMouseMotion and _pressed:
		if (event as InputEventMouseMotion).global_position.distance_to(_press_pos) > UITouchLib.LONG_PRESS_SLOP_PX:
			_pressed = false
			_token += 1

func _on_hold_deadline(my_token: int) -> void:
	if my_token != _token or not _pressed:
		return
	var hovered: Control = get_viewport().gui_get_hovered_control()
	var text: String = _tooltip_for(hovered)
	if text.is_empty():
		return
	_show_panel(text)

## Walks from the pressed control up through its Control ancestors and returns the first
## non-empty tooltip. Uses get_tooltip() so _get_tooltip overrides are honoured too.
func _tooltip_for(ctrl: Control) -> String:
	var walker: Control = ctrl
	while walker != null:
		var tip: String = walker.get_tooltip(walker.get_local_mouse_position())
		if not tip.is_empty():
			return tip
		walker = walker.get_parent() as Control
	return ""

func _show_panel(text: String) -> void:
	if _panel == null:
		_build_panel()
	_label.text = text
	_panel.visible = true
	# Measure after the text lands: reset, let the label ask for its wrapped size next frame.
	_panel.reset_size()
	await get_tree().process_frame
	if not _panel.visible:
		return
	var vp_size: Vector2 = _panel.get_viewport_rect().size
	var pos: Vector2 = _press_pos + Vector2(-_panel.size.x * 0.5, -_panel.size.y - FINGER_OFFSET)
	if pos.y < 8.0:
		pos.y = _press_pos.y + FINGER_OFFSET
	pos.x = clampf(pos.x, 8.0, maxf(8.0, vp_size.x - _panel.size.x - 8.0))
	pos.y = clampf(pos.y, 8.0, maxf(8.0, vp_size.y - _panel.size.y - 8.0))
	_panel.position = pos
	_token += 1
	var my_token: int = _token
	get_tree().create_timer(SHOW_SECONDS).timeout.connect(
		func() -> void:
			if my_token == _token:
				_hide_panel())

func cancel_floating_preview() -> void:
	_token += 1
	_pressed = false
	_hide_panel()

func _hide_panel() -> void:
	if _panel != null:
		_panel.visible = false

func _build_panel() -> void:
	_panel = PanelContainer.new()
	_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = Color(0.08, 0.08, 0.12, 0.95)
	style.border_color = Color(0.55, 0.55, 0.65, 0.9)
	style.set_border_width_all(1)
	style.set_corner_radius_all(6)
	style.set_content_margin_all(12)
	_panel.add_theme_stylebox_override("panel", style)
	_label = UIText.make_label(UIText.Role.BODY, "")
	_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_label.custom_minimum_size = Vector2(0.0, 0.0)
	_panel.add_child(_label)
	_panel.custom_minimum_size = Vector2(0.0, 0.0)
	_panel.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_panel.visible = false
	add_child(_panel)
	preload("res://shared/ui/overlay_host.gd").own(_panel, false, self, true)

## Keeps long text from growing past MAX_WIDTH: PanelContainer has no max-size, so clamp by
## enabling wrap width once the unwrapped panel would exceed it.
func _process(_delta: float) -> void:
	if _panel != null and _panel.visible and _panel.size.x > MAX_WIDTH:
		_label.custom_minimum_size.x = MAX_WIDTH - 24.0
		_panel.size.x = MAX_WIDTH
