## EIResearchPopup — the in-match research view: the canonical research tree as a playable popup.
##
## Opened from the bottom-bar "Research" button (and the Command Center popup's copy). A single global
## overlay with a row of BUILDING TABS (Command Center always first) that shows the selected building's
## tree via EIResearchTreeCanvas in READ-ONLY mode. Nodes are dependency-gated: an item is LOCKED until
## its prerequisites are researched (EIFactionState.prerequisites_met). Hovering a node shows a detail
## card (cost / time / buffs / prerequisites / status); clicking an available + affordable node researches
## THAT item (EIFactionState.try_research_item — the one-at-a-time / producing / cost rules are enforced
## there).
##
## The switcher is a row of plain Buttons (a tabbed panel), NOT an OptionButton: an OptionButton opens its
## list as a subwindow PopupMenu, whose selection did not route back reliably inside this nested match HUD
## (the dropdown "did nothing"). Tabs handle their own click directly, so switching buildings just works.
##
## Owned by EIMatchController (created once, added to the HUD root, ticked each frame). Presentation only:
## it reads the player's EIFactionState / EIEconomy and routes a click back through try_research_item.
class_name EIResearchPopup
extends Control

const Canvas := preload("res://empire_icon/scripts/ui/ei_research_tree_canvas.gd")

## Called after a successful research start so the controller can refresh the bottom bar (the ring/title).
var on_changed: Callable = Callable()

var world: EIWorld = null
var _state: EIFactionState = null
var _eco: EIEconomy = null

var _built: bool = false
## The active research SUBJECT: a building or a unit (its card id). _building_id holds the subject id.
var _subject_kind: int = EIResearchItem.SubjectKind.BUILDING
var _building_id: StringName = &"command_center"
var _avail_ids: Dictionary = {}  # id -> true, the currently-available items (rebuilt each refresh)

var _backdrop: ColorRect = null
var _frame: PanelContainer = null
var _tab_bar: HBoxContainer = null
var _tab_ids: Array[StringName] = []     # the subject id each tab drives (parallel to _tab_buttons)
var _tab_kinds: Array[int] = []          # the subject KIND of each tab (building / unit)
var _tab_buttons: Array[Button] = []     # the live tab buttons (kept so styling never indexes stale nodes)
var _canvas: EIResearchTreeCanvas = null
var _scroll: ScrollContainer = null
var _empty_hint: Label = null
var _detail: PanelContainer = null
var _detail_box: VBoxContainer = null


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	visible = false


# ---------------------------------------------------------------------------
# Open / close
# ---------------------------------------------------------------------------

func open(w: EIWorld) -> void:
	world = w
	if world == null:
		return
	_state = world.player_state()
	_eco = world.player_economy()
	if _state == null:
		return
	if not _built:
		_build()
	_canvas.read_only = true
	_canvas.state_resolver = Callable(self, "_node_state")
	_canvas.progress_resolver = Callable(self, "_node_progress")
	# Always (re)open on the Command Center tab. Make the popup visible FIRST so _refresh() (called by
	# _select_subject) isn't skipped by its own `not visible` guard — _select_subject then drives the
	# canvas and populates node states before the player sees it.
	_subject_kind = EIResearchItem.SubjectKind.BUILDING
	_building_id = &"command_center"
	visible = true
	# Force a full-rect fill of the HUD now that we're shown — guards against the anchor rect not having
	# resolved to the parent size while the popup sat hidden (which would shrink-wrap the framed panel).
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_rebuild_tabs()
	_select_subject(_subject_kind, _building_id)
	_hide_detail()
	_resize_popup()


func close() -> void:
	visible = false
	_hide_detail()


func is_open() -> bool:
	return visible


## Re-style the nodes live (research finishing, resources changing). Called by the controller each frame.
func tick() -> void:
	if not visible:
		return
	if world == null or _state == null or not is_instance_valid(world):
		close()
		return
	_refresh()


# ---------------------------------------------------------------------------
# UI construction
# ---------------------------------------------------------------------------

