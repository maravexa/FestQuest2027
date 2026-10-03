## CollapsiblePanel — the shared "minimize a side panel to a slim slice" wrapper.
##
## Every screen with a column docked to an edge (filter columns, the TD match's tower column, the
## jukebox browser, the multiplayer action columns…) can now fold that column down to a narrow
## slice holding only a mirrored chevron button: `‹` collapses a left-docked panel, the slice then
## shows `›` to bring it back (and the reverse pair on a right-docked panel). The content is only
## HIDDEN, never freed or reparented, so panel state — active filters, armed selections, live
## readouts — survives the round trip untouched.
##
## It folds panels docked to ANY of the four edges. A left/right panel folds sideways to a slim
## vertical slice (the original behaviour); a top/bottom panel folds to a slim horizontal strip,
## which is what lets the jukebox hand its visualiser the whole screen.
##
## Usage: build the panel exactly as before, add it to its Box, then
##
##     var wrap := CollapsiblePanel.wrap(panel, true)               # LEFT edge (of an HBox)
##     var wrap := CollapsiblePanel.wrap_edge(panel, CollapsiblePanel.Edge.BOTTOM)  # of a VBox
##
## wrap() replaces the panel with the wrapper AT ITS SPOT, inheriting its horizontal size flags
## and stretch ratio, so the surrounding layout does not change while expanded. Anything that used
## to write the panel's `size_flags_stretch_ratio` after the fact must write the WRAPPER's
## (the content's ratio no longer reaches the HBox).
##
## While expanded, the wrapper reports the content's minimum size, so width mechanisms of both
## kinds keep working — stretch ratios AND live `custom_minimum_size.x` writes (the TD match
## column's clamp). While collapsed it reports only the slice.
##
## The two axes place their toggle differently, on purpose. A side panel's chevron OVERLAYS its
## inner-edge top corner, where a tall narrow column has room to spare. A top/bottom panel is wide
## and short, so an overlay would land on top of its controls; its chevron gets a RESERVED strip
## along the inner edge instead, which is also why that strip is all that remains when it folds.
class_name CollapsiblePanel
extends Control

## Which edge the panel is docked to, and so which way it folds.
enum Edge { LEFT, RIGHT, TOP, BOTTOM }

## Thickness of the collapsed slice, floored to a finger target on touch. Width on a side panel,
## height on a top/bottom one.
const SLICE_PX: float = 30.0
## Height of a top/bottom panel's reserved chevron strip.
const STRIP_PX: float = 34.0
## The horizontal chevron pair. Deliberately not the ◀/▶ triangles — those are already the steppers
## / carousels on several of the screens this wraps.
const GLYPH_COLLAPSE_LEFT: String = "‹"
const GLYPH_EXPAND_LEFT: String = "›"
## The vertical pair. ▲/▼ rather than the ⌃/⌄ carets, which the project font draws off the baseline
## at button size; they collide with nothing, since every stepper in this project is ◀/▶.
const GLYPH_UP: String = "▲"
const GLYPH_DOWN: String = "▼"

## Which edge this panel is docked to. Set through wrap() / wrap_edge().
var edge: Edge = Edge.LEFT

var _content: Control = null
var _toggle: Button = null
var _collapsed: bool = false
## Top/bottom only: the reserved strip the chevron sits in, and the box that stacks it with the
## content. Null on a side panel, whose chevron overlays instead.
var _strip: Control = null
## The size flags the wrapper carries on its FOLDING axis while expanded, restored on expand.
var _expanded_flags: int = Control.SIZE_FILL
var _expanded_ratio: float = 1.0


## True when this panel folds up/down rather than left/right.
func is_vertical() -> bool:
	return edge == Edge.TOP or edge == Edge.BOTTOM


## Replaces `panel` with a wrapper at the same index of the same parent, inheriting its layout
## behaviour on the folding axis. Returns the wrapper (keep it if the ratio is written later).
##
## The bool overload is the original side-panel call and is what every HBox site uses;
## wrap_edge() is the general form.
static func wrap(panel: Control, p_edge_left: bool) -> CollapsiblePanel:
	return wrap_edge(panel, Edge.LEFT if p_edge_left else Edge.RIGHT)


static func wrap_edge(panel: Control, p_edge: Edge) -> CollapsiblePanel:
	var cp := CollapsiblePanel.new()
	cp.edge = p_edge
	if cp.is_vertical():
		cp._expanded_flags = panel.size_flags_vertical
		cp.size_flags_vertical = panel.size_flags_vertical
		cp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	else:
		cp._expanded_flags = panel.size_flags_horizontal
		cp.size_flags_horizontal = panel.size_flags_horizontal
		cp.size_flags_vertical = Control.SIZE_EXPAND_FILL
	cp._expanded_ratio = panel.size_flags_stretch_ratio
	cp.size_flags_stretch_ratio = panel.size_flags_stretch_ratio
	var parent: Node = panel.get_parent()
	if parent != null:
		var idx: int = panel.get_index()
		parent.remove_child(panel)
		parent.add_child(cp)
		parent.move_child(cp, idx)
	cp._set_content(panel)
	return cp


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_PASS


