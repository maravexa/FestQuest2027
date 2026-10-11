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

## Alpha applied to the HP bar's empty track and its coloured fill. The bar is an OVERLAY on the
## profile art rather than a band carved out above it, so the picture still reads through — but both
## sit high enough to stay legible against bright art, which matters more now that the bands are
## half as tall (there is less of each colour to read).
const HP_BAR_TRACK_ALPHA: float = 0.75
const HP_BAR_FILL_ALPHA: float = 0.95

## Alpha of the name strip's black backing, for the same reason as the HP bar's: a thinner strip
## needs a more solid backing to keep the name readable over the art beneath it.
const NAME_STRIP_ALPHA: float = 0.75

## Fraction of the square's height taken by the HP bar (top) and the name strip (bottom). Half the
## 25% the stacked layout gave them — they float OVER the art rather than shortening it, so making
## them thinner is pure gain: more of the portrait is visible with no layout change.
const HP_BAND_RATIO: float = 0.125
const NAME_BAND_RATIO: float = 0.125

## Name font size as a fraction of the name BAND's height (NAME_BAND_RATIO of the square). The name
## is deliberately fitted neither to its text nor to the strip it sits in — see
## _apply_fixed_name_font, where both of those would reintroduce a bug.
const NAME_FONT_HEIGHT_RATIO: float = 0.8

# Responsive-text bounds — the HP and name labels grow to fill their bar within this range.
const MIN_FONT_SIZE: int = 6
const MAX_FONT_SIZE: int = 48

var _hp_bar_bg: Panel = null
var _hp_bar_fill: Panel = null
var _hp_damage_preview: Panel = null
var _hp_actual_damage_preview: Panel = null
var _hp_label: Label = null
var _guild_panel: PanelContainer = null
var _pic_holder: Control = null
var _profile_pic: TextureRect = null
## The name band. A plain Panel, NOT a PanelContainer — see _build_ui for why that distinction is
## load-bearing rather than incidental.
var _name_strip: Panel = null
var _guild_name_label: Label = null

var _fill_style: StyleBoxFlat = null
var _base_style: StyleBoxFlat = null
var _resize_timer: Timer = null

# Profile-picture source + authored crop. The atlas is rebuilt to the profile area's current aspect
# so a null focus reproduces the old cover-crop exactly while authored framing is honored.
var _profile_source: Texture2D = null
var _profile_focus: ArtFocus = null
var _preview_damage: int = 0
var _actual_preview_damage: int = 0
var _hp_fill_color_override: Variant = null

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
	# The HP text still grows to fill its bar — it is a 2-4 character number, so fitting it reads as
	# scaling with the square rather than jumping about.
	_fit_label_to_box(_hp_label, _hp_bar_bg)
	# The NAME does not. Fitting a name to its box makes the font a function of how long the name
	# is — "Mara" rendered huge and "Bartholomew" tiny — so the same bar changed size whenever the
	# opponent changed. It is sized from the SQUARE's height instead: fixed with respect to both the
	# text and the strip, while still scaling with the board.
	_apply_fixed_name_font()

## Sizes the name label from THE SQUARE's height — never from its own text, and never from the strip
## it sits in.
##
## Deriving it from the strip is what the ratchet fed on: the label could influence the strip, so a
## font computed from the strip was a function of itself. The square's height is set by the board
## layout and nothing here can push it back, which makes this a one-way calculation and the growth
## impossible rather than merely bounded.
func _apply_fixed_name_font() -> void:
	if _guild_name_label == null:
		return
	var band_h: float = size.y * NAME_BAND_RATIO
	var font_size: int = clampi(int(band_h * NAME_FONT_HEIGHT_RATIO), MIN_FONT_SIZE, MAX_FONT_SIZE)
	_guild_name_label.add_theme_font_size_override("font_size", font_size)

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

