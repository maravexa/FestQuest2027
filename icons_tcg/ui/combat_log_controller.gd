## CombatLogController — dropdown log panel from the top of the screen.
## Collapses to a thin top bar; expands as a floating overlay that does not resize the board.
class_name CombatLogController
extends VBoxContainer

signal exit_requested

## Emitted when the developer types a command into the dev-console input and presses Enter.
## Carries the raw (stripped, non-empty) command text. The hosting battle controller interprets it.
signal command_submitted(command: String)

var _is_expanded: bool = false
var _all_events: Array[Dictionary] = []  ## [{text, type}]
var _active_filter: String = "All"

var _toggle_btn: Button = null
var _preview_label: Label = null
var _filter_btn: OptionButton = null
var _exit_btn: Button = null
var _log_panel: PanelContainer = null
var _log_text: RichTextLabel = null
## Dev-console command input pinned to the bottom of the expanded log panel. Only visible while the
## Dev Tools console toggle is on (DevTools.is_button_visible()); hidden otherwise.
var _command_input: LineEdit = null

const EVENT_COLORS: Dictionary = {
	"normal": "#CCCCCC",
	"combat": "#CCCCCC",
	"elements": "#44DDFF",
	"specials": "#DD88FF",
	"error": "#CC2222",
	"warning": "#CCCC22",
	"keywords": "#88FF88",
}

const FILTER_OPTIONS: Array[String] = ["All", "Combat", "Elements", "Specials", "Errors", "Keywords"]
const LOG_PANEL_HEIGHT_RATIO: float = 0.50  # 50% of viewport height

func _ready() -> void:
	_build_ui()

func _build_ui() -> void:
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_theme_constant_override("separation", 0)

	# TopBar — always visible thin bar
	var top_bar_panel: PanelContainer = PanelContainer.new()
	top_bar_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top_bar_panel.custom_minimum_size = Vector2(0, 34)
	var bar_style: StyleBoxFlat = StyleBoxFlat.new()
	bar_style.bg_color = Color(0, 0, 0, 0.7)
	bar_style.set_content_margin_all(4)
	top_bar_panel.add_theme_stylebox_override("panel", bar_style)
	add_child(top_bar_panel)

	var top_bar: HBoxContainer = HBoxContainer.new()
	top_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top_bar.add_theme_constant_override("separation", 8)
	top_bar_panel.add_child(top_bar)

	_toggle_btn = Button.new()
	_toggle_btn.text = "▼ Combat Log"
	_toggle_btn.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_toggle_btn.custom_minimum_size = Vector2(130, 0)
	_toggle_btn.pressed.connect(_toggle_log)
	top_bar.add_child(_toggle_btn)

	_preview_label = Label.new()
	_preview_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_preview_label.add_theme_font_size_override("font_size", 24)
	_preview_label.add_theme_color_override("font_color", Color(0.7, 0.7, 0.7))
	_preview_label.clip_text = true
	_preview_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	top_bar.add_child(_preview_label)

	_filter_btn = OptionButton.new()
	_filter_btn.custom_minimum_size = Vector2(120, 0)
	_filter_btn.size_flags_horizontal = Control.SIZE_SHRINK_END
	for f: String in FILTER_OPTIONS:
		_filter_btn.add_item(f)
	_filter_btn.item_selected.connect(_on_filter_changed)
	top_bar.add_child(_filter_btn)

	_exit_btn = Button.new()
	_exit_btn.text = "X"
	_exit_btn.size_flags_horizontal = Control.SIZE_SHRINK_END
	_exit_btn.custom_minimum_size = Vector2(36, 0)
	_exit_btn.pressed.connect(func() -> void: exit_requested.emit())
	top_bar.add_child(_exit_btn)

	# LogPanel — overlay, attached to parent CardBattleController via attach_overlay().
	# NOT added to self (VBoxContainer) — attaching here would push the board.
	_log_panel = PanelContainer.new()
	_log_panel.visible = false
	var log_style: StyleBoxFlat = StyleBoxFlat.new()
	log_style.bg_color = Color(0.133, 0.133, 0.133, 0.5)  # #222222 at 50%
	log_style.corner_radius_bottom_left = 6
	log_style.corner_radius_bottom_right = 6
	log_style.content_margin_top = 6
	log_style.content_margin_bottom = 6
	log_style.content_margin_left = 10
	log_style.content_margin_right = 10
	_log_panel.add_theme_stylebox_override("panel", log_style)

	# The panel stacks the scrolling log above a dev-console command input pinned to its bottom.
	var log_vbox: VBoxContainer = VBoxContainer.new()
	log_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	log_vbox.size_flags_vertical = Control.SIZE_EXPAND_FILL
	log_vbox.add_theme_constant_override("separation", 4)
	_log_panel.add_child(log_vbox)

	var log_scroll: ScrollContainer = ScrollContainer.new()
	log_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	log_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	log_vbox.add_child(log_scroll)

	_log_text = RichTextLabel.new()
	_log_text.bbcode_enabled = true
	_log_text.scroll_following = true
	_log_text.selection_enabled = true
	_log_text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_log_text.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_log_text.add_theme_font_size_override("normal_font_size", 24)
	log_scroll.add_child(_log_text)

	# Dev-console command input — bottom of the combat log. A developer types commands here (e.g.
	# "sandbox") and the hosting controller acts on `command_submitted`. Present only while the Dev
	# Tools console toggle is on; it appears/disappears live with that toggle via DevTools.
	_command_input = LineEdit.new()
	_command_input.placeholder_text = "Enter dev command (e.g. sandbox)…"
	_command_input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_command_input.add_theme_font_size_override("font_size", 20)
	_command_input.clear_button_enabled = true
	_command_input.text_submitted.connect(_on_command_input_submitted)
	_command_input.visible = DevTools.is_button_visible()
	log_vbox.add_child(_command_input)

	DevTools.button_visible_changed.connect(_on_dev_console_visibility_changed)

