## SkillTreeCanvas — renders ONE skill tree as a bottom-to-top node graph (one carousel tab).
##
## Modeled on EIResearchTreeCanvas: square image buttons laid out by (tier, column) with dependency
## lines drawn BEHIND them in _draw(). Differs in that it unlocks UPWARD — tier 0 sits at the bottom and
## higher tiers stack above it — and the whole canvas is tinted the tree's faction colour under a black
## translucent overlay (a muted tab background), with the tree name across the top.
##
## The nodes are blank stubs (image-only faces); their details live in a hover popup the owning menu
## parks beside the square (node_hovered / node_unhovered). Clicking an available node emits node_clicked
## so the menu can spend a skill point. Node styling reflects CharacterProgression state live.
class_name SkillTreeCanvas
extends Control

## Mouse entered/left a node — carries the node and its global rect so the menu can place a detail popup.
signal node_hovered(node: SkillNodeDef, global_rect: Rect2)
signal node_unhovered
## A node square was clicked (the menu decides whether it can be unlocked).
signal node_clicked(node: SkillNodeDef)

const SQUARE: Vector2 = Vector2(88, 88)
const COL_GAP: float = 26.0
const ROW_GAP: float = 30.0
const TOP_PAD: float = 58.0     # room for the tree-name header
const BOTTOM_PAD: float = 22.0
const SIDE_PAD: float = 24.0

var _tree: SkillTreeDef = null
var _buttons: Dictionary = {}      # node_id -> Button
var _rects: Dictionary = {}        # node_id -> Rect2 (this control's space)
var _nodes_by_id: Dictionary = {}  # node_id -> SkillNodeDef
var _max_tier: int = 0
var _max_col: int = 0


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	clip_contents = true
	resized.connect(_relayout)


func set_tree(tree: SkillTreeDef) -> void:
	_tree = tree
	_rebuild()


## Re-derive every node's style from CharacterProgression (cheap; call after an unlock or a point change).
func refresh_states() -> void:
	for id_any: Variant in _buttons.keys():
		_apply_state(id_any)
	queue_redraw()


# ---------------------------------------------------------------------------
# Build + layout
# ---------------------------------------------------------------------------

func _rebuild() -> void:
	for c: Node in get_children():
		c.queue_free()
	_buttons.clear()
	_rects.clear()
	_nodes_by_id.clear()
	_max_tier = 0
	_max_col = 0
	if _tree == null:
		queue_redraw()
		return
	for n: SkillNodeDef in _tree.nodes:
		_nodes_by_id[n.id] = n
		_max_tier = maxi(_max_tier, n.tier)
		_max_col = maxi(_max_col, n.column)
	for n: SkillNodeDef in _tree.nodes:
		var b: Button = _make_square(n)
		add_child(b)
		_buttons[n.id] = b
	_relayout()


func _content_size() -> Vector2:
	var w: float = (_max_col + 1) * SQUARE.x + _max_col * COL_GAP
	var h: float = (_max_tier + 1) * SQUARE.y + _max_tier * ROW_GAP
	return Vector2(w, h)


## Top-left of the node block: horizontally centered, vertically BOTTOM-anchored (so the tree grows up
## from the bottom of the tab), never overlapping the header.
func _origin() -> Vector2:
	var cs: Vector2 = _content_size()
	var ox: float = maxf(SIDE_PAD, (size.x - cs.x) * 0.5)
	var oy: float = maxf(TOP_PAD, size.y - BOTTOM_PAD - cs.y)
	return Vector2(ox, oy)


func _pos_for(n: SkillNodeDef) -> Vector2:
	var o: Vector2 = _origin()
	var x: float = o.x + n.column * (SQUARE.x + COL_GAP)
	# tier 0 at the bottom: invert so higher tiers sit higher on screen (smaller y).
	var inv: int = _max_tier - n.tier
	var y: float = o.y + inv * (SQUARE.y + ROW_GAP)
	return Vector2(x, y)


func _relayout() -> void:
	if _tree == null:
		return
	for id_any: Variant in _buttons.keys():
		var id: StringName = id_any
		var n: SkillNodeDef = _nodes_by_id.get(id, null)
		var b: Button = _buttons[id]
		if n == null or not is_instance_valid(b):
			continue
		var p: Vector2 = _pos_for(n)
		b.position = p
		b.size = SQUARE
		_rects[id] = Rect2(p, SQUARE)
	refresh_states()


# ---------------------------------------------------------------------------
# Node squares
# ---------------------------------------------------------------------------

func _make_square(n: SkillNodeDef) -> Button:
	var b := Button.new()
	b.custom_minimum_size = SQUARE
	b.focus_mode = Control.FOCUS_NONE
	b.clip_contents = true
	b.mouse_filter = Control.MOUSE_FILTER_STOP

	# The "square image" face: a faction-tinted placeholder panel filling the button (a real icon can
	# drop in here later). A centered state glyph reads as the skill's lock/unlock status.
	var art := Panel.new()
	art.name = "art"
	art.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	art.offset_left = 5.0
	art.offset_top = 5.0
	art.offset_right = -5.0
	art.offset_bottom = -5.0
	art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(art)

	var glyph := Label.new()
	glyph.name = "glyph"
	glyph.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	glyph.mouse_filter = Control.MOUSE_FILTER_IGNORE
	glyph.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	glyph.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	glyph.add_theme_font_size_override("font_size", 30)
	b.add_child(glyph)

	b.mouse_entered.connect(func() -> void: node_hovered.emit(n, Rect2(b.global_position, b.size)))
	b.mouse_exited.connect(func() -> void: node_unhovered.emit())
	b.pressed.connect(func() -> void: node_clicked.emit(n))
	return b


