## CombatLogController — Quake-style dropdown console from top of screen.
class_name CombatLogController
extends PanelContainer

signal exit_requested

var _is_expanded: bool = false
var _events: Array[Dictionary] = []  ## [{text: String, type: String}]
var _active_filter: String = "all"

# UI elements
var _collapsed_bar: HBoxContainer = null
var _toggle_btn: Button = null
var _preview_label: Label = null
var _filter_btn: OptionButton = null
var _exit_btn: Button = null
var _expanded_panel: PanelContainer = null
var _log_text: RichTextLabel = null

const EVENT_COLORS: Dictionary = {
	"normal": "#FFFFFF",
	"combat": "#FFFFFF",
	"elements": "#44DDFF",
	"specials": "#DD88FF",
	"error": "#CC2222",
	"warning": "#CCCC22",
	"keywords": "#88FF88",
}

const FILTER_TYPES: Array[String] = ["all", "combat", "elements", "specials", "errors", "keywords"]

func _ready() -> void:
	_build_ui()

func _build_ui() -> void:
	size_flags_horizontal = Control.SIZE_EXPAND_FILL

	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = Color(0, 0, 0, 0.7)
	style.set_content_margin_all(4)
	style.set_corner_radius_all(3)
	add_theme_stylebox_override("panel", style)

	var vbox: VBoxContainer = VBoxContainer.new()
	vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vbox.add_theme_constant_override("separation", 2)
	add_child(vbox)

	# Collapsed bar
	_collapsed_bar = HBoxContainer.new()
	_collapsed_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_collapsed_bar.add_theme_constant_override("separation", 8)
	vbox.add_child(_collapsed_bar)

	_toggle_btn = Button.new()
	_toggle_btn.text = "▼ Combat Log"
	_toggle_btn.custom_minimum_size = Vector2(120, 24)
	_toggle_btn.pressed.connect(toggle_expanded)
	_collapsed_bar.add_child(_toggle_btn)

	_preview_label = Label.new()
	_preview_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_preview_label.add_theme_font_size_override("font_size", 10)
	_preview_label.add_theme_color_override("font_color", Color(0.7, 0.7, 0.7))
	_preview_label.clip_text = true
	_preview_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_collapsed_bar.add_child(_preview_label)

	_filter_btn = OptionButton.new()
	_filter_btn.custom_minimum_size = Vector2(90, 24)
	for f: String in FILTER_TYPES:
		_filter_btn.add_item(f.capitalize())
	_filter_btn.item_selected.connect(_on_filter_selected)
	_collapsed_bar.add_child(_filter_btn)

	_exit_btn = Button.new()
	_exit_btn.text = "X"
	_exit_btn.custom_minimum_size = Vector2(28, 24)
	_exit_btn.pressed.connect(func() -> void: exit_requested.emit())
	_collapsed_bar.add_child(_exit_btn)

	# Expanded panel
	_expanded_panel = PanelContainer.new()
	_expanded_panel.visible = false
	_expanded_panel.custom_minimum_size = Vector2(0, 200)
	var exp_style: StyleBoxFlat = StyleBoxFlat.new()
	exp_style.bg_color = Color(0.05, 0.05, 0.1, 0.95)
	exp_style.set_content_margin_all(6)
	_expanded_panel.add_theme_stylebox_override("panel", exp_style)
	vbox.add_child(_expanded_panel)

	_log_text = RichTextLabel.new()
	_log_text.bbcode_enabled = true
	_log_text.scroll_following = true
	_log_text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_log_text.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_log_text.add_theme_font_size_override("normal_font_size", 11)
	_expanded_panel.add_child(_log_text)

# ---------------------------------------------------------------------------
# Public API
# ---------------------------------------------------------------------------

func add_event(text: String, event_type: String = "normal") -> void:
	_events.append({"text": text, "type": event_type})
	_preview_label.text = text
	_refresh_log_display()

func set_filter(filter: String) -> void:
	_active_filter = filter
	# Update option button selection
	var idx: int = FILTER_TYPES.find(filter)
	if idx >= 0:
		_filter_btn.selected = idx
	_refresh_log_display()

func toggle_expanded() -> void:
	_is_expanded = not _is_expanded
	_expanded_panel.visible = _is_expanded
	_toggle_btn.text = "▲ Combat Log" if _is_expanded else "▼ Combat Log"

func clear() -> void:
	_events.clear()
	_preview_label.text = ""
	_log_text.text = ""

# ---------------------------------------------------------------------------
# Internal
# ---------------------------------------------------------------------------

func _refresh_log_display() -> void:
	if not _is_expanded:
		return
	_log_text.clear()
	for event: Dictionary in _events:
		var etype: String = event["type"]
		if _active_filter != "all" and etype != _active_filter:
			# "errors" filter matches "error" type
			if not (_active_filter == "errors" and etype == "error"):
				continue
		var color: String = EVENT_COLORS.get(etype, "#FFFFFF")
		_log_text.append_text("[color=%s]%s[/color]\n" % [color, event["text"]])

func _on_filter_selected(idx: int) -> void:
	if idx >= 0 and idx < FILTER_TYPES.size():
		_active_filter = FILTER_TYPES[idx]
		_refresh_log_display()
