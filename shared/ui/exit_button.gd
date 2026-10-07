## ExitButton — the corner ✕ that leaves the current screen.
##
## Every menu used to end in a full-width bottom bar whose only content was a BACK button. On a
## phone that bar cost 70–110 px of the 1080 px canvas for one control, on screens where vertical
## space is the scarcest thing there is. So back moved into the corner: one red ✕ at the TOP-RIGHT,
## in the same square family as the ProfileBar's ">_" and SOUND buttons. Floating Exit controls
## default to white on red; ProfileBar configures a red glyph and border on black.
##
## Two hosting shapes, because not every screen carries a ProfileBar:
##
##   * **In the bar** — `ProfileBar` builds one as the right-most child of its button cluster
##     whenever its `exit_action` is set. Screens with a bar get the ✕ for free; see
##     `ProfileBar.exit_action`.
##   * **Floating** — `ExitButton.make_floating(host, action)` anchors one to the host's top-right
##     corner, for screens with no ProfileBar (the bracket selector, modal-ish overlays).
##
## It is a PanelContainer rather than a Button for the same reason SoundButton is: it has to wear
## the same branded fill + border + hover treatment as its neighbours, which a themed Button cannot
## do without fighting the theme.
class_name ExitButton
extends PanelContainer

## Emitted on click, on ui_accept while focused, and on a touch tap.
signal pressed

## ProfileBar uses these red accents for its glyph and border.
const EXIT_RED: Color = Color("#E5484D")
const EXIT_RED_BRIGHT: Color = Color("#FF7B7E")

## Button chrome. Set these BEFORE add_child() — they are consumed in _ready(). The defaults match
## the ProfileBar's action geometry (3 px border, 10 px radius), with the semantic exit fill.
##
## `margin` is deliberately ONE value, not a horizontal/vertical pair: the button is a PERFECT
## SQUARE, sized to `glyph_size + 2 * margin` on both axes and pinned there with
## custom_minimum_size, so it reads as a corner button rather than a wide chip that happens to
## contain an ✕.
var fill: Color = MenuStyle.EXIT_FILL
var accent: Color = Color.WHITE
var accent_hover: Color = Color.WHITE
var border_width: int = 3
var corner_radius: int = 10
var margin: int = 14
var glyph_size: int = 48

## Fraction of the inner box the ✕ spans, and its stroke width as a fraction of the button side.
## The glyph is DRAWN (two crossing strokes), not typeset: a font's ✕ sits on a baseline inside a
## line box, which reads off-centre in a square chip and can never fill it. Drawing gives an ✕
## that is geometrically centred and reaches almost to the padding on all four corners.
## Both scale together: shrinking the span alone would keep the stroke at its old absolute width,
## so a shorter ✕ would read BOLDER rather than smaller. 10% off each keeps the glyph's proportions
## and simply buys padding between it and the border.
const GLYPH_SPAN: float = 0.846
const GLYPH_STROKE_RATIO: float = 0.126

var _glyph: XGlyph = null

## Inset from the host's top-right corner used by make_floating(), matching the ProfileBar's own
## 16 px right inset so a floating ✕ lands where a bar-hosted one would.
const FLOAT_INSET: float = 16.0


## A ✕ anchored to `host`'s top-right corner, for a screen with no ProfileBar to host one.
## Added to `host` immediately and returned so the caller can hide/re-target it later.
static func make_floating(host: Control, action: Callable, inset: float = FLOAT_INSET) -> ExitButton:
	var btn := ExitButton.new()
	btn.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	btn.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	btn.offset_right = -inset
	btn.offset_top = inset
	# Above whatever the screen draws beneath it — the ✕ must never end up under a panel.
	btn.z_index = 50
	if action.is_valid():
		btn.pressed.connect(action)
	host.add_child(btn)
	return btn


## Wires the KEYBOARD/CONTROLLER half of the exit standard: Esc / pad-B (`ui_cancel`) fires the
## same action the ✕ does, immediately — menus never confirm; only leaving the game does.
##
## The closer inserts itself as the host's FIRST child. `_unhandled_input` walks the tree in
## reverse order, so everything opened later — overlays, popups, the ProfileBar's modals — is a
## later sibling and is offered the press first; the closer fires just before the host root
## would, preserving deepest-overlay-wins. A screen that needs custom gating (the title screen's
## quit confirm, the deck builder closing its preview first) keeps its own root handler instead.
static func attach_escape(host: Control, action: Callable) -> Node:
	var closer := EscapeCloser.new()
	closer.action = action
	host.add_child(closer)
	host.move_child(closer, 0)
	return closer


