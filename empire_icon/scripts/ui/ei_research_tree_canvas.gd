## EIResearchTreeCanvas — the 2D research-tree view for the Research Tree Editor.
##
## Renders ONE building's research as a top-to-bottom tech tree: four rarity rows (Common, Odd, Rare,
## Exotic = building levels 1..4), each tinted a muted version of its rarity color as a backdrop. A
## building's level-N research items render as square buttons in row N; dependency edges
## (EIResearchItem.prerequisites, lower level → higher level) are drawn as connecting lines BEHIND the
## squares in _draw(). Rows beyond the building's research-level span are dimmed and accept no new items.
##
## Authoring: clicking a square (outside link mode) selects it for editing; the per-row "+" adds an item
## at that level. In link mode, clicking a prerequisite square then a dependent square (strictly higher
## level) toggles an edge. The editor owns the data (EIFactionDef.research_items); this widget only reads
## it and emits intents.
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
const ROW_HEIGHT: float = 168.0
const LEFT_MARGIN: float = 138.0
const RIGHT_PAD: float = 24.0
const SQUARE: Vector2 = Vector2(116, 116)
const SQUARE_GAP: float = 28.0
const ROW_TOP_PAD: float = 30.0  # space at the top of each band for its label

## When on, clicks wire dependencies instead of selecting.
var link_mode: bool = false:
	set(value):
		link_mode = value
		_link_source_id = &""
		_restyle_squares()
		queue_redraw()

## When true the canvas is a read-only viewer (the in-match research popup): no "+" add affordances and
## no link mode — squares are styled by their NodeState (via state_resolver), clicks emit item_activated,
## and hovering emits item_hovered / item_unhovered.
var read_only: bool = false
## In read-only mode: item (EIResearchItem) -> NodeState int. Set by the popup, which knows the faction
## state. When unset, every square renders as AVAILABLE.
var state_resolver: Callable = Callable()

var _faction: int = -1
var _building_id: StringName = &""
var _levels: int = ROW_COUNT  # rows that accept items for this building

var _selected_id: StringName = &""
var _link_source_id: StringName = &""

# Per-rebuild geometry / lookups.
var _squares: Dictionary = {}      # StringName id -> Button
var _rects: Dictionary = {}        # StringName id -> Rect2 (in this Control's space)
var _items_by_id: Dictionary = {}  # StringName id -> EIResearchItem


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	clip_contents = false


# ---------------------------------------------------------------------------
# Public API
# ---------------------------------------------------------------------------

func set_building(faction: int, building_id: StringName) -> void:
	_faction = faction
	_building_id = building_id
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
	var vb: Node = b.get_child(0)
	if vb == null or vb.get_child_count() < 2:
		return
	var tex := vb.get_child(0) as TextureRect
	if tex != null:
		tex.texture = _icon_for(item)
	var lbl := vb.get_child(1) as Label
	if lbl != null:
		lbl.text = item.display_name if item.display_name != "" else String(item.id)


