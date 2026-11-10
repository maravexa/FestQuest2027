## ModpackEditor — "what is actually inside this modpack?", one section per content type.
##
## Opened from the Mods menu's EDIT button. A pack on disk is a folder of JSON files plus an art/
## directory, and until now the only thing the game said about it was a name and an ON/OFF badge.
## This screen opens the folder up: every content type the pack carries gets its own section, headed
## with a count.
##
## The CARDS section is the special one, and the reason this screen exists in this shape: it hosts a
## real `CardBrowserController` scoped to THIS pack's cards, so a pack's cards are browsed with the
## same grid, art and tile behaviour as the shop — not listed as text. The scoping is
## `set_card_source()` (an explicit card list) rather than the Source filter, so the grid cannot
## drift back to the full catalogue, and the filter bar is hidden because the scope is already fixed.
##
## Everything else is read straight from the pack's JSON files rather than from the registries. Two
## reasons: a disabled pack has no registered content but its files are still there and still worth
## inspecting, and the files are the thing this screen actually rewrites.
##
## Every row carries RENAME and DELETE. Both edit the pack ON DISK and then reload it through
## ModLoader.reload_mod, so the change is live in the shop and the card grid without a restart.
## **Rename changes the DISPLAY NAME, never the id.** An entry's id is what its registered content id
## is built from (`mod_<pack>_<id>`) and what the pack's own art file is named after, so renaming the
## id would orphan the art and silently break anything referring to the old one. The art section is
## delete-only for the same reason: its filenames ARE the reference.
##
##     var editor := ModpackEditor.new()
##     editor.setup("my_pack", "user://mods/my_pack/", "My Pack")
##     editor.closed.connect(...)
##     add_child(editor)
class_name ModpackEditor
extends PanelContainer

signal closed

## Every JSON content file a pack may carry, with the section title it gets. Mirrors the loaders in
## ModLoader._load_mod; cards.json is deliberately absent because the cards section is built from
## CardDatabase instead (see the class note).
const CONTENT_FILES: Array[Dictionary] = [
	{"file": "characters.json", "label": "Characters"},
	{"file": "outfits.json", "label": "Outfits"},
	{"file": "cosmetics.json", "label": "Cosmetics"},
	{"file": "palettes.json", "label": "Clothing Palettes"},
	{"file": "td_levels.json", "label": "Icons TD — Levels"},
	{"file": "ei_buildings.json", "label": "Empire Icon — Buildings"},
	{"file": "ei_ships.json", "label": "Empire Icon — Ships"},
	{"file": "ei_factions.json", "label": "Empire Icon — Factions"},
	{"file": "arena_maps.json", "label": "Icon Arena — Maps"},
	{"file": "brawl_stages.json", "label": "Icon Brawl — Stages"},
	{"file": "ammo.json", "label": "Ammo"},
	{"file": "ships.json", "label": "Ship Blueprints"},
	{"file": "weapon_blueprints.json", "label": "Weapon Blueprints"},
	{"file": "weapon_components.json", "label": "Weapon Components"},
]

const CARD_BROWSER_SCENE: String = "res://icons_tcg/ui/card_browser.tscn"
## Height reserved for the embedded card grid. It scrolls internally, so this is a viewport into the
## pack's cards rather than a height that has to fit them all.
const CARD_GRID_HEIGHT: int = 460
## Keys checked, in order, for a readable name on a JSON entry.
const NAME_KEYS: Array[String] = ["display_name", "name", "id"]

var _mod_id: String = ""
var _dir: String = ""
var _display_name: String = ""
var _body: VBoxContainer = null
## Cards are browsed in a grid, not listed as rows, so their RENAME / DELETE act on the SELECTION
## instead of sitting on each row. These track it.
var _selected_card_raw_id: String = ""
var _card_action_label: Label = null
var _card_rename_btn: Button = null
var _card_delete_btn: Button = null


## Call before add_child(). `dir` is the pack's folder (with trailing slash).
func setup(mod_id: String, dir: String, display_name: String) -> void:
	_mod_id = mod_id
	_dir = dir
	_display_name = display_name


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	MenuStyle.apply_black_background(self)
	_build_ui()