## Anchors `bar` as a full-width horizontal band over the overlay layer, from `top` to `bottom` as
## fractions of the square's height, so it tracks the square at any size.
##
## Every offset is zeroed EXPLICITLY: assigning Control.anchor_* keeps the control's existing offset
## by default, and on a freshly constructed (zero-sized, not-yet-parented) control that leaves the
## band collapsed to nothing rather than spanning its anchors.
func _anchor_band(bar: Control, top: float, bottom: float) -> void:
	bar.anchor_left = 0.0
	bar.anchor_top = top
	bar.anchor_right = 1.0
	bar.anchor_bottom = bottom
	bar.offset_left = 0.0
	bar.offset_top = 0.0
	bar.offset_right = 0.0
	bar.offset_bottom = 0.0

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

	# The square is TWO stacked full-rect layers, not three stacked rows. PanelContainer fits every
	# child to its whole content rect, so both layers get the full square and draw in child order:
	#   1. _guild_panel — the profile art (guild colour showing through as the fallback)
	#   2. overlay      — the HP bar and name strip, floating on top of it
	# The art therefore gets the WHOLE square instead of the middle 50% band the old
	# HP / picture / name VBoxContainer left it, which is what made the picture read as squashed
	# between the two bars.
	_guild_panel = PanelContainer.new()
	_guild_panel.clip_contents = true
	_guild_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var guild_style: StyleBoxFlat = StyleBoxFlat.new()
	guild_style.bg_color = Color.DARK_GRAY
	guild_style.set_corner_radius_all(2)
	_guild_panel.add_theme_stylebox_override("panel", guild_style)
	add_child(_guild_panel)

	# Plain Control between the panel and the picture: PanelContainer force-fits its child to its
	# own rect, which would stretch the picture to the panel's aspect. The holder absorbs that fit
	# so _layout_profile_pic() controls the picture's rect itself.
	_pic_holder = Control.new()
	_pic_holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_pic_holder.resized.connect(_layout_profile_pic)
	_guild_panel.add_child(_pic_holder)

	# Profile picture — the card's authored focus crop cut to the holder's aspect and filling it
	# (see _rebuild_profile_atlas). STRETCH_SCALE is distortion-free because the atlas region and
	# the rect it is drawn into share a shape. Hidden until a texture is supplied.
	_profile_pic = TextureRect.new()
	_profile_pic.stretch_mode = TextureRect.STRETCH_SCALE
	_profile_pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_profile_pic.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_profile_pic.visible = false
	_pic_holder.add_child(_profile_pic)

	# Overlay layer. Mouse-transparent throughout so the whole square stays hoverable/clickable for
	# the direct-face attack preview — a STOP-filtered bar would swallow the root's hover signals
	# over the band it covers.
	var overlay: Control = Control.new()
	overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(overlay)

	# HP Bar — anchored across the top HP_BAND_RATIO of the square, over the art.
	_hp_bar_bg = Panel.new()
	_anchor_band(_hp_bar_bg, 0.0, HP_BAND_RATIO)
	_hp_bar_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var bg_style: StyleBoxFlat = StyleBoxFlat.new()
	bg_style.bg_color = Color(HP_DEPLETED, HP_BAR_TRACK_ALPHA)
	bg_style.set_corner_radius_all(2)
	_hp_bar_bg.add_theme_stylebox_override("panel", bg_style)
	overlay.add_child(_hp_bar_bg)

	# HP bar fill (anchored left, width = hp%)
	_hp_bar_fill = Panel.new()
	_hp_bar_fill.set_anchors_preset(Control.PRESET_FULL_RECT)
	_hp_bar_fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fill_style = StyleBoxFlat.new()
	_fill_style.bg_color = Color(HP_GREEN, HP_BAR_FILL_ALPHA)
	_fill_style.set_corner_radius_all(2)
	_hp_bar_fill.add_theme_stylebox_override("panel", _fill_style)
	_hp_bar_bg.add_child(_hp_bar_fill)

	# A forecast occupies the portion of current HP that an incoming raw attack
	# total would remove. It deliberately ignores shields and other reductions.
	_hp_damage_preview = Panel.new()
	_hp_damage_preview.set_anchors_preset(Control.PRESET_FULL_RECT)
	_hp_damage_preview.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var preview_style := StyleBoxFlat.new()
	preview_style.bg_color = Color("f2cc4d")
	preview_style.set_corner_radius_all(2)
	_hp_damage_preview.add_theme_stylebox_override("panel", preview_style)
	_hp_bar_bg.add_child(_hp_damage_preview)

	# Orange occupies a parallel lower lane for the amount predicted to reach player HP, leaving the
	# complete raw yellow total visible in the upper lane even when both values are identical.
	_hp_actual_damage_preview = Panel.new()
	_hp_actual_damage_preview.set_anchors_preset(Control.PRESET_FULL_RECT)
	_hp_actual_damage_preview.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var actual_preview_style := StyleBoxFlat.new()
	actual_preview_style.bg_color = Color("f28c28")
	actual_preview_style.set_corner_radius_all(2)
	_hp_actual_damage_preview.add_theme_stylebox_override("panel", actual_preview_style)
	_hp_bar_bg.add_child(_hp_actual_damage_preview)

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

	# Name Bar — anchored across the bottom NAME_BAND_RATIO of the square, over the art. Its
	# translucent black backing is what keeps the name legible against bright card art.
	#
	# A plain Panel with the label ANCHORED inside it, exactly like the HP bar above — deliberately
	# NOT a PanelContainer, which is what this used to be and what made the name grow without bound.
	# A Container derives its minimum size from its children, and Godot clamps a Control's size UP to
	# its minimum, so the label's line height pushed the strip taller than its anchored band. That
	# fired `resized`, which recomputed the font from the now-taller strip, which pushed it taller
	# again: a ratchet that added a step on every relayout — i.e. every turn. A Panel is not a
	# Container, so the band's height is purely anchor-driven and the loop cannot form. (This is why
	# the HP readout beside it never had the same problem.)
	_name_strip = Panel.new()
	_anchor_band(_name_strip, 1.0 - NAME_BAND_RATIO, 1.0)
	_name_strip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# Clips a name too long for the band at the fixed font size, rather than letting it spill out
	# over the portrait.
	_name_strip.clip_contents = true
	var strip_style: StyleBoxFlat = StyleBoxFlat.new()
	strip_style.bg_color = Color(0, 0, 0, NAME_STRIP_ALPHA)
	_name_strip.add_theme_stylebox_override("panel", strip_style)
	overlay.add_child(_name_strip)

	_guild_name_label = Label.new()
	_guild_name_label.set_anchors_preset(Control.PRESET_FULL_RECT)
	_guild_name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_guild_name_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_guild_name_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	_guild_name_label.clip_text = true
	_guild_name_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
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

