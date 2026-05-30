## PostGameController — post-match results overlay.
## Shows victory/defeat, quick stats, and navigation buttons.
class_name PostGameController
extends Control

signal play_again_requested
signal change_guild_requested
signal back_requested

var _title_label: Label = null
var _subtitle_label: Label = null
var _reward_label: Label = null
var _stats_container: VBoxContainer = null
var _player_guild_color: Color = Color.WHITE
var _opponent_guild_color: Color = Color.WHITE

func _ready() -> void:
	_build_ui()

func _build_ui() -> void:
	anchor_right = 1.0
	anchor_bottom = 1.0
	mouse_filter = Control.MOUSE_FILTER_STOP

	# Semi-transparent background overlay
	var overlay: PanelContainer = PanelContainer.new()
	overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	var overlay_style: StyleBoxFlat = StyleBoxFlat.new()
	overlay_style.bg_color = Color(0, 0, 0, 0.7)
	overlay.add_theme_stylebox_override("panel", overlay_style)
	add_child(overlay)

	# Center panel
	var center: CenterContainer = CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(center)

	var panel: PanelContainer = PanelContainer.new()
	panel.custom_minimum_size = Vector2(500, 350)
	var panel_style: StyleBoxFlat = StyleBoxFlat.new()
	panel_style.bg_color = Color("#1A1A2E")
	panel_style.set_border_width_all(2)
	panel_style.border_color = Color("#444466")
	panel_style.set_corner_radius_all(8)
	panel_style.set_content_margin_all(20)
	panel.add_theme_stylebox_override("panel", panel_style)
	center.add_child(panel)

	var vbox: VBoxContainer = VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 12)
	panel.add_child(vbox)

	# Title row
	var title_row: HBoxContainer = HBoxContainer.new()
	title_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vbox.add_child(title_row)

	_title_label = Label.new()
	_title_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_title_label.add_theme_font_size_override("font_size", 24)
	title_row.add_child(_title_label)

	# Subtitle (guilds + turns)
	_subtitle_label = Label.new()
	_subtitle_label.add_theme_font_size_override("font_size", 12)
	_subtitle_label.add_theme_color_override("font_color", Color(0.7, 0.7, 0.7))
	vbox.add_child(_subtitle_label)

	# Doubloon reward earned this match (Quickplay wins only). Hidden by default;
	# show_results() reveals it when a positive reward was just paid out.
	_reward_label = Label.new()
	_reward_label.add_theme_font_size_override("font_size", 16)
	_reward_label.add_theme_color_override("font_color", Color("#FFD24A"))
	_reward_label.add_theme_constant_override("outline_size", 2)
	_reward_label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
	_reward_label.visible = false
	vbox.add_child(_reward_label)

	# Separator
	var sep: HSeparator = HSeparator.new()
	vbox.add_child(sep)

	# Stats header
	var stats_title: Label = Label.new()
	stats_title.text = "Quick Stats:"
	stats_title.add_theme_font_size_override("font_size", 14)
	stats_title.add_theme_color_override("font_color", Color.WHITE)
	vbox.add_child(stats_title)

	# Stats container
	_stats_container = VBoxContainer.new()
	_stats_container.add_theme_constant_override("separation", 4)
	vbox.add_child(_stats_container)

	# Spacer
	var spacer: Control = Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vbox.add_child(spacer)

	# Buttons
	var btn_row: HBoxContainer = HBoxContainer.new()
	btn_row.add_theme_constant_override("separation", 12)
	btn_row.alignment = BoxContainer.ALIGNMENT_CENTER
	vbox.add_child(btn_row)

	var play_again_btn: Button = Button.new()
	play_again_btn.text = "Play Again"
	play_again_btn.custom_minimum_size = Vector2(120, 36)
	play_again_btn.pressed.connect(func() -> void: play_again_requested.emit())
	btn_row.add_child(play_again_btn)

	var change_guild_btn: Button = Button.new()
	change_guild_btn.text = "Change Guild"
	change_guild_btn.custom_minimum_size = Vector2(120, 36)
	change_guild_btn.pressed.connect(func() -> void: change_guild_requested.emit())
	btn_row.add_child(change_guild_btn)

	var back_btn: Button = Button.new()
	back_btn.text = "Back"
	back_btn.custom_minimum_size = Vector2(100, 36)
	back_btn.pressed.connect(func() -> void: back_requested.emit())
	btn_row.add_child(back_btn)

