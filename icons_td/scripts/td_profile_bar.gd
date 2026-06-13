## TDProfileBar — the IconsTD top bar, mirroring the Icons & Minions ProfileBar but
## scoped to what IconsTD needs: the centered doubloon counter, the SHOP button (which
## opens the IconsTD deck builder), and the ">_" Dev Console button gated by the global
## DevTools toggle (set from the Mods screen). It reuses the shared DevTools autoload and
## the same dev-console scene as Icons & Minions, so the Mods "DEV TOOLS" toggle lights
## up the console and log here too.
##
## Instance it in code (`add_child(TDProfileBar.new())`) on top of a full-rect screen.
class_name TDProfileBar
extends Control

## The IconsTD deck builder the SHOP button opens (build your 10-Icon tower roster).
const DECK_BUILDER_PATH: String = "res://icons_td/scenes/td_deck_builder.tscn"
## The shared Dev Console scene (lives with Icons & Minions; the log is the global DevTools).
const DEV_CONSOLE_PATH: String = "res://icons_tcg/scenes/dev_console.tscn"

const BAR_BOTTOM: float = 134.0
const SHOP_FONT_SIZE: int = 48
const HIGHLIGHT_GOLD: Color = Color("#FFD24A")
const HIGHLIGHT_GOLD_BRIGHT: Color = Color("#FFE89A")
const DEV_GREEN: Color = Color("#5CE65C")
const DEV_GREEN_BRIGHT: Color = Color("#9CFF9C")
const USERNAME_COLOR: Color = Color(0.8, 0.8, 0.82)
const BAR_BORDER_COLOR: Color = Color(0.4, 0.4, 0.5, 0.9)

## When false the SHOP button is inert (set on the bar that lives inside the deck builder
## itself, so it can't recursively reopen the overlay).
var shop_navigation_enabled: bool = true
## When false the ">_" button never shows (set on the bar inside the Dev Console).
var show_dev_console_button: bool = true

var _name_label: Label = null
var _doubloon_label: Label = null
var _shop_button: PanelContainer = null
var _dev_button: PanelContainer = null

var _editor_overlay: Control = null
var _dev_console_overlay: Control = null

func _profile() -> Node:
	return get_node_or_null("/root/ProfileMgr")

func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_build_bar()
	CurrencyMgr.doubloons_changed.connect(_on_doubloons_changed)
	DevTools.button_visible_changed.connect(func(_v: bool) -> void: _update_dev_visibility())
	_update_dev_visibility()
	_refresh()

func _build_bar() -> void:
	# Bottom rule under the bar.
	var rule: Panel = Panel.new()
	rule.anchor_right = 1.0
	rule.offset_bottom = BAR_BOTTOM
	rule.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var rule_style: StyleBoxFlat = StyleBoxFlat.new()
	rule_style.bg_color = Color(0, 0, 0, 0)
	rule_style.border_color = BAR_BORDER_COLOR
	rule_style.border_width_bottom = 2
	rule.add_theme_stylebox_override("panel", rule_style)
	add_child(rule)

	var bar: HBoxContainer = HBoxContainer.new()
	bar.anchor_right = 1.0
	bar.offset_left = 16.0
	bar.offset_right = -16.0
	bar.offset_top = 14.0
	bar.custom_minimum_size = Vector2(0, 120)
	bar.add_theme_constant_override("separation", 24)
	add_child(bar)

	# Left: username.
	_name_label = Label.new()
	_name_label.add_theme_font_size_override("font_size", 48)
	_name_label.add_theme_color_override("font_color", USERNAME_COLOR)
	_name_label.add_theme_constant_override("outline_size", 10)
	_name_label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
	_name_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_name_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar.add_child(_name_label)

	var spacer: Control = Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar.add_child(spacer)

	# Dev console ">_" button.
	_dev_button = _make_button(">_", DEV_GREEN, Color.BLACK)
	_dev_button.tooltip_text = "Open the Dev Console"
	_dev_button.gui_input.connect(func(e: InputEvent) -> void:
		if e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT:
			_open_dev_console())
	_dev_button.mouse_entered.connect(func() -> void: _restyle(_dev_button, DEV_GREEN_BRIGHT, Color.BLACK))
	_dev_button.mouse_exited.connect(func() -> void: _restyle(_dev_button, DEV_GREEN, Color.BLACK))
	bar.add_child(_dev_button)

	# Shop button.
	_shop_button = _make_button("SHOP", HIGHLIGHT_GOLD, Color(0.22, 0.22, 0.24))
	_shop_button.tooltip_text = "Build your tower roster"
	_shop_button.gui_input.connect(func(e: InputEvent) -> void:
		if e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT:
			open_deck_builder())
	_shop_button.mouse_entered.connect(func() -> void: _restyle(_shop_button, HIGHLIGHT_GOLD_BRIGHT, Color(0.22, 0.22, 0.24)))
	_shop_button.mouse_exited.connect(func() -> void: _restyle(_shop_button, HIGHLIGHT_GOLD, Color(0.22, 0.22, 0.24)))
	bar.add_child(_shop_button)

	# Center: doubloon counter, centered across the whole bar.
	_build_doubloon_counter()

