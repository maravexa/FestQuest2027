## EIResearchTreeCanvas — the 2D research-tree view for the Research Tree Editor.
##
## Renders ONE building's research as a top-to-bottom tech tree: four rarity rows (Common, Odd, Rare,
## Exotic = building levels 1..4), each tinted a muted version of its rarity color as a backdrop. A
## building's level-N research items render as square buttons in row N, at their authored COLUMN
## (EIResearchItem.column, left→right; -1 auto-flows into the first free columns). Dependency edges
## (EIResearchItem.prerequisites, lower level → higher level) are drawn as connecting lines BEHIND the
## squares in _draw(). Rows beyond the building's research-level span are dimmed and accept no new items.
## The rows GROW to fill the canvas's available height (no blank space below the last row).
##
## Authoring (left pane editor): LEFT-CLICK a square to select it for editing; DRAG a square horizontally
## to set its column (live); the per-row "+" adds an item at that level. RIGHT-CLICK a square to begin a
## dependency link (it becomes the source, ringed), then RIGHT-CLICK a square on another row to toggle the
## edge — the dependent stacks into the prerequisite's column so links stay vertical and don't cross.
## Right-clicking empty space (or the source again) cancels the pending link. The editor owns the data
## (EIFactionDef.research_items); this widget only reads it and emits intents.
class_name EIResearchTreeCanvas
extends Control

## Emitted when a square is clicked outside link mode (selects the item for the form).
signal item_selected(item: EIResearchItem)
## Emitted when a row's "+" is pressed — the editor creates a new item at this building level.
signal add_requested(level: int)
## Emitted after the tree structure changed here (an edge toggled) so the editor marks itself dirty.
signal tree_changed

## Read-only (in-match) signals: a square clicked → research intent; hover enter/exit (with the square's
## global rect so the caller can park a detail popup beside it).
signal item_activated(item: EIResearchItem)
signal item_hovered(item: EIResearchItem, global_rect: Rect2)
signal item_unhovered

## In-match per-node lifecycle state (supplied by state_resolver in read-only mode).
enum NodeState { LOCKED, AVAILABLE, UNAFFORDABLE, ACTIVE, DONE }

const ROW_COUNT: int = 4
const ROW_HEIGHT: float = 168.0  # the MINIMUM row height; rows grow past this to fill the canvas height
const LEFT_MARGIN: float = 138.0
const RIGHT_PAD: float = 24.0
const SQUARE: Vector2 = Vector2(116, 116)
const SQUARE_GAP: float = 28.0
const COLUMN_WIDTH: float = SQUARE.x + SQUARE_GAP  # horizontal pitch of one column
const ROW_TOP_PAD: float = 30.0  # space at the top of each band for its label
const SQUARE_LABEL_H: float = 34.0  # height of the translucent name strip overlaid on a square's bottom
const DRAG_THRESHOLD: float = 8.0  # px of horizontal travel before a left-press becomes a column drag

## Blue research ring (matches the in-world research donut) over a dark track, drawn on the ACTIVE square.
const RING_FILL: Color = Color(0.55, 0.72, 1.0, 0.95)
const RING_TRACK: Color = Color(0.0, 0.0, 0.0, 0.5)

## When true the canvas is a read-only viewer (the in-match research popup): no "+" add affordances and
## no link / drag authoring — squares are styled by their NodeState (via state_resolver), clicks emit
## item_activated, and hovering emits item_hovered / item_unhovered.
var read_only: bool = false
## In read-only mode: item (EIResearchItem) -> NodeState int. Set by the popup, which knows the faction
## state. When unset, every square renders as AVAILABLE.
var state_resolver: Callable = Callable()
## In read-only mode: item (EIResearchItem) -> float (0..1) research progress for the ACTIVE item. Fills
## the on-square progress donut so the player can watch research progress without leaving the tree to
## look at the in-world donut over the command center. Unset or 0 → no ring drawn.
var progress_resolver: Callable = Callable()