# ---------------------------------------------------------------------------
# Public API
# ---------------------------------------------------------------------------

## Call this once after the CombatLogController is added to the scene tree.
## Attaches the expandable log panel to [parent] as an absolute-positioned overlay,
## positioned below the top bar at [top_offset] pixels from the viewport top.
func attach_overlay(parent: Control, top_offset: float) -> void:
	parent.add_child(_log_panel)
	_log_panel.anchor_left = 0.0
	_log_panel.anchor_right = 1.0
	_log_panel.anchor_top = 0.0
	_log_panel.anchor_bottom = 0.0
	_log_panel.offset_left = 0.0
	_log_panel.offset_right = 0.0
	_log_panel.offset_top = top_offset
	var log_height: float = parent.get_viewport_rect().size.y * LOG_PANEL_HEIGHT_RATIO
	_log_panel.offset_bottom = top_offset + log_height

func add_event(text: String, event_type: String = "normal") -> void:
	_all_events.append({text = text, type = event_type})
	_preview_label.text = text
	if _is_expanded and _passes_filter(event_type):
		_append_to_log(text, event_type)

func clear() -> void:
	_all_events.clear()
	_preview_label.text = ""
	if _log_text != null:
		_log_text.clear()

func toggle_expanded() -> void:
	_toggle_log()

func set_filter(filter: String) -> void:
	var idx: int = FILTER_OPTIONS.find(filter)
	if idx >= 0:
		_filter_btn.selected = idx
		_active_filter = filter
	if _is_expanded:
		_rebuild_visible_log()

# ---------------------------------------------------------------------------
# Dev console command input
# ---------------------------------------------------------------------------

## Forwards a submitted dev command to the host controller, then clears the field for the next one.
## Empty / whitespace-only input is ignored. Keeps focus so a developer can fire several commands.
func _on_command_input_submitted(text: String) -> void:
	var cmd: String = text.strip_edges()
	_command_input.clear()
	if cmd.is_empty():
		return
	command_submitted.emit(cmd)
	_command_input.grab_focus()

## Shows/hides the command input live as the Dev Tools console toggle flips in the Mods menu.
func _on_dev_console_visibility_changed(button_visible: bool) -> void:
	if _command_input != null:
		_command_input.visible = button_visible
		if not button_visible:
			_command_input.release_focus()

# ---------------------------------------------------------------------------
# Internal
# ---------------------------------------------------------------------------

func _toggle_log() -> void:
	_is_expanded = not _is_expanded
	if _is_expanded:
		var target_height: float = get_viewport_rect().size.y * LOG_PANEL_HEIGHT_RATIO
		_log_panel.custom_minimum_size.y = target_height
		_log_panel.visible = true
		_log_panel.modulate.a = 0.0
		var tween: Tween = create_tween()
		tween.tween_property(_log_panel, "modulate:a", 1.0, 0.15)
		_toggle_btn.text = "▲ Combat Log"
		_rebuild_visible_log()
	else:
		var tween: Tween = create_tween()
		tween.tween_property(_log_panel, "modulate:a", 0.0, 0.15)
		tween.tween_callback(func() -> void:
			_log_panel.visible = false
			_log_panel.custom_minimum_size.y = 0
		)
		_toggle_btn.text = "▼ Combat Log"

func _passes_filter(event_type: String) -> bool:
	match _active_filter:
		"All":
			return true
		"Combat":
			return event_type not in ["elements", "specials", "keywords"]
		"Elements":
			return event_type == "elements"
		"Specials":
			return event_type == "specials"
		"Errors":
			return event_type in ["error", "warning"]
		"Keywords":
			return event_type == "keywords"
	return true

func _append_to_log(text: String, event_type: String) -> void:
	var color: String = EVENT_COLORS.get(event_type, "#CCCCCC")
	_log_text.append_text("[color=%s]%s[/color]\n" % [color, text])

func _rebuild_visible_log() -> void:
	if _log_text == null:
		return
	_log_text.clear()
	for event: Dictionary in _all_events:
		var etype: String = event.get("type", "normal")
		if _passes_filter(etype):
			_append_to_log(event.get("text", ""), etype)

func _on_filter_changed(index: int) -> void:
	if index >= 0 and index < FILTER_OPTIONS.size():
		_active_filter = FILTER_OPTIONS[index]
	if _is_expanded:
		_rebuild_visible_log()