func _build_doubloon_counter() -> void:
	var layer: Control = Control.new()
	layer.anchor_right = 1.0
	layer.offset_top = 14.0
	layer.offset_bottom = BAR_BOTTOM
	layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(layer)
	var center: CenterContainer = CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(center)
	var panel: PanelContainer = PanelContainer.new()
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var style: StyleBoxFlat = _button_style(HIGHLIGHT_GOLD, Color.BLACK)
	panel.add_theme_stylebox_override("panel", style)
	center.add_child(panel)
	var row: HBoxContainer = HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(row)
	var coin: Panel = MenuStyle.make_coin(SHOP_FONT_SIZE, Color.BLACK, 2.0)
	coin.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(coin)
	_doubloon_label = _label("0", HIGHLIGHT_GOLD)
	row.add_child(_doubloon_label)

# ---------------------------------------------------------------------------
# Styling helpers
# ---------------------------------------------------------------------------

func _make_button(text: String, accent: Color, fill: Color) -> PanelContainer:
	var pc: PanelContainer = PanelContainer.new()
	pc.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	pc.mouse_filter = Control.MOUSE_FILTER_STOP
	pc.add_theme_stylebox_override("panel", _button_style(accent, fill))
	pc.add_child(_label(text, accent))
	return pc

func _restyle(pc: PanelContainer, accent: Color, fill: Color) -> void:
	if pc != null:
		pc.add_theme_stylebox_override("panel", _button_style(accent, fill))

func _button_style(border: Color, fill: Color) -> StyleBoxFlat:
	var s: StyleBoxFlat = StyleBoxFlat.new()
	s.bg_color = fill
	s.border_color = border
	s.set_border_width_all(3)
	s.set_corner_radius_all(10)
	s.content_margin_left = 22
	s.content_margin_right = 22
	s.content_margin_top = 8
	s.content_margin_bottom = 8
	return s

func _label(text: String, color: Color) -> Label:
	var l: Label = Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", SHOP_FONT_SIZE)
	l.add_theme_color_override("font_color", color)
	l.add_theme_constant_override("outline_size", 12)
	l.add_theme_color_override("font_outline_color", Color.BLACK)
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l

# ---------------------------------------------------------------------------
# State
# ---------------------------------------------------------------------------

func _refresh() -> void:
	if _doubloon_label != null:
		_doubloon_label.text = str(CurrencyMgr.get_doubloons_raw())
	if _name_label != null:
		var prof: Node = _profile()
		if prof != null and prof.has_method("has_profile") and prof.has_profile():
			_name_label.text = prof.get_username()
		else:
			_name_label.text = "Challenger"

func _on_doubloons_changed(_amount: int) -> void:
	_refresh()

func _update_dev_visibility() -> void:
	if _dev_button != null:
		_dev_button.visible = show_dev_console_button and DevTools.is_button_visible()

# ---------------------------------------------------------------------------
# Overlays
# ---------------------------------------------------------------------------

## Opens the IconsTD deck builder as a full-screen overlay above the current screen.
func open_deck_builder() -> void:
	if not shop_navigation_enabled or _editor_overlay != null:
		return
	var scene: PackedScene = load(DECK_BUILDER_PATH)
	if scene == null:
		push_warning("TDProfileBar: could not load td_deck_builder.tscn")
		return
	var screen: Control = scene.instantiate()
	add_child(screen)
	_editor_overlay = screen
	if screen.has_signal("back_requested"):
		screen.back_requested.connect(_close_deck_builder)

func _close_deck_builder() -> void:
	if _editor_overlay != null:
		_editor_overlay.queue_free()
		_editor_overlay = null

func _open_dev_console() -> void:
	if _dev_console_overlay != null:
		return
	var scene: PackedScene = load(DEV_CONSOLE_PATH)
	if scene == null:
		push_warning("TDProfileBar: dev console scene unavailable")
		return
	var console: Control = scene.instantiate()
	add_child(console)
	_dev_console_overlay = console
	if console.has_signal("back_requested"):
		console.back_requested.connect(_close_dev_console)

func _close_dev_console() -> void:
	if _dev_console_overlay != null:
		_dev_console_overlay.queue_free()
		_dev_console_overlay = null
