## TD Campaign uses the shared TCG bounty-poster presentation with TD progress and map data.
class_name TDCampaignController
extends PanelContainer

const Opponents = preload("res://icons_td/scripts/data/td_opponent_catalog.gd")
const Roster = preload("res://icons_td/scripts/data/td_roster_policy.gd")
const BountyVisuals = preload("res://shared/ui/bounty_poster_visuals.gd")
const POSTER_MIN_WIDTH: float = 232.0
const POSTER_MIN_HEIGHT: float = 440.0

signal level_selected(level_id: StringName)
signal back_requested

var _poster_row: GridContainer = null
var _scroll: ScrollContainer = null
var _profile_bar: ProfileBar = null
var _refresh_queued: bool = false
var _bounties: Dictionary = {}
var _opponent_bag: Array[StringName] = []

func _ready() -> void:
	_roll_bounties()
	_build_ui()
	UIThemeMgr.theme_changed.connect(_on_theme_changed)
	IconsTDSaveManager.progress_changed.connect(refresh)
	resized.connect(_resize_posters)
	_apply_theme()
	_profile_bar = ProfileBar.new()
	_profile_bar.configure_roster(
		Callable(IconsTDSaveManager, "get_deck"),
		Callable(IconsTDSaveManager, "set_deck"),
		IconsTDSaveManager.DECK_SIZE,
		"TD DECKS",
		[Constants.Season.S25], {Constants.CardClass.ICON: Roster.ICON_LIMIT, Constants.CardClass.SPECIAL: Roster.SPECIAL_LIMIT},
		Roster.is_eligible, IconsTDSaveManager)
	_profile_bar.game_context = DevCheats.Game.ICONS_TD
	_profile_bar.exit_action = func() -> void: back_requested.emit()
	add_child(_profile_bar)

func _build_ui() -> void:
	var frame := MarginContainer.new()
	frame.set_anchors_preset(Control.PRESET_FULL_RECT)
	frame.add_theme_constant_override("margin_left", 24)
	frame.add_theme_constant_override("margin_right", 24)
	frame.add_theme_constant_override("margin_top", 150)
	frame.add_theme_constant_override("margin_bottom", 24)
	add_child(frame)

	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 12)
	frame.add_child(column)
	var heading := HBoxContainer.new()
	heading.add_theme_constant_override("separation", 16)
	column.add_child(heading)
	var title := Label.new()
	title.name = "BountyTitle"
	title.text = "BOUNTY BOARD"
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	title.clip_text = true
	MenuStyle.autoscale_label(title, 48, 24)
	heading.add_child(title)
	var subtitle := Label.new()
	subtitle.name = "SeasonSubtitle"
	subtitle.text = "Season 25"
	subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	subtitle.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	subtitle.add_theme_font_size_override("font_size", BountyVisuals.SUBTITLE_FONT_SIZE)
	subtitle.add_theme_color_override("font_color", BountyVisuals.SUBTITLE_COLOR)
	heading.add_child(subtitle)

	var board := PanelContainer.new()
	board.size_flags_vertical = Control.SIZE_EXPAND_FILL
	board.add_theme_stylebox_override("panel", BountyVisuals.board_style())
	column.add_child(board)
	var padding := MarginContainer.new()
	for edge: String in ["left", "right", "top", "bottom"]:
		padding.add_theme_constant_override("margin_" + edge, 12)
	board.add_child(padding)
	_scroll = ScrollContainer.new()
	_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	# Keep the grid's previous column count from imposing its width on a shrinking window.
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER
	_scroll.follow_focus = true
	padding.add_child(_scroll)
	_poster_row = GridContainer.new()
	_poster_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_poster_row.add_theme_constant_override("h_separation", 16)
	_poster_row.add_theme_constant_override("v_separation", 16)
	_scroll.add_child(_poster_row)
	_scroll.resized.connect(_resize_posters)
	_populate()

## Coalesce profile/progress signals and the host's post-match refresh.
func refresh() -> void:
	if _refresh_queued:
		return
	_refresh_queued = true
	_populate.call_deferred()