var _faction: int = -1
## The SUBJECT this canvas renders: a building or a unit. `_building_id` holds the subject id (a building
## id or a unit card id) — the name is kept for continuity; `_subject_kind` disambiguates.
var _subject_kind: int = EIResearchItem.SubjectKind.BUILDING
var _building_id: StringName = &""
var _levels: int = ROW_COUNT  # rows that accept items for this subject

var _selected_id: StringName = &""
## The pending dependency-link SOURCE (set by a right-click on a square). While non-empty the canvas is
## "linking": the next right-click on a square on another row toggles the edge. "" = not linking.
var _link_source_id: StringName = &""

## Current row height (>= ROW_HEIGHT), recomputed from the control's height so the four rows always span
## the full available vertical space (Issue: no blank gap under the last row).
var _row_height: float = ROW_HEIGHT

# Left-drag (column reposition) state.
var _press_item: EIResearchItem = null  # the square a left-press landed on (drag/click candidate)
var _press_x: float = 0.0               # canvas-space mouse x at press (drag-threshold origin)
var _drag_grab_dx: float = 0.0          # offset of the press point within the square (for smooth drag)
var _dragging: bool = false

# Per-rebuild geometry / lookups.
var _squares: Dictionary = {}      # StringName id -> Button
var _rects: Dictionary = {}        # StringName id -> Rect2 (in this Control's space)
var _items_by_id: Dictionary = {}  # StringName id -> EIResearchItem
var _resolved_col: Dictionary = {} # StringName id -> int (the laid-out column, after auto-flow)
var _add_buttons: Array = []       # [{ "btn": Button, "level": int }] the per-row "+" widgets (for reflow)


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	clip_contents = false
	resized.connect(_on_resized)


# ---------------------------------------------------------------------------
# Public API
# ---------------------------------------------------------------------------

func set_building(faction: int, building_id: StringName) -> void:
	set_subject(faction, EIResearchItem.SubjectKind.BUILDING, building_id)


## Point the canvas at a research SUBJECT — a building OR a unit (its card id). A unit subject renders the
## four rarity-tier rows as unit levels 1→4; a building defers to its own research-level span.
func set_subject(faction: int, subject_kind: int, subject_id: StringName) -> void:
	_faction = faction
	_subject_kind = subject_kind
	_building_id = subject_id
	rebuild()


## Highlight the square for `item_id` (the editor's current selection) without rebuilding.
func set_selected(item_id: StringName) -> void:
	_selected_id = item_id
	_restyle_squares()
	queue_redraw()


## Update one square's caption + icon + tooltip in place (after a value-only form edit), without a full
## rebuild — so editing a name/icon doesn't steal focus or relayout the tree.
func refresh_item(item: EIResearchItem) -> void:
	if item == null or not _squares.has(item.id):
		return
	var b: Button = _squares[item.id]
	if not is_instance_valid(b) or b.get_child_count() == 0:
		return
	b.tooltip_text = item.description if item.description != "" else String(item.id)
	var tex := b.get_node_or_null("art") as TextureRect
	if tex != null:
		tex.texture = _icon_for(item)
	var lbl := b.get_node_or_null("strip/namelbl") as Label
	if lbl != null:
		lbl.text = item.display_name if item.display_name != "" else String(item.id)


