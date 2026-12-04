## OverworldVideoPanel — the video / graphics options screen reached from the Overworld pause
## menu's "Video" button. Lists every managed video setting (VideoSettings), each with a button
## showing its current value; clicking a button cycles that setting to its next option. A footer
## offers "Reset to Defaults" and "Back".
##
## All settings live in VideoSettings — this panel is a pure view/editor over it, and refreshes a
## row's value label through `changed`. Built entirely in code, reusing the shared MenuStyle chrome
## so it reads like the rest of the menus. Hosted on the pause CanvasLayer (PROCESS_MODE_ALWAYS), so
## it keeps receiving input while the game tree is paused.
class_name OverworldVideoPanel
extends Control

## Emitted when the player backs out (Back button or Esc).
signal back_requested

## setting key (StringName) -> its value Button, so `changed` can refresh a single row in place.
var _rows: Dictionary = {}

var _status_label: Label = null

## The master Quality preset value button (Low / Medium / High / Custom). Reflects
## VideoSettings.current_preset(); any individual-knob change can flip it to "Custom", so it is
## refreshed on every `changed` signal (not just its own key).
var _preset_button: Button = null

func _init() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build_ui()
	visible = false

func _ready() -> void:
	VideoSettings.changed.connect(_on_setting_changed)

func _build_ui() -> void:
	# Dimmed full-screen backdrop that swallows clicks so the menu behind stays inert (modal).
	var catcher := ColorRect.new()
	catcher.color = Color(0, 0, 0, 0.55)
	catcher.set_anchors_preset(Control.PRESET_FULL_RECT)
	catcher.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(catcher)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center)

	var panel := PanelContainer.new()
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	panel.custom_minimum_size = Vector2(560, 0)
	MenuStyle.apply_popup_panel(panel)
	center.add_child(panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 12)
	panel.add_child(vbox)

	var title := Label.new()
	title.text = "Video"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	UITextStandard.attach(title, UITextStandard.Role.TITLE, {"color": MenuStyle.POPUP_BORDER_GOLD})
	vbox.add_child(title)

	var hint := Label.new()
	hint.text = "Click a value to cycle it. Render distance / preload are for optimization testing."
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint.add_theme_font_size_override("font_size", 14)
	hint.add_theme_color_override("font_color", Color(0.75, 0.75, 0.8))
	vbox.add_child(hint)

	# Master quality preset selector: one Low / Medium / High choice that drives every effect knob
	# below. Sits above the individual rows; shows "Custom" once a power user tweaks any single row.
	vbox.add_child(_build_preset_row())

	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(0, 420)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vbox.add_child(scroll)

	var list := VBoxContainer.new()
	list.add_theme_constant_override("separation", 6)
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(list)

	for key: StringName in VideoSettings.ORDER:
		list.add_child(_build_row(key))

	_status_label = Label.new()
	_status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_status_label.add_theme_font_size_override("font_size", 13)
	_status_label.add_theme_color_override("font_color", Color(1.0, 0.85, 0.5))
	_status_label.custom_minimum_size = Vector2(0, 18)
	vbox.add_child(_status_label)

	var footer := HBoxContainer.new()
	footer.alignment = BoxContainer.ALIGNMENT_CENTER
	footer.add_theme_constant_override("separation", 16)
	vbox.add_child(footer)

	var reset_btn := Button.new()
	reset_btn.text = "Reset to Defaults"
	MenuStyle.style_menu_button(reset_btn, 16, 200, 42)
	reset_btn.pressed.connect(_on_reset_all)
	footer.add_child(reset_btn)

	var back_btn := Button.new()
	back_btn.text = "Back"
	MenuStyle.style_menu_button(back_btn, 16, 160, 42)
	MenuStyle.style_back_button(back_btn)
	back_btn.pressed.connect(_emit_back)
	footer.add_child(back_btn)