func _build() -> void:
	_built = true
	resized.connect(_resize_popup)

	_backdrop = ColorRect.new()
	_backdrop.color = Color(0.0, 0.0, 0.0, 0.55)
	_backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	_backdrop.mouse_filter = Control.MOUSE_FILTER_STOP
	_backdrop.gui_input.connect(_on_backdrop_input)
	add_child(_backdrop)

	# Full-rect with generous margins → a large centred panel that tracks the viewport size. The
	# custom_minimum_size floor guarantees the framed panel can never shrink-wrap to just its title +
	# tab row even if the anchor rect resolves degenerately (the long-standing "small panel" symptom).
	var frame := PanelContainer.new()
	_frame = frame
	frame.set_anchors_preset(Control.PRESET_FULL_RECT)
	frame.offset_left = 80.0
	frame.offset_top = 56.0
	frame.offset_right = -80.0
	frame.offset_bottom = -56.0
	frame.custom_minimum_size = Vector2.ZERO
	frame.mouse_filter = Control.MOUSE_FILTER_STOP
	MenuStyle.apply_popup_panel(frame)
	add_child(frame)

	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 8)
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.size_flags_vertical = Control.SIZE_EXPAND_FILL
	frame.add_child(col)

	# Top bar: title · close.
	var bar := HBoxContainer.new()
	bar.add_theme_constant_override("separation", 10)
	col.add_child(bar)
	var title := Label.new()
	title.text = "RESEARCH"
	title.add_theme_font_size_override("font_size", 20)
	title.add_theme_color_override("font_color", Color("#E0C341"))
	bar.add_child(title)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.add_child(spacer)
	var close_btn := Button.new()
	close_btn.text = "Close (Esc)"
	close_btn.pressed.connect(close)
	bar.add_child(close_btn)

	# Building tabs (one per building, Command Center first). Wrapped in a horizontal scroll so a long
	# row (many buildings / long faction-specific names) never overflows the panel.
	var tab_scroll := ScrollContainer.new()
	tab_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	tab_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	tab_scroll.custom_minimum_size = Vector2(0, 44)
	col.add_child(tab_scroll)
	_tab_bar = HBoxContainer.new()
	_tab_bar.add_theme_constant_override("separation", 6)
	tab_scroll.add_child(_tab_bar)

	col.add_child(HSeparator.new())

	# Tree canvas in a scroll region. The scroll is a DIRECT child of the VBox with EXPAND_FILL, so the
	# container stretches it to fill the remaining height — the proven pattern (mirrors the Research Tree
	# Editor and this popup's own original layout). The earlier plain-Control wrapper that hosted the
	# scroll via anchors collapsed to zero height in this nested match HUD, which left the framed panel
	# shrink-wrapped to its title + tabs ("small panel, no content"). The min height keeps the tree area
	# visible regardless of how the surrounding anchors resolve; the canvas (taller) then scrolls within.
	var scroll := ScrollContainer.new()
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.custom_minimum_size = Vector2(0.0, 120.0)
	col.add_child(scroll)
	_scroll = scroll
	_canvas = Canvas.new()
	_canvas.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_canvas.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_canvas.item_activated.connect(_on_item_activated)
	_canvas.item_hovered.connect(_on_item_hovered)
	_canvas.item_unhovered.connect(_on_item_unhovered)
	scroll.add_child(_canvas)

	# Empty-state hint, shown INSTEAD of the tree when the selected building has no authored research yet
	# (so the popup never shows a blank body). A sibling VBox child with the same EXPAND_FILL + min height
	# as the scroll; _refresh() swaps which of the two is visible. Hidden by default.
	_empty_hint = Label.new()
	_empty_hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_empty_hint.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_empty_hint.custom_minimum_size = Vector2(0.0, 120.0)
	_empty_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_empty_hint.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_empty_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_empty_hint.add_theme_font_size_override("font_size", 18)
	_empty_hint.add_theme_color_override("font_color", Color(0.78, 0.80, 0.86))
	_empty_hint.text = "No research has been authored for this building yet.\n\nResearch trees are created in the Research Tree Editor (Auto-populate → Save to Core)."
	_empty_hint.visible = false
	col.add_child(_empty_hint)


