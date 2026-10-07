## ProfileAchievementsPanel — the Achievements tab of the Player Profile screen, extracted from
## PlayerProfileController. A self-building Control that renders a scrolling list of achievement rows
## (via the shared AchievementButton): each carries its icon, an all-caps title, a mini-game badge,
## and how to unlock it. Unlocked rows read gold (title + border); locked rows read white-on-grey.
##
## A filter-tab bar across the top scopes the list to one mini-game (Icons & Minions, Icons TD, Empire
## Icon, Icon Arena, Icon Brawl) or to "All", with the completion readout right-anchored on that same
## row and scoped to whichever filter is active. The tabs and per-row badges come from AchievementMgr's game taxonomy (game_for /
## get_game_label / get_game_order), so adding a mini-game's achievements needs no change here. That
## taxonomy is scoped to the games the running build ships, so in the portable Icons TCG standalone
## it reports a single game and this panel drops the TABS and the per-row badges with it — the row
## itself stays, carrying the progress readout alone — see BuildProfile.
##
## Read-only against AchievementMgr (resolved via the same /root/ lookup the host uses), re-checks
## unlocks on open, and rebuilds the list when the active filter changes.
class_name ProfileAchievementsPanel
extends Control

## Gold used for the active filter tab's text (mirrors the profile sub-tab bar's selected colour).
const HIGHLIGHT_GOLD: Color = Color("#FFD24A")

## Synthetic filter id for the "All" tab (not a real GAME_* id) — shows every mini-game's roster.
const FILTER_ALL: StringName = &"all"

## Authored px for the completion readout, sized to sit level with the 18px filter tabs beside it.
const PROGRESS_FONT_PX: int = 22

## Side inset on the filter row. Matches the achievement rows' own margin below it, so the tabs line
## up with the left edge of the rows and the right-anchored readout is not flush against the screen.
const ROW_SIDE_MARGIN: int = 40

## Active filter: FILTER_ALL or one of AchievementMgr's GAME_* ids.
var _filter: StringName = FILTER_ALL
## The VBox the achievement rows are rebuilt into when the filter changes.
var _list_column: VBoxContainer = null
## filter id (FILTER_ALL / GAME_* ) -> its tab Button, so _update_tab_colours can recolour them.
var _tab_buttons: Dictionary = {}
## "Progress: N% (Unlocked / Total)", right-anchored on the filter row.
var _progress_label: Label = null
var _layout: VBoxContainer
var _filter_bar: Control

## Reach AchievementMgr through the scene tree rather than its global autoload identifier (its cyclic
## ProfileMgr-cluster dependency makes the compile-time global resolve non-deterministically). The
## /root/ lookup resolves at runtime — AchievementMgr is always registered when this panel displays.
func _achievements() -> Node:
	return get_node("/root/AchievementMgr")

func _ready() -> void:
	var root: VBoxContainer = VBoxContainer.new()
	_layout = root
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_theme_constant_override("separation", 12)
	add_child(root)

	# The filter row across the top (All + one per mini-game, plus the progress readout), then the
	# scrolling row list beneath. A build that ships a single mini-game (the portable Icons TCG
	# standalone) has nothing to filter BETWEEN, so it gets the row without the tabs.
	_filter_bar = _build_filter_bar()
	root.add_child(_filter_bar)

	# The roster runs past one screenful, so it scrolls vertically. Horizontal scrolling is disabled
	# so the rows stretch to the tab width (matching the Stats tab).
	var scroll: ScrollContainer = ScrollContainer.new()
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	root.add_child(scroll)

	var margin: MarginContainer = MarginContainer.new()
	margin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	margin.add_theme_constant_override("margin_left", 40)
	margin.add_theme_constant_override("margin_right", 40)
	margin.add_theme_constant_override("margin_bottom", 24)
	scroll.add_child(margin)

	_list_column = VBoxContainer.new()
	_list_column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list_column.add_theme_constant_override("separation", 14)
	margin.add_child(_list_column)

	# Re-check unlocks on open so anything newly earned this session (e.g. a fresh mini-game win)
	# reads as unlocked, then render the active filter's rows.
	_achievements().check_all()
	_rebuild_list()
	_update_tab_colours()
	_refresh_progress()
	# An unlock earned while this panel is open (a popup firing behind it) restyles its row from
	# locked to unlocked AND moves the readout, so both are refreshed together.
	_achievements().achievements_changed.connect(_on_achievements_changed)
	_achievements().roster_changed.connect(_on_roster_changed)

