## IdentitySquare — player/opponent identity display with HP bar and guild colors.
class_name IdentitySquare
extends PanelContainer

signal identity_clicked(is_player: bool)
signal identity_hovered(is_player: bool)
signal identity_hover_exited()

var _is_player: bool = true
var _guild: Constants.GuildFaction = Constants.GuildFaction.IMPERIAL_LEGION
var _max_hp: int = 40
var _current_hp: int = 40

# HP bar color thresholds
const HP_GREEN := Color("#22CC22")
const HP_YELLOW := Color("#CCCC22")
const HP_RED := Color("#CC2222")
const HP_DEPLETED := Color("#441111")

# Responsive-text bounds — the HP and name labels grow to fill their bar within this range.
const MIN_FONT_SIZE: int = 6
const MAX_FONT_SIZE: int = 48

var _hp_bar_bg: Panel = null
var _hp_bar_fill: Panel = null
var _hp_label: Label = null
var _guild_panel: PanelContainer = null
var _profile_pic: TextureRect = null
var _name_strip: PanelContainer = null
var _guild_name_label: Label = null

var _fill_style: StyleBoxFlat = null
var _base_style: StyleBoxFlat = null
var _resize_timer: Timer = null

# Profile-picture source + authored crop. The atlas is rebuilt to the profile area's current aspect
# so a null focus reproduces the old cover-crop exactly while authored framing is honored.
var _profile_source: Texture2D = null
var _profile_focus: ArtFocus = null

func _ready() -> void:
	_build_ui()
	mouse_filter = Control.MOUSE_FILTER_STOP
	gui_input.connect(_on_gui_input)
	# Hover signals drive the direct-face attack preview (tracer + damage number) the same way board
	# slots do, so aiming a held-up healer/recycler/conjurer at the player square reads identically.
	mouse_entered.connect(func() -> void: identity_hovered.emit(_is_player))
	mouse_exited.connect(func() -> void: identity_hover_exited.emit())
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
	# Both the HP text and the name text grow (or shrink) to fill their own bar — they
	# track the largest font size that still fits the bar in both width and height.
	_fit_label_to_box(_hp_label, _hp_bar_bg)
	_fit_label_to_box(_guild_name_label, _name_strip)

## Picks the largest font size (within [MIN_FONT_SIZE, MAX_FONT_SIZE]) at which [label]'s
## text fits inside [box] in both width and height, so the text expands to fill its bar.
func _fit_label_to_box(label: Label, box: Control) -> void:
	if label == null or box == null:
		return
	var avail_w: float = box.size.x - 6.0
	var avail_h: float = box.size.y - 2.0
	# Before the first layout pass the box has no size; fall back to sane defaults so the
	# text is never collapsed to the minimum.
	if avail_w < 4.0:
		avail_w = size.x - 8.0 if size.x > 12.0 else 60.0
	if avail_h < 4.0:
		avail_h = 16.0

	var font: Font = label.get_theme_font("font")
	var text: String = label.text
	var best: int = MIN_FONT_SIZE
	for candidate: int in range(MIN_FONT_SIZE, MAX_FONT_SIZE + 1):
		var dim: Vector2 = font.get_string_size(text, HORIZONTAL_ALIGNMENT_CENTER, -1, candidate)
		if dim.x <= avail_w and dim.y <= avail_h:
			best = candidate
		else:
			break
	label.add_theme_font_size_override("font_size", best)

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

	# Profile Picture Area — 50% of identity square height, between the HP and name bars.
	# Holds the landscape card art (cover-cropped to fill); the guild color shows through
	# as the graceful fallback when no profile picture is set.
	_guild_panel = PanelContainer.new()
	_guild_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_guild_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_guild_panel.size_flags_stretch_ratio = 2.0  # 50% (2/4)
	_guild_panel.clip_contents = true
	var guild_style: StyleBoxFlat = StyleBoxFlat.new()
	guild_style.bg_color = Color.DARK_GRAY
	guild_style.set_corner_radius_all(2)
	_guild_panel.add_theme_stylebox_override("panel", guild_style)
	vbox.add_child(_guild_panel)

	# Profile picture — fills the space between the HP bar and the name bar. The 756x512
	# landscape art is cover-cropped so it fills the area at any square size without
	# distortion. Hidden until a texture is supplied.
	_profile_pic = TextureRect.new()
	_profile_pic.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_profile_pic.size_flags_vertical = Control.SIZE_EXPAND_FILL
	# The atlas region is pre-shaped to the profile area's aspect, so STRETCH_SCALE fills it without
	# distortion. Rebuild the atlas whenever the area resizes so the aspect stays correct.
	_profile_pic.stretch_mode = TextureRect.STRETCH_SCALE
	_profile_pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_profile_pic.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_profile_pic.visible = false
	_profile_pic.resized.connect(_rebuild_profile_atlas)
	_guild_panel.add_child(_profile_pic)

	# Name Bar Area — 25% of identity square height
	_name_strip = PanelContainer.new()
	_name_strip.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_name_strip.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_name_strip.size_flags_stretch_ratio = 1.0  # 25% (1/4)
	var strip_style: StyleBoxFlat = StyleBoxFlat.new()
	strip_style.bg_color = Color(0, 0, 0, 0.5)
	strip_style.set_content_margin_all(2)
	_name_strip.add_theme_stylebox_override("panel", strip_style)
	vbox.add_child(_name_strip)

	_guild_name_label = Label.new()
	_guild_name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_guild_name_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_guild_name_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	_guild_name_label.clip_text = true
	_guild_name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_guild_name_label.add_theme_font_size_override("font_size", 13)
	_name_strip.add_child(_guild_name_label)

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

	# Guild fill panel: fill color (distinct from the accent-colored border)
	var fill_color: Color = guild_fill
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