## Builds the master Quality preset row: a "Quality Preset" label on the left and a value button on
## the right that cycles Low → Medium → High (wrapping) via VideoSettings.apply_preset(), and shows
## "Custom" whenever the live knobs match no preset. Mirrors _build_row's shape so it reads the same.
func _build_preset_row() -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)

	var name_label := Label.new()
	name_label.text = "Quality Preset"
	name_label.add_theme_font_size_override("font_size", 16)
	name_label.add_theme_color_override("font_color", MenuStyle.POPUP_BORDER_GOLD)
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(name_label)

	_preset_button = Button.new()
	_preset_button.text = _preset_display()
	_preset_button.clip_text = true
	MenuStyle.style_menu_button(_preset_button, 15, 190, 38)
	_preset_button.size_flags_horizontal = Control.SIZE_SHRINK_END
	_preset_button.pressed.connect(_on_preset_pressed)
	row.add_child(_preset_button)

	return row

## The current-value text for the preset button: the matched tier's label, or "Custom" when the
## individual knobs diverge from every preset (VideoSettings.current_preset() == -1).
func _preset_display() -> String:
	var p: int = VideoSettings.current_preset()
	if p < 0:
		return "Custom"
	return VideoSettings.QUALITY_PRESET_LABELS[p]

## Advances the preset one step (Low → Medium → High, wrapping); from "Custom" it snaps to Low. Each
## apply_preset() write fans out through VideoSettings.changed, refreshing every affected row.
func _on_preset_pressed() -> void:
	var p: int = VideoSettings.current_preset()
	var next: int = 0 if p < 0 else (p + 1) % VideoSettings.QUALITY_PRESET_LABELS.size()
	VideoSettings.apply_preset(next)

## Builds a single settings row: the setting label on the left, the current-value button on the right.
func _build_row(key: StringName) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)

	var name_label := Label.new()
	name_label.text = VideoSettings.label_for(key)
	name_label.add_theme_font_size_override("font_size", 16)
	name_label.add_theme_color_override("font_color", Color.WHITE)
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(name_label)

	var value_button := Button.new()
	value_button.text = VideoSettings.display_value(key)
	if key==&"rochester_rendering":
		value_button.tooltip_text="Rochester only. High adds smoother geometry edges and contact shading. Forward+ at launch adds indirect light and filmic grading."
	elif key==&"terrain_density":
		value_button.tooltip_text="Rochester uses this setting when you re-enter the map. Driving surfaces use the same settings-independent road heights."
	value_button.clip_text = true
	MenuStyle.style_menu_button(value_button, 15, 190, 38)
	value_button.size_flags_horizontal = Control.SIZE_SHRINK_END
	value_button.pressed.connect(func() -> void: VideoSettings.cycle(key))
	row.add_child(value_button)

	_rows[key] = value_button
	return row

# ---------------------------------------------------------------------------
# Show / hide
# ---------------------------------------------------------------------------

func open() -> void:
	_status_label.text = ""
	_refresh_all()
	visible = true

# ---------------------------------------------------------------------------
# Sync
# ---------------------------------------------------------------------------

func _on_setting_changed(key: StringName) -> void:
	if key == &"":
		_refresh_all()
		return
	if _rows.has(key):
		(_rows[key] as Button).text = VideoSettings.display_value(key)
	# Any single-knob change can flip the master preset to "Custom" (or onto a tier), so refresh it too.
	_refresh_preset()

func _refresh_all() -> void:
	for key: StringName in _rows:
		(_rows[key] as Button).text = VideoSettings.display_value(key)
	_refresh_preset()

func _refresh_preset() -> void:
	if _preset_button != null:
		_preset_button.text = _preset_display()

func _on_reset_all() -> void:
	VideoSettings.reset_all()
	_status_label.text = "Video settings reset to defaults."

func _emit_back() -> void:
	back_requested.emit()

# ---------------------------------------------------------------------------
# Input
# ---------------------------------------------------------------------------

## Esc backs out. Handled in _unhandled_input and accept_event'd so it never also reaches the
## player controller or the pause menu beneath.
func _unhandled_input(event: InputEvent) -> void:
	if not visible:
		return
	if event.is_action_pressed("ui_cancel"):
		accept_event()
		_emit_back()
