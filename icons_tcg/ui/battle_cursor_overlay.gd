## BattleCursorOverlay — the gold keyboard/controller selector ring drawn over whichever square or
## hand card currently holds keyboard focus.
##
## It is a full-rect overlay that FOLLOWS a target Control rather than restyling it, for two reasons:
##
##   1. The board's own highlights are StyleBox overrides that `GameBoardController.clear_all_highlights()`
##      repaints wholesale every time a selection changes. A cursor painted the same way would be
##      erased by any repaint, or would have to be re-applied from a dozen call sites.
##   2. The cursor has to compose WITH those highlights — sitting on a valid spawn slot must read as
##      "this yellow slot, the one I am on", not replace the yellow. Corner brackets over the top of
##      an untouched square do that; a fifth border colour would not.
##
## It tracks the target's global rect every frame, so it rides the hand's half-second slide and any
## board resize without needing to be told.
class_name BattleCursorOverlay
extends Control

## The selector gold. Deliberately the same amber as the spawn-point readout and the card summary's
## "Spawn Cost" tile — this is the "you, the player, are acting" colour throughout the battle.
const GOLD: Color = Color("#FFC23B")

## Bracket arm length as a fraction of the shorter side of the target rect, clamped to the pixel
## bounds below so the brackets stay legible on a 60 px slot and don't swallow a 400 px hand card.
const ARM_RATIO: float = 0.28
const ARM_MIN: float = 10.0
const ARM_MAX: float = 34.0

const LINE_WIDTH: float = 4.0
## Pixels the brackets sit OUTSIDE the target rect, so the ring frames the square instead of
## covering its border.
const INSET: float = -3.0

## Seconds for one full pulse cycle. Slow enough to read as "alive" rather than flashing.
const PULSE_SECONDS: float = 1.6
const ALPHA_MIN: float = 0.55
const ALPHA_MAX: float = 1.0

## The Control being framed. Held as a plain reference and validity-checked every frame — a slot can
## be freed by a board rebuild while the cursor still points at it.
var _target: Control = null
var _pulse: float = 0.0

func _init() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	# Above the hand panel (z 10) so a cursor on a hand card is not painted over, and below the card
	# preview (z 100), which must still float over everything.
	z_index = 11
	visible = false

func _process(delta: float) -> void:
	if not is_instance_valid(_target) or not _target.is_visible_in_tree():
		if visible:
			clear()
		return
	# Redrawn every frame regardless of movement: the ring pulses, so there is no still frame to
	# save, and _draw reads the target's rect live rather than a cached copy.
	_pulse = fmod(_pulse + delta, PULSE_SECONDS)
	queue_redraw()

## Points the cursor at `target`. Passing null (or a freed node) hides it.
func set_target(target: Control) -> void:
	if target == null or not is_instance_valid(target):
		clear()
		return
	_target = target
	visible = true
	queue_redraw()

func clear() -> void:
	_target = null
	visible = false
	queue_redraw()

func has_target() -> bool:
	return is_instance_valid(_target)

func get_target() -> Control:
	return _target if is_instance_valid(_target) else null

func _draw() -> void:
	if not is_instance_valid(_target):
		return
	# The overlay is full-rect but not necessarily at the window origin; convert the target's global
	# rect into this control's local space before drawing.
	var r: Rect2 = _target.get_global_rect().grow(-INSET)
	r.position -= global_position

	var arm: float = clampf(minf(r.size.x, r.size.y) * ARM_RATIO, ARM_MIN, ARM_MAX)
	# A half-cycle sine gives a smooth there-and-back pulse with no jump at the wrap point.
	var t: float = sin(_pulse / PULSE_SECONDS * TAU) * 0.5 + 0.5
	var col: Color = GOLD
	col.a = lerpf(ALPHA_MIN, ALPHA_MAX, t)

	var l: float = r.position.x
	var t_edge: float = r.position.y
	var rr: float = r.position.x + r.size.x
	var b: float = r.position.y + r.size.y

	# Four corner brackets. Drawn as pairs of lines rather than a full rect so the square's own
	# highlight colour stays visible along the middle of each edge.
	_bracket(Vector2(l, t_edge), Vector2(arm, 0), Vector2(0, arm), col)
	_bracket(Vector2(rr, t_edge), Vector2(-arm, 0), Vector2(0, arm), col)
	_bracket(Vector2(l, b), Vector2(arm, 0), Vector2(0, -arm), col)
	_bracket(Vector2(rr, b), Vector2(-arm, 0), Vector2(0, -arm), col)

func _bracket(corner: Vector2, horizontal: Vector2, vertical: Vector2, col: Color) -> void:
	draw_line(corner, corner + horizontal, col, LINE_WIDTH)
	draw_line(corner, corner + vertical, col, LINE_WIDTH)
