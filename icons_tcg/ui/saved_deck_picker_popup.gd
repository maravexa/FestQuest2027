## Modal wrapper around the shared Deck Picker Grid. Callers may supply indexed editor actions.
class_name SavedDeckPickerPopup
extends Control

signal deck_picked(deck: DeckDefinition)
signal entry_picked(entry: Dictionary)
signal dismissed
const GRID_SCRIPT = preload("res://icons_tcg/ui/deck_picker_grid.gd")
const VIEWPORT_FILL: float = 0.9
const POPUP_MIN_SIZE := Vector2(760, 520)
var current_deck_name: StringName = &""
var current_key: String = ""
var catalog_label: String = ""
var preserve_entry_order := false
var entries_provider: Callable
var heading_text := "CHOOSE YOUR DECK"
var search_hint := ""
var _catalog_refresh_pending: bool = false
var _center: CenterContainer
var _keyboard_height := -1.0
var _panel: PanelContainer
var _return_focus: WeakRef
var _grid: VBoxContainer

func _init() -> void:
	z_index = 100
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE

func _ready() -> void:
	preload("res://shared/ui/overlay_host.gd").own(self)
	var focused := get_viewport().gui_get_focus_owner()
	if focused != null: _return_focus = weakref(focused)
	var catcher := ColorRect.new()
	catcher.color = Color(0, 0, 0, 0.62)
	catcher.set_anchors_preset(Control.PRESET_FULL_RECT)
	catcher.gui_input.connect(func(event: InputEvent) -> void:
		if event is InputEventMouseButton and event.pressed:
			dismissed.emit())
	add_child(catcher)
	var center := CenterContainer.new()
	_center = center
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center)
	_panel = PanelContainer.new()
	_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	MenuStyle.apply_popup_panel(_panel)
	center.add_child(_panel)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 12)
	_panel.add_child(column)
	var header=preload("res://shared/ui/editor_popup_header.gd").new()
	header.configure(heading_text,func():dismissed.emit());column.add_child(header)
	_grid = GRID_SCRIPT.new()
	_grid.catalog_label = catalog_label
	_grid.preserve_entry_order = preserve_entry_order
	_grid.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_grid.current_key = current_key if not current_key.is_empty() else "standard:" + str(current_deck_name)
	_grid.entry_picked.connect(func(entry: Dictionary) -> void:
		entry_picked.emit(entry)
		deck_picked.emit(entry["deck"]))
	column.add_child(_grid)
	if not search_hint.is_empty():
		_grid._search.placeholder_text = search_hint
	for changed: Signal in [DevTools.button_visible_changed, DevTools.deck_editor_enabled_changed, DevTools.card_editor_enabled_changed]:
		changed.connect(func(_enabled: bool) -> void: _queue_catalog_refresh())
	DeckMgr.deck_saved.connect(func(_deck: DeckDefinition) -> void: _queue_catalog_refresh())
	DeckMgr.xl_deck_saved.connect(func(_deck: DeckDefinition) -> void: _refresh_catalog.call_deferred())
	resized.connect(_resize_popup)
	_refresh_catalog()
	_resize_popup.call_deferred()
	_grid.focus_search()

func configure_catalog(title: String, show_heading: bool = true, filters_visible: bool = true) -> void:
	catalog_label = title
	if _grid != null:
		_grid.configure_catalog(title, show_heading, filters_visible)

func set_search_context_menu_enabled(enabled: bool) -> void:
	if _grid != null:
		_grid.set_search_context_menu_enabled(enabled)

func _queue_catalog_refresh() -> void:
	if not _catalog_refresh_pending:
		_catalog_refresh_pending = true
		_refresh_catalog.call_deferred()

func _refresh_catalog() -> void:
	_catalog_refresh_pending = false
	var entries: Array = []
	if entries_provider.is_valid():
		entries = entries_provider.call()
	else:
		for xl: bool in [false, true]:
			for deck: DeckDefinition in available_decks(xl):
				entries.append({"deck": deck, "xl": xl, "key": deck_key(deck, xl)})
	_grid.set_entries(entries)

static func deck_key(deck: DeckDefinition, xl: bool) -> String:
	return ("%s:" % ("xl" if xl else "standard")) + deck.deck_name

func _resize_popup() -> void:
	if _panel == null:
		return
	var available: Vector2 = (size - Vector2(32, 32 + maxf(0, _keyboard_height))).max(Vector2(1, 1))
	_center.offset_bottom = -maxf(0, _keyboard_height)
	_panel.custom_minimum_size = Vector2(minf(available.x, maxf(POPUP_MIN_SIZE.x, size.x * VIEWPORT_FILL)),
		minf(available.y, maxf(POPUP_MIN_SIZE.y, size.y * VIEWPORT_FILL)))

func _unhandled_input(event: InputEvent) -> void:
	if not preload("res://shared/ui/overlay_host.gd").is_active(self): return
	if event.is_action_pressed(&"ui_cancel"):
		get_viewport().set_input_as_handled()
		dismissed.emit()

static func available_decks(xl: bool = false) -> Array[DeckDefinition]:
	var decks: Array[DeckDefinition] = DeckMgr.get_all_xl_decks() if xl else DeckMgr.get_all_decks()
	if DevTools.is_dev_tools_enabled():
		return decks
	# Older profiles seeded Exotic decks without provenance. Match both name and contents,
	# so a player-authored deck with the same name is never hidden merely for sharing a title.
	var legacy: Dictionary = {}
	for dir_path: String in ["res://shared/data/decks/exotic/", "res://shared/data/decks/s26/exotic/", "res://shared/data/decks/xl/"]:
		for path: String in ResourceLibrary.list_resource_paths(dir_path, true):
			var core: DeckDefinition = load(path) as DeckDefinition
			if core != null:
				legacy[core.deck_name] = core.card_ids
	return decks.filter(func(deck: DeckDefinition) -> bool:
		return not deck.has_meta("dev_source") and not (legacy.has(deck.deck_name) and legacy[deck.deck_name] == deck.card_ids))

func _process(_delta: float) -> void:
	var height: float = preload("res://shared/ui/keyboard_viewport.gd").covered_height(self)
	if not is_equal_approx(height, _keyboard_height):
		_keyboard_height = height
		_resize_popup()

func _exit_tree() -> void:
	if _return_focus != null:
		var previous = _return_focus.get_ref()
		if is_instance_valid(previous) and previous.is_inside_tree() and previous.is_visible_in_tree():
			previous.grab_focus.call_deferred()
