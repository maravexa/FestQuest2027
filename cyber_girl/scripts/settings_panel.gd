## CyberGirlSettingsPanel — the CyberGIRL "Settings" screen (Controls → Settings).
##
## A clone of the Mods panel (cyber_girl/scripts/mods_panel.gd): a "SETTINGS" heading above
## a scrollable list of setting entries, recoloured with the active CyberGIRL color scheme.
## Where Mods exposes a Dev Tools toggle, Settings exposes a "Themes" row that opens the
## Unified Theme Editor for the CyberGIRL context (the editor's dropdown reaches the rest),
## and an "Audio" row that opens the global mixer (AudioSettingsPopup over AudioMgr).
##
## Hosted by CyberGirlMenu as a detail scene: it sets `back_callback` (→ the Controls panel)
## and the panel calls it from its Back button / ESC. Future device settings (display, controls)
## slot in as additional rows here.
class_name CyberGirlSettingsPanel
extends PanelContainer

## Theme context for this screen's text roles. CyberGIRL paints its own cyan palette through
## CyberDeckThemeMgr, so roles are attached with `keep_color`: the role supplies size + outline,
## the palette keeps supplying colour.
const CG_TEXT_CONTEXT: StringName = &"cybergirl"

## Set by CyberGirlMenu when shown as a detail; called to return to the Controls panel.
var back_callback: Callable

## Right-edge strip reserved on each row for its action badge.
const _BADGE_STRIP: int = 110

var _title_label: Label
var _subtitle_label: Label
var _list: VBoxContainer
var _back_btn: Button

## One entry per rendered row, holding the nodes/styles needed to recolour on theme change.
## Keys: button, normal, hover, name_label, sub_label, indicator (Label).
var _rows: Array[Dictionary] = []


func _ready() -> void:
	# The CyberGIRL pauses the game tree while open, so keep this panel processing/interactive.
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build_ui()
	_populate()
	CyberDeckThemeMgr.theme_changed.connect(_apply_theme)
	_apply_theme()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		_handle_back()
		get_viewport().set_input_as_handled()


# ---------------------------------------------------------------------------
# UI construction
# ---------------------------------------------------------------------------

func _build_ui() -> void:
	MenuStyle.apply_black_background(self)
	set_anchors_preset(Control.PRESET_FULL_RECT)

	var margin: MarginContainer = MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 40)
	margin.add_theme_constant_override("margin_right", 40)
	margin.add_theme_constant_override("margin_top", 24)
	margin.add_theme_constant_override("margin_bottom", 24)
	add_child(margin)

	var col: VBoxContainer = VBoxContainer.new()
	col.add_theme_constant_override("separation", 12)
	margin.add_child(col)

	_title_label = Label.new()
	_title_label.text = "SETTINGS"
	UITextStandard.attach(_title_label, UITextStandard.Role.DISPLAY, {"keep_color": true, "context": CG_TEXT_CONTEXT})
	col.add_child(_title_label)

	_subtitle_label = Label.new()
	_subtitle_label.text = "Device configuration"
	UITextStandard.attach(_subtitle_label, UITextStandard.Role.SUBTITLE, {"keep_color": true, "context": CG_TEXT_CONTEXT})
	col.add_child(_subtitle_label)

	col.add_child(HSeparator.new())

	var scroll: ScrollContainer = ScrollContainer.new()
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	col.add_child(scroll)

	_list = VBoxContainer.new()
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list.add_theme_constant_override("separation", 12)
	scroll.add_child(_list)

	var footer: HBoxContainer = HBoxContainer.new()
	footer.alignment = BoxContainer.ALIGNMENT_END
	col.add_child(footer)

	_back_btn = Button.new()
	_back_btn.text = "Back"
	MenuStyle.style_menu_button(_back_btn, 22, 200, 52)
	_back_btn.pressed.connect(_handle_back)
	footer.add_child(_back_btn)


func _populate() -> void:
	_rows.clear()
	for child: Node in _list.get_children():
		child.free()

	# Themes — opens the Unified Theme Editor at the CyberGIRL context.
	_add_row("Themes", "Edit & save UI themes", "OPEN", func() -> void:
		ThemeEditor.open_for(&"cybergirl", self))

	# Audio — the global master / music / sound-effects mix (AudioMgr). Global, not per-layer:
	# the CyberGIRL travels across every layer, so the device's volume should too.
	_add_row("Audio", "Master, music & effect volume", "OPEN", func() -> void:
		AudioSettingsPopup.open_over(self))


