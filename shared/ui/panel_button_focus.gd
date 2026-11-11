## PanelButtonFocus — makes a branded "panel button" reachable from a keyboard or controller.
##
## The game builds most of its distinctive buttons as a PanelContainer plus a `gui_input` handler
## rather than as a Button, because a themed Button cannot carry the branded fill + border + hover
## treatment without fighting the theme (see the note at the top of shared/ui/sound_button.gd). The
## cost of that choice is invisible until you put the mouse down: a bare Control defaults to
## FOCUS_NONE, and a handler that only reads InputEventMouseButton has no keyboard path at all. Every
## one of those buttons was unreachable without a mouse.
##
## Attaching this to a host Control fixes all three halves of the problem at once:
##
##   * sets the host focusable, so Godot's own directional focus walk can reach it;
##   * activates it on the ui_accept action, so the same key/pad button that presses a real Button
##     presses this one;
##   * draws a focus ring, because a focusable control the player cannot SEE the focus on is not
##     meaningfully navigable.
##
## It is deliberately an overlay child rather than a stylebox swap: the host's panel stylebox is
## already carrying brand + hover state and is rebuilt by its owner on every hover, so a focus ring
## painted into it would be erased by the next mouse move.
##
## `make_children_mouse_passthrough()` solves the MOUSE half of the same problem and so lives here
## too: a composite panel only receives its own clicks while its children decline them.
class_name PanelButtonFocus
extends Control

## Focus ring colour. The same amber the battle's keyboard cursor uses — "this is where the keyboard
## is" should be one colour across the game.
const RING_COLOR: Color = Color("#FFC23B")
const RING_WIDTH: float = 3.0
## Pixels the ring sits outside the host's rect, so it frames the button rather than covering its
## own border.
const RING_GROW: float = 3.0

var _host: Control = null
var _on_activate: Callable = Callable()

## Makes `host` behave like a focusable button and returns the ring overlay (rarely needed — the
## helper wires itself up). `on_activate` is called with no arguments when the button is triggered
## from the keyboard; the host keeps its own mouse handler unchanged.
##
## Safe to call twice on the same host: the second call is a no-op rather than a second ring.
static func attach(host: Control, on_activate: Callable) -> PanelButtonFocus:
	if host == null or not is_instance_valid(host):
		return null
	for child: Node in host.get_children():
		if child is PanelButtonFocus:
			return child as PanelButtonFocus
	var ring := PanelButtonFocus.new()
	ring._host = host
	ring._on_activate = on_activate
	host.focus_mode = Control.FOCUS_ALL
	host.add_child(ring)
	return ring


## Recursively sets every child Control under `root` (the root itself excepted) to
## MOUSE_FILTER_IGNORE, so the root is the sole receiver of the mouse events over its own rect.
## Call in _ready() on a composite tile whose whole face should click as one button.
static func make_children_mouse_passthrough(root: Control) -> void:
	if root == null or not is_instance_valid(root):
		return
	_passthrough_node(root, root)

static func _passthrough_node(node: Node, root: Control) -> void:
	for child: Node in node.get_children():
		if child is Control and child != root:
			(child as Control).mouse_filter = Control.MOUSE_FILTER_IGNORE
		_passthrough_node(child, root)


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	# Above the host's own content so the ring is never hidden behind a glyph or label.
	z_index = 1
	visible = false


func _ready() -> void:
	preload("res://shared/ui/menu_input_defaults.gd").ensure_pad_defaults()
	set_anchors_preset(Control.PRESET_FULL_RECT)
	if _host == null:
		return
	_host.focus_entered.connect(_on_focus_changed.bind(true))
	_host.focus_exited.connect(_on_focus_changed.bind(false))
	# Godot routes key events to the FOCUSED control's gui_input, so this is the same channel the
	# host already uses for its mouse clicks — no separate _input hook, and nothing fires while the
	# button is not focused.
	_host.gui_input.connect(_on_host_gui_input)


func _on_focus_changed(focused: bool) -> void:
	visible = focused
	queue_redraw()


func _on_host_gui_input(event: InputEvent) -> void:
	if not event.is_action_pressed(&"ui_accept"):
		return
	if _on_activate.is_valid():
		_on_activate.call()
	_host.accept_event()


func _draw() -> void:
	if _host == null or not is_instance_valid(_host):
		return
	var r: Rect2 = Rect2(Vector2.ZERO, size).grow(RING_GROW)
	draw_rect(r, RING_COLOR, false, RING_WIDTH)
	# A second, dimmer pass just inside the first keeps the ring legible against both the light
	# parchment board theme and the dark cyber one without needing to know which is active.
	var inner: Color = RING_COLOR
	inner.a = 0.35
	draw_rect(r.grow(-RING_WIDTH), inner, false, 1.0)
