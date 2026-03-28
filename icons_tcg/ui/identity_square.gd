## IdentitySquare — player/opponent identity display with HP bar and guild colors.
class_name IdentitySquare
extends PanelContainer

signal identity_clicked(is_player: bool)

var _is_player: bool = true
var _guild: Constants.GuildFaction = Constants.GuildFaction.IMPERIAL_LEGION
var _max_hp: int = 40
var _current_hp: int = 40

# HP bar color thresholds
const HP_GREEN := Color("#22CC22")
const HP_YELLOW := Color("#CCCC22")
const HP_RED := Color("#CC2222")
const HP_DEPLETED := Color("#441111")

var _hp_bar_bg: Panel = null
var _hp_bar_fill: Panel = null
var _hp_label: Label = null
var _guild_panel: PanelContainer = null
var _guild_name_label: Label = null

var _fill_style: StyleBoxFlat = null
var _base_style: StyleBoxFlat = null
var _resize_timer: Timer = null

func _ready() -> void:
	_build_ui()
	mouse_filter = Control.MOUSE_FILTER_STOP
	gui_input.connect(_on_gui_input)
	resized.connect(_on_resized)
	_resize_timer = Timer.new()
	_resize_timer.one_shot = true
	_resize_timer.wait_time = 0.1
	_resize_timer.timeout.connect(_update_text_sizes)
	add_child(_resize_timer)

func _on_resized() -> void:
	_resize_timer.start()

func _update_font_sizes() -> void:
	_update_text_sizes()

func _update_text_sizes() -> void:
	if _hp_label == null:
		return
	var available_width: float = size.x - 8.0
	if available_width < 4.0:
		available_width = 60.0

	# Guild name: auto-fit font size
	var guild_text: String = _guild_name_label.text
	var font: Font = _guild_name_label.get_theme_font("font")
	var target_size: int = 13
	while target_size > 6:
		var text_width: float = font.get_string_size(guild_text, HORIZONTAL_ALIGNMENT_CENTER, -1, target_size).x
		if text_width <= available_width:
			break
		target_size -= 1
	_guild_name_label.add_theme_font_size_override("font_size", target_size)

	# HP label: auto-fit font size
	var hp_text: String = _hp_label.text
	var hp_target: int = 12
	while hp_target > 6:
		var w: float = font.get_string_size(hp_text, HORIZONTAL_ALIGNMENT_CENTER, -1, hp_target).x
		if w <= available_width:
			break
		hp_target -= 1
	_hp_label.add_theme_font_size_override("font_size", hp_target)

func _build_ui() -> void:
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL

	_base_style = StyleBoxFlat.new()
	_base_style.bg_color = Color(0, 0, 0, 0)
	_base_style.set_border_width_all(2)
	_base_style.border_color = Color(0.5, 0.5, 0.5, 0.3)
	_base_style.set_corner_radius_all(3)
	_base_style.set_content_margin_all(2)
	add_theme_stylebox_override("panel", _base_style)

	var vbox: VBoxContainer = VBoxContainer.new()
	vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vbox.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vbox.add_theme_constant_override("separation", 0)
	add_child(vbox)

	# HP Bar Area — 25% of identity square height
	_hp_bar_bg = Panel.new()
	_hp_bar_bg.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_hp_bar_bg.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_hp_bar_bg.size_flags_stretch_ratio = 1.0  # 25% (1/4)
	var bg_style: StyleBoxFlat = StyleBoxFlat.new()
	bg_style.bg_color = HP_DEPLETED
	bg_style.set_corner_radius_all(2)
	_hp_bar_bg.add_theme_stylebox_override("panel", bg_style)
	vbox.add_child(_hp_bar_bg)

	# HP bar fill (anchored left, width = hp%)
	_hp_bar_fill = Panel.new()
	_hp_bar_fill.set_anchors_preset(Control.PRESET_FULL_RECT)
	_fill_style = StyleBoxFlat.new()
	_fill_style.bg_color = HP_GREEN
	_fill_style.set_corner_radius_all(2)
	_hp_bar_fill.add_theme_stylebox_override("panel", _fill_style)
	_hp_bar_bg.add_child(_hp_bar_fill)

	# HP text overlay with shadow
	_hp_label = Label.new()
	_hp_label.set_anchors_preset(Control.PRESET_FULL_RECT)
	_hp_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hp_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_hp_label.add_theme_font_size_override("font_size", 12)
	var hp_settings: LabelSettings = LabelSettings.new()
	hp_settings.font_color = Color.WHITE
	hp_settings.shadow_color = Color(0, 0, 0, 0.8)
	hp_settings.shadow_offset = Vector2(1, 1)
	_hp_label.label_settings = hp_settings
	_hp_bar_bg.add_child(_hp_label)

	# Guild Fill Area — 50% of identity square height
	_guild_panel = PanelContainer.new()
	_guild_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_guild_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_guild_panel.size_flags_stretch_ratio = 2.0  # 50% (2/4)
	var guild_style: StyleBoxFlat = StyleBoxFlat.new()
	guild_style.bg_color = Color.DARK_GRAY
	guild_style.set_corner_radius_all(2)
	_guild_panel.add_theme_stylebox_override("panel", guild_style)
	vbox.add_child(_guild_panel)

	# Name Bar Area — 25% of identity square height
	var name_strip: PanelContainer = PanelContainer.new()
	name_strip.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_strip.size_flags_vertical = Control.SIZE_EXPAND_FILL
	name_strip.size_flags_stretch_ratio = 1.0  # 25% (1/4)
	var strip_style: StyleBoxFlat = StyleBoxFlat.new()
	strip_style.bg_color = Color(0, 0, 0, 0.5)
	strip_style.set_content_margin_all(2)
	name_strip.add_theme_stylebox_override("panel", strip_style)
	vbox.add_child(name_strip)

	_guild_name_label = Label.new()
	_guild_name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_guild_name_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_guild_name_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	_guild_name_label.clip_text = true
	_guild_name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_guild_name_label.add_theme_font_size_override("font_size", 13)
	name_strip.add_child(_guild_name_label)

