## Shared faction-filter appearance for card and deck catalogues.
extends Button

const FactionTheme = preload("res://icons_tcg/scripts/faction_theme.gd")
var _faction := 0

static func create(guild: int) -> Button:
	var fill: Color = Constants.GUILD_FILL_COLORS.get(guild, Color.GRAY)
	var alt: Color = Constants.GUILD_ALT_COLORS.get(guild, Color.WHITE)
	var button := new()
	button._faction = guild
	button.icon = FactionTheme.texture(guild)
	button.expand_icon = true
	button.add_theme_constant_override("icon_max_width", 24)
	button.text = str(Constants.GUILD_DISPLAY_NAMES.get(guild, "Unknown")).to_upper()
	button.tooltip_text = button.text
	button.add_theme_font_size_override("font_size", UITouch.font_px(12))
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.clip_text = true
	button.custom_minimum_size.y = UITouch.button_height(30)
	button.set_meta("fill_color", fill)
	button.set_meta("alt_color", alt)
	var style := StyleBoxFlat.new()
	style.bg_color = fill
	style.border_color = alt
	style.set_border_width_all(1)
	style.set_corner_radius_all(4)
	style.content_margin_left = 4
	style.content_margin_right = 4
	style.content_margin_top = 4
	style.content_margin_bottom = 4
	button.add_theme_stylebox_override("normal", style)
	var hover: StyleBoxFlat = style.duplicate()
	hover.bg_color = fill.lerp(Color.WHITE, 0.15)
	button.add_theme_stylebox_override("hover", hover)
	# Faction accent colors are not guaranteed to contrast with their own fills.
	# Keep faction identity in the fill/border, and choose readable text independently.
	var luminance: float = fill.srgb_to_linear().get_luminance()
	var ink: Color = Color.WHITE if 1.05 / (luminance + 0.05) >= (luminance + 0.05) / 0.05 else Color.BLACK
	for state: String in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
		button.add_theme_color_override(state, ink)
	return button


func _enter_tree() -> void:
	FactionTheme.events.changed.connect(_refresh_orb)
	ProfileMgr.profile_switched.connect(_refresh_orb)
	ProfileMgr.profile_created.connect(_refresh_orb)
	ProfileMgr.profile_deleted.connect(_refresh_orb)
	_refresh_orb()

func _exit_tree() -> void:
	if FactionTheme.events.changed.is_connected(_refresh_orb):
		FactionTheme.events.changed.disconnect(_refresh_orb)
	if ProfileMgr.profile_switched.is_connected(_refresh_orb):
		ProfileMgr.profile_switched.disconnect(_refresh_orb)
	if ProfileMgr.profile_created.is_connected(_refresh_orb):
		ProfileMgr.profile_created.disconnect(_refresh_orb)
	if ProfileMgr.profile_deleted.is_connected(_refresh_orb):
		ProfileMgr.profile_deleted.disconnect(_refresh_orb)

func _refresh_orb(_profile_id := "", _username := "") -> void:
	icon = FactionTheme.texture(_faction)
