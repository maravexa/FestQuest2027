## CharacterLevelMenu — the player's Character Level screen (opened with P in the overworld).
##
## Shows the character's level + XP progress bar across the top, then the current overworld sub-context's
## skill trees as Q/E-navigable carousel tabs (the same standard rotation the CyberGIRL uses). Each tab is
## a SkillTreeCanvas tinted its faction colour; a dozen blank stub nodes per tree showcase what a full
## skill tree could look like, wired with unlock dependencies from the bottom up. Hovering a node opens a
## detail popup; clicking an available node spends a skill point to unlock it.
##
## Which trees show depends on where the player is: FF25 "The Younger Scrolls" (6 guild trees), FF26
## "Vampirates" (the 7 deadly sins), or FF27 "Cyberfest" (a single stub) — resolved by SkillTreeLibrary.
##
## Hosted on a PROCESS_MODE_ALWAYS CanvasLayer over the paused overworld (same chrome as the pause /
## station menus). Levelling has no live XP source yet, so a clearly-labelled dev button grants XP to
## exercise the spend loop.
class_name CharacterLevelMenu
extends Control

signal closed

const SLIDE_DURATION: float = 0.16
const BUMP_OVERSHOOT: float = 22.0
const DEV_XP_PER_CLICK: int = 60

var _trees: Array[SkillTreeDef] = []
var _context: int = SkillTreeLibrary.Context.FF25
var _current: int = 0
var _is_sliding: bool = false
var _panel_width: float = 0.0

# Chrome nodes.
var _context_label: Label = null
var _level_label: Label = null
var _xp_bar: ProgressBar = null
var _xp_label: Label = null
var _points_label: Label = null
var _sea_bar: ProgressBar = null
var _sea_label: Label = null
var _tree_name_label: Label = null
var _dots_row: HBoxContainer = null
var _clip: Control = null
var _strip: Control = null
var _canvases: Array[SkillTreeCanvas] = []
var _dots: Array[Panel] = []

# Hover detail popup.
var _hover_popup: PanelContainer = null
var _hover_box: VBoxContainer = null


func _init() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build_ui()
	visible = false


func _ready() -> void:
	# Live-refresh when XP / points / unlocks change (e.g. the dev XP button, or a future combat source).
	# Guarded so re-entering the tree (which re-runs _ready) doesn't double-connect.
	if not CharacterProgression.xp_changed.is_connected(_on_xp_changed):
		CharacterProgression.xp_changed.connect(_on_xp_changed)
	if not CharacterProgression.skill_points_changed.is_connected(_on_skill_points_changed):
		CharacterProgression.skill_points_changed.connect(_on_skill_points_changed)
	if not CharacterProgression.leveled_up.is_connected(_on_leveled_up):
		CharacterProgression.leveled_up.connect(_on_leveled_up)
	if not CharacterProgression.sea_relationship_changed.is_connected(_on_sea_relationship_changed):
		CharacterProgression.sea_relationship_changed.connect(_on_sea_relationship_changed)


func _on_xp_changed(_x: int, _n: int, _l: int) -> void:
	_refresh_header()


func _on_skill_points_changed(_p: int) -> void:
	_refresh_header()
	_refresh_all_canvases()


func _on_leveled_up(_l: int, _p: int) -> void:
	_refresh_header()


func _on_sea_relationship_changed(_v: float) -> void:
	_refresh_header()


# ---------------------------------------------------------------------------
# Open / close
# ---------------------------------------------------------------------------

## Opens the menu for the player's CURRENT sub-context (re-resolved each open, since it changes as the
## player moves between the overworld and the islands). Rebuilds the tree tabs, then reveals.
func open() -> void:
	_context = SkillTreeLibrary.current_context()
	_trees = SkillTreeLibrary.trees_for_context(_context)
	_current = 0
	_rebuild_tabs()
	_refresh_header()
	_hide_hover()
	visible = true
	_context_label.text = "%s  —  Skill Trees" % SkillTreeLibrary.context_display_name(_context)
	# Defer the carousel layout until the clip has its real size.
	call_deferred("_layout_strip")


func _close() -> void:
	_hide_hover()
	visible = false
	closed.emit()