## The Node behind attach_escape. Split out so hosts can free or disable it independently.
class EscapeCloser:
	extends Node

	var action: Callable = Callable()

	func _unhandled_input(event: InputEvent) -> void:
		if not event.is_action_pressed(&"ui_cancel"):
			return
		# Consumed before leaving: backing out can free the host, after which the viewport is gone.
		get_viewport().set_input_as_handled()
		if action.is_valid():
			action.call()


## A compact ✕ for a thin bar (the in-match top bar's proportions rather than the ProfileBar's).
static func make_square(size: int) -> ExitButton:
	var btn := ExitButton.new()
	btn.glyph_size = maxi(12, roundi(float(size) * 0.62))
	btn.margin = maxi(2, roundi(float(size) * 0.19))
	btn.border_width = 2
	btn.corner_radius = 4
	return btn


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	size_flags_vertical = Control.SIZE_SHRINK_CENTER
	size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	tooltip_text = "Leave this screen"
	# A perfect square, floored to a finger target on a touchscreen. Pinned on BOTH axes so the
	# containing HBox cannot stretch it into a rectangle.
	var side: float = UITouch.min_target(float(glyph_size + 2 * margin))
	custom_minimum_size = Vector2(side, side)
	add_theme_stylebox_override("panel", _style(accent))
	gui_input.connect(_on_gui_input)
	mouse_entered.connect(_on_hover.bind(true))
	mouse_exited.connect(_on_hover.bind(false))
	# Keyboard/controller reachability for a PanelContainer-based button — the same seam the
	# ProfileBar's other chips use.
	PanelButtonFocus.attach(self, _activate)

	# The ✕ is drawn, not typeset — see GLYPH_SPAN. XGlyph is a plain Control with no minimum
	# size of its own, so the square custom_minimum_size above is what decides the chip's size.
	_glyph = XGlyph.new()
	_glyph.color = accent
	add_child(_glyph)


func _style(border: Color) -> StyleBoxFlat:
	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = fill
	style.border_color = border
	style.set_border_width_all(border_width)
	style.set_corner_radius_all(corner_radius)
	# The chip's SIZE budgets glyph_size + 2*margin, but the glyph's box is inset far less than
	# `margin`: the drawn ✕ should reach almost to the border, not float in a padded middle.
	style.set_content_margin_all(maxf(4.0, float(margin) * 0.4))
	return style


func _on_gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed \
			and (event as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
		accept_event()
		_activate()


func _activate() -> void:
	# A PanelContainer is invisible to AudioMgr's global Button click hook, so the sound is played
	# here — the same thing the ProfileBar's chips do. "back" rather than "click": this control
	# always means leaving, and it should sound like the thing it replaced.
	AudioMgr.play_sfx(&"ui_back")
	pressed.emit()


func _on_hover(hovering: bool) -> void:
	var color: Color = accent_hover if hovering else accent
	var style := _style(color)
	if _glyph != null:
		_glyph.color = color
		_glyph.queue_redraw()
	if hovering and fill == MenuStyle.EXIT_FILL:
		style.bg_color = MenuStyle.EXIT_HOVER_FILL
	add_theme_stylebox_override("panel", style)


## The drawn ✕: two bold strokes crossing at the control's exact centre, spanning GLYPH_SPAN of
## the shorter side. Stroke width scales with the chip so a compact bar ✕ and the ProfileBar's
## full-size one keep the same weight.
class XGlyph:
	extends Control

	var color: Color = Color.WHITE

	func _init() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		var side: float = minf(size.x, size.y)
		if side <= 0.0:
			return
		var half: float = side * ExitButton.GLYPH_SPAN * 0.5
		var c: Vector2 = size * 0.5
		var w: float = maxf(3.0, side * ExitButton.GLYPH_STROKE_RATIO)
		draw_line(c + Vector2(-half, -half), c + Vector2(half, half), color, w, true)
		draw_line(c + Vector2(-half, half), c + Vector2(half, -half), color, w, true)

	func _notification(what: int) -> void:
		if what == NOTIFICATION_RESIZED:
			queue_redraw()