func _build_ui() -> void:
	var frame := MarginContainer.new()
	frame.set_anchors_preset(Control.PRESET_FULL_RECT)
	frame.add_theme_constant_override("margin_left", 48)
	frame.add_theme_constant_override("margin_top", int(ProfileBar.BAR_BOTTOM + 16))  # clears the ProfileBar overlay
	frame.add_theme_constant_override("margin_right", 48)
	frame.add_theme_constant_override("margin_bottom", 48)
	add_child(frame)

	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 16)
	frame.add_child(col)

	var title := Label.new()
	MenuStyle.style_heading(title, _display_name.to_upper(), 64)
	col.add_child(title)

	var path_line := Label.new()
	path_line.text = _dir.trim_prefix("user://").trim_prefix("res://")
	path_line.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	path_line.add_theme_font_size_override("font_size", UITouch.font_px(14))
	path_line.add_theme_color_override("font_color", Color(0.68, 0.68, 0.76))
	col.add_child(path_line)

	var scroll := ScrollContainer.new()
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	col.add_child(scroll)

	_body = VBoxContainer.new()
	_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_body.add_theme_constant_override("separation", 20)
	scroll.add_child(_body)

	_build_cards_section()
	_build_elements_overlay_section()
	for entry: Dictionary in CONTENT_FILES:
		_build_json_section(String(entry["file"]), String(entry["label"]))
	_build_art_section()

	if _body.get_child_count() == 0:
		var empty := Label.new()
		empty.text = "This modpack is empty. Save content into it from any editor's Save Mod button."
		empty.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		empty.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		empty.add_theme_font_size_override("font_size", UITouch.font_px(18))
		empty.add_theme_color_override("font_color", Color(0.78, 0.78, 0.84))
		_body.add_child(empty)

	var back := Button.new()
	back.text = "← BACK"
	MenuStyle.style_menu_button(back, 20, 0, 56)
	MenuStyle.style_exit_button(back)
	back.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	back.pressed.connect(func() -> void: closed.emit())
	col.add_child(back)


## The cards section: a real card grid, scoped to this pack. Skipped entirely when the pack has no
## registered cards — which also covers a DISABLED pack, whose cards are unregistered by design.
func _build_cards_section() -> void:
	var cards: Array = _pack_cards()
	if cards.is_empty():
		# The files may still exist while the pack is off; say so rather than silently omitting the
		# section, so "my cards vanished" has an answer on screen.
		if FileAccess.file_exists(_dir + "cards.json"):
			_add_header("Cards", _json_entries("cards.json").size())
			_add_note("This pack is disabled, so its cards are not loaded. Enable it on the Mods screen to browse them.")
		return

	_add_header("Cards", cards.size())
	var browser: Control = load(CARD_BROWSER_SCENE).instantiate()
	browser.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	browser.custom_minimum_size = Vector2(0, CARD_GRID_HEIGHT)
	_body.add_child(browser)
	# After add_child: the browser builds its UI in _ready, and these setters touch that UI.
	browser.set_filter_bar_visible(false)  # the scope is fixed; a filter bar would only mislead
	browser.set_owns_hover_preview(true)
	browser.set_card_source(cards)
	browser.card_selected.connect(_on_card_selected)
	_body.add_child(_build_card_actions())


## RENAME / DELETE for the cards section. The grid is the row list here, so these act on whatever is
## selected in it rather than being repeated per tile — which also keeps the tiles the same card
## tiles the shop uses, instead of tiles with buttons welded on.
func _build_card_actions() -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	row.custom_minimum_size = Vector2(0, UITouch.min_target(ROW_HEIGHT))

	_card_action_label = Label.new()
	_card_action_label.text = "Select a card above to rename or delete it."
	_card_action_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_card_action_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_card_action_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_card_action_label.add_theme_font_size_override("font_size", UITouch.font_px(16))
	_card_action_label.add_theme_color_override("font_color", Color(0.78, 0.78, 0.84))
	row.add_child(_card_action_label)

	_card_rename_btn = _action_button("RENAME", false, _on_card_rename)
	_card_delete_btn = _action_button("DELETE", true, _on_card_delete)
	row.add_child(_card_rename_btn)
	row.add_child(_card_delete_btn)
	_set_card_actions_enabled(false)
	return row


func _set_card_actions_enabled(on: bool) -> void:
	if _card_rename_btn != null:
		_card_rename_btn.disabled = not on
	if _card_delete_btn != null:
		_card_delete_btn.disabled = not on


