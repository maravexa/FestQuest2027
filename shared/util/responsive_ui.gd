## ResponsiveUI — font scaling and mouse-passthrough helpers for all UI components.
## All methods are static so this can be used without instantiation.
class_name ResponsiveUI

## Base design resolution — fonts are authored for this height.
const BASE_VIEWPORT_HEIGHT: float = 720.0

## Font size tiers (in base-resolution pixels).
const FONT_TINY: float = 9.0
const FONT_SMALL: float = 11.0
const FONT_NORMAL: float = 12.0
const FONT_MEDIUM: float = 14.0
const FONT_LARGE: float = 18.0
const FONT_XLARGE: float = 24.0

## Logical (canvas-item / stretch-space) viewport height — the same space the UI is laid out in.
## NOT DisplayServer.window_get_size(), which is the physical OS window height: under Linux
## fractional DPI the two differ, so scaling fonts off the physical size mismatches the layout and
## produces tiny/oversized text. Falls back to the base height when the tree isn't ready.
static func _logical_height() -> float:
	var loop: SceneTree = Engine.get_main_loop() as SceneTree
	if loop != null and loop.root != null:
		var h: float = loop.root.get_visible_rect().size.y
		if h >= 100.0:
			return h
	return BASE_VIEWPORT_HEIGHT

## Returns a font size scaled to the current logical viewport height.
## Falls back to base size if the viewport size is unavailable.
static func scaled_font(base_size: float) -> int:
	var scale: float = _logical_height() / BASE_VIEWPORT_HEIGHT
	return maxi(int(base_size * scale), 6)

static func font_tiny() -> int:   return scaled_font(FONT_TINY)
static func font_small() -> int:  return scaled_font(FONT_SMALL)
static func font_normal() -> int: return scaled_font(FONT_NORMAL)
static func font_medium() -> int: return scaled_font(FONT_MEDIUM)
static func font_large() -> int:  return scaled_font(FONT_LARGE)
static func font_xlarge() -> int: return scaled_font(FONT_XLARGE)

## Dampened scaling for dense UI elements (e.g. stance cells).
## Uses sqrt of scale so 4K gives 2x size instead of 4x — stays compact.
static func scaled_font_dense(base_size: float) -> int:
	var scale: float = sqrt(_logical_height() / BASE_VIEWPORT_HEIGHT)
	return maxi(int(base_size * scale), 6)

## Recursively sets all child Control nodes (except root) to MOUSE_FILTER_IGNORE
## so the root node is the sole event receiver. Call in _ready() on interactive cards.
static func make_children_mouse_passthrough(root: Control) -> void:
	_passthrough_node(root, root)

static func _passthrough_node(node: Node, root: Control) -> void:
	for child: Node in node.get_children():
		if child is Control and child != root:
			(child as Control).mouse_filter = Control.MOUSE_FILTER_IGNORE
		_passthrough_node(child, root)