func _unhandled_input(event: InputEvent) -> void:
	if not visible:
		return
	if event.is_action_pressed("ui_cancel"):
		accept_event()
		_close()
	elif event.is_action_pressed("cybergirl_tab_left"):
		accept_event()
		_slide_to(_current - 1)
	elif event.is_action_pressed("cybergirl_tab_right"):
		accept_event()
		_slide_to(_current + 1)


# ---------------------------------------------------------------------------
# UI construction (static chrome)
# ---------------------------------------------------------------------------

func _build_ui() -> void:
	var catcher := ColorRect.new()
	catcher.color = Color(0, 0, 0, 0.6)
	catcher.set_anchors_preset(Control.PRESET_FULL_RECT)
	catcher.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(catcher)

	var panel := PanelContainer.new()
	panel.set_anchors_preset(Control.PRESET_FULL_RECT)
	panel.offset_left = 44
	panel.offset_top = 40
	panel.offset_right = -44
	panel.offset_bottom = -40
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	MenuStyle.apply_popup_panel(panel)
	add_child(panel)

	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 10)
	panel.add_child(root)

	# --- Header row: title (left) + close (right).
	var header := HBoxContainer.new()
	root.add_child(header)

	var title := Label.new()
	title.text = "CHARACTER LEVEL"
	title.add_theme_font_size_override("font_size", 30)
	title.add_theme_color_override("font_color", MenuStyle.POPUP_BORDER_GOLD)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(title)

	var close_btn := Button.new()
	close_btn.text = "Close"
	MenuStyle.style_menu_button(close_btn, 16, 130, 40)
	MenuStyle.style_back_button(close_btn)
	close_btn.pressed.connect(_close)
	header.add_child(close_btn)

	_context_label = Label.new()
	_context_label.add_theme_font_size_override("font_size", 15)
	_context_label.add_theme_color_override("font_color", Color(0.72, 0.75, 0.82))
	root.add_child(_context_label)

	# --- Level / XP row.
	var lvl_row := HBoxContainer.new()
	lvl_row.add_theme_constant_override("separation", 14)
	root.add_child(lvl_row)

	_level_label = Label.new()
	_level_label.add_theme_font_size_override("font_size", 24)
	_level_label.custom_minimum_size = Vector2(130, 0)
	lvl_row.add_child(_level_label)

	var xp_col := VBoxContainer.new()
	xp_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	xp_col.add_theme_constant_override("separation", 2)
	lvl_row.add_child(xp_col)

	_xp_bar = ProgressBar.new()
	_xp_bar.show_percentage = false
	_xp_bar.custom_minimum_size = Vector2(0, 20)
	_xp_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	xp_col.add_child(_xp_bar)

	_xp_label = Label.new()
	_xp_label.add_theme_font_size_override("font_size", 12)
	_xp_label.add_theme_color_override("font_color", Color(0.70, 0.73, 0.80))
	xp_col.add_child(_xp_label)

	_points_label = Label.new()
	_points_label.add_theme_font_size_override("font_size", 18)
	_points_label.add_theme_color_override("font_color", Color("#E0C341"))
	_points_label.custom_minimum_size = Vector2(170, 0)
	_points_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_points_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	lvl_row.add_child(_points_label)

	var dev_btn := Button.new()
	dev_btn.text = "Gain XP (dev)"
	dev_btn.tooltip_text = "Placeholder XP source — grants %d XP to test levelling / skill points." % DEV_XP_PER_CLICK
	MenuStyle.style_menu_button(dev_btn, 14, 150, 40)
	dev_btn.pressed.connect(func() -> void: CharacterProgression.add_xp(DEV_XP_PER_CLICK))
	lvl_row.add_child(dev_btn)

	# --- Friend of the Sea relationship (the Painted Sirens faction track). Starts neutral and slides
	# toward the negative as the player harms sea creatures; the sirens will read this later.
	var sea_row := HBoxContainer.new()
	sea_row.add_theme_constant_override("separation", 14)
	root.add_child(sea_row)

	var sea_title := Label.new()
	sea_title.text = "Friend of the Sea"
	sea_title.add_theme_font_size_override("font_size", 16)
	sea_title.add_theme_color_override("font_color", Color(0.55, 0.8, 0.95))
	sea_title.custom_minimum_size = Vector2(180, 0)
	sea_title.tooltip_text = "Your standing with the Painted Sirens. Harming sea creatures lowers it."
	sea_row.add_child(sea_title)

	_sea_bar = ProgressBar.new()
	_sea_bar.show_percentage = false
	_sea_bar.min_value = CharacterProgression.SEA_REL_MIN
	_sea_bar.max_value = CharacterProgression.SEA_REL_MAX
	_sea_bar.step = 0.01
	_sea_bar.custom_minimum_size = Vector2(0, 18)
	_sea_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sea_row.add_child(_sea_bar)

	_sea_label = Label.new()
	_sea_label.add_theme_font_size_override("font_size", 13)
	_sea_label.add_theme_color_override("font_color", Color(0.72, 0.75, 0.82))
	_sea_label.custom_minimum_size = Vector2(150, 0)
	_sea_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_sea_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	sea_row.add_child(_sea_label)

	# --- Tab header: ◀  tree name  ▶  + dots.
	var tab_row := HBoxContainer.new()
	tab_row.add_theme_constant_override("separation", 10)
	root.add_child(tab_row)

	var left_chev := Button.new()
	left_chev.text = "◀ Q"
	MenuStyle.style_menu_button(left_chev, 16, 70, 40)
	left_chev.pressed.connect(func() -> void: _slide_to(_current - 1))
	tab_row.add_child(left_chev)

	_tree_name_label = Label.new()
	_tree_name_label.add_theme_font_size_override("font_size", 26)
	_tree_name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_tree_name_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_tree_name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tab_row.add_child(_tree_name_label)

	var right_chev := Button.new()
	right_chev.text = "E ▶"
	MenuStyle.style_menu_button(right_chev, 16, 70, 40)
	right_chev.pressed.connect(func() -> void: _slide_to(_current + 1))
	tab_row.add_child(right_chev)

	_dots_row = HBoxContainer.new()
	_dots_row.alignment = BoxContainer.ALIGNMENT_CENTER
	_dots_row.add_theme_constant_override("separation", 8)
	root.add_child(_dots_row)

	# --- Body: the sliding carousel of tree canvases.
	_clip = Control.new()
	_clip.clip_contents = true
	_clip.mouse_filter = Control.MOUSE_FILTER_STOP
	_clip.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_clip.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_clip.custom_minimum_size = Vector2(0, 520)
	_clip.resized.connect(_layout_strip)
	root.add_child(_clip)

	_strip = Control.new()
	_strip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_clip.add_child(_strip)

	# --- Footer hint.
	var hint := Label.new()
	hint.text = "Q / E — switch skill tree     •     Click a node to spend a skill point     •     Esc — close"
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint.add_theme_font_size_override("font_size", 13)
	hint.add_theme_color_override("font_color", Color(0.62, 0.65, 0.72))
	root.add_child(hint)

	# --- Hover detail popup (parked beside a node on hover).
	_hover_popup = PanelContainer.new()
	MenuStyle.apply_popup_panel(_hover_popup)
	_hover_popup.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hover_popup.visible = false
	_hover_popup.z_index = 50
	_hover_box = VBoxContainer.new()
	_hover_box.add_theme_constant_override("separation", 4)
	_hover_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hover_popup.add_child(_hover_box)
	add_child(_hover_popup)