func rebuild() -> void:
	for c: Node in get_children():
		c.queue_free()
	_squares.clear()
	_rects.clear()
	_items_by_id.clear()
	_add_buttons.clear()
	_resolved_col.clear()
	if _faction < 0 or _building_id == &"":
		queue_redraw()
		return

	_levels = EILibrary.research_levels_for_subject(_subject_kind, _building_id)
	_row_height = _compute_row_height()
	_resolve_columns()

	var widest: float = 0.0
	for r: int in ROW_COUNT:
		var level: int = r + 1
		var active: bool = level <= _levels
		var row_y: float = _row_y(r)
		var max_col: int = -1
		if active:
			for item: EIResearchItem in EILibrary.research_items_for_subject(_faction, _subject_kind, _building_id, level):
				var col: int = int(_resolved_col.get(item.id, 0))
				var x: float = LEFT_MARGIN + col * COLUMN_WIDTH
				var btn: Button = _make_square(item)
				add_child(btn)
				btn.position = Vector2(x, row_y)
				btn.size = SQUARE
				_squares[item.id] = btn
				_rects[item.id] = Rect2(Vector2(x, row_y), SQUARE)
				_items_by_id[item.id] = item
				max_col = maxi(max_col, col)
			# Per-row "+" add affordance (authoring only — hidden in the read-only in-match viewer); it
			# sits one column past the row's rightmost item.
			if not read_only:
				var add_x: float = LEFT_MARGIN + (max_col + 1) * COLUMN_WIDTH
				var add_btn: Button = _make_add_button(level)
				add_child(add_btn)
				add_btn.position = Vector2(add_x, row_y + SQUARE.y * 0.25)
				add_btn.size = Vector2(SQUARE.y * 0.5, SQUARE.y * 0.5)
				_add_buttons.append({"btn": add_btn, "level": level})
				widest = maxf(widest, add_x + SQUARE.y * 0.5)
		widest = maxf(widest, LEFT_MARGIN + (max_col + 1) * COLUMN_WIDTH)

	custom_minimum_size = Vector2(widest + RIGHT_PAD, ROW_COUNT * ROW_HEIGHT)
	_restyle_squares()
	queue_redraw()


## Lay out each row's items into columns: items with an authored column (>= 0) claim it first (bumped to
## the next free slot on a collision), then any "unassigned" (column < 0) items auto-flow into the lowest
## free columns in their existing order — so legacy/freshly-added items keep the old left→right flow while
## authored columns (from a drag or a prerequisite link) are honored. Fills _resolved_col (id -> column).
func _resolve_columns() -> void:
	_resolved_col.clear()
	for r: int in ROW_COUNT:
		var level: int = r + 1
		var items: Array = EILibrary.research_items_for_subject(_faction, _subject_kind, _building_id, level)
		var used: Dictionary = {}
		var explicit: Array = []
		var auto: Array = []
		for it: EIResearchItem in items:
			if it == null:
				continue
			if it.column >= 0:
				explicit.append(it)
			else:
				auto.append(it)
		# Authored columns claim their slot first (bumped to the next free slot on a collision)...
		explicit.sort_custom(func(a: EIResearchItem, b: EIResearchItem) -> bool:
			if a.column != b.column:
				return a.column < b.column
			return String(a.id) < String(b.id))
		for ex: EIResearchItem in explicit:
			var ec: int = maxi(ex.column, 0)
			while used.has(ec):
				ec += 1
			used[ec] = true
			_resolved_col[ex.id] = ec
		# ...then unassigned items auto-flow into the lowest remaining free columns, in their array order.
		for au: EIResearchItem in auto:
			var ac: int = 0
			while used.has(ac):
				ac += 1
			used[ac] = true
			_resolved_col[au.id] = ac


## Row height that makes the four rows fill the canvas's current height (never below the ROW_HEIGHT floor),
## so there's no blank space under the last row when the editor gives the canvas more vertical room.
func _compute_row_height() -> float:
	return maxf(ROW_HEIGHT, size.y / float(ROW_COUNT))


## Top-of-square Y for row index `r` (0-based), centered within the band beneath its label.
func _row_y(r: int) -> float:
	return r * _row_height + ROW_TOP_PAD + (_row_height - ROW_TOP_PAD - SQUARE.y) * 0.5


## Nearest column index for a canvas-space X (used when a drag is released).
func _column_from_x(x: float) -> int:
	return maxi(0, int(round((x - LEFT_MARGIN) / COLUMN_WIDTH)))


## Re-derive the row height on resize and reflow the existing squares vertically (no full rebuild), so the
## rows keep filling the available height as the editor panel grows/shrinks.
func _on_resized() -> void:
	if _faction < 0 or _building_id == &"":
		return
	var rh: float = _compute_row_height()
	if is_equal_approx(rh, _row_height):
		return
	_row_height = rh
	_reflow_y()


