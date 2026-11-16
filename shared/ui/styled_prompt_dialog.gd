## StyledPromptDialog — StyledConfirmDialog's sibling for the case where the answer is TEXT.
##
## The project had no text-input popup: every "name this thing" flow either invented its own or was
## simply not offered. This is the shared one, built to the same shape as StyledConfirmDialog (dim
## click-catcher, gold-bordered popup panel, Cancel / OK row) so the two read as one family.
##
## Emits exactly one of `submitted(text)` / `canceled` and then leaves itself on screen — the host
## frees it, because only the host knows what should be showing afterwards.
##
##     var prompt := StyledPromptDialog.new()
##     prompt.setup("New Modpack", "Name your pack:", "Create")
##     prompt.validator = func(t: String) -> String: return "" if t != "" else "Name required"
##     prompt.submitted.connect(_on_named)
##     add_child(prompt)
##     prompt.popup()
class_name StyledPromptDialog
extends Control

## The player confirmed. Carries the trimmed text.
signal submitted(text: String)
signal canceled

## Optional live check. Given the current text it returns "" for OK, or a message to show under the
## field (which also disables the confirm button). Runs on every keystroke, so keep it cheap.
var validator: Callable = Callable()

var _button_row: BoxContainer
var _keyboard_frame: ScrollContainer
var _keyboard_height := -1.0
var _panel: PanelContainer = null
var _title_label: Label = null
var _message_label: Label = null
var _line_edit: LineEdit = null
var _error_label: Label = null
var _ok_button: Button = null
var _cancel_button: Button = null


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

	_keyboard_frame = ScrollContainer.new()
	_keyboard_frame.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_keyboard_frame.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	add_child(_keyboard_frame)
	var center := CenterContainer.new()
	center.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	center.size_flags_vertical = Control.SIZE_EXPAND_FILL
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_keyboard_frame.add_child(center)

	_panel = PanelContainer.new()
	_panel.custom_minimum_size = Vector2(480, 0)
	MenuStyle.apply_popup_panel(_panel)
	center.add_child(_panel)

	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 14)
	_panel.add_child(col)

	_title_label = Label.new()
	_title_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_title_label.add_theme_font_size_override("font_size", 22)
	_title_label.add_theme_color_override("font_color", MenuStyle.POPUP_BORDER_GOLD)
	col.add_child(_title_label)

	_message_label = Label.new()
	_message_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_message_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_message_label.custom_minimum_size = Vector2(0, 0)
	_message_label.add_theme_font_size_override("font_size", UITouch.font_px(16))
	col.add_child(_message_label)

	_line_edit = LineEdit.new()
	_line_edit.custom_minimum_size = Vector2(0, UITouch.button_height(36))
	_line_edit.add_theme_font_size_override("font_size", UITouch.font_px(18))
	_line_edit.text_changed.connect(_on_text_changed)
	_line_edit.text_submitted.connect(func(_t: String) -> void: _on_ok())
	col.add_child(_line_edit)

	_error_label = Label.new()
	_error_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_error_label.add_theme_font_size_override("font_size", UITouch.font_px(14))
	_error_label.add_theme_color_override("font_color", Color("#E5484D"))
	_error_label.visible = false
	col.add_child(_error_label)

	var row := BoxContainer.new()
	_button_row = row
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 16)
	col.add_child(row)

	_cancel_button = Button.new()
	_cancel_button.text = "Cancel"
	MenuStyle.style_menu_button(_cancel_button, 18, 160, 44)
	_cancel_button.pressed.connect(_on_cancel)
	row.add_child(_cancel_button)

	_ok_button = Button.new()
	_ok_button.text = "OK"
	MenuStyle.style_menu_button(_ok_button, 18, 160, 44)
	MenuStyle.style_start_button(_ok_button)
	_ok_button.pressed.connect(_on_ok)
	row.add_child(_ok_button)


## Sets the copy. `placeholder` is the greyed hint inside the field; `initial` prefills it.
func setup(title_text: String, message_text: String, ok_text: String = "OK",
		placeholder: String = "", initial: String = "") -> void:
	_title_label.text = title_text
	_message_label.text = message_text
	_message_label.visible = message_text != ""
	_ok_button.text = ok_text
	_line_edit.placeholder_text = placeholder
	_line_edit.text = initial


func popup() -> void:
	visible = true
	_revalidate()
	# Focus the field, not a button: the player is here to type.
	_line_edit.grab_focus.call_deferred()
	_line_edit.select_all.call_deferred()


func _on_text_changed(_text: String) -> void:
	_revalidate()


## Re-runs the validator and reflects it in the error line and the confirm button.
func _revalidate() -> void:
	var text: String = _line_edit.text.strip_edges()
	var problem: String = ""
	if validator.is_valid():
		problem = String(validator.call(text))
	elif text == "":
		problem = "Enter a name."
	_error_label.text = problem
	_error_label.visible = problem != ""
	_ok_button.disabled = problem != ""


func _on_ok() -> void:
	if _ok_button.disabled:
		return
	submitted.emit(_line_edit.text.strip_edges())


func _on_cancel() -> void:
	canceled.emit()


func _unhandled_input(event: InputEvent) -> void:
	if not preload("res://shared/ui/overlay_host.gd").is_active(self): return
	if not visible:
		return
	if event.is_action_pressed(&"ui_cancel"):
		accept_event()
		_on_cancel()

func _ready() -> void:
	preload("res://shared/ui/overlay_host.gd").own(self)
	resized.connect(func() -> void: _layout_keyboard())
	_layout_keyboard()

func _process(_delta: float) -> void:
	var height: float = preload("res://shared/ui/keyboard_viewport.gd").covered_height(self)
	if not is_equal_approx(height, _keyboard_height): _layout_keyboard(height)

func _layout_keyboard(covered: float = -1.0) -> void:
	if _keyboard_frame == null: return
	_keyboard_height = preload("res://shared/ui/keyboard_viewport.gd").covered_height(self) if covered < 0 else covered
	var safe := preload("res://shared/ui/design/safe_region.gd").insets(self)
	_keyboard_frame.position = Vector2(16 + safe.x, 16 + safe.y)
	_keyboard_frame.size = Vector2(maxf(1, size.x - 32 - safe.x - safe.z), maxf(1, size.y - maxf(safe.w, _keyboard_height) - safe.y - 32))
	_panel.custom_minimum_size.x = minf(480, maxf(1, size.x - 32))

func _notification(what: int) -> void:
	if what != NOTIFICATION_RESIZED or _button_row == null: return
	_button_row.vertical = size.x < 480
	_title_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_error_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	for button in [_ok_button,_cancel_button]:
		button.custom_minimum_size.x = 0
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		preload("res://shared/ui/design/compatibility.gd").action(button)
	preload("res://shared/ui/design/compatibility.gd").field(_line_edit)
