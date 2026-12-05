## ModpackPicker — the one "which modpack am I saving into?" dialog.
##
## Before this, every editor that could save a mod wrote to the same hard-coded per-profile pack
## (`ProfileMgr.get_custom_cards_dir()`, mod_id `_custom_cards`) with no way to choose, and the
## constant was duplicated in three editors. A player with several packs had no way to say which one
## a new card belonged to. This dialog is the shared answer: every Save Mod button opens it, picks a
## target, and hands back a directory.
##
## It lists the profile's custom-content pack first (always available, and the historical default)
## then every writable user pack from `ModLoader.get_writable_modpacks()`. Bundled `res://` packs are
## never offered — res:// is read-only in an exported build, so it would be offering an impossible
## write. Each row previews the RELATIVE save path the file will land at, so the choice is concrete
## rather than a name to trust.
##
##     var picker := ModpackPicker.new()
##     picker.setup("Save Card", "custom_card.png")      # the file this save will write
##     picker.chosen.connect(func(mod_id: String, dir: String) -> void: ...)
##     add_child(picker)
##     picker.popup()
class_name ModpackPicker
extends Control

## The player picked a destination. `mod_id` is `_custom_cards` for the profile pack, otherwise the
## pack's id; `dir` is the absolute `user://…/` directory to write into (with a trailing slash).
signal chosen(mod_id: String, dir: String)
signal canceled

## Row height, and the panel's minimum width. Wide because a row carries a name AND a path — a
## profile pack's path (`profiles/<id>/_custom_cards/cards.json`) is the long one to fit.
const ROW_HEIGHT: int = 64
const PANEL_WIDTH: int = 760
## Beyond this many characters a previewed path is shortened from the LEFT, keeping the tail (the
## pack folder and the file), which is the half that identifies the destination.
const PATH_MAX_CHARS: int = 64

var scope: StringName = &""
var include_profile_pack := true
var _panel: PanelContainer = null
var _title_label: Label = null
var _list: VBoxContainer = null
var _scroll: ScrollContainer
var _preview_file: String = ""
var _title_text: String = "Save to Modpack"


func _init() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_build_ui()
	visible = false


func _build_ui() -> void:
	var catcher := ColorRect.new()
	catcher.color = Color(0, 0, 0, 0.55)
	catcher.set_anchors_preset(Control.PRESET_FULL_RECT)
	catcher.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(catcher)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center)

	_panel = PanelContainer.new()
	_panel.custom_minimum_size = Vector2(PANEL_WIDTH, 0)
	MenuStyle.apply_popup_panel(_panel)
	center.add_child(_panel)

	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 12)
	_panel.add_child(col)

	_title_label = Label.new()
	_title_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_title_label.add_theme_font_size_override("font_size", 22)
	_title_label.add_theme_color_override("font_color", MenuStyle.POPUP_BORDER_GOLD)
	col.add_child(_title_label)

	# Scrolled: a player may have many packs, and the dialog must not grow past the screen.
	var scroll := ScrollContainer.new()
	_scroll = scroll
	scroll.follow_focus = true
	scroll.custom_minimum_size = Vector2(PANEL_WIDTH - 40, ROW_HEIGHT * 5)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	col.add_child(scroll)

	_list = VBoxContainer.new()
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list.add_theme_constant_override("separation", 8)
	scroll.add_child(_list)

	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	col.add_child(row)
	var cancel := Button.new()
	cancel.text = "Cancel"
	MenuStyle.style_menu_button(cancel, 18, 160, 44)
	cancel.pressed.connect(func() -> void: canceled.emit())
	row.add_child(cancel)


## `file_name` is the file this save will write (e.g. "cards.json"); it is appended to each row's
## previewed path so the player sees exactly where the thing lands.
func setup(title_text: String, file_name: String = "") -> void:
	_title_text = title_text
	_preview_file = file_name


func popup() -> void:
	_rebuild()
	visible = true
	_layout.call_deferred()
	if _list.get_child_count() > 0 and _list.get_child(0) is Button:
		(_list.get_child(0) as Button).grab_focus.call_deferred()


func _ready() -> void:
	resized.connect(_layout)