## The grid hands back a registered CardDefinition; the pack's own file keys it by the RAW id, so the
## `mod_<pack>_` prefix comes back off here.
func _on_card_selected(card_def: CardDefinition) -> void:
	if card_def == null:
		_selected_card_raw_id = ""
		_set_card_actions_enabled(false)
		return
	_selected_card_raw_id = String(card_def.id).trim_prefix("mod_%s_" % _mod_id)
	_card_action_label.text = "Selected:  %s" % card_def.card_name
	_set_card_actions_enabled(true)


func _on_card_rename() -> void:
	var index: int = _card_index(_selected_card_raw_id)
	if index < 0:
		return
	var entries: Array = _json_entries("cards.json")
	_prompt_rename("cards.json", "Cards", entries[index], index)


func _on_card_delete() -> void:
	var index: int = _card_index(_selected_card_raw_id)
	if index < 0:
		return
	var entries: Array = _json_entries("cards.json")
	_confirm_delete_entry("cards.json", "Cards", entries[index], index)


## Position of a card in cards.json by its raw id, or -1.
func _card_index(raw_id: String) -> int:
	if raw_id == "":
		return -1
	var entries: Array = _json_entries("cards.json")
	for i: int in range(entries.size()):
		if entries[i] is Dictionary and str((entries[i] as Dictionary).get("id", "")) == raw_id:
			return i
	return -1


## Every card CardDatabase holds for this pack. Mod card ids are prefixed "mod_<mod_id>_", which is
## the same convention unregister_mod_cards matches on.
func _pack_cards() -> Array:
	var prefix: String = "mod_%s_" % _mod_id
	var out: Array = []
	for card: CardDefinition in CardDatabase.get_all_cards():
		if String(card.id).begins_with(prefix):
			out.append(card)
	return out


## Inspect the native overlay as data, without importing its optional rules engine
## into every game or exposing generic row renames that would damage this schema.
func _build_elements_overlay_section() -> void:
	var path:=_dir.path_join("elements_overlay.json")
	if not FileAccess.file_exists(path):return
	var file:=FileAccess.open(path,FileAccess.READ)
	if file==null or file.get_length()>1024*1024:
		_add_note("Elements tuning file cannot be read. The original file is preserved.")
		return
	var parsed: Variant=JSON.parse_string(file.get_as_text());file.close()
	if not parsed is Dictionary or parsed.get("format")!="iconic_elements.customizations" or parsed.get("version")!=1 or not parsed.get("cards") is Array or parsed.cards.size()>478:
		_add_note("Unsupported Elements tuning file. The original file is preserved.")
		return
	_add_header("Elements Tuning",parsed.cards.size())
	_add_note("Edit card settings in Iconic Elements, then use Mod Overlay to save the validated changes to this pack.")
	for row: Variant in parsed.cards.slice(0,32):
		if row is Dictionary and row.get("id") is String and row.get("changes") is Dictionary:
			_add_note(str(row.id)+": "+", ".join(row.changes.keys()))
	if parsed.cards.size()>32:_add_note("Showing the first 32 edited cards.")


## One section per JSON content file the pack carries, listing each entry's readable name.
func _build_json_section(file_name: String, label: String) -> void:
	var entries: Array = _json_entries(file_name)
	if entries.is_empty():
		return
	_add_header(label, entries.size())
	var list := VBoxContainer.new()
	list.add_theme_constant_override("separation", 4)
	_body.add_child(list)
	for i: int in range(entries.size()):
		list.add_child(_make_entry_row(file_name, label, entries[i], i))


## The art/ folder, listed by file name — it is what the cards and cosmetics point at.
func _build_art_section() -> void:
	var art_dir: String = _dir + "art/"
	var dir: DirAccess = DirAccess.open(art_dir)
	if dir == null:
		return
	var files: PackedStringArray = PackedStringArray()
	dir.list_dir_begin()
	var entry: String = dir.get_next()
	while entry != "":
		if not dir.current_is_dir() and not entry.begins_with(".") and not entry.ends_with(".import"):
			files.append(entry)
		entry = dir.get_next()
	dir.list_dir_end()
	if files.is_empty():
		return
	files.sort()
	_add_header("Art", files.size())
	_add_note("Art files are referenced by name, so they can be removed but not renamed.")
	var list := VBoxContainer.new()
	list.add_theme_constant_override("separation", 4)
	_body.add_child(list)
	for f: String in files:
		list.add_child(_make_art_row(art_dir, f))


# ---------------------------------------------------------------------------
# Rows and their RENAME / DELETE controls
# ---------------------------------------------------------------------------

