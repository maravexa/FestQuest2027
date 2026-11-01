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

## Display only the five newest matches; older records and replays remain stored.
const PAGE_SIZE: int = 5
var _list: VBoxContainer = null
var _legacy_portraits: Dictionary = {}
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
	header.add_theme_font_size_override("font_size", 24)
	header.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	header.add_theme_color_override("font_color", HIGHLIGHT_GOLD)
	content.add_child(header)

	_list = VBoxContainer.new()
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list.add_theme_constant_override("separation", 8)
	content.add_child(_list)


	# Auto-refresh when a match is recorded / the profile switches. The connection is cleaned up
	# automatically when this panel is freed.
	_history().history_changed.connect(_rebuild)
	_rebuild()

func _rebuild() -> void:
	for child: Node in _list.get_children():
		_list.remove_child(child)
		child.queue_free()

	var entries: Array[Dictionary] = _history().list_matches().slice(0, PAGE_SIZE)
	if entries.is_empty():
		var empty: Label = Label.new()
		empty.text = "No matches recorded yet — finish a match and it will appear here."
		empty.add_theme_font_size_override("font_size", 18)
		empty.add_theme_color_override("font_color", MUTED)
		empty.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_list.add_child(empty)
		return

	for entry: Dictionary in entries:
		_list.add_child(_build_row(entry))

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

	var line := BoxContainer.new()
	var fit := func() -> void: line.vertical = minf(line.size.x,get_viewport_rect().size.x) < 700 if is_inside_tree() else line.vertical
	line.resized.connect(fit);fit.call_deferred()
	line.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	line.add_theme_constant_override("separation", 18)
	row.add_child(line)

	var result: String = str(entry.get("result", ""))
	var result_color: Color = Color("#4CAF50") if result == "victory" else Color("#E24B4B")
	row_style.border_color = result_color
	row_style.set_border_width_all(2)
	line.add_child(_build_deck_identity(entry, true))
	var middle := VBoxContainer.new()
	middle.alignment = BoxContainer.ALIGNMENT_CENTER
	middle.custom_minimum_size.x = 180
	line.add_child(middle)
	var versus := Label.new()
	versus.text = "vs"
	versus.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	versus.add_theme_font_size_override("font_size", 30)
	versus.add_theme_color_override("font_color", Color.WHITE)
	middle.add_child(versus)
	var result_label := _muted_cell(_result_text(result), 18)
	result_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	result_label.add_theme_color_override("font_color", result_color)
	middle.add_child(result_label)
	var mode := _muted_cell(_mode_text(entry), 18)
	mode.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var tier: int = int(entry.get("campaign_tier", -1))
	if tier >= 0:
		mode.add_theme_color_override("font_color", Constants.RARITY_COLORS.get(tier, Color.WHITE))
	middle.add_child(mode)
	var date := _muted_cell(_date_text(int(entry.get("started_unix", 0))), 14)
	date.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	middle.add_child(date)
	line.add_child(_build_deck_identity(entry, false))

	if _expanded_id == id:
		box.add_child(_build_detail(entry))
	return box


## New records snapshot the deck portrait at match time; older records resolve their named deck.
func _history_card_id(entry: Dictionary, side: String) -> StringName:
	var card_id := StringName(str(entry.get(side + "_deck_pic", "")))
	if card_id != &"": return card_id
	var cache_key: String = str(entry.get(side + "_deck", ""))
	if _legacy_portraits.has(cache_key): return _legacy_portraits[cache_key]
	var deck: DeckDefinition = DeckMgr.get_deck(StringName(cache_key))
	if deck == null: deck = DeckMgr.get_xl_deck(StringName(cache_key))
	if deck == null:
		for path: String in ResourceLibrary.list_resource_paths("res://shared/data/decks/", true):
			var candidate := load(path) as DeckDefinition
			if candidate != null and candidate.deck_name == cache_key:
				deck = candidate
				break
	if deck != null: card_id = DeckMgr.resolve_profile_card_id(deck, deck.card_ids.size() > 40)
	_legacy_portraits[cache_key] = card_id
	return card_id

func _history_portrait(entry: Dictionary, side: String) -> Texture2D:
	var card_id := _history_card_id(entry, side)
	return CardDatabase.get_card_texture(card_id) if card_id != &"" else null

## Old AI records used the deck name for both captions. Resolve the snapshotted Icon for those
## rows without rewriting history, and preserve human names even when they match a deck name.
func _identity_name(entry: Dictionary, player: bool) -> String:
	var side: String = "player" if player else "opponent"
	var name: String = str(entry.get(side + "_name", "You" if player else "Opponent"))
	if not player and str(entry.get("mode", "")) != "lan" and (name.is_empty() or name == str(entry.get("opponent_deck", ""))):
		var icon: CardDefinition = CardDatabase.get_card(_history_card_id(entry, side))
		return icon.card_name if icon != null else "Opponent"
	return name

func _build_deck_identity(entry: Dictionary, player: bool) -> Control:
	var side: String = "player" if player else "opponent"
	var group := HBoxContainer.new()
	group.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	group.size_flags_stretch_ratio = 1
	group.add_theme_constant_override("separation", 14)
	group.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var portrait := PanelContainer.new()
	portrait.custom_minimum_size = Vector2(96, 96)
	portrait.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	portrait.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var guild: int = int(entry.get(side + "_guild", 0))
	var background := StyleBoxFlat.new()
	background.bg_color = Constants.GUILD_COLORS.get(guild, Color.DIM_GRAY)
	portrait.add_theme_stylebox_override("panel", background)
	var picture := TextureRect.new()
	picture.texture = _history_portrait(entry, side)
	picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	picture.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	picture.clip_contents = true
	picture.mouse_filter = Control.MOUSE_FILTER_IGNORE
	portrait.add_child(picture)
	var captions := VBoxContainer.new()
	captions.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	captions.alignment = BoxContainer.ALIGNMENT_CENTER
	captions.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for value: String in [_identity_name(entry, player), str(entry.get(side + "_deck", ""))]:
		var label := _muted_cell(value, 22)
		label.clip_text = true
		label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT if player else HORIZONTAL_ALIGNMENT_RIGHT
		label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		captions.add_child(label)
	group.add_child(portrait if player else captions)
	group.add_child(captions if player else portrait)
	return group

## The expanded summary pane under a selected row: the match's headline numbers side by side,
## then the WATCH REPLAY action.
func _build_detail(entry: Dictionary) -> Control:
	var pane: PanelContainer = PanelContainer.new()
	pane.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = Color(0.10, 0.10, 0.15)
	style.set_corner_radius_all(6)
	style.content_margin_left = 16
	style.content_margin_right = 16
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

	var actions := HFlowContainer.new()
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
			return "Tournament · Match %d" % m if m > 0 else "Tournament"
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
