## ShopEditorToggle — the small square chip in the TOP-RIGHT corner of the Shop's card-detail view
## that swaps the Shop between browsing and CARD EDITOR mode.
##
## One control with two faces: a GREEN GEAR while the Shop is browsing ("open the editor"), and a
## RED ✕ while the editor is open ("back to the Shop"). Both sit on the same black translucent
## rounded square, so the chip stays put and only its glyph changes — the corner never reflows.
##
## BOTH GLYPHS ARE DRAWN, NOT TYPESET, and that is deliberate on two counts:
##   - Coverage. The packaged symbol subsets (tools/build_symbol_fonts.py) carry ✕ but NOT ⚙
##     (U+2699). A typeset gear renders as a hex box in the web build, which is exactly the class of
##     bug docs/TEXT_LEGIBILITY_AUDIT.md's symbol-font rule exists to prevent. Drawing needs no font.
##   - Centring. A font glyph sits on a baseline inside a line box, so it reads off-centre in a
##     square chip and can never fill it — the same reasoning shared/ui/exit_button.gd records for
##     drawing its ✕ rather than setting it as text.
##
## Extends Button (rather than drawing on a bare Control) so it inherits focus, ui_accept activation
## and hover for free: the chip is reachable by keyboard and controller without any extra wiring.
class_name ShopEditorToggle
extends Button

## Emitted when the chip is pressed. The host decides what the mode switch means; this control only
## reports the click and renders the face it was told to.
signal toggled_editor(want_editor: bool)

## Chip side length before the touch floor is applied. UITouch.min_target lifts it on a touch device.
const BASE_SIDE: float = 34.0

## Fraction of the chip the glyph spans, leaving a margin so neither face touches the rounded edge.
const GLYPH_SPAN: float = 0.60

const BG_COLOR: Color = Color(0.0, 0.0, 0.0, 0.55)
const BG_COLOR_HOVER: Color = Color(0.0, 0.0, 0.0, 0.75)
const CORNER_RADIUS: float = 6.0

const GEAR_COLOR: Color = Color("#3FD46A")
const GEAR_COLOR_HOVER: Color = Color("#6BE88F")
const CLOSE_COLOR: Color = Color("#E5484D")
const CLOSE_COLOR_HOVER: Color = Color("#FF6B70")

## Gear geometry: an annulus (drawn as a stroked arc so the hub reads as a hole without having to
## match the translucent background colour) plus this many radial teeth around it.
const GEAR_TEETH: int = 8
const GEAR_RING_RADIUS: float = 0.30
const GEAR_RING_WIDTH: float = 0.16
const GEAR_TOOTH_LENGTH: float = 0.16
const GEAR_TOOTH_HALF_WIDTH: float = 0.10

## Which face to draw. false = green gear (enter the editor); true = red ✕ (return to the Shop).
var editor_mode: bool = false:
	set(value):
		if editor_mode == value:
			return
		editor_mode = value
		_sync_hint()
		queue_redraw()

var _hovering: bool = false


func _ready() -> void:
	flat = true
	focus_mode = Control.FOCUS_ALL
	mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	var side: float = UITouch.min_target(BASE_SIDE)
	custom_minimum_size = Vector2(side, side)
	# The chip is parented to a bare Control (so its corner anchoring survives — see the Shop's
	# preview wrapper), and a bare Control does not size its children. Take the minimum size directly.
	size = Vector2(side, side)
	_sync_hint()
	mouse_entered.connect(_on_hover_changed.bind(true))
	mouse_exited.connect(_on_hover_changed.bind(false))
	focus_entered.connect(_on_hover_changed.bind(true))
	focus_exited.connect(_on_hover_changed.bind(false))
	pressed.connect(func() -> void: toggled_editor.emit(not editor_mode))


func _on_hover_changed(hovering: bool) -> void:
	_hovering = hovering
	queue_redraw()


## The tooltip is the only text this control carries, so TouchTooltip serves it on long-press and a
## mouse user gets it on hover — the chip itself is wordless by design.
func _sync_hint() -> void:
	tooltip_text = "Close the Card Editor and return to the Shop" if editor_mode \
		else "Open the Card Editor for this card"


func _draw() -> void:
	var box: Rect2 = Rect2(Vector2.ZERO, size)
	var bg: Color = BG_COLOR_HOVER if _hovering else BG_COLOR
	draw_style_box(_chip_style(bg), box)

	var center: Vector2 = size * 0.5
	var span: float = minf(size.x, size.y) * GLYPH_SPAN
	if editor_mode:
		_draw_close(center, span)
	else:
		_draw_gear(center, span)


## The black translucent rounded square both faces sit on.
func _chip_style(bg: Color) -> StyleBoxFlat:
	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = bg
	style.set_corner_radius_all(int(CORNER_RADIUS))
	return style


## A gear: a stroked ring (so the hub is a real hole rather than a colour-matched disc) with
## trapezoidal teeth stepped evenly around it.
func _draw_gear(center: Vector2, span: float) -> void:
	var color: Color = GEAR_COLOR_HOVER if _hovering else GEAR_COLOR
	var ring_radius: float = span * GEAR_RING_RADIUS
	var ring_width: float = maxf(span * GEAR_RING_WIDTH, 1.5)
	draw_arc(center, ring_radius, 0.0, TAU, 28, color, ring_width, true)

	var tooth_inner: float = ring_radius + ring_width * 0.35
	var tooth_outer: float = tooth_inner + span * GEAR_TOOTH_LENGTH
	var half_width: float = span * GEAR_TOOTH_HALF_WIDTH
	for i: int in range(GEAR_TEETH):
		var angle: float = TAU * float(i) / float(GEAR_TEETH)
		var radial: Vector2 = Vector2(cos(angle), sin(angle))
		var lateral: Vector2 = Vector2(-radial.y, radial.x) * half_width
		# Tapered outward so it reads as a gear tooth rather than a spoke.
		var points: PackedVector2Array = PackedVector2Array([
			center + radial * tooth_inner + lateral,
			center + radial * tooth_inner - lateral,
			center + radial * tooth_outer - lateral * 0.62,
			center + radial * tooth_outer + lateral * 0.62,
		])
		draw_colored_polygon(points, color)


## Two crossing strokes, matching the unified red ✕ back control (shared/ui/exit_button.gd).
func _draw_close(center: Vector2, span: float) -> void:
	var color: Color = CLOSE_COLOR_HOVER if _hovering else CLOSE_COLOR
	var arm: float = span * 0.42
	var width: float = maxf(span * 0.14, 2.0)
	draw_line(center - Vector2(arm, arm), center + Vector2(arm, arm), color, width, true)
	draw_line(center - Vector2(arm, -arm), center + Vector2(arm, -arm), color, width, true)