func _on_roster_changed() -> void:
	if not is_inside_tree() or is_queued_for_deletion():
		return
	if _filter != FILTER_ALL and not _achievements().get_game_order().has(_filter):
		_filter = FILTER_ALL
	_layout.remove_child(_filter_bar)
	_filter_bar.queue_free()
	_tab_buttons.clear()
	_filter_bar = _build_filter_bar()
	_layout.add_child(_filter_bar)
	_layout.move_child(_filter_bar, 0)
	_rebuild_list()
	_update_tab_colours()
	_refresh_progress()

## Builds the filter row: the mini-game tabs on the left, the completion readout right-anchored on
## the same line.
##
## The tabs sit in their own horizontal ScrollContainer so a narrow window scrolls them rather than
## overflowing the row; the readout is a sibling of that scroller, NOT a child of it, so it stays
## pinned to the right edge instead of scrolling away with the tabs.
##
## A single-mini-game build (the portable Icons TCG standalone) has nothing to filter between, so it
## gets the row with the readout alone.
func _build_filter_bar() -> Control:
	var margin: MarginContainer = MarginContainer.new()
	margin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	margin.add_theme_constant_override("margin_left", ROW_SIDE_MARGIN)
	margin.add_theme_constant_override("margin_right", ROW_SIDE_MARGIN)

	var row: HBoxContainer = HBoxContainer.new()
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_theme_constant_override("separation", 16)
	row.custom_minimum_size = Vector2(0, 54)
	margin.add_child(row)

	if _is_multi_game():
		row.add_child(_build_filter_tabs())
	else:
		# Nothing on the left, so the readout still lands on the right edge.
		var spacer: Control = Control.new()
		spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(spacer)

	_progress_label = Label.new()
	_progress_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_progress_label.size_flags_horizontal = Control.SIZE_SHRINK_END
	_progress_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	UITextStandard.attach(_progress_label, UITextStandard.Role.HEADER,
		{"color": HIGHLIGHT_GOLD, "base_size": PROGRESS_FONT_PX, "outlined": true})
	row.add_child(_progress_label)
	return margin


## The scrolling strip of filter tabs: an "All" tab followed by one tab per mini-game, in
## AchievementMgr's display order.
func _build_filter_tabs() -> Control:
	var scroll: ScrollContainer = ScrollContainer.new()
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED

	var bar: HBoxContainer = HBoxContainer.new()
	bar.add_theme_constant_override("separation", 10)
	scroll.add_child(bar)

	_tab_buttons.clear()
	var filters: Array[StringName] = [FILTER_ALL]
	filters.append_array(_achievements().get_game_order())
	for f: StringName in filters:
		var btn: Button = Button.new()
		btn.text = "All" if f == FILTER_ALL else _achievements().get_game_label(f)
		# Shared menu-button shape (grey fill + grey border), 44px tall with NO minimum width: each
		# tab sizes to its own label, which is what the enclosing horizontal ScrollContainer is for.
		# clip_text must stay OFF here — Button.get_minimum_size() drops the text's width when it is
		# on, so with a 0 min-width and SHRINK_CENTER these collapse to bare stylebox margins and
		# render as blank grey boxes. (The Profile sub-tabs get away with clip_text only because
		# their 150px min-width happens to exceed their labels.)
		MenuStyle.style_menu_button(btn, 18, 0, 44)
		btn.add_theme_constant_override("outline_size", 3)
		btn.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
		var key: StringName = f
		btn.pressed.connect(func() -> void: _set_filter(key))
		_tab_buttons[f] = btn
		bar.add_child(btn)
	return scroll