## Rebuild the building tab row. Command Center is ALWAYS the first tab, then the Barracks, then every
## other building that carries authored research for this faction. One plain Button per building (a tab);
## clicking it switches the tree. Mirrors the old dropdown's building set, minus the OptionButton.
func _rebuild_tabs() -> void:
	if _tab_bar == null or _state == null:
		return
	# Remove old tabs from the tree immediately (so a reopen never overlaps stale buttons or throws off
	# _style_tabs' indexing) and queue them for safe deletion.
	for c: Node in _tab_bar.get_children():
		_tab_bar.remove_child(c)
		c.queue_free()
	_tab_ids.clear()
	_tab_kinds.clear()
	_tab_buttons.clear()

	var faction: int = _state.faction
	# BUILDINGS first: Command Center + Barracks forced (so the row is never empty), then any other
	# building carrying authored research (mods / future buildings).
	var ordered: Array[StringName] = []
	var seen: Dictionary = {}
	for forced: StringName in [&"command_center", &"barracks"]:
		if not seen.has(forced) and EILibrary.building_def(forced) != null:
			ordered.append(forced)
			seen[forced] = true
	for def: EIBuildingDef in EILibrary.building_defs():
		if def == null or seen.has(def.id):
			continue
		if _faction_subject_has_research(faction, EIResearchItem.SubjectKind.BUILDING, def.id) or def.is_command_center or def.is_barracks:
			ordered.append(def.id)
			seen[def.id] = true
	for bid: StringName in ordered:
		var def: EIBuildingDef = EILibrary.building_def(bid)
		_add_tab(EIResearchItem.SubjectKind.BUILDING, bid, EILibrary.display_name_for(def, faction) if def != null else String(bid))

	# Then a tab per UNIT that carries authored research (units only show when they have research).
	for card_id: StringName in _research_unit_ids(faction):
		var c: CardDefinition = CardDatabase.get_card(card_id)
		_add_tab(EIResearchItem.SubjectKind.UNIT, card_id, c.card_name if c != null and c.card_name != "" else String(card_id))

	# Make sure the remembered subject is one of the tabs; otherwise fall back to the first (Command
	# Center). _select_subject (called by open()) applies it and styles the active tab.
	if not _has_tab(_subject_kind, _building_id):
		if _tab_ids.is_empty():
			_subject_kind = EIResearchItem.SubjectKind.BUILDING
			_building_id = &""
		else:
			_subject_kind = _tab_kinds[0]
			_building_id = _tab_ids[0]


## Add one subject tab (building or unit). NOTE: do NOT clip_text — a clipped Button excludes its label
## from its minimum width, so in the HBoxContainer the tab collapses to just its margins and the name
## vanishes. Let each tab size to its label; the tab row's horizontal ScrollContainer handles a long row.
func _add_tab(kind: int, id: StringName, label: String) -> void:
	var tab := Button.new()
	tab.text = label
	tab.focus_mode = Control.FOCUS_NONE
	tab.add_theme_font_size_override("font_size", 15)
	tab.pressed.connect(_select_subject.bind(kind, id))
	_tab_bar.add_child(tab)
	_tab_ids.append(id)
	_tab_kinds.append(kind)
	_tab_buttons.append(tab)


func _has_tab(kind: int, id: StringName) -> bool:
	for i: int in _tab_ids.size():
		if _tab_kinds[i] == kind and _tab_ids[i] == id:
			return true
	return false


## Unit card ids (sorted by rarity then name) that carry authored research for this faction.
func _research_unit_ids(faction: int) -> Array:
	var ids: Array = []
	var seen: Dictionary = {}
	for it: EIResearchItem in EILibrary.faction_research_items(faction):
		if it != null and it.is_unit_subject() and not seen.has(it.building_id):
			seen[it.building_id] = true
			ids.append(it.building_id)
	ids.sort_custom(func(a, b) -> bool:
		var ca: CardDefinition = CardDatabase.get_card(a)
		var cb: CardDefinition = CardDatabase.get_card(b)
		var ra: int = ca.rarity if ca != null else 0
		var rb: int = cb.rarity if cb != null else 0
		if ra != rb:
			return ra < rb
		return String(a) < String(b))
	return ids


func _faction_subject_has_research(faction: int, subject_kind: int, subject_id: StringName) -> bool:
	for it: EIResearchItem in EILibrary.faction_research_items(faction):
		if it != null and it.subject_kind == subject_kind and it.building_id == subject_id:
			return true
	return false


## Switch the tree to a subject (building or unit): drive the canvas, restyle the tabs (active
## highlighted), and refresh node states. The shared entry point for the tab buttons and open().
func _select_subject(subject_kind: int, subject_id: StringName) -> void:
	if _state == null:
		return
	_subject_kind = subject_kind
	_building_id = subject_id
	_hide_detail()
	if _canvas != null:
		_canvas.set_subject(_state.faction, _subject_kind, _building_id)
	_style_tabs()
	_refresh()


## Highlight the active tab (bright text + gold underline) and dim the rest.
func _style_tabs() -> void:
	for i: int in _tab_buttons.size():
		var tab: Button = _tab_buttons[i]
		if not is_instance_valid(tab):
			continue
		_apply_tab_style(tab, _tab_kinds[i] == _subject_kind and _tab_ids[i] == _building_id)


