## MatchHistoryPanel — the Match History section at the very bottom of the Player Profile's Stats
## tab. A full-width bordered panel (visually matching ProfileStatsPanel's titled sections) listing
## MatchHistoryMgr's recorded matches, newest first. Clicking a row expands its summary — the
## per-match stats captured at match end — with a WATCH REPLAY button that asks the host screen to
## open the fullscreen spectator playback (ReplayPlaybackScreen) via replay_requested.
##
## Read-only over MatchHistoryMgr; rebuilds itself on history_changed. Styling deliberately mirrors
## ProfileStatsPanel's literal palette so the tab reads as one screen.
class_name MatchHistoryPanel
extends PanelContainer

## The player pressed WATCH REPLAY on a history entry. The host (PlayerProfileController) opens
## the playback overlay; this panel never builds one itself.
signal replay_requested(entry_id: String)

const HIGHLIGHT_GOLD: Color = Color("#FFD24A")
const MUTED: Color = Color(0.82, 0.82, 0.9)
const HEADER_GREY: Color = Color(0.7, 0.7, 0.78)

## Matches per page. The list is the first thing on the Stats tab now, so it must not push the rest
## of the tab a screen down — it shows a page at a time and steps through the rest.
const PAGE_SIZE: int = 10

var _list: VBoxContainer = null
## The pager row under the list (‹ PREV · "Page 1 / 4 · 37 matches" · NEXT ›), hidden on a single
## page. Rebuilt with the list.
var _pager: HBoxContainer = null
var _page_label: Label = null
var _prev_btn: Button = null
var _next_btn: Button = null
## 0-based page currently shown. Clamped on every rebuild, so recording a match (or switching
## profile) can never strand the view past the end of a shorter list.
var _page: int = 0
## id of the entry whose summary is expanded ("" = none). One at a time — an accordion.
var _expanded_id: String = ""

func _history() -> Node:
	return get_node("/root/MatchHistoryMgr")

func _ready() -> void:
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	# Same frame as ProfileStatsPanel._build_titled_panel, so the section belongs to the tab.
	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = Color(0.08, 0.08, 0.12)
	style.border_color = Color(0.4, 0.4, 0.5, 0.9)
	style.set_border_width_all(2)
	style.set_corner_radius_all(8)
	style.content_margin_left = 20
	style.content_margin_right = 20
	style.content_margin_top = 16
	style.content_margin_bottom = 16
	add_theme_stylebox_override("panel", style)

	var content: VBoxContainer = VBoxContainer.new()
	content.add_theme_constant_override("separation", 14)
	add_child(content)

	var header: Label = Label.new()
	header.text = "Match History"
	header.add_theme_font_size_override("font_size", 36)
	header.add_theme_color_override("font_color", HIGHLIGHT_GOLD)
	content.add_child(header)

	_list = VBoxContainer.new()
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list.add_theme_constant_override("separation", 8)
	content.add_child(_list)

	content.add_child(_build_pager())

	# Auto-refresh when a match is recorded / the profile switches. The connection is cleaned up
	# automatically when this panel is freed.
	_history().history_changed.connect(_rebuild)
	_rebuild()

## The pager under the list. Built once and shown/hidden per rebuild, so paging cannot make the
## panel jump height between pages.
func _build_pager() -> HBoxContainer:
	_pager = HBoxContainer.new()
	_pager.alignment = BoxContainer.ALIGNMENT_CENTER
	_pager.add_theme_constant_override("separation", 16)

	_prev_btn = Button.new()
	_prev_btn.text = "‹ PREV"
	MenuStyle.style_menu_button(_prev_btn, 20, 140, 44)
	_prev_btn.pressed.connect(func() -> void: _go_to_page(_page - 1))
	_pager.add_child(_prev_btn)

	_page_label = Label.new()
	_page_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_page_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_page_label.custom_minimum_size = Vector2(280, 0)
	_page_label.add_theme_font_size_override("font_size", 22)
	_page_label.add_theme_color_override("font_color", MUTED)
	_pager.add_child(_page_label)

	_next_btn = Button.new()
	_next_btn.text = "NEXT ›"
	MenuStyle.style_menu_button(_next_btn, 20, 140, 44)
	_next_btn.pressed.connect(func() -> void: _go_to_page(_page + 1))
	_pager.add_child(_next_btn)
	return _pager


