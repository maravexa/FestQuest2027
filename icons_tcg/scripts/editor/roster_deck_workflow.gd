## Named mini-game decks reuse the deck picker/header without applying TCG composition rules.
extends Node

signal deck_loaded(deck: DeckDefinition)
signal status_changed(message: String, success: bool)

var library: Node
var working_ids: Callable
var limit: int = 8
var catalog_label: String = "SAVED DECKS"
var name_edit: LineEdit
var picker: DeckPickerButton
var header: DeckHeader
var _selected_name: StringName = &""

func mount_controls(parent: VBoxContainer) -> void:
	name_edit = LineEdit.new()
	name_edit.placeholder_text = "Deck name"
	name_edit.max_length = 64
	name_edit.select_all_on_focus = true
	name_edit.custom_minimum_size.y = 40
	parent.add_child(name_edit)
	var fresh := Button.new()
	fresh.text = "New Deck"
	MenuStyle.style_menu_button(fresh, 15, 0, 40)
	fresh.pressed.connect(new_deck)
	parent.add_child(fresh)
	var remove := Button.new()
	remove.text = "Delete Saved Deck"
	MenuStyle.style_menu_button(remove, 15, 0, 40)
	remove.pressed.connect(_confirm_delete)
	parent.add_child(remove)

func mount_header(parent: Control) -> void:
	var row := HBoxContainer.new()
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_theme_constant_override("separation", 8)
	parent.add_child(row)
	picker = DeckPickerButton.new()
	picker.catalog_label = catalog_label
	picker.custom_minimum_size.y = 64
	picker.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	picker.item_selected.connect(_pick)
	row.add_child(picker)
	header = DeckHeader.new()
	header.portrait_size = 64
	header.portrait_selected.connect(_portrait_selected)
	row.add_child(header)
	library.deck_changed.connect(_library_changed)

func reload_profile() -> void:
	if picker != null: picker._close_picker()
	var deck: DeckDefinition = library.get_active_named_deck()
	_selected_name = StringName(deck.deck_name) if deck != null else &""
	if name_edit != null: name_edit.text = str(_selected_name)
	refresh_catalog()
	if header != null: header.close_tray()
	deck_loaded.emit(deck if deck != null else DeckDefinition.new())

func new_deck() -> void:
	_selected_name = &""
	name_edit.text = ""
	refresh_catalog()
	deck_loaded.emit(DeckDefinition.new())
	name_edit.grab_focus()
	status_changed.emit("Choose cards and a name, then Save Deck.", true)

func refresh_catalog() -> void:
	if picker == null: return
	picker.clear()
	picker.add_item("Choose saved deck…")
	var active: DeckDefinition = library.get_active_named_deck()
	for deck: DeckDefinition in library.get_named_decks():
		picker.add_item(deck.deck_name + ("   ★ Active" if active != null and active.deck_name == deck.deck_name else ""))
		picker.set_item_deck(picker.item_count - 1, deck)
		if StringName(deck.deck_name) == _selected_name: picker.select(picker.item_count - 1)
	refresh_header()

func refresh_header() -> void:
	if header != null:
		header.refresh(working_ids.call(), limit, library.get_named_deck(_selected_name))

func is_modal_open() -> bool:
	return (header != null and header.is_tray_open()) or (picker != null and is_instance_valid(picker._layer))

func save_current() -> bool:
	var source: DeckDefinition = library.get_named_deck(_selected_name)
	var portrait: StringName = source.profile_card_id if source != null else &""
	if not library.save_named_deck(name_edit.text, working_ids.call(), portrait):
		status_changed.emit(library.get_last_error(), false)
		return false
	_selected_name = StringName(name_edit.text.strip_edges())
	refresh_catalog()
	status_changed.emit("Saved deck '%s'." % _selected_name, true)
	return true

func _pick(index: int) -> void:
	var deck: DeckDefinition = picker._entries[index].get("deck")
	if deck == null: return
	if not library.select_named_deck(StringName(deck.deck_name)):
		refresh_catalog()
		status_changed.emit(library.get_last_error(), false)
		return
	_selected_name = StringName(deck.deck_name)
	name_edit.text = deck.deck_name
	deck_loaded.emit(deck)
	refresh_catalog()
	status_changed.emit("Loaded deck '%s'." % deck.deck_name, true)

func _portrait_selected(id: StringName) -> void:
	if library.set_named_deck_portrait(_selected_name, id, working_ids.call()):
		refresh_catalog()
		status_changed.emit("Deck portrait saved.", true)
	else:
		status_changed.emit(library.get_last_error(), false)

func _library_changed(_ids: Array) -> void:
	# Refresh saved identities without replacing the open composition draft.
	refresh_catalog()

func _confirm_delete() -> void:
	if _selected_name == &"":
		status_changed.emit("Choose a saved deck first.", false)
		return
	var owner: String = ProfileMgr.get_profile_id()
	var name: StringName = _selected_name
	var dialog := StyledConfirmDialog.new()
	dialog.setup("Delete deck", "Delete '%s'? Your cards remain in your collection." % name, "Delete", "Keep Deck")
	dialog.confirmed.connect(func() -> void:
		if owner == ProfileMgr.get_profile_id():
			if library.delete_named_deck(name): reload_profile()
			else: status_changed.emit(library.get_last_error(), false)
		dialog.queue_free())
	dialog.canceled.connect(dialog.queue_free)
	get_parent().add_child(dialog)
	dialog.popup()