## Rebuilds the profile atlas through the shared resolver, sampling the card's authored focus crop
## at the HOLDER'S OWN ASPECT so the picture fills the holder edge to edge.
##
## It used to sample at a fixed 1.0 (square) on the assumption that the identity square really is
## square. It is not — it is whatever rect the board layout hands it — so a square crop centred in a
## taller-than-wide holder left the panel's dark backing showing as black bars above and below the
## art. Cropping at the holder's aspect removes them at the source: the region and the rect it is
## drawn into share a shape, so STRETCH_SCALE stays distortion-free and the focal point is still
## honoured, just framed to a wider or taller window onto the same art.
func _rebuild_profile_atlas() -> void:
	if _profile_pic == null:
		return
	if _profile_source == null:
		_profile_pic.texture = null
		_profile_pic.visible = false
		return
	_profile_pic.texture = ArtFocus.make_atlas(_profile_source, _profile_focus, _holder_aspect())
	_profile_pic.visible = true
	_layout_profile_pic()

## The holder's width/height, or 1.0 (square) before the first layout pass has given it a size.
func _holder_aspect() -> float:
	if _pic_holder == null or _pic_holder.size.y <= 0.0 or _pic_holder.size.x <= 0.0:
		return 1.0
	return _pic_holder.size.x / _pic_holder.size.y