# ---------------------------------------------------------------------------
# Tab (carousel) construction
# ---------------------------------------------------------------------------

func _rebuild_tabs() -> void:
	for c: SkillTreeCanvas in _canvases:
		if is_instance_valid(c):
			c.queue_free()
	_canvases.clear()
	for p: Panel in _dots:
		if is_instance_valid(p):
			p.queue_free()
	_dots.clear()

	for tree: SkillTreeDef in _trees:
		var canvas := SkillTreeCanvas.new()
		canvas.set_tree(tree)
		canvas.node_hovered.connect(_on_node_hovered)
		canvas.node_unhovered.connect(_hide_hover)
		canvas.node_clicked.connect(_on_node_clicked)
		_strip.add_child(canvas)
		_canvases.append(canvas)

		var dot := Panel.new()
		dot.custom_minimum_size = Vector2(12, 12)
		dot.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_dots_row.add_child(dot)
		_dots.append(dot)

	_update_tab_header()


func _layout_strip() -> void:
	if _clip == null or _canvases.is_empty():
		return
	_panel_width = _clip.size.x
	var h: float = _clip.size.y
	for i: int in _canvases.size():
		var canvas: SkillTreeCanvas = _canvases[i]
		canvas.position = Vector2(i * _panel_width, 0.0)
		canvas.size = Vector2(_panel_width, h)
	_strip.size = Vector2(_panel_width * maxi(1, _canvases.size()), h)
	_strip.position = Vector2(-_current * _panel_width, 0.0)