func show_results(
	result: String,
	player_guild: Constants.GuildFaction,
	opponent_guild: Constants.GuildFaction,
	turn_count: int,
	board_state: TCGBoardState,
	p_match_stats: Dictionary,
	doubloons_won: int = 0
) -> void:
	_player_guild_color = Constants.GUILD_ALT_COLORS.get(player_guild, Color.WHITE)
	_opponent_guild_color = Constants.GUILD_ALT_COLORS.get(opponent_guild, Color.WHITE)

	# Title
	if result == "victory":
		_title_label.text = "VICTORY"
		_title_label.add_theme_color_override("font_color", Color("#22CC22"))
	else:
		_title_label.text = "DEFEAT"
		_title_label.add_theme_color_override("font_color", Color("#CC2222"))

	# Subtitle
	var p_name: String = Constants.GUILD_DISPLAY_NAMES.get(player_guild, "?")
	var o_name: String = Constants.GUILD_DISPLAY_NAMES.get(opponent_guild, "?")
	_subtitle_label.text = "%s vs %s — %d turns" % [p_name, o_name, turn_count]

	# Doubloon reward (Quickplay wins pay out the moment the match concludes).
	if doubloons_won > 0:
		_reward_label.text = "+%d Doubloons" % doubloons_won
		_reward_label.visible = true
	else:
		_reward_label.visible = false

	# Clear old stats
	for child: Node in _stats_container.get_children():
		child.queue_free()

	# Build stat rows
	_add_stat_row("Total Damage Dealt",
		str(p_match_stats.get("player_damage_dealt", 0)),
		str(p_match_stats.get("opponent_damage_dealt", 0)))
	_add_stat_row("Creatures Spawned",
		str(p_match_stats.get("player_creatures_spawned", 0)),
		str(p_match_stats.get("opponent_creatures_spawned", 0)))
	_add_stat_row("Specials Used",
		str(p_match_stats.get("player_specials_used", 0)),
		str(p_match_stats.get("opponent_specials_used", 0)))
	_add_stat_row("Cards Remaining",
		str(board_state.player_deck.size()),
		str(board_state.opponent_deck.size()))
	_add_stat_row("Final HP",
		str(maxi(board_state.player_hp, 0)),
		str(maxi(board_state.opponent_hp, 0)))

	visible = true

func _add_stat_row(label_text: String, player_val: String, opponent_val: String) -> void:
	var hbox: HBoxContainer = HBoxContainer.new()
	hbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hbox.add_theme_constant_override("separation", 8)
	_stats_container.add_child(hbox)

	var stat_label: Label = Label.new()
	stat_label.text = label_text + ":"
	stat_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	stat_label.add_theme_font_size_override("font_size", 12)
	stat_label.add_theme_color_override("font_color", Color(0.7, 0.7, 0.7))
	hbox.add_child(stat_label)

	var p_label: Label = Label.new()
	p_label.text = "Player: %s" % player_val
	p_label.custom_minimum_size = Vector2(120, 0)
	p_label.add_theme_font_size_override("font_size", 12)
	p_label.add_theme_color_override("font_color", _player_guild_color)
	hbox.add_child(p_label)

	var o_label: Label = Label.new()
	o_label.text = "Opponent: %s" % opponent_val
	o_label.custom_minimum_size = Vector2(120, 0)
	o_label.add_theme_font_size_override("font_size", 12)
	o_label.add_theme_color_override("font_color", _opponent_guild_color)
	hbox.add_child(o_label)