## Steps to another page. Collapses any expanded row first: the expansion belongs to a row that is
## about to be replaced, and leaving it set would silently re-open a different match's detail.
func _go_to_page(page: int) -> void:
	if page == _page:
		return
	_page = page
	_expanded_id = ""
	_rebuild()


func _rebuild() -> void:
	for child: Node in _list.get_children():
		_list.remove_child(child)
		child.queue_free()

	var entries: Array[Dictionary] = _history().list_matches()
	if entries.is_empty():
		var empty: Label = Label.new()
		empty.text = "No matches recorded yet — finish a match and it will appear here."
		empty.add_theme_font_size_override("font_size", 24)
		empty.add_theme_color_override("font_color", MUTED)
		empty.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_list.add_child(empty)
		if _pager != null:
			_pager.visible = false
		return

	# Clamp: a page can fall off the end when the list shrinks (a profile switch) or when a new
	# match shifts the paging. Recomputed rather than remembered, so the view is always in range.
	var page_count: int = int(ceilf(float(entries.size()) / float(PAGE_SIZE)))
	_page = clampi(_page, 0, page_count - 1)
	var first: int = _page * PAGE_SIZE
	var last: int = mini(first + PAGE_SIZE, entries.size())
	for i: int in range(first, last):
		_list.add_child(_build_row(entries[i]))

	if _pager != null:
		# A single page needs no pager at all — the controls would be three dead widgets.
		_pager.visible = page_count > 1
		_page_label.text = "Page %d / %d  ·  %d match%s" % [
			_page + 1, page_count, entries.size(), "" if entries.size() == 1 else "es"]
		_prev_btn.disabled = _page <= 0
		_next_btn.disabled = _page >= page_count - 1

# ---------------------------------------------------------------------------
# Rows
# ---------------------------------------------------------------------------