## Row height and the width reserved for each of the two action buttons.
const ROW_HEIGHT: int = 44
const ACTION_WIDTH: int = 110

## One JSON entry: its name, then RENAME and DELETE. `index` is its position in the file's array,
## which is what the rewrite targets — ids are not guaranteed unique across a hand-edited pack, and
## position is unambiguous.
func _make_entry_row(file_name: String, label: String, entry: Variant, index: int) -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	row.custom_minimum_size = Vector2(0, UITouch.min_target(ROW_HEIGHT))

	var name_label := Label.new()
	name_label.text = "•  " + _entry_name(entry)
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	name_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	name_label.add_theme_font_size_override("font_size", UITouch.font_px(16))
	name_label.add_theme_color_override("font_color", Color(0.86, 0.86, 0.90))
	row.add_child(name_label)

	# Only a Dictionary entry has a display name to change; a bare-string entry has nothing to rename.
	if entry is Dictionary:
		row.add_child(_action_button("RENAME", false,
			func() -> void: _prompt_rename(file_name, label, entry, index)))
	row.add_child(_action_button("DELETE", true,
		func() -> void: _confirm_delete_entry(file_name, label, entry, index)))
	return row


## One art file: its name and DELETE. No rename — see the class note.
func _make_art_row(art_dir: String, file_name: String) -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	row.custom_minimum_size = Vector2(0, UITouch.min_target(ROW_HEIGHT))

	var name_label := Label.new()
	name_label.text = "•  " + file_name
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	name_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	name_label.add_theme_font_size_override("font_size", UITouch.font_px(16))
	name_label.add_theme_color_override("font_color", Color(0.86, 0.86, 0.90))
	row.add_child(name_label)

	row.add_child(_action_button("DELETE", true,
		func() -> void: _confirm_delete_art(art_dir, file_name)))
	return row


## A row action button. Size flags go AFTER MenuStyle, which writes them itself.
func _action_button(text: String, destructive: bool, on_pressed: Callable) -> Button:
	var btn := Button.new()
	btn.text = text
	MenuStyle.style_menu_button(btn, 14, ACTION_WIDTH, ROW_HEIGHT)
	if destructive:
		MenuStyle.style_exit_button(btn)
	btn.size_flags_horizontal = Control.SIZE_SHRINK_END
	btn.custom_minimum_size = Vector2(ACTION_WIDTH, UITouch.min_target(ROW_HEIGHT))
	btn.pressed.connect(on_pressed)
	return btn

# ---------------------------------------------------------------------------
# Mutations — every one rewrites the pack on disk, then reloads it
# ---------------------------------------------------------------------------

## Renames an entry's DISPLAY NAME (never its id — see the class note). Writes into whichever name
## key the entry already uses, so an outfit keyed `display_name` and a card keyed `name` each keep
## their own schema.
func _prompt_rename(file_name: String, label: String, entry: Variant, index: int) -> void:
	var dict: Dictionary = entry
	var key: String = _name_key_of(dict)
	var prompt := StyledPromptDialog.new()
	prompt.setup("Rename %s" % label.trim_suffix("s"),
		"Its id stays '%s', so nothing that refers to it breaks." % str(dict.get("id", "?")),
		"Rename", "Name", str(dict.get(key, "")))
	prompt.validator = func(text: String) -> String:
		return "" if text != "" else "Enter a name."
	prompt.submitted.connect(func(text: String) -> void:
		prompt.queue_free()
		_apply_rename(file_name, index, key, text))
	prompt.canceled.connect(func() -> void: prompt.queue_free())
	add_child(prompt)
	prompt.popup()


func _apply_rename(file_name: String, index: int, key: String, new_name: String) -> void:
	var entries: Array = _json_entries(file_name)
	if index < 0 or index >= entries.size() or not (entries[index] is Dictionary):
		return
	var dict: Dictionary = entries[index]
	dict[key] = new_name
	entries[index] = dict
	_write_json(file_name, entries)
	_reload_and_rebuild()


