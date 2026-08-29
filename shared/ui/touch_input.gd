## UITouch — touchscreen support for every UI layer (the Android builds).
##
## The game was authored mouse-first: right-click carries actions (stance toggle, detail
## previews), hover carries information (card previews, tooltips), and button sizes assume a
## pixel-precise pointer. On a touchscreen none of those exist, so this file is the single home
## for the touch adaptations:
##
##   * `is_touch_device()` gates every behavioural difference — on a mouse-driven desktop
##     nothing here changes anything, so the desktop feel stays untouched.
##   * `LongPressTracker` maps press-and-hold to whatever a control does on right-click.
##   * `button_height()` / `min_target()` floor authored control sizes to a finger-sized
##     target (MIN_TARGET_PX) on touch devices only.
##
## Godot's default `emulate_mouse_from_touch` turns taps into left-button events, which is why
## the tracker speaks InputEventMouseButton rather than InputEventScreenTouch — one input path
## serves mouse and finger alike.
class_name UITouch
extends RefCounted

## Minimum comfortable touch-target dimension, in canvas px. The canvas is 1920x1080 keep_height;
## on a typical phone that maps ~1:1 to device pixels, where 48 px ≈ 7 mm — the accepted floor
## for a reliable finger target.
const MIN_TARGET_PX: int = 48

## Hold time before a press counts as a long-press (the touch stand-in for right-click).
const LONG_PRESS_SECONDS: float = 0.55
## Finger drift allowed during the hold; beyond this the gesture is a drag, not a long-press.
const LONG_PRESS_SLOP_PX: float = 24.0

static func is_touch_device() -> bool:
	return DisplayServer.is_touchscreen_available()

## True on platforms where the OS pointer arrow should never be drawn (touch-only environments,
## i.e. the mobile exports). A desktop machine that happens to have a touchscreen keeps its
## cursor.
static func should_hide_cursor() -> bool:
	return OS.has_feature("mobile") and DisplayServer.is_touchscreen_available()

## Floors an authored control height to the touch target minimum on touch devices; returns the
## authored value untouched everywhere else. Meant for the shared button builders, so every
## menu button grows to a tappable size in one place.
static func button_height(authored_px: int) -> int:
	return maxi(authored_px, MIN_TARGET_PX) if is_touch_device() else authored_px

## Same floor for an arbitrary dimension (arrow-button widths, stepper sizes, dropdown rows).
static func min_target(authored_px: float) -> float:
	return maxf(authored_px, float(MIN_TARGET_PX)) if is_touch_device() else authored_px


## Density floor for RAW font sizes, mirroring UITextStandard's handheld recipe (that file owns
## the same numbers for role-routed text; this is the escape hatch for the many call sites that
## hardcode `add_theme_font_size_override`). On a dense touch screen, text authored below the
## dpi-scaled floor is lifted toward it (capped so layouts survive); on a mouse desktop this is
## the identity, so wrapping an authored literal in font_px() changes nothing there.
const FONT_FLOOR_BASE_PX: float = 12.0
const FONT_FLOOR_REF_DPI: float = 230.0
const FONT_FLOOR_MAX_FACTOR: float = 2.0
const FONT_SCALE_MAX: float = 1.6
static var _font_floor_cache: float = -1.0

static func font_px(authored_px: int) -> int:
	if authored_px <= 0 or not is_touch_device():
		return authored_px
	var floor_px: float = _font_floor()
	if float(authored_px) >= floor_px:
		return authored_px
	return roundi(float(authored_px) * clampf(floor_px / float(authored_px), 1.0, FONT_SCALE_MAX))

static func _font_floor() -> float:
	if _font_floor_cache < 0.0:
		_font_floor_cache = FONT_FLOOR_BASE_PX
		var dpi: float = float(DisplayServer.screen_get_dpi())
		if dpi > 0.0:
			_font_floor_cache = FONT_FLOOR_BASE_PX \
				* clampf(dpi / FONT_FLOOR_REF_DPI, 1.0, FONT_FLOOR_MAX_FACTOR)
	return _font_floor_cache


## LongPressTracker — per-control left-press lifecycle for the touch path.
##
## The owning Control feeds it press / motion / release from `_gui_input` (and cancel from
## `mouse_exited`). When a press survives LONG_PRESS_SECONDS without drifting past the slop,
## `on_long_press` fires and the eventual `handle_release()` returns true so the caller can
## suppress its tap action — a long-press is either the right-click stand-in or a tap, never
## both.
class LongPressTracker:
	extends RefCounted

	## Fired once per qualifying hold, while the finger is still down.
	var on_long_press: Callable = Callable()

	## True from handle_press until the gesture ends (release, drift past the slop, exit, or a
	## double-click taking over). A release only counts as a tap while the press is still live.
	var _live: bool = false
	var _fired: bool = false
	var _press_pos: Vector2 = Vector2.ZERO
	## Invalidates the pending timer callback when the press it belongs to has ended.
	var _token: int = 0

	func handle_press(global_pos: Vector2) -> void:
		_live = true
		_fired = false
		_press_pos = global_pos
		_token += 1
		var my_token: int = _token
		var tree: SceneTree = Engine.get_main_loop() as SceneTree
		if tree == null:
			return
		tree.create_timer(UITouch.LONG_PRESS_SECONDS).timeout.connect(
			func() -> void: _on_deadline(my_token))

	func handle_motion(global_pos: Vector2) -> void:
		if _live and not _fired \
				and global_pos.distance_to(_press_pos) > UITouch.LONG_PRESS_SLOP_PX:
			cancel()

	## Ends the press. Returns true when the gesture was CONSUMED — the hold fired as a
	## long-press, drifted into a drag, or was cancelled — meaning the release must NOT be
	## treated as a tap. A plain short still press returns false: that is the tap.
	func handle_release() -> bool:
		var consumed: bool = _fired or not _live
		_live = false
		_fired = false
		_token += 1
		return consumed

	func cancel() -> void:
		_live = false
		_fired = false
		_token += 1

	func _on_deadline(my_token: int) -> void:
		if my_token != _token or not _live or _fired:
			return
		_fired = true
		if on_long_press.is_valid():
			on_long_press.call()