func _build_row(entry: Dictionary) -> Control:
	var box: VBoxContainer = VBoxContainer.new()
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.add_theme_constant_override("separation", 0)

	var id: String = str(entry.get("id", ""))
	var row: PanelContainer = PanelContainer.new()
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	var row_style: StyleBoxFlat = StyleBoxFlat.new()
	row_style.bg_color = Color(0.12, 0.12, 0.18)
	row_style.set_corner_radius_all(6)
	row_style.content_margin_left = 14
	row_style.content_margin_right = 14
	row_style.content_margin_top = 8
	row_style.content_margin_bottom = 8
	row.add_theme_stylebox_override("panel", row_style)
	row.gui_input.connect(func(event: InputEvent) -> void:
		var mb: InputEventMouseButton = event as InputEventMouseButton
		if mb != null and mb.pressed and mb.button_index == MOUSE_BUTTON_LEFT:
			_toggle_expanded(id)
	)
	# The row is a PanelContainer pretending to be a button, so it defaults to FOCUS_NONE and the
	# handler above only reads the mouse: expanding a match was impossible from a keyboard or pad.
	PanelButtonFocus.attach(row, func() -> void: _toggle_expanded(id))
	# Hover feedback without a second stylebox: a slight lift on the whole row.
	row.mouse_entered.connect(func() -> void: row.modulate = Color(1.15, 1.15, 1.15))
	row.mouse_exited.connect(func() -> void: row.modulate = Color.WHITE)
	box.add_child(row)

	var line: HBoxContainer = HBoxContainer.new()
	line.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	line.add_theme_constant_override("separation", 18)
	row.add_child(line)

	# Result chip — win green / loss red (the tab's established pairing).
	var result: String = str(entry.get("result", ""))
	var won: bool = result == "victory"
	var result_color: Color = Constants.GUILD_FILL_COLORS[Constants.GuildFaction.TRASHFIGHTERS] if won \
		else Constants.GUILD_FILL_COLORS[Constants.GuildFaction.IMPERIAL_LEGION]
	var result_label: Label = Label.new()
	result_label.text = _result_text(result)
	result_label.custom_minimum_size = Vector2(110, 0)
	result_label.add_theme_font_size_override("font_size", 26)
	result_label.add_theme_color_override("font_color", _readable_on_dark(result_color))
	line.add_child(result_label)

	# Opponent, in their guild's colour.
	var opp_guild: int = int(entry.get("opponent_guild", 0))
	var opp: Label = Label.new()
	opp.text = "vs %s" % str(entry.get("opponent_name", "Opponent"))
	opp.add_theme_font_size_override("font_size", 26)
	opp.add_theme_color_override("font_color",
		_readable_on_dark(Constants.GUILD_FILL_COLORS.get(opp_guild, Color.WHITE)))
	opp.clip_text = true
	opp.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	opp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	line.add_child(opp)

	line.add_child(_muted_cell(_mode_text(entry), 22))
	line.add_child(_muted_cell("%d turns" % int(entry.get("turns", 0)), 22))
	line.add_child(_muted_cell("HP %d–%d" % [int(entry.get("player_hp", 0)), int(entry.get("opponent_hp", 0))], 22))
	line.add_child(_muted_cell(_date_text(int(entry.get("started_unix", 0))), 22))

	var caret: Label = Label.new()
	caret.text = "▲" if _expanded_id == id else "▼"
	caret.add_theme_font_size_override("font_size", 20)
	caret.add_theme_color_override("font_color", HEADER_GREY)
	line.add_child(caret)

	if _expanded_id == id:
		box.add_child(_build_detail(entry))
	return box

## The expanded summary pane under a selected row: the match's headline numbers side by side,
## then the WATCH REPLAY action.
func _build_detail(entry: Dictionary) -> Control:
	var pane: PanelContainer = PanelContainer.new()
	pane.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = Color(0.10, 0.10, 0.15)
	style.set_corner_radius_all(6)
	style.content_margin_left = 26
	style.content_margin_right = 26
	style.content_margin_top = 12
	style.content_margin_bottom = 14
	pane.add_theme_stylebox_override("panel", style)

	var col: VBoxContainer = VBoxContainer.new()
	col.add_theme_constant_override("separation", 10)
	pane.add_child(col)

	var stats: Dictionary = {}
	if entry.get("stats") is Dictionary:
		stats = entry.get("stats")

	var grid: GridContainer = GridContainer.new()
	grid.columns = 3
	grid.add_theme_constant_override("h_separation", 40)
	grid.add_theme_constant_override("v_separation", 6)
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.add_child(grid)

	_add_cell(grid, "", HEADER_GREY, 22, HORIZONTAL_ALIGNMENT_LEFT)
	_add_cell(grid, "You", HEADER_GREY, 22, HORIZONTAL_ALIGNMENT_RIGHT)
	_add_cell(grid, "Opponent", HEADER_GREY, 22, HORIZONTAL_ALIGNMENT_RIGHT)
	_add_stat_pair(grid, "Damage dealt", stats, "player_damage_dealt", "opponent_damage_dealt")
	_add_stat_pair(grid, "Creatures spawned", stats, "player_creatures_spawned", "opponent_creatures_spawned")
	_add_stat_pair(grid, "Specials cast", stats, "player_specials_used", "opponent_specials_used")
	_add_cell(grid, "Final HP", MUTED, 24, HORIZONTAL_ALIGNMENT_LEFT)
	_add_cell(grid, str(int(entry.get("player_hp", 0))), Color.WHITE, 24, HORIZONTAL_ALIGNMENT_RIGHT)
	_add_cell(grid, str(int(entry.get("opponent_hp", 0))), Color.WHITE, 24, HORIZONTAL_ALIGNMENT_RIGHT)

	var meta_bits: PackedStringArray = []
	meta_bits.append("Duration %s" % _duration_text(int(entry.get("duration_ms", 0))))
	var player_deck: String = str(entry.get("player_deck", ""))
	var opp_deck: String = str(entry.get("opponent_deck", ""))
	if not player_deck.is_empty() or not opp_deck.is_empty():
		meta_bits.append("Decks: %s vs %s" % [player_deck, opp_deck])
	col.add_child(_muted_cell(" · ".join(meta_bits), 22))

	var actions: HBoxContainer = HBoxContainer.new()
	actions.add_theme_constant_override("separation", 16)
	col.add_child(actions)

	var watch: Button = Button.new()
	watch.text = "▶ WATCH REPLAY"
	MenuStyle.style_menu_button(watch, 20, 280, 52)
	if bool(entry.get("has_replay", false)):
		var id: String = str(entry.get("id", ""))
		watch.pressed.connect(func() -> void: replay_requested.emit(id))
	else:
		watch.disabled = true
		watch.tooltip_text = "Replay data is not available for this match"
	actions.add_child(watch)

	return pane