func _reflow_y() -> void:
	for id_any in _squares.keys():
		var id: StringName = id_any
		var item: EIResearchItem = _items_by_id.get(id, null)
		var b: Button = _squares[id]
		if item == null or not is_instance_valid(b):
			continue
		var y: float = _row_y(item.building_level - 1)
		b.position.y = y
		var r: Rect2 = _rects.get(id, Rect2(b.position, SQUARE))
		r.position.y = y
		_rects[id] = r
	for entry: Dictionary in _add_buttons:
		var btn: Button = entry.get("btn", null)
		if is_instance_valid(btn):
			btn.position.y = _row_y(int(entry.get("level", 1)) - 1) + SQUARE.y * 0.25
	queue_redraw()


# ---------------------------------------------------------------------------
# Drawing (row bands + dependency lines, behind the square buttons)
# ---------------------------------------------------------------------------

func _draw() -> void:
	var font: Font = get_theme_default_font()
	var w: float = maxf(size.x, custom_minimum_size.x)
	for r: int in ROW_COUNT:
		var level: int = r + 1
		var active: bool = level <= _levels
		var rarity: int = EILibrary.CIV_TIERS[r]
		var band := Rect2(0, r * _row_height, w, _row_height - 4.0)
		var base: Color = Constants.RARITY_COLORS.get(rarity, Color(0.3, 0.3, 0.3))
		# Muted backdrop: darken the vibrant rarity color and keep it semi-transparent so squares pop.
		var bg: Color = base.darkened(0.55)
		bg.a = 0.42 if active else 0.16
		draw_rect(band, bg, true)
		# A brighter top edge stripe per row keeps the tiers visually separated.
		var stripe: Color = base.darkened(0.25)
		stripe.a = 0.55 if active else 0.22
		draw_rect(Rect2(0, r * _row_height, w, 3.0), stripe, true)
		# Row label (tier name + level).
		var label: String = "%s — Level %d" % [_tier_name(r), level]
		if not active:
			label += "  (n/a)"
		var lc := Color(0.92, 0.94, 0.98, 1.0 if active else 0.45)
		draw_string(font, Vector2(14, r * _row_height + 22), label,
			HORIZONTAL_ALIGNMENT_LEFT, LEFT_MARGIN - 18, 15, lc)

	# Dependency edges: prerequisite (lower row, bottom-center) → dependent (higher row, top-center).
	for id_any in _items_by_id.keys():
		var id: StringName = id_any
		var item: EIResearchItem = _items_by_id[id]
		if item == null:
			continue
		for pre_any in item.prerequisites:
			var pre: StringName = pre_any
			if not _rects.has(pre) or not _rects.has(id):
				continue
			var from_r: Rect2 = _rects[pre]
			var to_r: Rect2 = _rects[id]
			var from_pt := Vector2(from_r.position.x + from_r.size.x * 0.5, from_r.position.y + from_r.size.y)
			var to_pt := Vector2(to_r.position.x + to_r.size.x * 0.5, to_r.position.y)
			var hot: bool = id == _selected_id or pre == _selected_id
			var col := Color("#E0C341") if hot else Color(0.55, 0.62, 0.74, 0.85)
			draw_line(from_pt, to_pt, col, 3.0 if hot else 2.0, true)
			# Little arrow head at the dependent end.
			var dir: Vector2 = (to_pt - from_pt).normalized()
			var perp := Vector2(-dir.y, dir.x)
			var tip: Vector2 = to_pt
			draw_colored_polygon(PackedVector2Array([
				tip,
				tip - dir * 11.0 + perp * 5.0,
				tip - dir * 11.0 - perp * 5.0,
			]), col)

	# Pending-link hint: ring the right-clicked source square while it waits for a target.
	if _link_source_id != &"" and _rects.has(_link_source_id):
		var sr: Rect2 = _rects[_link_source_id]
		draw_rect(sr.grow(4.0), Color("#3FE0B0"), false, 3.0)


# ---------------------------------------------------------------------------
# Square + add widgets
# ---------------------------------------------------------------------------