# ---------------------------------------------------------------------------
# Public API
# ---------------------------------------------------------------------------

func set_outer_border(color: Color, width: int) -> void:
	_base_style.border_color = color
	_base_style.set_border_width_all(width)

func setup(guild: Constants.GuildFaction, max_hp: int, p_is_player: bool = true) -> void:
	_guild = guild
	_max_hp = max_hp
	_current_hp = max_hp
	_is_player = p_is_player

	# Outer border: accent color at 60% opacity; background: fill color at 30% opacity (matches playable slot border tint)
	var guild_fill: Color = Constants.GUILD_FILL_COLORS.get(guild, Color.GRAY)
	var guild_accent: Color = Constants.GUILD_ALT_COLORS.get(guild, guild_fill)
	_base_style.bg_color = Color(guild_fill.r, guild_fill.g, guild_fill.b, 0.3)
	_base_style.border_color = Color(guild_accent.r, guild_accent.g, guild_accent.b, 0.6)

	# Guild fill panel: primary guild color (internal panel shows the faction color)
	var fill_color: Color = guild_accent
	var guild_style: StyleBoxFlat = _guild_panel.get_theme_stylebox("panel").duplicate() as StyleBoxFlat
	guild_style.bg_color = fill_color
	_guild_panel.add_theme_stylebox_override("panel", guild_style)

	# Guild name
	var display_name: String = Constants.GUILD_DISPLAY_NAMES.get(guild, "Unknown")
	_guild_name_label.text = display_name
	var alt_color: Color = Constants.GUILD_ALT_COLORS.get(guild, Color.WHITE)
	_guild_name_label.add_theme_color_override("font_color", alt_color)

	update_hp(max_hp, max_hp)
	_update_text_sizes()

func update_hp(current_hp: int, max_hp: int) -> void:
	_current_hp = current_hp
	_max_hp = max_hp

	_hp_label.text = "%d / %d HP" % [current_hp, max_hp]
	_update_text_sizes()

	# Fill width proportion
	var pct: float = 0.0
	if max_hp > 0:
		pct = clampf(float(current_hp) / float(max_hp), 0.0, 1.0)
	_hp_bar_fill.anchor_right = pct

	# Color thresholds
	var pct100: float = pct * 100.0
	if pct100 >= 60.0:
		_fill_style.bg_color = HP_GREEN
	elif pct100 >= 30.0:
		_fill_style.bg_color = HP_YELLOW
	else:
		_fill_style.bg_color = HP_RED

func _on_gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed:
		var mb: InputEventMouseButton = event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT:
			identity_clicked.emit(_is_player)