func _toggle_expanded(id: String) -> void:
	_expanded_id = "" if _expanded_id == id else id
	_rebuild()

# ---------------------------------------------------------------------------
# Formatting helpers
# ---------------------------------------------------------------------------

func _result_text(result: String) -> String:
	match result:
		"victory":
			return "WIN"
		"defeat":
			return "LOSS"
		"forfeit":
			return "FORFEIT"
	return result.to_upper()

func _mode_text(entry: Dictionary) -> String:
	match str(entry.get("mode", "")):
		"campaign":
			var tier: int = int(entry.get("campaign_tier", -1))
			var tier_names: Array = Constants.Rarity.keys()
			var tier_text: String = str(tier_names[tier]).capitalize() if tier >= 0 and tier < tier_names.size() else ""
			return "Campaign" if tier_text.is_empty() else "Campaign · %s" % tier_text
		"tournament":
			var m: int = int(entry.get("tournament_match", 0))
			var t: int = int(entry.get("tournament_total", 0))
			return "Tournament %d/%d" % [m, t] if t > 0 else "Tournament"
		"lan":
			return "LAN"
	return "Quickplay"

func _date_text(unix: int) -> String:
	if unix <= 0:
		return ""
	var d: Dictionary = Time.get_datetime_dict_from_unix_time(unix)
	return "%04d-%02d-%02d %02d:%02d" % [d["year"], d["month"], d["day"], d["hour"], d["minute"]]

func _duration_text(ms: int) -> String:
	var total_s: int = maxi(ms / 1000, 0)
	return "%d:%02d" % [total_s / 60, total_s % 60]

func _muted_cell(text: String, font_size: int) -> Label:
	var label: Label = Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", MUTED)
	return label

func _add_cell(grid: GridContainer, text: String, color: Color, font_size: int, align: HorizontalAlignment) -> void:
	var label: Label = Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	label.horizontal_alignment = align
	if align == HORIZONTAL_ALIGNMENT_RIGHT:
		label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.add_child(label)

func _add_stat_pair(grid: GridContainer, label: String, stats: Dictionary, you_key: String, opp_key: String) -> void:
	_add_cell(grid, label, MUTED, 24, HORIZONTAL_ALIGNMENT_LEFT)
	_add_cell(grid, str(int(stats.get(you_key, 0))), Color.WHITE, 24, HORIZONTAL_ALIGNMENT_RIGHT)
	_add_cell(grid, str(int(stats.get(opp_key, 0))), Color.WHITE, 24, HORIZONTAL_ALIGNMENT_RIGHT)

## Lightens very dark guild colours so text stays legible on the dark rows (mirrors
## ProfileStatsPanel._readable_on_dark).
func _readable_on_dark(c: Color) -> Color:
	if c.get_luminance() < 0.25:
		return c.lightened(0.5)
	return c