func _apply_tab_style(tab: Button, active: bool) -> void:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.18, 0.20, 0.26, 1.0) if active else Color(0.10, 0.11, 0.14, 1.0)
	sb.corner_radius_top_left = 6
	sb.corner_radius_top_right = 6
	sb.content_margin_left = 14
	sb.content_margin_right = 14
	sb.content_margin_top = 6
	sb.content_margin_bottom = 6
	sb.border_width_bottom = 3
	sb.border_color = Color("#E0C341") if active else Color(0.22, 0.24, 0.30)
	var hover := sb.duplicate() as StyleBoxFlat
	hover.bg_color = sb.bg_color.lightened(0.08)
	tab.add_theme_stylebox_override("normal", sb)
	tab.add_theme_stylebox_override("hover", hover)
	tab.add_theme_stylebox_override("pressed", hover)
	tab.add_theme_stylebox_override("focus", sb)
	tab.add_theme_color_override("font_color", Color("#F2E4A6") if active else Color(0.72, 0.74, 0.80))
	tab.add_theme_color_override("font_hover_color", Color.WHITE)


# ---------------------------------------------------------------------------
# State / refresh
# ---------------------------------------------------------------------------

func _refresh() -> void:
	if not visible or _state == null:
		return
	_avail_ids = {}
	for it in _state.available_research_items():
		if it != null:
			_avail_ids[it.id] = true
	if _canvas != null:
		_canvas.refresh_states()
	# Swap the tree for the empty-state hint when the selected subject has no authored research (a bare
	# tree). Exactly one of the two is visible, each filling the body, so neither can collapse the panel.
	var has_research: bool = _building_id != &"" and _faction_subject_has_research(_state.faction, _subject_kind, _building_id)
	if _scroll != null:
		_scroll.visible = has_research
	if _empty_hint != null:
		_empty_hint.visible = not has_research


## item (EIResearchItem) -> EIResearchTreeCanvas.NodeState. Uses only public faction state.
func _node_state(item: EIResearchItem) -> int:
	if _state == null or item == null:
		return Canvas.NodeState.AVAILABLE
	var civ: EICivProgression = _state.civ
	if civ.is_researched(item.id):
		return Canvas.NodeState.DONE
	if civ.is_researching() and civ.researching_item_id() == item.id:
		return Canvas.NodeState.ACTIVE
	if not _avail_ids.has(item.id):
		return Canvas.NodeState.LOCKED
	if _eco != null and not _eco.can_afford(item.effective_cost()):
		return Canvas.NodeState.UNAFFORDABLE
	return Canvas.NodeState.AVAILABLE


## item (EIResearchItem) -> 0..1 research progress, but only for the item currently being researched (so
## the on-square donut fills only on the ACTIVE node). Anything else returns 0 (no ring).
func _node_progress(item: EIResearchItem) -> float:
	if _state == null or item == null:
		return 0.0
	var civ: EICivProgression = _state.civ
	if civ.is_researching() and civ.researching_item_id() == item.id:
		return civ.research_fraction()
	return 0.0


func _on_item_activated(item: EIResearchItem) -> void:
	if _state == null or item == null:
		return
	# try_research_item enforces availability + prerequisites + one-at-a-time + cost; a blocked click is a
	# harmless no-op (e.g. while another node is mid-research or the HQ is spawning a villager).
	if _state.try_research_item(item):
		if on_changed.is_valid():
			on_changed.call()
	_refresh()


# ---------------------------------------------------------------------------
# Hover detail card
# ---------------------------------------------------------------------------

func _on_item_hovered(item: EIResearchItem, global_rect: Rect2) -> void:
	if item == null:
		return
	_build_detail(item)
	_position_detail(global_rect)


func _on_item_unhovered() -> void:
	_hide_detail()


func _hide_detail() -> void:
	if _detail != null:
		_detail.visible = false