func _make_square(item: EIResearchItem) -> Button:
	var b := Button.new()
	b.custom_minimum_size = SQUARE
	b.clip_contents = true  # keep the art + name strip inside the button rect
	b.tooltip_text = item.description if item.description != "" else String(item.id)

	# The art FILLS the button, CENTERED (a small inset off the border) — it's no longer pushed up by the
	# label. A translucent black strip FLOATS over the bottom edge so the name reads over any image.
	var tex := TextureRect.new()
	tex.name = "art"
	tex.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	tex.offset_left = 4.0
	tex.offset_top = 4.0
	tex.offset_right = -4.0
	tex.offset_bottom = -4.0
	tex.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tex.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tex.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	tex.texture = _icon_for(item)
	b.add_child(tex)

	var strip := PanelContainer.new()
	strip.name = "strip"
	strip.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	strip.offset_top = -SQUARE_LABEL_H
	strip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var strip_style := StyleBoxFlat.new()
	strip_style.bg_color = Color(0.0, 0.0, 0.0, 0.5)
	strip_style.set_content_margin_all(2)
	strip.add_theme_stylebox_override("panel", strip_style)
	b.add_child(strip)
	var lbl := Label.new()
	lbl.name = "namelbl"
	lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	lbl.text = item.display_name if item.display_name != "" else String(item.id)
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	lbl.add_theme_font_size_override("font_size", 12)
	strip.add_child(lbl)

	if read_only:
		# Progress DONUT shown over the square while THIS item is the one being researched, so the player
		# can watch progress right here instead of leaving the tree to read the in-world donut. Mostly
		# transparent (only the thin ring band draws), so it doesn't obscure the art. Driven in
		# _apply_state_style from progress_resolver.
		var ring := ColorRect.new()
		ring.name = "ring"
		ring.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		ring.mouse_filter = Control.MOUSE_FILTER_IGNORE
		ring.material = _make_ring_material()
		ring.visible = false
		b.add_child(ring)
		# In-match viewer: a corner state badge (✓ / …), hover → detail popup, click → research intent.
		var badge := Label.new()
		badge.name = "badge"
		badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
		badge.add_theme_font_size_override("font_size", 16)
		badge.set_anchors_preset(Control.PRESET_TOP_RIGHT)
		badge.offset_left = -24.0
		badge.offset_top = 2.0
		badge.offset_right = -4.0
		badge.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		b.add_child(badge)
		b.focus_mode = Control.FOCUS_ALL
		b.focus_entered.connect(func() -> void: item_hovered.emit(item, Rect2(b.global_position, b.size)))
		b.focus_exited.connect(func() -> void: item_unhovered.emit())
		b.mouse_entered.connect(func() -> void: item_hovered.emit(item, Rect2(b.global_position, b.size)))
		b.mouse_exited.connect(func() -> void: item_unhovered.emit())
		b.pressed.connect(func() -> void: item_activated.emit(item))
	else:
		# Authoring: route ALL mouse handling through gui_input so we can tell a click (select) from a
		# horizontal drag (set column) and handle right-click (dependency linking) — see _on_square_gui_input.
		b.focus_mode = Control.FOCUS_NONE
		b.gui_input.connect(_on_square_gui_input.bind(item))
	return b


## The on-square research progress donut material (a canvas_item ring shader). `progress` (0..1) fills
## the blue arc clockwise from 12 o'clock as research advances; `rect_size` keeps it a true circle on a
## non-square button (the squares are ~square, so it's ≈1). Mirrors EIAbilityCooldown's ring, but fills
## UP with progress instead of counting a cooldown down.
func _make_ring_material() -> ShaderMaterial:
	var shader := Shader.new()
	shader.code = _RING_SHADER_CODE
	var mat := ShaderMaterial.new()
	mat.shader = shader
	mat.set_shader_parameter("progress", 0.0)
	mat.set_shader_parameter("rect_size", Vector2(1.0, 1.0))
	mat.set_shader_parameter("fill_color", RING_FILL)
	mat.set_shader_parameter("track_color", RING_TRACK)
	return mat