func rebuild() -> void:
	for c: Node in get_children():
		c.queue_free()
	_squares.clear()
	_rects.clear()
	_items_by_id.clear()
	if _faction < 0 or _building_id == &"":
		queue_redraw()
		return

	var def: EIBuildingDef = EILibrary.building_def(_building_id)
	_levels = EILibrary.research_levels_for(def)

	var widest: float = 0.0
	for r: int in ROW_COUNT:
		var level: int = r + 1
		var active: bool = level <= _levels
		var row_y: float = r * ROW_HEIGHT + ROW_TOP_PAD + (ROW_HEIGHT - ROW_TOP_PAD - SQUARE.y) * 0.5
		var x: float = LEFT_MARGIN
		if active:
			for item: EIResearchItem in EILibrary.research_items_for(_faction, _building_id, level):
				var btn: Button = _make_square(item)
				add_child(btn)
				btn.position = Vector2(x, row_y)
				btn.size = SQUARE
				_squares[item.id] = btn
				_rects[item.id] = Rect2(Vector2(x, row_y), SQUARE)
				_items_by_id[item.id] = item
				x += SQUARE.x + SQUARE_GAP
			# Per-row "+" add affordance (authoring only — hidden in the read-only in-match viewer).
			if not read_only:
				var add_btn: Button = _make_add_button(level)
				add_child(add_btn)
				add_btn.position = Vector2(x, row_y + (SQUARE.y - SQUARE.y * 0.5) * 0.5)
				add_btn.size = Vector2(SQUARE.y * 0.5, SQUARE.y * 0.5)
				x += SQUARE.y * 0.5 + SQUARE_GAP
		widest = maxf(widest, x)

	custom_minimum_size = Vector2(widest + RIGHT_PAD, ROW_COUNT * ROW_HEIGHT)
	_restyle_squares()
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
		var band := Rect2(0, r * ROW_HEIGHT, w, ROW_HEIGHT - 4.0)
		var base: Color = Constants.RARITY_COLORS.get(rarity, Color(0.3, 0.3, 0.3))
		# Muted backdrop: darken the vibrant rarity color and keep it semi-transparent so squares pop.
		var bg: Color = base.darkened(0.55)
		bg.a = 0.42 if active else 0.16
		draw_rect(band, bg, true)
		# A brighter top edge stripe per row keeps the tiers visually separated.
		var stripe: Color = base.darkened(0.25)
		stripe.a = 0.55 if active else 0.22
		draw_rect(Rect2(0, r * ROW_HEIGHT, w, 3.0), stripe, true)
		# Row label (tier name + level).
		var label: String = "%s — Level %d" % [_tier_name(r), level]
		if not active:
			label += "  (n/a)"
		var lc := Color(0.92, 0.94, 0.98, 1.0 if active else 0.45)
		draw_string(font, Vector2(14, r * ROW_HEIGHT + 22), label,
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

	# Link-mode hint: ring the pending source square.
	if link_mode and _link_source_id != &"" and _rects.has(_link_source_id):
		var sr: Rect2 = _rects[_link_source_id]
		draw_rect(sr.grow(4.0), Color("#3FE0B0"), false, 3.0)


# ---------------------------------------------------------------------------
# Square + add widgets
# ---------------------------------------------------------------------------

func _make_square(item: EIResearchItem) -> Button:
	var b := Button.new()
	b.custom_minimum_size = SQUARE
	b.clip_text = true
	b.tooltip_text = item.description if item.description != "" else String(item.id)

	var vb := VBoxContainer.new()
	vb.set_anchors_preset(Control.PRESET_FULL_RECT)
	vb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vb.add_theme_constant_override("separation", 2)

	var tex := TextureRect.new()
	tex.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tex.size_flags_vertical = Control.SIZE_EXPAND_FILL
	tex.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tex.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	tex.texture = _icon_for(item)
	vb.add_child(tex)

	var lbl := Label.new()
	lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	lbl.text = item.display_name if item.display_name != "" else String(item.id)
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	lbl.add_theme_font_size_override("font_size", 11)
	vb.add_child(lbl)

	b.add_child(vb)
	if read_only:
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
		b.focus_mode = Control.FOCUS_NONE
		b.mouse_entered.connect(func() -> void: item_hovered.emit(item, Rect2(b.global_position, b.size)))
		b.mouse_exited.connect(func() -> void: item_unhovered.emit())
		b.pressed.connect(func() -> void: item_activated.emit(item))
	else:
		b.pressed.connect(_on_square_pressed.bind(item))
	return b


func _make_add_button(level: int) -> Button:
	var b := Button.new()
	b.text = "+"
	b.tooltip_text = "Add a research item at Level %d" % level
	b.add_theme_font_size_override("font_size", 22)
	b.pressed.connect(func() -> void: add_requested.emit(level))
	return b


func _icon_for(item: EIResearchItem) -> Texture2D:
	# Mirror EIResearchTreeEditor._item_texture: explicit icon overrides source card art.
	if item.icon_path != "":
		var t: Texture2D = EILibrary.load_image_texture(item.icon_path)
		if t != null:
			return t
	if item.source_card_id != &"":
		return CardDatabase.get_card_texture(item.source_card_id)
	return null


# ---------------------------------------------------------------------------
# Interaction
# ---------------------------------------------------------------------------

func _on_square_pressed(item: EIResearchItem) -> void:
	if item == null:
		return
	if link_mode:
		_handle_link_click(item)
		return
	set_selected(item.id)
	item_selected.emit(item)


## Two-click edge authoring. First click picks the source; the second forms/toggles the edge between the
## lower-level item (prerequisite) and the higher-level item (dependent). Same-level clicks are ignored.
func _handle_link_click(item: EIResearchItem) -> void:
	if _link_source_id == &"":
		_link_source_id = item.id
		queue_redraw()
		return
	if item.id == _link_source_id:
		_link_source_id = &""  # clicking the source again cancels
		queue_redraw()
		return
	var src: EIResearchItem = _items_by_id.get(_link_source_id, null)
	_link_source_id = &""
	if src == null:
		queue_redraw()
		return
	if src.building_level == item.building_level:
		queue_redraw()  # no horizontal edges
		return
	# Lower level is the prerequisite; higher level is the dependent.
	var prereq: EIResearchItem = src if src.building_level < item.building_level else item
	var dependent: EIResearchItem = item if src.building_level < item.building_level else src
	if prereq.id in dependent.prerequisites:
		dependent.prerequisites.erase(prereq.id)
	else:
		dependent.prerequisites.append(prereq.id)
	tree_changed.emit()
	queue_redraw()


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
		var is_link_src: bool = link_mode and id == _link_source_id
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