func _populate() -> void:
	_refresh_queued = false
	if _poster_row == null:
		return
	var focus: Control = get_viewport().gui_get_focus_owner()
	var focused_level: StringName = focus.name if focus != null and focus.get_parent() == _poster_row else &""
	var focus_target: Button = null
	for child: Node in _poster_row.get_children():
		_poster_row.remove_child(child)
		child.queue_free()
	for level_id: StringName in IconsTDSaveManager.BUILT_IN_IDS:
		var level: TDMapDef = get_bounty(level_id)
		if level == null:
			continue
		var unlocked: bool = IconsTDSaveManager.is_tier_unlocked(level.id)
		var poster: Button = _make_poster(level, unlocked)
		_poster_row.add_child(poster)
		if focus_target == null and not poster.disabled:
			focus_target = poster
		if poster.name == focused_level and not poster.disabled:
			focus_target = poster
	if focused_level != &"" and focus_target != null:
		focus_target.grab_focus.call_deferred()
	_resize_posters.call_deferred()

func _make_poster(level: TDMapDef, unlocked: bool) -> Button:
	var poster := Button.new()
	poster.name = "Level_" + String(level.id)
	poster.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	poster.custom_minimum_size = Vector2(POSTER_MIN_WIDTH, POSTER_MIN_HEIGHT)
	poster.disabled = not unlocked
	poster.focus_mode = Control.FOCUS_ALL if unlocked else Control.FOCUS_NONE
	var color: Color = BountyVisuals.TOURNAMENT_COLOR if level.endless else BountyVisuals.RARITY_COLORS[clampi(level.tier, 0, BountyVisuals.RARITY_COLORS.size() - 1)]
	BountyVisuals.style_button(poster, color, unlocked)
	var req: Dictionary = IconsTDSaveManager.tier_prerequisite(level.id)
	var requirement: String = "Win %d %s matches (%d/%d)" % [int(req.wins), str(req.tier).capitalize(), IconsTDSaveManager.get_campaign_wins(req.level_id), int(req.wins)] if not req.is_empty() else ""
	poster.tooltip_text = ("Survive indefinitely. Best wave is saved." if level.endless else "Play %s — %d waves. Three stars requires no leaks." % [level.display_name, level.waves.size()]) if unlocked else requirement
	if unlocked:
		poster.pressed.connect(_select_level.bind(level.id))

	var overlay := MarginContainer.new()
	overlay.name = "PosterContent"
	for edge: String in ["left", "right", "top", "bottom"]:
		overlay.add_theme_constant_override("margin_" + edge, 14)
	overlay.clip_contents = true
	BountyVisuals.ignore_mouse(overlay)
	poster.add_child(overlay)
	var stack := VBoxContainer.new()
	stack.add_theme_constant_override("separation", 10)
	BountyVisuals.ignore_mouse(stack)
	overlay.add_child(stack)
	var text_color: Color = Color.WHITE if unlocked else Color(0.62, 0.62, 0.68)
	var title_box := PanelContainer.new()
	title_box.add_theme_stylebox_override("panel", BountyVisuals.title_style(text_color))
	BountyVisuals.ignore_mouse(title_box)
	stack.add_child(title_box)
	var tier := _label("ENDLESS" if level.endless else RarityBadge.get_rarity_display_name(level.tier).to_upper(), 36, color)
	tier.custom_minimum_size.y = 48
	tier.add_theme_constant_override("outline_size", 12)
	title_box.add_child(tier)

	var portrait_id: StringName = level.opponent_id
	poster.set_meta("portrait_card_id", portrait_id)
	var portrait: Control = BountyVisuals.portrait(portrait_id, text_color, unlocked, poster)
	stack.add_child(portrait)
	var details := VBoxContainer.new()
	details.add_theme_constant_override("separation", 4)
	BountyVisuals.ignore_mouse(details)
	stack.add_child(details)
	var map_name := _label(level.display_name, 27, text_color)
	map_name.name = "MapName"
	map_name.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	map_name.custom_minimum_size.y = 64
	details.add_child(map_name)
	var opponent: Dictionary = Opponents.describe(level.opponent_id)
	var deck_name := _label(str(opponent.get("name", "")), 20, text_color)
	deck_name.name = "OpponentDeck"
	deck_name.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	deck_name.tooltip_text = str(opponent.get("description", ""))
	portrait.add_child(deck_name)
	poster.tooltip_text += "\n" + str(opponent.get("description", ""))
	if not level.endless:
		var wins := _label("%d wins" % IconsTDSaveManager.get_campaign_wins(level.id), 20, text_color)
		wins.name = "TierWins"
		details.add_child(wins)
	details.add_child(_label("Unlimited waves" if level.endless else "%d waves" % level.waves.size(), 20, text_color))
	var stars: int = IconsTDSaveManager.get_stars(level.id)
	var progress := _label("Best wave %d" % IconsTDSaveManager.get_stat("endless_best_wave") if level.endless else TDFormat.stars_text(stars), 30 if level.endless else 108, MenuStyle.COIN_GOLD if stars > 0 else text_color)
	progress.name = "Stars"
	progress.set_meta("earned_stars", stars)
	details.add_child(progress)
	if not unlocked:
		var status := BountyVisuals.status_band("LOCKED", requirement, Color(0.9, 0.32, 0.3))
		status.name = "LockBand"
		poster.add_child(status)
	BountyVisuals.fit_content(poster, overlay, stack)
	return poster