const _RING_SHADER_CODE := """shader_type canvas_item;

uniform float progress = 0.0;
uniform vec2 rect_size = vec2(1.0, 1.0);
uniform vec4 fill_color : source_color = vec4(0.55, 0.72, 1.0, 0.95);
uniform vec4 track_color : source_color = vec4(0.0, 0.0, 0.0, 0.5);

void fragment() {
	float aspect = rect_size.x / max(rect_size.y, 1.0);
	vec2 p = UV - vec2(0.5);
	p.x *= aspect;  // express both axes in half-height units so the ring stays circular
	float r = length(p);
	if (r > 0.40 || r < 0.26) {
		COLOR.a = 0.0;
	} else {
		float ang = atan(p.x, -p.y) / (2.0 * PI);  // 0 at top, clockwise
		ang = fract(ang);
		if (ang <= progress) {
			COLOR = fill_color;
		} else {
			COLOR = track_color;
		}
	}
}
"""


func _make_add_button(level: int) -> Button:
	var b := Button.new()
	b.text = "+"
	b.tooltip_text = "Add a research item at Level %d" % level
	b.add_theme_font_size_override("font_size", 22)
	b.pressed.connect(func() -> void: add_requested.emit(level))
	return b


func _icon_for(item: EIResearchItem) -> Texture2D:
	# A SQUARE, focus-framed crop of the source picture — the same profile-pic framing the HUD's player
	# avatar uses (ArtFocus.make_atlas), NOT the full widescreen card art. An explicit icon overrides the
	# source card art (a picked/uploaded image has no authored focus → centered square crop); a card-seeded
	# item honors the card's authored art_focus.
	if item.icon_path != "":
		var t: Texture2D = EILibrary.load_image_texture(item.icon_path)
		if t != null:
			return ArtFocus.make_atlas(t, null, 1.0)
	if item.source_card_id != &"":
		var tex: Texture2D = CardDatabase.get_card_texture(item.source_card_id)
		if tex != null:
			var card: CardDefinition = CardDatabase.get_card(item.source_card_id)
			var focus: ArtFocus = card.art_focus if card != null else null
			return ArtFocus.make_atlas(tex, focus, 1.0)
	return null


# ---------------------------------------------------------------------------
# Interaction
# ---------------------------------------------------------------------------

## Right-clicking EMPTY canvas space (not on a square) cancels a pending dependency link.
func _gui_input(event: InputEvent) -> void:
	if read_only:
		return
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_RIGHT and event.pressed:
		if _link_source_id != &"":
			_link_source_id = &""
			_restyle_squares()
			queue_redraw()
			accept_event()


## All authoring interaction for a square funnels through here (connected to the Button's gui_input, so we
## consume the event before the Button's own press handling). LEFT: a press starts a click/drag candidate,
## a release with no travel selects the item, a release after travel commits the dragged column. RIGHT:
## toggles the dependency-link source / target (see _handle_link_click).
func _on_square_gui_input(event: InputEvent, item: EIResearchItem) -> void:
	if read_only or item == null:
		return
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_LEFT:
			if event.pressed:
				var b: Button = _squares.get(item.id, null)
				_press_item = item
				_dragging = false
				_press_x = get_local_mouse_position().x
				_drag_grab_dx = _press_x - (b.position.x if b != null else 0.0)
				accept_event()
			else:
				if _dragging:
					_finish_drag(item)
				elif _press_item == item:
					if _link_source_id != &"":
						_link_source_id = &""  # a plain click also cancels a pending link
						_restyle_squares()
						queue_redraw()
					set_selected(item.id)
					item_selected.emit(item)
				_press_item = null
				_dragging = false
				accept_event()
		elif event.button_index == MOUSE_BUTTON_RIGHT and event.pressed:
			_press_item = null  # abandon any half-started left drag
			_dragging = false
			_handle_link_click(item)
			accept_event()
	elif event is InputEventMouseMotion and _press_item == item:
		var mx: float = get_local_mouse_position().x
		if not _dragging and absf(mx - _press_x) > DRAG_THRESHOLD:
			_dragging = true
		if _dragging:
			_drag_move(item, mx)
			accept_event()


