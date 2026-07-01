## AimCrosshair — a tiny centre-screen aiming reticle for the overworld combat modes.
##
## Shape signals the active mode: a small CIRCLE while in magic mode (the Mage Staff is equipped), a
## TRIANGLE while in melee / combat (sword) mode, and a PLUS-SIGN crosshair while a ranged weapon (bow /
## firearm) is equipped. MODE_NONE hides it (menus, build mode, mounts, swim, non-orbit cameras).
## PlayerController decides the mode each frame; OverworldHUD feeds it here.
##
## Drawn in code (no texture) so it stays crisp at any resolution and needs no asset import.
class_name AimCrosshair
extends Control

const MODE_NONE: int = 0
const MODE_MAGIC: int = 1     # small circle
const MODE_COMBAT: int = 2    # triangle
const MODE_RANGED: int = 3    # plus-sign crosshair

## Reticle size + look (world-agnostic screen pixels).
const RADIUS: float = 8.0             # circle radius / triangle half-extent
const LINE_WIDTH: float = 2.0
const DOT_RADIUS: float = 1.5
const MAGIC_COLOR: Color = Color(0.72, 0.5, 1.0, 0.9)    # spell purple, readable on the toon world
const COMBAT_COLOR: Color = Color(1.0, 1.0, 1.0, 0.85)   # plain white
const RANGED_COLOR: Color = Color(1.0, 0.85, 0.25, 0.95) # marksman amber/gold
const RANGED_GAP: float = 2.5                            # centre gap of the plus, in pixels
const CIRCLE_SEGMENTS: int = 24

var _mode: int = MODE_NONE


func _ready() -> void:
	# Fill the screen and never eat mouse events — we only draw a mark at the centre.
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	visible = false


## Sets the reticle mode; redraws only on an actual change. MODE_NONE hides the reticle entirely.
func set_mode(mode: int) -> void:
	if mode == _mode:
		return
	_mode = mode
	visible = _mode != MODE_NONE
	queue_redraw()


func _process(_delta: float) -> void:
	# Keep the mark centred even if the window resizes (cheap — a few line segments). Only while shown.
	if visible:
		queue_redraw()


func _draw() -> void:
	# Draw at the live viewport centre (robust regardless of this control's own resolved size).
	var c: Vector2 = get_viewport_rect().size * 0.5
	match _mode:
		MODE_MAGIC:
			draw_arc(c, RADIUS, 0.0, TAU, CIRCLE_SEGMENTS, MAGIC_COLOR, LINE_WIDTH, true)
			draw_circle(c, DOT_RADIUS, MAGIC_COLOR)
		MODE_COMBAT:
			# An upward-pointing triangle outline (closed polyline).
			var top: Vector2 = c + Vector2(0.0, -RADIUS)
			var bl: Vector2 = c + Vector2(-RADIUS * 0.9, RADIUS * 0.7)
			var br: Vector2 = c + Vector2(RADIUS * 0.9, RADIUS * 0.7)
			draw_polyline(PackedVector2Array([top, bl, br, top]), COMBAT_COLOR, LINE_WIDTH, true)
			draw_circle(c, DOT_RADIUS, COMBAT_COLOR)
		MODE_RANGED:
			# A precise plus-sign crosshair: four arms with a small centre gap + a dot.
			draw_line(c + Vector2(-RADIUS, 0.0), c + Vector2(-RANGED_GAP, 0.0), RANGED_COLOR, LINE_WIDTH, true)
			draw_line(c + Vector2(RANGED_GAP, 0.0), c + Vector2(RADIUS, 0.0), RANGED_COLOR, LINE_WIDTH, true)
			draw_line(c + Vector2(0.0, -RADIUS), c + Vector2(0.0, -RANGED_GAP), RANGED_COLOR, LINE_WIDTH, true)
			draw_line(c + Vector2(0.0, RANGED_GAP), c + Vector2(0.0, RADIUS), RANGED_COLOR, LINE_WIDTH, true)
			draw_circle(c, DOT_RADIUS, RANGED_COLOR)
