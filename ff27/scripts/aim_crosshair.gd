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

## The primary reticle = the RIGHT hand (left-mouse) mode; the secondary = the LEFT hand (right-mouse) mode,
## drawn smaller and offset when it differs. Independent per hand so a pistol-right + spell-left loadout
## shows a plus with a small circle beside it.
var _mode: int = MODE_NONE
var _secondary: int = MODE_NONE

## The secondary reticle's scale + offset from centre (lower-right).
const SECONDARY_SCALE: float = 0.62
const SECONDARY_OFFSET: Vector2 = Vector2(18.0, 14.0)


func _ready() -> void:
	# Fill the screen and never eat mouse events — we only draw a mark at the centre.
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	visible = false


## Sets the single (primary) reticle mode — kept for callers that don't distinguish hands.
func set_mode(mode: int) -> void:
	set_modes(mode, MODE_NONE)


## Sets the primary (right-hand) + secondary (left-hand) reticle modes; redraws only on a change. Both
## MODE_NONE hides the reticle entirely.
func set_modes(primary: int, secondary: int) -> void:
	if primary == _mode and secondary == _secondary:
		return
	_mode = primary
	_secondary = secondary
	visible = _mode != MODE_NONE or _secondary != MODE_NONE
	queue_redraw()


func _process(_delta: float) -> void:
	# Keep the mark centred even if the window resizes (cheap — a few line segments). Only while shown.
	if visible:
		queue_redraw()


func _draw() -> void:
	# Draw at the live viewport centre (robust regardless of this control's own resolved size).
	var c: Vector2 = get_viewport_rect().size * 0.5
	_draw_reticle(c, _mode, 1.0)
	# The off-hand's mode, smaller + offset, only when it differs from NONE (a shield/empty off hand shows none).
	if _secondary != MODE_NONE:
		_draw_reticle(c + SECONDARY_OFFSET, _secondary, SECONDARY_SCALE)


## Draws one reticle of `mode` centred at `c`, scaled by `s` (1.0 = full size). Shared by primary + secondary.
func _draw_reticle(c: Vector2, mode: int, s: float) -> void:
	var r: float = RADIUS * s
	var lw: float = LINE_WIDTH * s
	var dot: float = DOT_RADIUS * s
	match mode:
		MODE_MAGIC:
			draw_arc(c, r, 0.0, TAU, CIRCLE_SEGMENTS, MAGIC_COLOR, lw, true)
			draw_circle(c, dot, MAGIC_COLOR)
		MODE_COMBAT:
			# An upward-pointing triangle outline (closed polyline).
			var top: Vector2 = c + Vector2(0.0, -r)
			var bl: Vector2 = c + Vector2(-r * 0.9, r * 0.7)
			var br: Vector2 = c + Vector2(r * 0.9, r * 0.7)
			draw_polyline(PackedVector2Array([top, bl, br, top]), COMBAT_COLOR, lw, true)
			draw_circle(c, dot, COMBAT_COLOR)
		MODE_RANGED:
			# A precise plus-sign crosshair: four arms with a small centre gap + a dot.
			var gap: float = RANGED_GAP * s
			draw_line(c + Vector2(-r, 0.0), c + Vector2(-gap, 0.0), RANGED_COLOR, lw, true)
			draw_line(c + Vector2(gap, 0.0), c + Vector2(r, 0.0), RANGED_COLOR, lw, true)
			draw_line(c + Vector2(0.0, -r), c + Vector2(0.0, -gap), RANGED_COLOR, lw, true)
			draw_line(c + Vector2(0.0, gap), c + Vector2(0.0, r), RANGED_COLOR, lw, true)
			draw_circle(c, dot, RANGED_COLOR)