## Live-move the dragged square's X (and its dependency-line endpoints) while a column drag is in progress.
func _drag_move(item: EIResearchItem, mx: float) -> void:
	var b: Button = _squares.get(item.id, null)
	if b == null:
		return
	var x: float = maxf(LEFT_MARGIN, mx - _drag_grab_dx)
	b.position.x = x
	var r: Rect2 = _rects.get(item.id, Rect2(b.position, SQUARE))
	r.position.x = x
	_rects[item.id] = r
	queue_redraw()


## Snap a released drag to the nearest column, pull any single-prerequisite dependents along (so a chain
## stays vertical), relay out, and mark the tree dirty for Save-to-Core.
func _finish_drag(item: EIResearchItem) -> void:
	var b: Button = _squares.get(item.id, null)
	if b == null:
		return
	item.column = _column_from_x(b.position.x)
	_align_dependents(item, {})
	rebuild()
	tree_changed.emit()


## Recursively pull every dependent that hangs SOLELY off `item` into item's column, so dragging the root
## of a clean chain keeps the whole vertical line aligned. A node that merges several prerequisites is left
## alone (its column is ambiguous). `visited` guards against cycles.
func _align_dependents(item: EIResearchItem, visited: Dictionary) -> void:
	if item == null or visited.has(item.id):
		return
	visited[item.id] = true
	var col: int = maxi(item.column, 0)
	for other_id in _items_by_id.keys():
		var other: EIResearchItem = _items_by_id[other_id]
		if other == null:
			continue
		if other.prerequisites.size() == 1 and other.prerequisites[0] == item.id:
			other.column = col
			_align_dependents(other, visited)


## Right-click edge authoring. The first right-click picks the source (ringed); the second forms/toggles
## the edge between the lower-level item (prerequisite) and the higher-level item (dependent). Same-level
## clicks are ignored. Creating an edge STACKS the dependent into the prerequisite's column (pinning both),
## so the new link is a clean vertical line that doesn't cross its neighbors.
func _handle_link_click(item: EIResearchItem) -> void:
	if _link_source_id == &"":
		_link_source_id = item.id
		_restyle_squares()
		queue_redraw()
		return
	if item.id == _link_source_id:
		_link_source_id = &""  # right-clicking the source again cancels
		_restyle_squares()
		queue_redraw()
		return
	var src: EIResearchItem = _items_by_id.get(_link_source_id, null)
	_link_source_id = &""
	if src == null or src.building_level == item.building_level:
		_restyle_squares()
		queue_redraw()  # no source, or a same-level target (no horizontal edges)
		return
	# Lower level is the prerequisite; higher level is the dependent.
	var prereq: EIResearchItem = src if src.building_level < item.building_level else item
	var dependent: EIResearchItem = item if src.building_level < item.building_level else src
	if prereq.id in dependent.prerequisites:
		dependent.prerequisites.erase(prereq.id)
	else:
		dependent.prerequisites.append(prereq.id)
		# Stack the dependent directly beneath its prerequisite (pin both columns), so the new edge reads
		# as a vertical line and the prereqs visibly stack in one column.
		var col: int = int(_resolved_col.get(prereq.id, maxi(prereq.column, 0)))
		prereq.column = col
		dependent.column = col
	rebuild()
	tree_changed.emit()


# ---------------------------------------------------------------------------
# Styling
# ---------------------------------------------------------------------------

## Re-apply per-node state styling (read-only viewer) without rebuilding — cheap enough to call each tick
## so nodes update live as research completes / resources change.
func refresh_states() -> void:
	_restyle_squares()
	queue_redraw()


func _restyle_squares() -> void:
	for id_any in _squares.keys():
		var id: StringName = id_any
		var b: Button = _squares[id]
		if not is_instance_valid(b):
			continue
		if read_only:
			_apply_state_style(id, b)
			continue
		var selected: bool = id == _selected_id
		var is_link_src: bool = id == _link_source_id
		_style_square(b, selected, is_link_src)