## Style one node by its live CharacterProgression state: owned / available (affordable) / reachable but
## unaffordable / locked-behind-prerequisites.
func _apply_state(id_any: Variant) -> void:
	var id: StringName = id_any
	var b: Button = _buttons.get(id, null)
	var n: SkillNodeDef = _nodes_by_id.get(id, null)
	if not is_instance_valid(b) or n == null or _tree == null:
		return

	var owned: bool = CharacterProgression.is_unlocked(id)
	var reachable: bool = CharacterProgression.prerequisites_met(n.prerequisites)
	var affordable: bool = CharacterProgression.can_afford(n.cost)

	var accent: Color = _tree.accent_color
	var border: Color
	var glyph_text: String
	var glyph_col: Color = accent
	var art_fill: Color
	var art_alpha: float
	var dim: bool = false

	if owned:
		border = accent
		glyph_text = "★"
		art_fill = _tree.fill_color.lightened(0.12)
		art_alpha = 1.0
	elif reachable and affordable:
		border = Color("#E0C341")   # gold: unlockable right now
		glyph_text = "+"
		glyph_col = Color("#E0C341")
		art_fill = _tree.fill_color.darkened(0.15)
		art_alpha = 0.9
	elif reachable:
		border = accent.darkened(0.1)   # reachable but no points to spend
		glyph_text = "+"
		glyph_col = accent.darkened(0.1)
		art_fill = _tree.fill_color.darkened(0.35)
		art_alpha = 0.7
	else:
		border = Color(0.30, 0.32, 0.38)   # locked behind prerequisites
		glyph_text = "–"   # en dash
		glyph_col = Color(0.55, 0.58, 0.64)
		art_fill = _tree.fill_color.darkened(0.6)
		art_alpha = 0.55
		dim = true

	# Button chrome (border + hover).
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.09, 0.10, 0.13, 0.94)
	sb.set_corner_radius_all(8)
	sb.set_content_margin_all(0)
	sb.set_border_width_all(3 if (owned or (reachable and affordable)) else 2)
	sb.border_color = border
	var hover := sb.duplicate() as StyleBoxFlat
	hover.bg_color = Color(0.14, 0.16, 0.20, 0.98)
	b.add_theme_stylebox_override("normal", sb)
	b.add_theme_stylebox_override("hover", hover)
	b.add_theme_stylebox_override("pressed", hover)
	b.add_theme_stylebox_override("focus", sb)
	b.modulate = Color(0.72, 0.72, 0.78, 1.0) if dim else Color(1, 1, 1, 1)

	# Art face.
	var art := b.get_node_or_null("art") as Panel
	if art != null:
		var art_sb := StyleBoxFlat.new()
		art_fill.a = art_alpha
		art_sb.bg_color = art_fill
		art_sb.set_corner_radius_all(5)
		art.add_theme_stylebox_override("panel", art_sb)

	var glyph := b.get_node_or_null("glyph") as Label
	if glyph != null:
		glyph.text = glyph_text
		glyph.add_theme_color_override("font_color", glyph_col)


# ---------------------------------------------------------------------------
# Background tint + dependency lines
# ---------------------------------------------------------------------------

func _draw() -> void:
	# Muted faction background: the full-strength tree colour under a black translucent overlay.
	if _tree != null:
		draw_rect(Rect2(Vector2.ZERO, size), _tree.fill_color, true)
	draw_rect(Rect2(Vector2.ZERO, size), Color(0.0, 0.0, 0.0, 0.55), true)

	if _tree == null:
		return

	# Tree name header, centered along the top band.
	var font: Font = get_theme_default_font()
	var fsize: int = 30
	var name_w: float = font.get_string_size(_tree.display_name, HORIZONTAL_ALIGNMENT_LEFT, -1, fsize).x
	draw_string(font, Vector2((size.x - name_w) * 0.5, 40.0), _tree.display_name,
		HORIZONTAL_ALIGNMENT_LEFT, -1, fsize, _tree.accent_color)

	# Dependency edges: prerequisite (lower tier, its TOP edge) → dependent (higher tier, its BOTTOM edge),
	# so every line reads as flowing upward into the node it unlocks.
	for id_any: Variant in _nodes_by_id.keys():
		var id: StringName = id_any
		var n: SkillNodeDef = _nodes_by_id[id]
		if n == null or not _rects.has(id):
			continue
		var to_r: Rect2 = _rects[id]
		for pre_any: Variant in n.prerequisites:
			var pre: StringName = pre_any
			if not _rects.has(pre):
				continue
			var from_r: Rect2 = _rects[pre]
			var from_pt := Vector2(from_r.position.x + from_r.size.x * 0.5, from_r.position.y)
			var to_pt := Vector2(to_r.position.x + to_r.size.x * 0.5, to_r.position.y + to_r.size.y)
			var lit: bool = CharacterProgression.is_unlocked(id) or CharacterProgression.is_unlocked(pre)
			var col: Color = _tree.accent_color if lit else Color(0.55, 0.60, 0.70, 0.7)
			draw_line(from_pt, to_pt, col, 3.0 if lit else 2.0, true)
			# Arrow head pointing UP into the dependent's bottom edge.
			var dir: Vector2 = (to_pt - from_pt).normalized()
			var perp := Vector2(-dir.y, dir.x)
			draw_colored_polygon(PackedVector2Array([
				to_pt,
				to_pt - dir * 11.0 + perp * 5.0,
				to_pt - dir * 11.0 - perp * 5.0,
			]), col)
