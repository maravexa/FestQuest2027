## TouchScroll — single-finger swipe scrolling for touchscreen environments (the Android builds).
##
## Godot's ScrollContainer only pans on unconsumed single-finger drags, and nearly every tile /
## button in these menus consumes its pointer events (MOUSE_FILTER_STOP), so lists full of
## interactive tiles cannot be swiped at all on a touchscreen. Rather than give every mini-game
## its own workaround, this autoload pans the nearest scrollable under the first finger. Press and
## release still flow to the GUI unchanged, so a still gesture remains a tap / long-press and the
## controls' existing drift cancellation suppresses a tap once that finger moves.
##
## Additional fingers are consumed only while a scrollable owns the gesture. Controls with
## owns_touch_gestures retain every finger, including pinch releases.
##
## Scroll targets are resolved from the control under the pointer, walking up to the nearest
## ScrollContainer (or any control exposing get_v_scroll_bar(): RichTextLabel, ItemList, Tree).
## Registered as an autoload; on a non-touch device it disables its own input processing.
extends Node

const UITouchLib := preload("res://shared/ui/touch_input.gd")

var _active_touch_index: int = -1  ## first finger in the current gesture; -1 = none
var _pan_target: Control = null     ## scrollable locked when the active finger first drags
## The GUI hover owner is updated after `_input` sees the initial touch. Resolve on the first drag,
## when it is guaranteed to describe the active finger, and never retarget during that gesture.
var _pan_target_resolved: bool = false

func _ready() -> void:
	if not UITouchLib.is_touch_device():
		set_process_input(false)

func _input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		var st: InputEventScreenTouch = event as InputEventScreenTouch
		if st.pressed:
			if _active_touch_index < 0:
				_active_touch_index = st.index
				_pan_target = null
				_pan_target_resolved = false
			else:
				if not _pan_target_resolved:
					_pan_target = _scrollable_under_pointer(); _pan_target_resolved = true
				if is_instance_valid(_pan_target): get_viewport().set_input_as_handled()
		elif st.index == _active_touch_index:
			_active_touch_index = -1
			_pan_target = null
			_pan_target_resolved = false
		else:
			# Only consume secondary fingers owned by this scrolling gesture.
			if is_instance_valid(_pan_target): get_viewport().set_input_as_handled()
	elif event is InputEventScreenDrag:
		var sd: InputEventScreenDrag = event as InputEventScreenDrag
		if sd.index == _active_touch_index:
			if not _pan_target_resolved:
				# By the first drag, touch-to-mouse emulation has updated the GUI hover owner to
				# the pressed control. Lock once so crossing nested children cannot retarget.
				_pan_target = _scrollable_under_pointer()
				_pan_target_resolved = true
			if is_instance_valid(_pan_target):
				# One physical finger maps one-for-one to content movement. Leave the event
				# unhandled so the pressed tile also receives motion and cancels its tap/hold.
				_apply_scroll(sd.relative)
			else:
				_pan_target = null
		else:
			# Only the first finger owns this gesture. Consuming later drags keeps multi-touch
			# from activating unrelated controls while preserving one consistent scroll speed.
			if is_instance_valid(_pan_target): get_viewport().set_input_as_handled()

## The nearest scrollable ancestor of the control the GUI pointer is over, or null.
func _scrollable_under_pointer() -> Control:
	var ctrl: Control = get_viewport().gui_get_hovered_control()
	while ctrl != null:
		if bool(ctrl.get_meta("owns_touch_gestures", false)): return null
		if ctrl is ScrollContainer:
			var sc: ScrollContainer = ctrl as ScrollContainer
			# Only a container that actually overflows is a pan target; otherwise keep
			# walking so a full-size inner container doesn't shadow the scrolling outer one.
			var inner: Vector2 = _content_size(sc)
			if sc.vertical_scroll_mode != ScrollContainer.SCROLL_MODE_DISABLED and inner.y > sc.size.y + 1.0 or sc.horizontal_scroll_mode != ScrollContainer.SCROLL_MODE_DISABLED and inner.x > sc.size.x + 1.0:
				return sc
		elif ctrl.has_method("get_v_scroll_bar"):
			var bar: VScrollBar = ctrl.call("get_v_scroll_bar")
			if bar != null and bar.visible and bar.max_value > bar.page:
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
	if _pan_target.has_method("get_v_scroll_bar"):
		var vbar: VScrollBar = _pan_target.call("get_v_scroll_bar") as VScrollBar
		if vbar != null and vbar.visible:
			vbar.value -= delta.y
	if _pan_target.has_method("get_h_scroll_bar"):
		var hbar: HScrollBar = _pan_target.call("get_h_scroll_bar") as HScrollBar
		if hbar != null and hbar.visible:
			hbar.value -= delta.x