func _set_content(panel: Control) -> void:
	_content = panel

	_toggle = Button.new()
	_toggle.focus_mode = Control.FOCUS_NONE
	_toggle.add_theme_font_size_override("font_size", UITouch.font_px(20))
	_toggle.pressed.connect(func() -> void: set_collapsed(not _collapsed))

	if is_vertical():
		_build_vertical(panel)
	else:
		_build_horizontal(panel)
	_content.minimum_size_changed.connect(update_minimum_size)
	_refresh()


## Side panel: the content fills the wrapper and the chevron overlays its inner-edge top corner.
func _build_horizontal(panel: Control) -> void:
	panel.set_anchors_preset(Control.PRESET_FULL_RECT)
	# The content lays itself out inside the wrapper; its own size flags no longer feed an HBox.
	add_child(panel)

	var slice: float = UITouch.min_target(SLICE_PX)
	_toggle.custom_minimum_size = Vector2(slice, UITouch.min_target(STRIP_PX))
	# Pinned to the wrapper's INNER-edge top corner: the edge the panel folds toward the screen
	# edge FROM, which is also where the collapsed slice ends up.
	if edge == Edge.LEFT:
		_toggle.set_anchors_preset(Control.PRESET_TOP_RIGHT)
		_toggle.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	else:
		_toggle.set_anchors_preset(Control.PRESET_TOP_LEFT)
	# Last sibling draws above its content without escaping into later menus/modals.
	_toggle.z_index = 0
	add_child(_toggle)


## Top/bottom panel: a VBox stacks a reserved chevron strip against the inner edge with the content
## beside it. The strip is what is left on screen once the panel folds.
func _build_vertical(panel: Control) -> void:
	var box: VBoxContainer = VBoxContainer.new()
	box.set_anchors_preset(Control.PRESET_FULL_RECT)
	box.add_theme_constant_override("separation", 0)
	add_child(box)

	_strip = HBoxContainer.new()
	_strip.custom_minimum_size = Vector2(0, UITouch.min_target(STRIP_PX))
	_strip.alignment = BoxContainer.ALIGNMENT_END
	_toggle.custom_minimum_size = Vector2(UITouch.min_target(48.0), UITouch.min_target(STRIP_PX))
	_strip.add_child(_toggle)

	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	# Strip against the INNER edge: above a bottom-docked panel, below a top-docked one.
	if edge == Edge.BOTTOM:
		box.add_child(_strip)
		box.add_child(panel)
	else:
		box.add_child(panel)
		box.add_child(_strip)


func set_collapsed(value: bool) -> void:
	if _collapsed == value:
		return
	_collapsed = value
	_refresh()


func is_collapsed() -> bool:
	return _collapsed


## Updates the stretch ratio the wrapper uses while expanded — the seam for screens that re-ratio
## their columns after the fact (the deck builder's per-tab 20/50/30 vs 20/40/40). Applied live
## when expanded, remembered for the next expand when collapsed.
func set_expanded_ratio(ratio: float) -> void:
	_expanded_ratio = ratio
	if not _collapsed:
		size_flags_stretch_ratio = ratio


func _refresh() -> void:
	if _content != null:
		_content.visible = not _collapsed
	# Collapsed, the wrapper claims no share of its box: plain FILL at the slice's minimum, so the
	# neighbouring content absorbs everything the panel gave up.
	var flags: int = Control.SIZE_FILL if _collapsed else _expanded_flags
	if is_vertical():
		size_flags_vertical = flags
	else:
		size_flags_horizontal = flags
	size_flags_stretch_ratio = 1.0 if _collapsed else _expanded_ratio
	if _toggle != null:
		_toggle.text = _expand_glyph() if _collapsed else _collapse_glyph()
		_toggle.tooltip_text = "Restore this panel" if _collapsed else "Minimize this panel"
	update_minimum_size()


## The glyph that points the way the panel folds — toward the edge it is docked to.
func _collapse_glyph() -> String:
	match edge:
		Edge.LEFT: return GLYPH_COLLAPSE_LEFT
		Edge.RIGHT: return GLYPH_EXPAND_LEFT
		Edge.TOP: return GLYPH_UP
		_: return GLYPH_DOWN


## …and its mirror, which brings the panel back.
func _expand_glyph() -> String:
	match edge:
		Edge.LEFT: return GLYPH_EXPAND_LEFT
		Edge.RIGHT: return GLYPH_COLLAPSE_LEFT
		Edge.TOP: return GLYPH_DOWN
		_: return GLYPH_UP


func _get_minimum_size() -> Vector2:
	var slice: float = UITouch.min_target(SLICE_PX)
	if is_vertical():
		# The strip is always on screen, so it is always in the minimum; the content adds to it
		# only while expanded.
		var strip_h: float = UITouch.min_target(STRIP_PX)
		if _collapsed or _content == null:
			return Vector2(0.0, strip_h)
		var vmin: Vector2 = _content.get_combined_minimum_size()
		return Vector2(vmin.x, vmin.y + strip_h)
	if _collapsed or _content == null:
		return Vector2(slice, 0.0)
	var content_min: Vector2 = _content.get_combined_minimum_size()
	return Vector2(maxf(content_min.x, slice), content_min.y)
