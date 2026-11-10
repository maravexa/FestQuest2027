extends VBoxContainer
## Existing editor workspace action; portable JSON is never treated as executable mod code.
signal imported
const Overlay = preload("res://mods/iconic_elements/scripts/customization_overlay.gd")
var catalog: RefCounted
var profile_scope := ""
var _text: TextEdit
var _status: Label

func configure(source: RefCounted) -> void:
	catalog = source
	profile_scope = ProfileMgr.get_profile_dir()

func _ready() -> void:
	var help := Label.new()
	help.text = "Export saved card edits or paste an overlay to import. Import replaces only the listed cards' edits for this profile and applies to new matches. Artwork, audio and particle files are not bundled."
	help.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(help)
	_text = TextEdit.new()
	_text.name = "OverlayJSON"
	_text.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_text.custom_minimum_size.y = 220
	add_child(_text)
	var row := GridContainer.new()
	row.columns = 2
	add_child(row)
	_button(row, "EXPORT", _export)
	_button(row, "COPY", func() -> void: DisplayServer.clipboard_set(_text.text))
	_button(row, "PASTE", _paste)
	_button(row, "IMPORT", _request_import)
	_button(row, "SAVE TO PACK", _save_pack)
	_status = EditorWidgets.status_label()
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(_status)
	_export()

func _button(parent: Node, label: String, action: Callable) -> void:
	var button := Button.new()
	button.text = label
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	MenuStyle.style_menu_button(button, 16, 0, 48)
	button.pressed.connect(action)
	parent.add_child(button)
	UITextStandard.attach(button,UITextStandard.Role.BODY,{"base_size":16,"keep_color":true})

func _current() -> bool:
	return not profile_scope.is_empty() and ProfileMgr.get_profile_dir() == profile_scope

func _export() -> void:
	if not _current():
		EditorWidgets.set_status(_status, "The profile changed. Reopen Mod Overlay.", false)
		return
	var result: Dictionary = catalog.export_customization_overlay()
	if int(result.error) != OK:
		EditorWidgets.set_status(_status, str(result.get("message", "Export failed.")), false)
		return
	_text.text = result.text
	EditorWidgets.set_status(_status, "Saved edits exported as version-1 JSON. Copy it to share or save as a .json file.")

func _paste() -> void:
	var text := DisplayServer.clipboard_get()
	if text.to_utf8_buffer().size() > Overlay.MAX_BYTES:
		EditorWidgets.set_status(_status, "Overlay exceeds the 1 MiB limit.", false)
		return
	_text.text = text

func _request_import() -> void:
	if not _current():
		EditorWidgets.set_status(_status, "The profile changed. Reopen Mod Overlay.", false)
		return
	var text := _text.text
	var checked := Overlay.parse(text, catalog.original_definitions(), catalog.REVISION)
	if int(checked.error) != OK:
		EditorWidgets.set_status(_status, str(checked.message), false)
		return
	var confirmation := StyledConfirmDialog.new()
	confirmation.setup("Import card overlay?", "Replace saved edits for %d listed cards? Unlisted cards and live matches are unchanged. An empty changes object restores that card's defaults." % checked.cards.size(), "Import", "Cancel")
	confirmation.z_index = 150
	add_child(confirmation)
	confirmation.confirmed.connect(func() -> void:
		var result: Dictionary = catalog.import_customization_overlay(text, profile_scope)
		EditorWidgets.set_status(_status, str(result.get("message", "Import failed.")), int(result.error) == OK)
		if int(result.error) == OK:
			preload("res://mods/iconic_elements/scripts/mod_catalog_layers.gd").rebuild(catalog,CardDatabase.get_all_cards())
			imported.emit()
		confirmation.queue_free())
	confirmation.canceled.connect(confirmation.queue_free)
	confirmation.popup()

func _save_pack() -> void:
	if not _current():EditorWidgets.set_status(_status,"The profile changed. Reopen Mod Overlay.",false);return
	var picker:=ModpackPicker.new();picker.scope=&"iconic_elements";picker.include_profile_pack=false
	picker.setup("Save Elements Tuning","elements_overlay.json")
	picker.chosen.connect(func(id: String,_dir: String):
		var result:=preload("res://mods/iconic_elements/scripts/mod_catalog_layers.gd").save_pack(catalog,id,_text.text,profile_scope)
		EditorWidgets.set_status(_status,str(result.message),result.error==OK)
		if result.error==OK:
			preload("res://mods/iconic_elements/scripts/mod_catalog_layers.gd").rebuild(catalog,CardDatabase.get_all_cards())
			imported.emit()
		picker.queue_free())
	picker.canceled.connect(picker.queue_free);add_child(picker);picker.popup()