func _layout() -> void:
	if not visible:
		return
	var safe := preload("res://shared/ui/design/safe_region.gd").insets(self)
	var room := size - Vector2(safe.x + safe.z, safe.y + safe.w)
	var width := maxf(220, minf(PANEL_WIDTH, room.x - 48))
	_panel.custom_minimum_size.x = width
	_scroll.custom_minimum_size = Vector2(width - 40, minf(ROW_HEIGHT * 5, maxf(64, room.y - 220)))
	var center := _panel.get_parent() as CenterContainer
	center.offset_left = safe.x
	center.offset_right = -safe.z
	center.offset_top = safe.y
	center.offset_bottom = -safe.w


func _rebuild() -> void:
	_title_label.text = _title_text
	for child: Node in _list.get_children():
		_list.remove_child(child)
		child.queue_free()

	var profile: Node = Engine.get_main_loop().root.get_node_or_null("ProfileMgr")
	if include_profile_pack and profile != null and profile.has_method("get_custom_cards_dir"):
		var custom_dir: String = String(profile.call("get_custom_cards_dir"))
		_add_row(ModLoader.CUSTOM_MOD_ID, "My Custom Content", custom_dir,
			"The per-profile pack the editors have always written to.")

	for pack: Dictionary in ModLoader.get_writable_modpacks(scope):
		_add_row(str(pack["mod_id"]), str(pack["name"]), str(pack["path"]), "")

	if _list.get_child_count() == 0:
		var empty := Label.new()
		empty.text = "No writable modpacks. Create one from the Mods menu."
		empty.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		empty.add_theme_font_size_override("font_size", UITouch.font_px(16))
		empty.add_theme_color_override("font_color", Color(0.78, 0.78, 0.84))
		_list.add_child(empty)


## One destination row: the pack's name over the relative path the save will produce.
func _add_row(mod_id: String, display_name: String, dir: String, note: String) -> void:
	var btn := Button.new()
	MenuStyle.style_menu_button(btn, 16, 0, ROW_HEIGHT)
	# AFTER styling, both of them: style_menu_button writes size_flags_horizontal AND
	# custom_minimum_size itself. Setting them first left every row a 40px stub in a 588px list, with
	# its labels spilling outside the plate and the path ellipsised away to nothing.
	btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn.custom_minimum_size = Vector2(0, UITouch.min_target(ROW_HEIGHT))
	btn.focus_mode = Control.FOCUS_ALL
	btn.clip_text = true
	btn.text = ""
	btn.accessibility_name = display_name
	btn.pressed.connect(func() -> void: chosen.emit(mod_id, dir))
	_list.add_child(btn)

	var col := VBoxContainer.new()
	col.set_anchors_preset(Control.PRESET_FULL_RECT)
	col.offset_left = 12.0
	col.offset_right = -12.0
	col.alignment = BoxContainer.ALIGNMENT_CENTER
	col.add_theme_constant_override("separation", 0)
	col.mouse_filter = Control.MOUSE_FILTER_IGNORE
	btn.add_child(col)

	var name_label := Label.new()
	name_label.text = display_name
	name_label.add_theme_font_size_override("font_size", UITouch.font_px(18))
	name_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	name_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(name_label)

	var path_label := Label.new()
	path_label.text = _preview_path(dir)
	path_label.add_theme_font_size_override("font_size", UITouch.font_px(13))
	path_label.add_theme_color_override("font_color", Color(0.68, 0.68, 0.76))
	path_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	path_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	col.add_child(path_label)
	if note != "":
		path_label.tooltip_text = note


## The path shown on a row: `user://…` trimmed of its scheme so the row reads as a location rather
## than a URI, with the file this save writes appended when the caller named one.
##
## Shortened from the LEFT past PATH_MAX_CHARS rather than ellipsised by the Label, because a Label
## trims the TAIL — and the tail (which pack, which file) is the half that answers "where is this
## going?". A long profile id is the usual culprit.
func _preview_path(dir: String) -> String:
	var shown: String = dir.trim_prefix("user://")
	if _preview_file != "":
		shown = shown.path_join(_preview_file)
	if shown.length() <= PATH_MAX_CHARS:
		return shown
	return "…" + shown.substr(shown.length() - PATH_MAX_CHARS)


func _unhandled_input(event: InputEvent) -> void:
	if not visible or not preload("res://shared/ui/overlay_host.gd").is_active(self):
		return
	if event.is_action_pressed(&"ui_cancel"):
		accept_event()
		canceled.emit()
