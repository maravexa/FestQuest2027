## probe_shop_scale — headless gate for the shop card grid's tile sizing (CardBrowserController).
##
## Run: `godot --headless tools/probe_shop_scale.tscn`.
##
## THE BUG THIS GUARDS. The deck builder / shop builds its whole screen synchronously inside
## `_ready()`, before any layout pass, so `set_target_columns()` measures a zero-width scroll
## container, bails, and leaves `_card_size` at its authored 240×340 default. Correction used to
## rest ENTIRELY on the scroll container's `resized` firing later. On Android — where the surface
## size settles on its own schedule after startup — that single-shot promise was not kept, and the
## shop opened at the wrong scale until a card click forced a scroll + rebind.
##
## So case B below is the real test: it DISCONNECTS the resized signal after setup, reproducing
## "the correcting signal never comes", and requires the tile size to settle anyway (the _process
## retry). Case A is the ordinary path, and case C is a resize afterwards.
extends Node

## Widths the grid is given, and the column count the shop asks for.
const GRID_WIDTHS: Array[float] = [1200.0, 760.0, 420.0]
const TARGET_COLUMNS: int = 4
## The authored default the browser starts at — the value the bug left in place.
const DEFAULT_TILE_W: float = 240.0

var _failures: int = 0
var _checks: int = 0


func _ready() -> void:
	_run.call_deferred()


func _check(ok: bool, label: String, detail: String = "") -> void:
	_checks += 1
	if not ok:
		_failures += 1
	print("%s  %s%s" % ["PASS" if ok else "FAIL", label, ("  — " + detail) if detail != "" else ""])


## The tile width the browser SHOULD land on for a grid of `width`, mirroring _recompute_card_size.
static func _expected_tile_w(width: float) -> float:
	var usable: float = width - 16.0 - 8.0 * float(TARGET_COLUMNS - 1)
	return maxf(floorf(usable / float(TARGET_COLUMNS)), 60.0)


## Builds a browser inside a fixed-size host the way the deck builder does: added to the tree and
## handed set_target_columns() in the SAME frame, before any layout pass has run.
func _build_browser(width: float) -> Dictionary:
	var host: Control = Control.new()
	host.size = Vector2(width, 800.0)
	host.custom_minimum_size = Vector2(width, 800.0)
	add_child(host)

	var scene: PackedScene = load("res://icons_tcg/ui/card_browser.tscn")
	var browser: CardBrowserController = scene.instantiate()
	browser.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	host.add_child(browser)
	# The shop's call, made before the first layout pass — exactly as _set_active_tab does.
	browser.set_target_columns(TARGET_COLUMNS)
	return {"host": host, "browser": browser}


func _run() -> void:
	for width: float in GRID_WIDTHS:
		await _case_normal(width)
		await _case_signal_never_fires(width)
	await _case_resize_after_settle()

	print("\n%d checks, %d failures" % [_checks, _failures])
	print("RESULT: %s" % ("PASS" if _failures == 0 else "FAIL"))
	get_tree().quit(1 if _failures > 0 else 0)


## A: the ordinary path — layout happens, the tile size lands on the width-derived value.
func _case_normal(width: float) -> void:
	var bundle: Dictionary = _build_browser(width)
	var browser: CardBrowserController = bundle["browser"]
	for i: int in range(6):
		await get_tree().process_frame
	var want: float = _expected_tile_w(browser._card_grid_scroll.size.x)
	_check(browser._card_size_settled, "w=%.0f settles" % width)
	_check(is_equal_approx(browser._card_size.x, want),
		"w=%.0f tile width derived from the grid" % width,
		"got %.0f want %.0f" % [browser._card_size.x, want])
	_check(not is_equal_approx(browser._card_size.x, DEFAULT_TILE_W),
		"w=%.0f left the 240px authored default" % width,
		"got %.0f" % browser._card_size.x)
	(bundle["host"] as Node).queue_free()
	await get_tree().process_frame


## B: the Android failure mode — the correcting `resized` signal never arrives. The retry in
## _process must settle the size regardless. Before the fix this left _card_size at 240×340.
func _case_signal_never_fires(width: float) -> void:
	var bundle: Dictionary = _build_browser(width)
	var browser: CardBrowserController = bundle["browser"]
	var scroll: ScrollContainer = browser._card_grid_scroll
	# Sever every correction path except the retry loop.
	if scroll.resized.is_connected(browser._recompute_card_size):
		scroll.resized.disconnect(browser._recompute_card_size)
	if scroll.resized.is_connected(browser._relayout_grid):
		scroll.resized.disconnect(browser._relayout_grid)
	for i: int in range(8):
		await get_tree().process_frame
	var want: float = _expected_tile_w(scroll.size.x)
	_check(browser._card_size_settled,
		"w=%.0f settles with NO resized signal (the Android case)" % width)
	_check(is_equal_approx(browser._card_size.x, want),
		"w=%.0f correct tile width with no resized signal" % width,
		"got %.0f want %.0f" % [browser._card_size.x, want])
	# And the retry must switch itself off once settled, not idle forever.
	_check(not browser.is_processing() or browser._window_dirty,
		"w=%.0f retry loop stops once settled" % width)
	(bundle["host"] as Node).queue_free()
	await get_tree().process_frame


## C: a later resize still re-derives the tile size (the fix must not have broken the live path).
func _case_resize_after_settle() -> void:
	var bundle: Dictionary = _build_browser(1200.0)
	var host: Control = bundle["host"]
	var browser: CardBrowserController = bundle["browser"]
	for i: int in range(6):
		await get_tree().process_frame
	var before: float = browser._card_size.x
	host.custom_minimum_size = Vector2(600.0, 800.0)
	host.size = Vector2(600.0, 800.0)
	for i: int in range(6):
		await get_tree().process_frame
	var want: float = _expected_tile_w(browser._card_grid_scroll.size.x)
	_check(browser._card_size.x < before, "resize shrinks the tiles",
		"%.0f -> %.0f" % [before, browser._card_size.x])
	_check(is_equal_approx(browser._card_size.x, want), "resize re-derives the tile width",
		"got %.0f want %.0f" % [browser._card_size.x, want])
	host.queue_free()
	await get_tree().process_frame