func _slide_to(target: int) -> void:
	if _is_sliding or _canvases.is_empty():
		return
	if target < 0 or target >= _canvases.size():
		_play_bump(target < 0)
		return
	if target == _current:
		return
	_hide_hover()
	_current = target
	_is_sliding = true
	_update_tab_header()
	var tween := create_tween()
	tween.tween_property(_strip, "position:x", -_current * _panel_width, SLIDE_DURATION) \
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tween.tween_callback(func() -> void: _is_sliding = false)


## A little rubber-band nudge when trying to page past the first/last tree.
func _play_bump(is_left: bool) -> void:
	if _is_sliding:
		return
	_is_sliding = true
	var base_x: float = -_current * _panel_width
	var dir: float = BUMP_OVERSHOOT if is_left else -BUMP_OVERSHOOT
	var tween := create_tween()
	tween.tween_property(_strip, "position:x", base_x + dir, 0.08).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tween.tween_property(_strip, "position:x", base_x, 0.12).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tween.tween_callback(func() -> void: _is_sliding = false)


func _update_tab_header() -> void:
	if _current < 0 or _current >= _trees.size():
		return
	var tree: SkillTreeDef = _trees[_current]
	_tree_name_label.text = tree.display_name
	_tree_name_label.add_theme_color_override("font_color", tree.accent_color)
	for i: int in _dots.size():
		var dot: Panel = _dots[i]
		if not is_instance_valid(dot):
			continue
		var sb := StyleBoxFlat.new()
		sb.set_corner_radius_all(6)
		sb.bg_color = tree.accent_color if i == _current else Color(0.35, 0.37, 0.43)
		dot.add_theme_stylebox_override("panel", sb)


# ---------------------------------------------------------------------------
# Header refresh
# ---------------------------------------------------------------------------

func _refresh_header() -> void:
	if _level_label == null:
		return
	_level_label.text = "Level %d" % CharacterProgression.level
	var to_next: int = CharacterProgression.current_xp_to_next()
	_xp_bar.max_value = maxf(1.0, float(to_next))
	_xp_bar.value = float(CharacterProgression.xp)
	_xp_label.text = "%d / %d XP to next level" % [CharacterProgression.xp, to_next]
	var pts: int = CharacterProgression.skill_points
	_points_label.text = "Skill Points: %d" % pts
	if _sea_bar != null:
		var sea: float = CharacterProgression.sea_relationship
		_sea_bar.value = sea
		_sea_label.text = _sea_standing_text(sea)


## A short word for the current Friend of the Sea standing. Only neutral-and-below tiers exist so far
## (harming sea creatures is the only mover); positive tiers are reserved for future sea-friendly deeds.
func _sea_standing_text(v: float) -> String:
	if v <= -0.6:
		return "Reviled"
	if v <= -0.25:
		return "Disliked"
	if v < -0.02:
		return "Wary"
	return "Neutral"


func _refresh_all_canvases() -> void:
	for c: SkillTreeCanvas in _canvases:
		if is_instance_valid(c):
			c.refresh_states()


# ---------------------------------------------------------------------------
# Node interaction
# ---------------------------------------------------------------------------