## Adds one action row (a full-width button with a title/subtitle on the left and a static
## badge on the right). Pressing it calls `on_press`. Styleboxes/labels are stored so
## _apply_theme can recolour them when the active scheme changes.
func _add_row(title: String, subtitle: String, badge: String, on_press: Callable) -> void:
	var btn: Button = Button.new()
	btn.focus_mode = Control.FOCUS_NONE
	btn.text = ""
	btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	btn.custom_minimum_size = Vector2(0, 76)

	var normal: StyleBoxFlat = StyleBoxFlat.new()
	normal.set_corner_radius_all(8)
	normal.set_border_width_all(1)
	var hover: StyleBoxFlat = normal.duplicate()
	btn.add_theme_stylebox_override("normal", normal)
	btn.add_theme_stylebox_override("hover", hover)
	btn.add_theme_stylebox_override("pressed", hover)
	btn.add_theme_stylebox_override("focus", normal)

	var text_box: VBoxContainer = VBoxContainer.new()
	text_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	text_box.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	text_box.offset_left = 20
	text_box.offset_right = -_BADGE_STRIP
	text_box.alignment = BoxContainer.ALIGNMENT_CENTER
	text_box.add_theme_constant_override("separation", 2)
	btn.add_child(text_box)

	var name_label: Label = Label.new()
	name_label.text = title
	name_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	UITextStandard.attach(name_label, UITextStandard.Role.TITLE, {"keep_color": true, "context": CG_TEXT_CONTEXT})
	text_box.add_child(name_label)

	var sub_label: Label = Label.new()
	sub_label.text = subtitle
	sub_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	UITextStandard.attach(sub_label, UITextStandard.Role.BODY, {"keep_color": true, "context": CG_TEXT_CONTEXT})
	text_box.add_child(sub_label)

	var indicator: Label = Label.new()
	indicator.text = badge
	indicator.mouse_filter = Control.MOUSE_FILTER_IGNORE
	indicator.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	indicator.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	indicator.anchor_left = 1.0
	indicator.anchor_right = 1.0
	indicator.anchor_top = 0.0
	indicator.anchor_bottom = 1.0
	indicator.offset_left = -_BADGE_STRIP
	indicator.offset_right = -12
	UITextStandard.attach(indicator, UITextStandard.Role.SUBTITLE, {"keep_color": true, "context": CG_TEXT_CONTEXT})
	btn.add_child(indicator)

	btn.pressed.connect(on_press)

	_list.add_child(btn)
	_rows.append({
		"button": btn, "normal": normal, "hover": hover,
		"name_label": name_label, "sub_label": sub_label, "indicator": indicator,
	})


# ---------------------------------------------------------------------------
# Theme
# ---------------------------------------------------------------------------

func _apply_theme() -> void:
	if _title_label:
		_title_label.add_theme_color_override("font_color", CyberDeckThemeMgr.get_color(&"primary"))
		var heading_font: Font = CyberDeckThemeMgr.get_font(&"heading")
		if heading_font:
			_title_label.add_theme_font_override("font", heading_font)
		else:
			_title_label.remove_theme_font_override("font")
	if _subtitle_label:
		_subtitle_label.add_theme_color_override("font_color", CyberDeckThemeMgr.get_color(&"dim"))

	for row: Dictionary in _rows:
		var normal: StyleBoxFlat = row.get("normal")
		if normal:
			normal.bg_color = CyberDeckThemeMgr.get_color(&"bg_cell")
			normal.border_color = CyberDeckThemeMgr.get_color(&"border_normal")
		var hover: StyleBoxFlat = row.get("hover")
		if hover:
			hover.bg_color = CyberDeckThemeMgr.get_color(&"bg_hover")
			hover.border_color = CyberDeckThemeMgr.get_color(&"border_normal")
		var name_label: Label = row.get("name_label")
		if name_label:
			name_label.add_theme_color_override("font_color", CyberDeckThemeMgr.get_color(&"primary"))
		var sub_label: Label = row.get("sub_label")
		if sub_label:
			sub_label.add_theme_color_override("font_color", CyberDeckThemeMgr.get_color(&"dim"))
		var indicator: Label = row.get("indicator")
		if indicator:
			indicator.add_theme_color_override("font_color", CyberDeckThemeMgr.get_color(&"dim"))


# ---------------------------------------------------------------------------
# Navigation
# ---------------------------------------------------------------------------

func _handle_back() -> void:
	if back_callback.is_valid():
		back_callback.call()
	else:
		GameLayerMgr.pop_layer()
