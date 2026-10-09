## Indexed deck selector backed by the shared grid. Indices preserve each caller's load/add actions.
class_name DeckPickerButton
extends Button

signal item_selected(index: int)
var selected: int = 0
## A single-format game supplies its label instead of TCG Standard/XL controls.
var catalog_label: String = ""
## Detached catalogues supply their own grouping instead of core season/faction filters.
var catalog_filters_visible: bool = true
var item_count: int:
	get: return _entries.size()
var _entries: Array[Dictionary] = []
var _layer: CanvasLayer

func _init() -> void:
	MenuStyle.style_menu_button(self, 18, 0, 44)
	clip_text = true
	pressed.connect(_open_picker)
	resized.connect(func() -> void:
		add_theme_font_size_override("font_size", clampi(int(size.y * 0.48), 18, 36)))

func _ready() -> void:
	visibility_changed.connect(func() -> void:
		if not is_visible_in_tree():
			_close_picker())

func clear() -> void:
	_entries.clear()
	selected = 0
	text = "Choose deck…"

func add_item(label: String) -> void:
	_entries.append({"label": label, "key": str(_entries.size())})
	if _entries.size() == 1:
		text = label

func add_separator(label: String) -> void:
	add_item(label)
	set_item_disabled(item_count - 1, true)

func set_item_disabled(index: int, value: bool) -> void:
	_entries[index]["disabled"] = value

func is_item_disabled(index: int) -> bool:
	return bool(_entries[index].get("disabled", false))

func get_item_text(index: int) -> String:
	return str(_entries[index]["label"])

func set_item_deck(index: int, deck: DeckDefinition) -> void:
	_entries[index]["deck"] = deck

func get_item_deck(index: int) -> DeckDefinition:
	return _entries[index].get("deck") as DeckDefinition if index >= 0 and index < _entries.size() else null

func set_item_metadata(index: int, metadata: Dictionary) -> void:
	if index < 0 or index >= _entries.size():
		return
	for key: Variant in metadata:
		if key not in ["label", "key", "deck", "disabled"]:
			_entries[index][key] = metadata[key]

func get_item_metadata(index: int, key: StringName, default: Variant = null) -> Variant:
	return _entries[index].get(key, default) if index >= 0 and index < _entries.size() else default

func open_picker() -> void:
	_open_picker()

func close_picker() -> void:
	_close_picker()

func is_picker_open() -> bool:
	return is_instance_valid(_layer)

func select(index: int) -> void:
	selected = index if index >= 0 and index < item_count else 0
	if not _entries.is_empty():
		text = str(_entries[selected]["label"])

func _catalog_entries() -> Array:
	return _entries.filter(func(entry: Dictionary) -> bool:
		var deck: DeckDefinition = entry.get("deck")
		return deck != null and not bool(entry.get("disabled", false)) and (DevTools.is_dev_tools_enabled() or not deck.has_meta("dev_source")))

func _open_picker() -> void:
	if disabled:
		return
	_close_picker()
	_layer = CanvasLayer.new()
	_layer.layer = 100
	add_child(_layer)
	var popup := SavedDeckPickerPopup.new()
	popup.catalog_label = catalog_label
	popup.current_key = str(selected)
	popup.entries_provider = _catalog_entries
	popup.entry_picked.connect(func(entry: Dictionary) -> void:
		select(int(entry["key"]))
		item_selected.emit(selected)
		_close_picker())
	popup.dismissed.connect(_close_picker)
	_layer.add_child(popup)
	if not catalog_filters_visible:
		popup.configure_catalog(catalog_label, true, false)

func _close_picker() -> void:
	if is_instance_valid(_layer):
		_layer.queue_free()
	_layer = null
	if is_visible_in_tree():
		grab_focus()