func _build_detail(item: EIResearchItem) -> void:
	if _detail == null:
		_detail = PanelContainer.new()
		_detail.mouse_filter = Control.MOUSE_FILTER_IGNORE
		MenuStyle.apply_popup_panel(_detail)
		add_child(_detail)
		_detail_box = VBoxContainer.new()
		_detail_box.add_theme_constant_override("separation", 4)
		_detail_box.custom_minimum_size = Vector2(280, 0)
		_detail.add_child(_detail_box)
	for c: Node in _detail_box.get_children():
		c.queue_free()

	# Header: icon + name.
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 8)
	head.add_child(EIWidgets.portrait_rect(EICivCommands.research_item_texture(item), 44.0, Color(0.2, 0.22, 0.28)))
	var name_lbl := Label.new()
	name_lbl.text = item.display_name if item.display_name != "" else String(item.id)
	name_lbl.add_theme_font_size_override("font_size", 16)
	name_lbl.add_theme_color_override("font_color", Color("#E0C341"))
	name_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	name_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(name_lbl)
	_detail_box.add_child(head)

	# Status line (Locked / Available / Researching / Done).
	_detail_box.add_child(_status_label(item))

	if item.description != "":
		var desc := Label.new()
		desc.text = item.description
		desc.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		desc.add_theme_color_override("font_color", Color(0.8, 0.82, 0.88))
		_detail_box.add_child(desc)

	# Cost + time.
	var cost := RichTextLabel.new()
	cost.bbcode_enabled = true
	cost.fit_content = true
	cost.scroll_active = false
	cost.autowrap_mode = TextServer.AUTOWRAP_OFF
	cost.mouse_filter = Control.MOUSE_FILTER_IGNORE
	cost.text = "Cost: %s" % EIWidgets.cost_markup(item.effective_cost(), _eco)
	_detail_box.add_child(cost)
	_detail_box.add_child(_dim_line("Time: %ds" % int(round(item.effective_seconds()))))

	# Buffs.
	if not item.effects.is_empty():
		_detail_box.add_child(_section_line("Buffs"))
		for e: EIResearchEffect in item.effects:
			if e != null:
				_detail_box.add_child(_dim_line("• %s" % e.describe()))

	# Prerequisites (with ✓ / ✗ for researched state).
	if not item.prerequisites.is_empty():
		_detail_box.add_child(_section_line("Requires"))
		for pre_id in item.prerequisites:
			var done: bool = _state != null and _state.civ.is_researched(pre_id)
			var line := Label.new()
			line.text = "%s %s" % ["✓" if done else "✗", _item_name(StringName(pre_id))]
			line.add_theme_color_override("font_color", Color("#4FE08A") if done else Color("#FF9F6B"))
			_detail_box.add_child(line)


func _status_label(item: EIResearchItem) -> Label:
	var l := Label.new()
	var state: int = _node_state(item)
	match state:
		Canvas.NodeState.DONE:
			l.text = "✓ Researched"; l.add_theme_color_override("font_color", Color("#4FE08A"))
		Canvas.NodeState.ACTIVE:
			l.text = "Researching… %d%%" % int(_state.civ.research_fraction() * 100.0)
			l.add_theme_color_override("font_color", Color("#E0C341"))
		Canvas.NodeState.AVAILABLE:
			l.text = "Available — click to research"; l.add_theme_color_override("font_color", Color("#9FD6FF"))
		Canvas.NodeState.UNAFFORDABLE:
			l.text = "Can't afford yet"; l.add_theme_color_override("font_color", Color("#C98A3A"))
		Canvas.NodeState.LOCKED:
			l.text = "Locked — research its prerequisites / build its building"
			l.add_theme_color_override("font_color", Color(0.7, 0.72, 0.8))
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return l


func _item_name(item_id: StringName) -> String:
	for it: EIResearchItem in EILibrary.faction_research_items(_state.faction):
		if it != null and it.id == item_id:
			return it.display_name if it.display_name != "" else String(it.id)
	return String(item_id)


func _section_line(text: String) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", 13)
	l.add_theme_color_override("font_color", Color("#3FE0B0"))
	return l


func _dim_line(text: String) -> Label:
	var l := Label.new()
	l.text = text
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.add_theme_color_override("font_color", Color(0.8, 0.82, 0.88))
	return l


## Park the detail card beside the hovered square (rect in global/self space), flipping left if it would
## run off the right edge, clamped to an 8px margin — mirrors TDPreviewController / EIHud build-details.
func _position_detail(rect: Rect2) -> void:
	if _detail == null:
		return
	_detail.visible = true
	_detail.reset_size()
	var sz: Vector2 = _detail.size
	var p := Vector2(rect.position.x + rect.size.x + 12.0, rect.position.y)
	if p.x + sz.x > size.x - 8.0:
		p.x = rect.position.x - sz.x - 12.0
	p.x = clampf(p.x, 8.0, maxf(8.0, size.x - sz.x - 8.0))
	p.y = clampf(p.y, 8.0, maxf(8.0, size.y - sz.y - 8.0))
	_detail.position = p


func _on_backdrop_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		close()


func _resize_popup() -> void:
	if _frame == null: return
	var inset: float = 12.0 if size.x < 900.0 else 48.0
	_frame.offset_left = inset
	_frame.offset_right = -inset
	_frame.offset_top = 40.0
	_frame.offset_bottom = -12.0