func _on_node_clicked(node: SkillNodeDef) -> void:
	var ok: bool = CharacterProgression.try_unlock(node.id, node.prerequisites, node.cost)
	if ok:
		# skill_points_changed already refreshes the header + canvases; refresh the open popup for feedback.
		if _hover_popup.visible:
			_populate_hover(node)


func _on_node_hovered(node: SkillNodeDef, global_rect: Rect2) -> void:
	_populate_hover(node)
	# Reveal (so reset_size measures real content) then park beside the node, clamped to the viewport.
	_hover_popup.visible = true
	_hover_popup.reset_size()
	var sz: Vector2 = _hover_popup.size
	var vp: Vector2 = get_viewport_rect().size
	var margin: float = 10.0
	# Prefer to the right of the node; flip to the left if it would overflow.
	var x: float = global_rect.position.x + global_rect.size.x + 12.0
	if x + sz.x > vp.x - margin:
		x = global_rect.position.x - sz.x - 12.0
	var y: float = global_rect.position.y
	x = clampf(x, margin, maxf(margin, vp.x - sz.x - margin))
	y = clampf(y, margin, maxf(margin, vp.y - sz.y - margin))
	_hover_popup.position = Vector2(x, y)


func _hide_hover() -> void:
	if _hover_popup != null:
		_hover_popup.visible = false


func _populate_hover(node: SkillNodeDef) -> void:
	for c: Node in _hover_box.get_children():
		c.queue_free()
	var tree: SkillTreeDef = _trees[_current] if _current < _trees.size() else null
	var accent: Color = tree.accent_color if tree != null else Color.WHITE

	var title := Label.new()
	title.text = ("%s — %s" % [tree.display_name, node.display_name]) if tree != null else node.display_name
	title.add_theme_font_size_override("font_size", 17)
	title.add_theme_color_override("font_color", accent)
	_hover_box.add_child(title)

	var status := Label.new()
	status.add_theme_font_size_override("font_size", 13)
	var owned: bool = CharacterProgression.is_unlocked(node.id)
	var reachable: bool = CharacterProgression.prerequisites_met(node.prerequisites)
	var affordable: bool = CharacterProgression.can_afford(node.cost)
	if owned:
		status.text = "✔ Unlocked"
		status.add_theme_color_override("font_color", Color("#66E08A"))
	elif reachable and affordable:
		status.text = "Available — click to spend %d point" % node.cost
		status.add_theme_color_override("font_color", Color("#E0C341"))
	elif reachable:
		status.text = "Available — need %d skill point%s" % [node.cost, "" if node.cost == 1 else "s"]
		status.add_theme_color_override("font_color", Color(0.85, 0.60, 0.35))
	else:
		status.text = "Locked — unlock its prerequisites first"
		status.add_theme_color_override("font_color", Color(0.70, 0.72, 0.78))
	_hover_box.add_child(status)

	var cost := Label.new()
	cost.text = "Cost: %d skill point%s" % [node.cost, "" if node.cost == 1 else "s"]
	cost.add_theme_font_size_override("font_size", 12)
	cost.add_theme_color_override("font_color", Color(0.72, 0.75, 0.82))
	_hover_box.add_child(cost)

	var req := Label.new()
	req.add_theme_font_size_override("font_size", 12)
	if node.prerequisites.is_empty():
		req.text = "Requires: nothing (root skill)"
	else:
		var names: Array[String] = []
		for pre: StringName in node.prerequisites:
			var pn: SkillNodeDef = _node_by_id(pre)
			names.append(pn.display_name if pn != null else String(pre))
		req.text = "Requires: %s" % ", ".join(names)
	req.add_theme_color_override("font_color", Color(0.72, 0.75, 0.82))
	_hover_box.add_child(req)

	var desc := Label.new()
	desc.text = node.description
	desc.add_theme_font_size_override("font_size", 12)
	desc.add_theme_color_override("font_color", Color(0.66, 0.68, 0.74))
	desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	desc.custom_minimum_size = Vector2(280, 0)
	_hover_box.add_child(desc)


func _node_by_id(id: StringName) -> SkillNodeDef:
	if _current >= _trees.size():
		return null
	for n: SkillNodeDef in _trees[_current].nodes:
		if n.id == id:
			return n
	return null
