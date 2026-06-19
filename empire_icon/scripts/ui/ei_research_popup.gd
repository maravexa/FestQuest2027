## EIResearchPopup — the in-match research view: the canonical research tree as a playable popup.
##
## Opened from the bottom-bar "Research" button (and the Command Center popup's copy). A single global
## overlay with a BUILDING SWITCHER that shows the selected building's tree via EIResearchTreeCanvas in
## READ-ONLY mode. Nodes are dependency-gated: an item is LOCKED until its prerequisites are researched
## (EIFactionState.prerequisites_met). Hovering a node shows a detail card (cost / time / buffs /
## prerequisites / status); clicking an available + affordable node researches THAT item
## (EIFactionState.try_research_item — the one-at-a-time / producing / cost rules are enforced there).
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
var _building_id: StringName = &"command_center"
var _avail_ids: Dictionary = {}  # id -> true, the currently-available items (rebuilt each refresh)

var _backdrop: ColorRect = null
var _building_opt: OptionButton = null
var _canvas: EIResearchTreeCanvas = null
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
	_populate_buildings()
	_canvas.read_only = true
	_canvas.state_resolver = Callable(self, "_node_state")
	_canvas.set_building(_state.faction, _building_id)
	visible = true
	_hide_detail()
	_refresh()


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

	_backdrop = ColorRect.new()
	_backdrop.color = Color(0.0, 0.0, 0.0, 0.55)
	_backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	_backdrop.mouse_filter = Control.MOUSE_FILTER_STOP
	_backdrop.gui_input.connect(_on_backdrop_input)
	add_child(_backdrop)

	# Full-rect with generous margins → a large centred panel that tracks the viewport size.
	var frame := PanelContainer.new()
	frame.set_anchors_preset(Control.PRESET_FULL_RECT)
	frame.offset_left = 80.0
	frame.offset_top = 56.0
	frame.offset_right = -80.0
	frame.offset_bottom = -56.0
	frame.mouse_filter = Control.MOUSE_FILTER_STOP
	MenuStyle.apply_popup_panel(frame)
	add_child(frame)

	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 8)
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.size_flags_vertical = Control.SIZE_EXPAND_FILL
	frame.add_child(col)

	# Top bar: title · building switcher · close.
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
	var blbl := Label.new()
	blbl.text = "Building:"
	blbl.add_theme_color_override("font_color", Color(0.7, 0.72, 0.8))
	bar.add_child(blbl)
	_building_opt = OptionButton.new()
	_building_opt.custom_minimum_size = Vector2(220, 0)
	_building_opt.item_selected.connect(_on_building_selected)
	bar.add_child(_building_opt)
	var close_btn := Button.new()
	close_btn.text = "Close (Esc)"
	close_btn.pressed.connect(close)
	bar.add_child(close_btn)

	col.add_child(HSeparator.new())

	# The tree canvas in a scroll region (it can grow wider/taller than the panel).
	var scroll := ScrollContainer.new()
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	col.add_child(scroll)
	_canvas = Canvas.new()
	_canvas.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_canvas.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_canvas.item_activated.connect(_on_item_activated)
	_canvas.item_hovered.connect(_on_item_hovered)
	_canvas.item_unhovered.connect(_on_item_unhovered)
	scroll.add_child(_canvas)

	# Empty-state hint, overlaid (centred) over the tree when the selected building has no authored
	# research yet, so the popup never shows a blank body. A second child of the PanelContainer fills
	# the same inner rect as `col`; mouse-ignore so it never blocks the switcher / close button beneath
	# it. Hidden by default; toggled per-building in _refresh().
	_empty_hint = Label.new()
	_empty_hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_empty_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_empty_hint.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_empty_hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_empty_hint.add_theme_font_size_override("font_size", 18)
	_empty_hint.add_theme_color_override("font_color", Color(0.78, 0.80, 0.86))
	_empty_hint.text = "No research has been authored for this building yet.\n\nResearch trees are created in the Research Tree Editor (Auto-populate → Save to Core)."
	_empty_hint.visible = false
	frame.add_child(_empty_hint)


func _populate_buildings() -> void:
	if _building_opt == null:
		return
	_building_opt.clear()
	var faction: int = _state.faction
	var seen: Dictionary = {}
	var idx: int = 0
	var first_id: StringName = &""
	for def: EIBuildingDef in EILibrary.building_defs():
		if def == null or seen.has(def.id):
			continue
		# List buildings that carry authored research for this faction, PLUS the canonical research
		# hosts (command center + barracks) so the switcher is never empty — even before any research
		# is authored. Without this an unauthored faction shows a blank dropdown (and the canvas then
		# renders nothing, so the whole popup looks collapsed instead of filling the screen).
		if not (_faction_building_has_research(faction, def.id) or def.is_command_center or def.is_barracks):
			continue
		seen[def.id] = true
		_building_opt.add_item(EILibrary.display_name_for(def, faction))
		_building_opt.set_item_metadata(idx, def.id)
		if first_id == &"":
			first_id = def.id
		if def.id == _building_id:
			_building_opt.select(idx)
		idx += 1
	if idx == 0:
		_building_id = &""
		return
	# If the remembered building has no research, fall back to the first listed one.
	if not _building_has_option(_building_id):
		_building_id = first_id
		_building_opt.select(0)


func _faction_building_has_research(faction: int, building_id: StringName) -> bool:
	for it: EIResearchItem in EILibrary.faction_research_items(faction):
		if it != null and it.building_id == building_id:
			return true
	return false


func _building_has_option(building_id: StringName) -> bool:
	for i: int in _building_opt.item_count:
		if StringName(_building_opt.get_item_metadata(i)) == building_id:
			return true
	return false


func _on_building_selected(idx: int) -> void:
	_building_id = StringName(_building_opt.get_item_metadata(idx))
	_hide_detail()
	_canvas.set_building(_state.faction, _building_id)
	_refresh()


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
	# Show the empty-state hint when the selected building has no authored research (its tree is bare).
	if _empty_hint != null:
		_empty_hint.visible = _building_id != &"" and not _faction_building_has_research(_state.faction, _building_id)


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