func _select_level(level_id: StringName) -> void:
	var index: int = IconsTDSaveManager.BUILT_IN_IDS.find(level_id)
	# A profile switch can arrive before the deferred poster refresh.
	if index >= 0 and IconsTDSaveManager.is_tier_unlocked(level_id):
		level_selected.emit(level_id)

func _label(value: String, font_size: int, color: Color) -> Label:
	var label := Label.new()
	label.text = value
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	label.add_theme_color_override("font_outline_color", Color.BLACK)
	label.add_theme_constant_override("outline_size", 4)
	BountyVisuals.ignore_mouse(label)
	return label

func get_bounty(level_id: StringName) -> TDMapDef:
	var level: TDMapDef = TDLevelLibrary.get_level(level_id)
	if level == null: return null
	var opponent: StringName = _bounties.get(level_id, &"")
	return Opponents.apply_to_map(level, opponent) if opponent != &"" else level.duplicate(true)

func reroll_bounties() -> void:
	_roll_bounties()
	refresh()

func _roll_bounties() -> void:
	for level_id: StringName in IconsTDSaveManager.BUILT_IN_IDS:
		if _opponent_bag.is_empty():
			_opponent_bag = Opponents.ids()
			_opponent_bag.shuffle()
		if _opponent_bag.is_empty(): continue
		var previous: StringName = _bounties.get(level_id, &"")
		if _opponent_bag[-1] == previous:
			if _opponent_bag.size() == 1:
				_opponent_bag = Opponents.ids()
				_opponent_bag.erase(previous)
				_opponent_bag.shuffle()
				_opponent_bag.push_front(previous)
			else:
				var swap: StringName = _opponent_bag[0]
				_opponent_bag[0] = _opponent_bag[-1]
				_opponent_bag[-1] = swap
		_bounties[level_id] = _opponent_bag.pop_back()

func _resize_posters() -> void:
	if _poster_row == null or _scroll == null:
		return
	var width: float = maxf(0.0, _scroll.size.x - _scroll.get_v_scroll_bar().size.x)
	_poster_row.columns = clampi(int((width + 16.0) / (POSTER_MIN_WIDTH + 16.0)), 1, IconsTDSaveManager.BUILT_IN_IDS.size())
	var height: float = maxf(POSTER_MIN_HEIGHT, _scroll.size.y) if _poster_row.columns == IconsTDSaveManager.BUILT_IN_IDS.size() else POSTER_MIN_HEIGHT
	for poster: Control in _poster_row.get_children():
		poster.custom_minimum_size.y = height
	_keep_focused_poster_visible.call_deferred()

func _keep_focused_poster_visible() -> void:
	var focus: Control = get_viewport().gui_get_focus_owner()
	if focus != null and focus.get_parent() == _poster_row:
		_scroll.ensure_control_visible(focus)

func _on_theme_changed(context_id: StringName) -> void:
	if context_id == &"td_menu":
		_apply_theme()

func _apply_theme() -> void:
	MenuStyle.apply_themed_background(self, UIThemeMgr.get_theme(&"td_menu"))