## Fills the holder with the profile picture. The atlas region is cut to the holder's aspect by
## _rebuild_profile_atlas, so filling the rect neither stretches the art nor leaves a gap.
##
## Re-cuts the region first when the holder's shape has changed (a window resize reshapes the board
## slots): the crop is aspect-dependent, so a stale square region stretched into a new rect is
## exactly the distortion this is here to avoid.
func _layout_profile_pic() -> void:
	if _profile_pic == null or _pic_holder == null:
		return
	var box: Vector2 = _pic_holder.size
	if box.x <= 0.0 or box.y <= 0.0:
		return
	var atlas: AtlasTexture = _profile_pic.texture as AtlasTexture
	if _profile_source != null and (atlas == null or not is_equal_approx(
			atlas.region.size.x / maxf(atlas.region.size.y, 0.001), _holder_aspect())):
		_profile_pic.texture = ArtFocus.make_atlas(_profile_source, _profile_focus, _holder_aspect())
	_profile_pic.position = Vector2.ZERO
	_profile_pic.size = box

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
	var remaining_pct := clampf(float(current_hp - _preview_damage) / float(max_hp), 0.0, pct) if max_hp > 0 else 0.0
	var forecasts_differ := _preview_damage > _actual_preview_damage
	_hp_bar_fill.anchor_right = remaining_pct
	_hp_damage_preview.anchor_left = remaining_pct
	_hp_damage_preview.anchor_right = pct
	_hp_damage_preview.visible = forecasts_differ and _preview_damage > 0 and pct > remaining_pct
	var actual_remaining_pct := clampf(float(current_hp - _actual_preview_damage) / float(max_hp), 0.0, pct) if max_hp > 0 else 0.0
	_hp_damage_preview.anchor_top = 0.0
	_hp_damage_preview.anchor_bottom = 0.5 if forecasts_differ and _actual_preview_damage > 0 else 1.0
	_hp_actual_damage_preview.anchor_left = actual_remaining_pct
	_hp_actual_damage_preview.anchor_right = pct
	_hp_actual_damage_preview.anchor_top = 0.5 if forecasts_differ else 0.0
	_hp_actual_damage_preview.anchor_bottom = 1.0
	_hp_actual_damage_preview.visible = _actual_preview_damage > 0 and pct > actual_remaining_pct

	# Consumers may request one stable fill color when forecast segments need unambiguous contrast.
	# Without an override, retain the standard green/yellow/red threshold treatment.
	var pct100: float = pct * 100.0
	if _hp_fill_color_override is Color:
		_fill_style.bg_color = Color(_hp_fill_color_override, HP_BAR_FILL_ALPHA)
	elif pct100 >= 60.0:
		_fill_style.bg_color = Color(HP_GREEN, HP_BAR_FILL_ALPHA)
	elif pct100 >= 30.0:
		_fill_style.bg_color = Color(HP_YELLOW, HP_BAR_FILL_ALPHA)
	else:
		_fill_style.bg_color = Color(HP_RED, HP_BAR_FILL_ALPHA)

## Shows raw incoming attack in yellow and predicted post-mitigation player damage in orange.
## Parallel lanes keep both complete amounts visible at once.
func set_damage_preview(amount: int, actual_amount: int = -1) -> void:
	var normalized := maxi(0, amount)
	var normalized_actual := 0 if actual_amount < 0 else clampi(actual_amount, 0, normalized)
	if normalized == _preview_damage and normalized_actual == _actual_preview_damage:
		return
	_preview_damage = normalized
	_actual_preview_damage = normalized_actual
	update_hp(_current_hp, _max_hp)

func clear_damage_preview() -> void:
	set_damage_preview(0, 0)

## Pins the normal HP fill to one color while leaving the yellow damage forecast independent.
## Iconic Elements uses this because a yellow low-health fill would conceal its raw-damage segment.
func set_hp_fill_color_override(color: Color) -> void:
	_hp_fill_color_override = color
	update_hp(_current_hp, _max_hp)

func clear_hp_fill_color_override() -> void:
	_hp_fill_color_override = null
	update_hp(_current_hp, _max_hp)

func _on_gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed:
		var mb: InputEventMouseButton = event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT:
			identity_clicked.emit(_is_player)