## Style + gate one square by its NodeState (read-only viewer). Only AVAILABLE / UNAFFORDABLE squares are
## clickable (research intent); LOCKED / ACTIVE / DONE are display-only. A corner badge shows ✓ (done) or
## … (researching); locked squares are greyed + dimmed.
func _apply_state_style(id: StringName, b: Button) -> void:
	var item: EIResearchItem = _items_by_id.get(id, null)
	var state: int = NodeState.AVAILABLE
	if state_resolver.is_valid() and item != null:
		state = int(state_resolver.call(item))
	var border := Color(0.34, 0.38, 0.46)
	var bg := Color(0.13, 0.15, 0.19, 0.96)
	var badge_text := ""
	var badge_col := Color.WHITE
	var clickable := false
	var dim := false
	match state:
		NodeState.DONE:
			border = Color("#4FE08A"); badge_text = "✓"; badge_col = Color("#4FE08A")
		NodeState.ACTIVE:
			border = Color("#E0C341"); badge_text = "…"; badge_col = Color("#E0C341")
		NodeState.AVAILABLE:
			border = Color("#9FD6FF"); clickable = true
		NodeState.UNAFFORDABLE:
			border = Color("#C98A3A"); clickable = true
		NodeState.LOCKED:
			border = Color(0.28, 0.30, 0.36); bg = Color(0.10, 0.11, 0.13, 0.96); dim = true
	var sb := StyleBoxFlat.new()
	sb.bg_color = bg
	sb.set_corner_radius_all(8)
	sb.set_content_margin_all(6)
	sb.set_border_width_all(3 if state == NodeState.ACTIVE else 2)
	sb.border_color = border
	var hover := sb.duplicate() as StyleBoxFlat
	hover.bg_color = bg.lightened(0.06)
	b.add_theme_stylebox_override("normal", sb)
	b.add_theme_stylebox_override("hover", hover)
	b.add_theme_stylebox_override("pressed", hover)
	b.add_theme_stylebox_override("focus", sb)
	# LOCKED / ACTIVE / DONE squares are disabled (display-only) — override the disabled stylebox too so
	# they keep their state border instead of falling back to the theme's default disabled box.
	b.add_theme_stylebox_override("disabled", sb)
	b.modulate = Color(0.6, 0.6, 0.66, 1.0) if dim else Color(1, 1, 1, 1)
	b.disabled = not clickable
	var badge := b.get_node_or_null("badge") as Label
	if badge != null:
		badge.text = badge_text
		badge.add_theme_color_override("font_color", badge_col)
	# Progress donut: fill it from progress_resolver while THIS item is actively researching; else hide it.
	var ring := b.get_node_or_null("ring") as ColorRect
	if ring != null:
		var rmat := ring.material as ShaderMaterial
		if state == NodeState.ACTIVE and rmat != null and progress_resolver.is_valid():
			rmat.set_shader_parameter("progress", clampf(float(progress_resolver.call(item)), 0.0, 1.0))
			rmat.set_shader_parameter("rect_size", b.size if b.size.x > 0.0 else SQUARE)
			ring.visible = true
		else:
			ring.visible = false


func _style_square(b: Button, selected: bool, is_link_src: bool) -> void:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.13, 0.15, 0.19, 0.96)
	sb.set_corner_radius_all(8)
	sb.set_content_margin_all(6)
	sb.set_border_width_all(2)
	if is_link_src:
		sb.border_color = Color("#3FE0B0")
		sb.set_border_width_all(3)
	elif selected:
		sb.border_color = Color("#E0C341")
		sb.set_border_width_all(3)
	else:
		sb.border_color = Color(0.34, 0.38, 0.46)
	var hover := sb.duplicate() as StyleBoxFlat
	hover.bg_color = Color(0.18, 0.20, 0.25, 0.98)
	b.add_theme_stylebox_override("normal", sb)
	b.add_theme_stylebox_override("hover", hover)
	b.add_theme_stylebox_override("pressed", hover)
	b.add_theme_stylebox_override("focus", sb)


func _tier_name(row: int) -> String:
	match row:
		0: return "Common"
		1: return "Odd"
		2: return "Rare"
		3: return "Exotic"
		_: return "Tier %d" % (row + 1)