## Confirms, then drops one entry from its file. A card additionally loses its art, mirroring what
## the Card Editor's own Delete does — an orphaned PNG would otherwise sit in the pack forever.
func _confirm_delete_entry(file_name: String, label: String, entry: Variant, index: int) -> void:
	var name_text: String = _entry_name(entry)
	var dialog := StyledConfirmDialog.new()
	dialog.setup("Delete %s?" % label.trim_suffix("s"),
		"'%s' will be removed from this modpack. This cannot be undone." % name_text,
		"Delete", "Keep")
	dialog.confirmed.connect(func() -> void:
		dialog.queue_free()
		_apply_delete_entry(file_name, index))
	dialog.canceled.connect(func() -> void: dialog.queue_free())
	add_child(dialog)
	dialog.popup()


func _apply_delete_entry(file_name: String, index: int) -> void:
	var entries: Array = _json_entries(file_name)
	if index < 0 or index >= entries.size():
		return
	var removed: Variant = entries[index]
	entries.remove_at(index)
	_write_json(file_name, entries)
	if file_name == "cards.json" and removed is Dictionary:
		var art: String = _dir + "art/" + str((removed as Dictionary).get("id", "")) + ".png"
		if FileAccess.file_exists(art):
			DirAccess.remove_absolute(art)
	_reload_and_rebuild()


func _confirm_delete_art(art_dir: String, file_name: String) -> void:
	var dialog := StyledConfirmDialog.new()
	dialog.setup("Delete Art?",
		"'%s' will be removed. Anything in this pack still pointing at it will fall back to its placeholder." % file_name,
		"Delete", "Keep")
	dialog.confirmed.connect(func() -> void:
		dialog.queue_free()
		DirAccess.remove_absolute(art_dir + file_name)
		# Godot writes a .import sidecar beside every imported file; leaving it orphans a stub.
		if FileAccess.file_exists(art_dir + file_name + ".import"):
			DirAccess.remove_absolute(art_dir + file_name + ".import")
		_reload_and_rebuild())
	dialog.canceled.connect(func() -> void: dialog.queue_free())
	add_child(dialog)
	dialog.popup()


## Writes an array back to one of the pack's content files.
func _write_json(file_name: String, entries: Array) -> void:
	var file: FileAccess = FileAccess.open(_dir + file_name, FileAccess.WRITE)
	if file == null:
		push_warning("ModpackEditor: cannot write '%s'" % (_dir + file_name))
		return
	file.store_string(JSON.stringify(entries, "\t"))
	file.close()


## Re-registers the pack (so the shop and the card grid see the edit immediately) and rebuilds this
## screen from the new files. The rebuild is deferred: a row's own button is what called this, and
## freeing the tree it lives in from inside its pressed handler is how you get a freed-object error.
func _reload_and_rebuild() -> void:
	ModLoader.reload_mod(_mod_id, _dir)
	_rebuild.call_deferred()


func _rebuild() -> void:
	for child: Node in get_children():
		remove_child(child)
		child.queue_free()
	_body = null
	_build_ui()


## The key an entry already stores its readable name under, so a rename writes back into the same
## schema rather than inventing a second name field.
func _name_key_of(dict: Dictionary) -> String:
	for key: String in NAME_KEYS:
		if str(dict.get(key, "")) != "":
			return key
	return "display_name"


## Reads one of the pack's JSON arrays. Returns empty for a missing or malformed file rather than
## warning: a pack simply not carrying a content type is the normal case, not an error.
func _json_entries(file_name: String) -> Array:
	var path: String = _dir + file_name
	if not FileAccess.file_exists(path):
		return []
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	return parsed if parsed is Array else []


## A readable name for a JSON entry, falling back through display_name → name → id → the raw value.
func _entry_name(entry: Variant) -> String:
	if entry is Dictionary:
		for key: String in NAME_KEYS:
			var value: String = str((entry as Dictionary).get(key, ""))
			if value != "":
				return value
		return "(unnamed)"
	return str(entry)


func _add_header(label: String, count: int) -> void:
	var header := Label.new()
	header.text = "%s  (%d)" % [label.to_upper(), count]
	header.add_theme_font_size_override("font_size", UITouch.font_px(22))
	header.add_theme_color_override("font_color", MenuStyle.POPUP_BORDER_GOLD)
	_body.add_child(header)


func _add_note(text: String) -> void:
	var note := Label.new()
	note.text = text
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	note.add_theme_font_size_override("font_size", UITouch.font_px(16))
	note.add_theme_color_override("font_color", Color(0.78, 0.78, 0.84))
	_body.add_child(note)


func _unhandled_input(event: InputEvent) -> void:
	if visible and event.is_action_pressed(&"ui_cancel"):
		accept_event()
		closed.emit()
