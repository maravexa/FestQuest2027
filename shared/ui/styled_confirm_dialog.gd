## StyledConfirmDialog — a framed confirmation popup that matches the sandbox Ctrl+Click menus:
## a gold-bordered, translucent-black panel centred over a dimmed full-screen catcher, with a
## title, a message, optional caller content, and Cancel / OK buttons. A drop-in replacement for the native
## ConfirmationDialog used across Icons & Minions, so every confirmation reads with the same chrome.
##
## Emits `confirmed` when the OK button is pressed and `canceled` when the Cancel button or the
## Escape key dismisses it. The node hides itself on either action; callers decide whether to reuse
## it (build once, popup() again — the quit dialogs do) or free it on dismissal (connect queue_free).
class_name StyledConfirmDialog
extends Control

signal confirmed
signal canceled
## Emitted when the optional THIRD choice is taken (see setup_alt). Only ever fires on a dialog that
## opted into one; two-button dialogs behave exactly as before.
signal alt_chosen

var _return_focus: WeakRef
var _safe_scroll: ScrollContainer
var _button_row: BoxContainer
var _panel: PanelContainer = null
var _title_label: Label = null
var _message_label: Label = null
## Optional caller-owned content between the message and buttons. Hidden for ordinary confirms;
## gear replacement uses it for the full card detail of the piece about to be discarded.
var _content_host: CenterContainer = null
var _ok_button: Button = null
var _cancel_button: Button = null
## The optional middle button. Hidden unless setup_alt() gave it a label — a question with three
## real answers ("replace this profile" / "add it as a new one" / "never mind") would otherwise have
## to be asked as two chained prompts.
var _alt_button: Button = null

func _init() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE  # children below decide what to catch
	_build_ui()
	visible = false

func _build_ui() -> void:
	# Dimmed full-screen backdrop that swallows clicks so the screen behind stays inert (modal).
	# A click on the backdrop is intentionally a no-op — a stray click must never trigger the
	# destructive action behind a quit / delete prompt.
	var catcher := ColorRect.new()
	catcher.color = Color(0, 0, 0, 0.55)
	catcher.set_anchors_preset(Control.PRESET_FULL_RECT)
	catcher.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(catcher)

	# CenterContainer keeps the framed panel centred at its own minimum size. It ignores the mouse
	# so clicks on the empty area around the panel fall through to the catcher below.
	_safe_scroll = ScrollContainer.new()
	_safe_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_safe_scroll.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_safe_scroll.offset_left = 16; _safe_scroll.offset_right = -16; _safe_scroll.offset_top = 16; _safe_scroll.offset_bottom = -16
	add_child(_safe_scroll)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_safe_scroll.add_child(center)
	center.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	center.size_flags_vertical = Control.SIZE_EXPAND_FILL

	_panel = PanelContainer.new()
	_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	_panel.custom_minimum_size = Vector2(440, 0)
	MenuStyle.apply_popup_panel(_panel)
	center.add_child(_panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 16)
	_panel.add_child(vbox)

	_title_label = Label.new()
	_title_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_title_label.add_theme_font_size_override("font_size", 22)
	_title_label.add_theme_color_override("font_color", MenuStyle.POPUP_BORDER_GOLD)
	vbox.add_child(_title_label)

	_message_label = Label.new()
	_message_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_message_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_message_label.custom_minimum_size = Vector2.ZERO
	_message_label.add_theme_font_size_override("font_size", UITouch.font_px(16))
	_message_label.add_theme_color_override("font_color", Color(0.9, 0.9, 0.92))
	vbox.add_child(_message_label)

	_content_host = CenterContainer.new()
	_content_host.visible = false
	_content_host.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vbox.add_child(_content_host)

	var btn_row := BoxContainer.new()
	_button_row = btn_row
	btn_row.alignment = BoxContainer.ALIGNMENT_CENTER
	btn_row.add_theme_constant_override("separation", 16)
	vbox.add_child(btn_row)

	# Cancel = neutral menu button (the safe default); OK = red exit button to flag the destructive
	# action (quit / delete / power off). Both build on the shared menu-button shape.
	_cancel_button = Button.new()
	MenuStyle.style_menu_button(_cancel_button, 18, 160, 44)
	_cancel_button.pressed.connect(_on_cancel)
	btn_row.add_child(_cancel_button)

	# Middle slot: the non-destructive alternative, styled as a neutral menu button so the red OK
	# stays the only button that reads as "this is the one that destroys something".
	_alt_button = Button.new()
	MenuStyle.style_menu_button(_alt_button, 18, 160, 44)
	_alt_button.visible = false
	_alt_button.pressed.connect(_on_alt)
	btn_row.add_child(_alt_button)

	_ok_button = Button.new()
	MenuStyle.style_menu_button(_ok_button, 18, 160, 44)
	MenuStyle.style_exit_button(_ok_button)
	_ok_button.pressed.connect(_on_confirm)
	btn_row.add_child(_ok_button)

