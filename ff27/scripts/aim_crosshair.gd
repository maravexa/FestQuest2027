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

## The primary reticle = the RIGHT hand (left-mouse) mode; the secondary = the LEFT hand (right-mouse) mode.
## For a mixed loadout both are drawn CONCENTRICALLY over each other (the shapes are distinct primitives —
## a circle, a triangle, a plus — so they read cleanly layered rather than side by side).
var _mode: int = MODE_NONE
var _secondary: int = MODE_NONE

## Reload-progress donut + dry-fire X state (fed by OverworldHUD from the equipped ranged weapon).
var _reload_progress: float = 0.0    # 0..1 while reloading
var _reloading: bool = false
var _dry_fire_flash: float = 0.0     # seconds of red-X remaining after a dry fire / misfire
## Widowmaker fuse: a RED, REVERSED donut (starts full, drains to empty as the fuse burns down) shown while
## a hand-cannon fuse is armed. `_fuse_progress` is 1→0 (remaining fraction).
var _fuse_progress: float = 0.0
var _fusing: bool = false

## Reload donut geometry (a ring just outside the reticle) and the dry-fire flash.
const RELOAD_RING_RADIUS: float = 15.0
const RELOAD_RING_WIDTH: float = 2.5
const RELOAD_RING_BG: Color = Color(1.0, 1.0, 1.0, 0.18)
const RELOAD_RING_FG: Color = Color(1.0, 0.85, 0.25, 0.95)   # marksman amber, matches the ranged reticle
const DRY_FIRE_FLASH_TIME: float = 0.5
const DRY_FIRE_COLOR: Color = Color(1.0, 0.2, 0.2, 0.95)
const DRY_FIRE_X_RADIUS: float = 9.0
## The armed-fuse donut is drawn thicker + red so the countdown reads as a warning, distinct from the amber
## reload ring.
const FUSE_RING_WIDTH: float = 3.5
const FUSE_RING_COLOR: Color = Color(1.0, 0.15, 0.1, 0.95)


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


## Feeds the reload state each frame: `progress` is 0..1 (0 = just started, 1 = done), `reloading` gates
## whether the donut ring shows at all.
func set_reload(progress: float, reloading: bool) -> void:
	_reload_progress = clampf(progress, 0.0, 1.0)
	_reloading = reloading


## Feeds the Widowmaker fuse state: `progress` is the REMAINING fraction 1→0 (drawn as a draining red ring);
## `active` gates whether the fuse ring shows at all.
func set_fuse(progress: float, active: bool) -> void:
	_fuse_progress = clampf(progress, 0.0, 1.0)
	_fusing = active


## Pulses the red dry-fire X (a click on an empty chamber / a misfire — the gun didn't go off).
func flash_dry_fire() -> void:
	_dry_fire_flash = DRY_FIRE_FLASH_TIME


func _process(delta: float) -> void:
	if _dry_fire_flash > 0.0:
		_dry_fire_flash = maxf(_dry_fire_flash - delta, 0.0)
	# Keep the mark centred even if the window resizes (cheap — a few line segments). Only while shown.
	if visible:
		queue_redraw()


func _draw() -> void:
	# Draw at the live viewport centre (robust regardless of this control's own resolved size).
	var c: Vector2 = get_viewport_rect().size * 0.5
	_draw_reticle(c, _mode, 1.0)
	# The off-hand's mode is LAYERED concentrically over the primary (not offset beside it): the shapes are
	# distinct primitives (circle / triangle / plus) so a mixed loadout reads as one stacked reticle.
	if _secondary != MODE_NONE and _secondary != _mode:
		_draw_reticle(c, _secondary, 1.0)
	# Reload-progress donut: a faint full ring with a bright arc sweeping clockwise from 12 o'clock as the
	# reload completes.
	if _reloading:
		draw_arc(c, RELOAD_RING_RADIUS, 0.0, TAU, CIRCLE_SEGMENTS, RELOAD_RING_BG, RELOAD_RING_WIDTH, true)
		if _reload_progress > 0.0:
			var start: float = -PI * 0.5   # 12 o'clock
			draw_arc(c, RELOAD_RING_RADIUS, start, start + TAU * _reload_progress, CIRCLE_SEGMENTS,
					RELOAD_RING_FG, RELOAD_RING_WIDTH, true)
	# Widowmaker fuse: a RED, REVERSED donut — full ring at arm, draining clockwise from 12 o'clock to
	# nothing as the fuse burns down (the opposite sweep to the amber reload donut). Warns the shot is coming.
	if _fusing and _fuse_progress > 0.0:
		draw_arc(c, RELOAD_RING_RADIUS, 0.0, TAU, CIRCLE_SEGMENTS, RELOAD_RING_BG, FUSE_RING_WIDTH, true)
		var fstart: float = -PI * 0.5   # 12 o'clock
		draw_arc(c, RELOAD_RING_RADIUS, fstart, fstart + TAU * _fuse_progress, CIRCLE_SEGMENTS,
				FUSE_RING_COLOR, FUSE_RING_WIDTH, true)
	# Dry-fire: a red X over the reticle while the flash lasts (the gun clicked empty / misfired).
	if _dry_fire_flash > 0.0:
		var a: float = clampf(_dry_fire_flash / DRY_FIRE_FLASH_TIME, 0.0, 1.0)
		var col: Color = Color(DRY_FIRE_COLOR.r, DRY_FIRE_COLOR.g, DRY_FIRE_COLOR.b, DRY_FIRE_COLOR.a * a)
		var d: float = DRY_FIRE_X_RADIUS
		draw_line(c + Vector2(-d, -d), c + Vector2(d, d), col, LINE_WIDTH * 1.5, true)
		draw_line(c + Vector2(d, -d), c + Vector2(-d, d), col, LINE_WIDTH * 1.5, true)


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