## Repaints the square with explicit fill + accent colors, overriding the guild palette applied by
## setup(). Used by the custom player-board-color feature so the player's identity square matches the
## colors they picked on the Profile → Colors tab. Mirrors setup()'s color treatment exactly: fill at
## 30% opacity behind, accent at 60% for the outer border, solid fill on the guild panel, accent for
## the name label. Call AFTER setup() (which seeds the rest of the square's layout).
func apply_color_override(fill: Color, accent: Color) -> void:
	_base_style.bg_color = Color(fill.r, fill.g, fill.b, 0.3)
	_base_style.border_color = Color(accent.r, accent.g, accent.b, 0.6)
	var guild_style: StyleBoxFlat = _guild_panel.get_theme_stylebox("panel").duplicate() as StyleBoxFlat
	guild_style.bg_color = fill
	_guild_panel.add_theme_stylebox_override("panel", guild_style)
	_guild_name_label.add_theme_color_override("font_color", accent)

## Sets the central profile picture (the landscape card art for the player or AI deck), framed by
## the card's authored crop. Passing null reveals the guild-color fallback again. A null focus
## reproduces the previous centered cover-crop exactly.
func set_profile_texture(tex: Texture2D, focus: ArtFocus = null) -> void:
	if _profile_pic == null:
		return
	_profile_source = tex
	_profile_focus = focus
	_rebuild_profile_atlas()

## Rebuilds the profile atlas through the shared resolver, shaping the sampled region to the profile
## area's current aspect (square or otherwise) so STRETCH_SCALE fills it without distortion.
func _rebuild_profile_atlas() -> void:
	if _profile_pic == null:
		return
	if _profile_source == null:
		_profile_pic.texture = null
		_profile_pic.visible = false
		return
	var s: Vector2 = _profile_pic.size
	var aspect: float = (s.x / s.y) if (s.x > 0.0 and s.y > 0.0) else 1.0
	_profile_pic.texture = ArtFocus.make_atlas(_profile_source, _profile_focus, aspect)
	_profile_pic.visible = true

## Overrides the bottom-bar label text (used to show the player's name in place of the
## faction). The text stays responsive — it re-fits to fill the bar.
func set_bottom_label(text: String) -> void:
	if _guild_name_label == null:
		return
	_guild_name_label.text = text
	_update_text_sizes()

## Current bottom-strip text (player username / guild name). Used by the sandbox player editor
## to prefill its name field.
func get_bottom_label() -> String:
	return _guild_name_label.text if _guild_name_label != null else ""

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
