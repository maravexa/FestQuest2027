## TDCampaignController — the IconsTD campaign, presented in the Icons & Minions bounty-board
## format: a row of tier-coloured posters, one per level, gated by progress (a level unlocks
## once the previous one is cleared). Each poster shows the level name, its rarity tier, the
## stars earned, and a lock overlay when still locked. Clicking a playable poster launches it.
##
## Emits level_selected(level_id) and back_requested; the host (TDMainController) shows/hides it
## and listens. refresh() rebuilds the board (e.g. after a level is cleared).
class_name TDCampaignController
extends PanelContainer

signal level_selected(level_id: StringName)
signal back_requested

var _poster_row: HBoxContainer = null
var _profile_bar: ProfileBar = null

func _ready() -> void:
	MenuStyle.apply_black_background(self)
	_build_ui()
	_profile_bar = ProfileBar.new()
	_profile_bar.configure_roster(
		Callable(IconsTDSaveManager, "get_deck"),
		Callable(IconsTDSaveManager, "set_deck"),
		IconsTDSaveManager.DECK_SIZE,
		"TOWER ROSTER",
		[Constants.Season.S25])
	_profile_bar.game_context = DevCheats.Game.ICONS_TD
	add_child(_profile_bar)

func _build_ui() -> void:
	var frame: MarginContainer = MarginContainer.new()
	frame.set_anchors_preset(Control.PRESET_FULL_RECT)
	frame.add_theme_constant_override("margin_left", 48)
	frame.add_theme_constant_override("margin_right", 48)
	frame.add_theme_constant_override("margin_top", 150)
	frame.add_theme_constant_override("margin_bottom", 48)
	add_child(frame)

	var column: VBoxContainer = VBoxContainer.new()
	column.add_theme_constant_override("separation", 18)
	frame.add_child(column)

	var title: Label = Label.new()
	MenuStyle.style_heading(title, "CAMPAIGN", 84)
	column.add_child(title)

	var subtitle: Label = Label.new()
	subtitle.text = "Bounty Board · Season 25 · clear a level to unlock the next"
	subtitle.add_theme_font_size_override("font_size", 24)
	subtitle.add_theme_color_override("font_color", Color(0.7, 0.7, 0.8))
	column.add_child(subtitle)

	_poster_row = HBoxContainer.new()
	_poster_row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_poster_row.add_theme_constant_override("separation", 18)
	column.add_child(_poster_row)

	var back_btn: Button = Button.new()
	back_btn.text = "BACK"
	MenuStyle.style_menu_button(back_btn, 28, 240, 64)
	MenuStyle.style_back_button(back_btn)
	back_btn.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	back_btn.pressed.connect(func() -> void: back_requested.emit())
	column.add_child(back_btn)

	_populate()

## Rebuilds the poster row from current progress.
func refresh() -> void:
	_populate()

func _populate() -> void:
	if _poster_row == null:
		return
	for child: Node in _poster_row.get_children():
		child.queue_free()
	var levels: Array[Dictionary] = TDLevelLibrary.get_levels()
	var prev_cleared: bool = true  # first level is always unlocked
	for lvl: Dictionary in levels:
		var unlocked: bool = prev_cleared
		_poster_row.add_child(_make_poster(lvl, unlocked))
		prev_cleared = IconsTDSaveManager.is_cleared(lvl["id"])

func _make_poster(level: Dictionary, unlocked: bool) -> Control:
	var tier: int = int(level.get("tier", Constants.Rarity.COMMON))
	var tier_color: Color = Constants.RARITY_COLORS.get(tier, Color("#CD7F32"))
	var level_id: StringName = level["id"]

	var poster: PanelContainer = PanelContainer.new()
	poster.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	poster.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = Color(0.10, 0.10, 0.13) if unlocked else Color(0.06, 0.06, 0.07)
	style.border_color = tier_color if unlocked else Color(0.3, 0.3, 0.34)
	style.set_border_width_all(4)
	style.set_corner_radius_all(10)
	style.content_margin_left = 16
	style.content_margin_right = 16
	style.content_margin_top = 16
	style.content_margin_bottom = 16
	poster.add_theme_stylebox_override("panel", style)

	var box: VBoxContainer = VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	poster.add_child(box)

	var tier_label: Label = Label.new()
	tier_label.text = _tier_text(tier)
	tier_label.add_theme_font_size_override("font_size", 22)
	tier_label.add_theme_color_override("font_color", tier_color)
	tier_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(tier_label)

	var name_label: Label = Label.new()
	name_label.text = str(level.get("display_name", "Level"))
	name_label.add_theme_font_size_override("font_size", 30)
	name_label.add_theme_color_override("font_color", Color.WHITE if unlocked else Color(0.5, 0.5, 0.55))
	name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	name_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(name_label)

	var info: Label = Label.new()
	info.text = "%d waves" % int((level.get("waves", []) as Array).size())
	info.add_theme_font_size_override("font_size", 20)
	info.add_theme_color_override("font_color", Color(0.7, 0.7, 0.78))
	info.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(info)

	var spacer: Control = Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	box.add_child(spacer)

	var status: Label = Label.new()
	status.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	status.add_theme_font_size_override("font_size", 26)
	if not unlocked:
		status.text = "🔒 LOCKED"
		status.add_theme_color_override("font_color", Color(0.6, 0.4, 0.4))
	else:
		var stars: int = IconsTDSaveManager.get_stars(level_id)
		status.text = _stars_text(stars) if stars > 0 else "NEW"
		status.add_theme_color_override("font_color", Color("#FFD24A") if stars > 0 else Color(0.5, 0.9, 0.6))
	box.add_child(status)

	if unlocked:
		poster.mouse_filter = Control.MOUSE_FILTER_STOP
		poster.gui_input.connect(func(e: InputEvent) -> void:
			if e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_LEFT:
				level_selected.emit(level_id))
	return poster

func _tier_text(tier: int) -> String:
	match tier:
		Constants.Rarity.ODD:
			return "ODD"
		Constants.Rarity.RARE:
			return "RARE"
		Constants.Rarity.EXOTIC:
			return "EXOTIC"
		_:
			return "COMMON"

func _stars_text(stars: int) -> String:
	var s: String = ""
	for i: int in range(3):
		s += "★" if i < stars else "☆"
	return s