## Switches the active mini-game filter, rebuilds the list, and rescopes the readout to match. No-op
## when the filter is unchanged.
func _set_filter(f: StringName) -> void:
	if f == _filter:
		return
	_filter = f
	_rebuild_list()
	_update_tab_colours()
	_refresh_progress()

## Clears and rebuilds the row list for the active filter. Each roster entry whose mini-game matches
## the filter (every entry under FILTER_ALL) becomes one AchievementButton row carrying its bespoke
## photo (null keeps the placeholder sword), locked/unlocked styling, and its mini-game badge.
func _rebuild_list() -> void:
	for child: Node in _list_column.get_children():
		child.queue_free()
	# With one mini-game in the build every row would carry the same badge, which is noise rather
	# than information — the badge is dropped along with the filter bar.
	var multi: bool = _is_multi_game()
	var roster: Array = _achievements().get_roster()
	var ordered: Array = roster.filter(func(entry: Dictionary) -> bool: return _achievements().is_unlocked(entry["id"]))
	ordered.append_array(roster.filter(func(entry: Dictionary) -> bool: return not _achievements().is_unlocked(entry["id"])))
	for entry: Dictionary in ordered:
		var game: StringName = _achievements().game_for(entry["id"])
		if _filter != FILTER_ALL and game != _filter:
			continue
		var unlocked: bool = _achievements().is_unlocked(entry["id"])
		var icon: Texture2D = _achievements().get_icon_texture(entry["id"])
		var label: String = _achievements().get_game_label(game) if multi else ""
		_list_column.add_child(AchievementButton.build(entry["title"], entry["description"], unlocked, \
			AchievementButton.ROW_HEIGHT, icon, label))

## Updates the completion readout: "Progress: N% (Unlocked / Total)".
##
## The fraction is scoped to the ACTIVE FILTER, matching the rows shown beneath it — "All" reads the
## whole roster (44 / 44), "Icons TD" reads only Icons TD's (1 / 1). The readout sits on the filter
## row, so a number that ignored the filter would contradict the tab the player just pressed.
##
## Counted over get_roster(), which AchievementMgr has already scoped to the mini-games this build
## ships — so the portable standalone never reports permanently-locked filler against itself, and
## the "All" figure still agrees with AchievementMgr's own get_unlocked_count() / get_total_count().
## Deliberately its own pass rather than a by-product of _rebuild_list(), so it stays callable from
## anywhere (the unlock signal, a filter change) without depending on rebuild order.
func _refresh_progress() -> void:
	if _progress_label == null:
		return
	var total: int = 0
	var unlocked: int = 0
	for entry: Dictionary in _achievements().get_roster():
		if _filter != FILTER_ALL and _achievements().game_for(entry["id"]) != _filter:
			continue
		total += 1
		if _achievements().is_unlocked(entry["id"]):
			unlocked += 1
	var percent: int = int(round(float(unlocked) / float(total) * 100.0)) if total > 0 else 0
	_progress_label.text = "Progress: %d%% (%d / %d)" % [percent, unlocked, total]


## An achievement unlocked while this panel is on screen: its row must flip to the unlocked styling
## and the readout must count it.
func _on_achievements_changed() -> void:
	if not is_inside_tree() or is_queued_for_deletion():
		return
	_rebuild_list()
	_refresh_progress()


## Whether this build ships more than one mini-game, and so has both filter tabs and per-row
## mini-game badges to show. False in the portable Icons TCG standalone.
func _is_multi_game() -> bool:
	return _achievements().get_game_order().size() > 1

## Recolours the filter tabs so the active one reads gold and the rest light grey, matching the
## profile sub-tab bar's selected/idle treatment.
func _update_tab_colours() -> void:
	for f: Variant in _tab_buttons:
		var active: bool = (f == _filter)
		var btn: Button = _tab_buttons[f]
		var colour: Color = HIGHLIGHT_GOLD if active else Color(0.78, 0.78, 0.82)
		btn.add_theme_color_override("font_color", colour)
		btn.add_theme_color_override("font_hover_color", HIGHLIGHT_GOLD if active else Color(0.92, 0.92, 0.96))
		btn.add_theme_color_override("font_pressed_color", colour)