## Configures the dialog's text. ok_text defaults to "OK", cancel_text to "Cancel".
func setup(title_text: String, message_text: String, ok_text: String = "OK", cancel_text: String = "Cancel") -> void:
	_title_label.text = title_text
	_message_label.text = message_text
	_ok_button.text = ok_text
	_cancel_button.text = cancel_text

## Confirmation is red by default because most callers delete or quit. Constructive dialogs such
## as Match Rules can opt into the shared green action treatment without reimplementing the shell.
func set_confirm_destructive(destructive: bool) -> void:
	MenuStyle.style_menu_button(_ok_button, 18, 160, 44)
	if destructive:
		MenuStyle.style_exit_button(_ok_button)
	else:
		MenuStyle.style_start_button(_ok_button)

## Installs optional custom content between the message and action row. The dialog owns the node
## after this call. Supplying null clears and hides the area again.
func set_custom_content(content: Control) -> void:
	for child: Node in _content_host.get_children():
		_content_host.remove_child(child)
		child.queue_free()
	if content != null:
		_content_host.add_child(content)
	_content_host.visible = content != null

## Adds (or, with an empty string, removes) the optional third choice between Cancel and OK. Call
## after setup(). Pressing it emits `alt_chosen` and hides the dialog, exactly like the other two.
func setup_alt(alt_text: String) -> void:
	_alt_button.text = alt_text
	_alt_button.visible = alt_text != ""

## Shows the dialog centred and focuses the (safe) Cancel button so Enter / Space don't fire the
## destructive action by default.
func popup() -> void:
	var focused := get_viewport().gui_get_focus_owner()
	if focused != null and not is_ancestor_of(focused): _return_focus = weakref(focused)
	visible = true
	(_cancel_button if _cancel_button.visible else _ok_button).grab_focus.call_deferred()

func _on_confirm() -> void:
	visible = false
	_restore_caller_focus()
	confirmed.emit()

func _on_alt() -> void:
	visible = false
	_restore_caller_focus()
	alt_chosen.emit()

func _on_cancel() -> void:
	visible = false
	_restore_caller_focus()
	canceled.emit()

## Escape cancels. Handled in _unhandled_input (and accept_event'd) so it consumes the key before a
## host screen's own Esc handler can also act on it (e.g. backing out of the profile underneath).
func _unhandled_input(event: InputEvent) -> void:
	if not preload("res://shared/ui/overlay_host.gd").is_active(self): return
	if not visible:
		return
	if event.is_action_pressed(&"ui_cancel"):
		accept_event()
		_on_cancel()

func _ready() -> void:
	preload("res://shared/ui/overlay_host.gd").own(self)
	resized.connect(_adaptive_layout)
	_adaptive_layout()
func _adaptive_layout() -> void:
	_panel.custom_minimum_size.x = minf(560,maxf(1,size.x-32))
	_button_row.vertical = size.x < 600
	_title_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	for button in [_cancel_button,_alt_button,_ok_button]:
		button.custom_minimum_size.x = 0
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		preload("res://shared/ui/design/compatibility.gd").action(button)

func _restore_caller_focus() -> void:
	if _return_focus == null: return
	var previous = _return_focus.get_ref()
	if is_instance_valid(previous) and previous.is_inside_tree() and previous.is_visible_in_tree():
		previous.grab_focus()
