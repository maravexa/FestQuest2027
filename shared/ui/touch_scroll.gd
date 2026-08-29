## TouchScroll — two-finger swipe scrolling for touchscreen environments (the Android builds).
##
## Godot's ScrollContainer only pans on unconsumed single-finger drags, and nearly every tile /
## button in these menus consumes its pointer events (MOUSE_FILTER_STOP), so lists full of
## interactive tiles cannot be swiped at all on a touchscreen. Rather than fight each tile's
## event handling, this autoload implements a TWO-finger pan: put two fingers anywhere inside a
## scrollable region and drag. One finger stays the tap / long-press pointer; two fingers always
## mean scroll.
##
## Index-0 touch keeps flowing to the GUI unchanged — the tiles' own drift-cancel then
## suppresses their tap while the fingers move — but index>=1 touches are consumed here whenever
## two or more fingers are down, so the second finger never presses a button of its own.
##
## Scroll targets are resolved from the control under the pointer, walking up to the nearest
## ScrollContainer (or any control exposing get_v_scroll_bar(): RichTextLabel, ItemList, Tree).
## Registered as an autoload; on a non-touch device it disables its own input processing.
extends Node

const UITouchLib := preload("res://shared/ui/touch_input.gd")

var _touch_points: Dictionary = {}   ## touch index -> last known position (canvas coords)
var _pan_target: Control = null      ## resolved scrollable under the fingers; null = no pan

func _ready() -> void:
	if not UITouchLib.is_touch_device():
		set_process_input(false)

func _input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		var st: InputEventScreenTouch = event as InputEventScreenTouch
		if st.pressed:
			_touch_points[st.index] = st.position
			# The pan target is locked when the second finger lands, from wherever the GUI's
			# pointer currently is — both fingers are over the list being scrolled.
			if _touch_points.size() == 2:
				_pan_target = _scrollable_under_pointer()
		else:
			_touch_points.erase(st.index)
			if _touch_points.size() < 2:
				_pan_target = null
		if st.index > 0 and _touch_points.size() >= 1:
			get_viewport().set_input_as_handled()
	elif event is InputEventScreenDrag:
		var sd: InputEventScreenDrag = event as InputEventScreenDrag
		if _touch_points.has(sd.index):
			_touch_points[sd.index] = sd.position
		if _touch_points.size() >= 2 and is_instance_valid(_pan_target):
			# Each finger's drag contributes half, so the pan follows the gesture's midpoint
			# and doesn't double-speed when both fingers report the same motion.
			_apply_scroll(sd.relative * 0.5)
		if sd.index > 0:
			get_viewport().set_input_as_handled()

## The nearest scrollable ancestor of the control the GUI pointer is over, or null.
func _scrollable_under_pointer() -> Control:
	var ctrl: Control = get_viewport().gui_get_hovered_control()
	while ctrl != null:
		if ctrl is ScrollContainer:
			var sc: ScrollContainer = ctrl as ScrollContainer
			# Only a container that actually overflows is a pan target; otherwise keep
			# walking so a full-size inner container doesn't shadow the scrolling outer one.
			var inner: Vector2 = _content_size(sc)
			if inner.y > sc.size.y + 1.0 or inner.x > sc.size.x + 1.0:
				return sc
		elif ctrl.has_method("get_v_scroll_bar"):
			return ctrl
		ctrl = ctrl.get_parent() as Control
	return null

## The combined minimum size of a ScrollContainer's content children.
func _content_size(sc: ScrollContainer) -> Vector2:
	var biggest: Vector2 = Vector2.ZERO
	for child: Node in sc.get_children():
		if child is Control and not (child is ScrollBar):
			var c: Control = child as Control
			biggest = biggest.max(c.size)
	return biggest

func _apply_scroll(delta: Vector2) -> void:
	if _pan_target is ScrollContainer:
		var sc: ScrollContainer = _pan_target as ScrollContainer
		sc.scroll_vertical -= roundi(delta.y)
		sc.scroll_horizontal -= roundi(delta.x)
		return
	var bar: VScrollBar = _pan_target.call("get_v_scroll_bar") as VScrollBar
	if bar != null and bar.visible:
		bar.value -= delta.y
