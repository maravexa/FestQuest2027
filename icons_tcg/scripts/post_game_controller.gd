## PostGameController — post-match results overlay.
## Shows victory/defeat, quick stats, and navigation buttons.
class_name PostGameController
extends Control

signal back_requested

var _title_label: Label = null
var _subtitle_label: Label = null
## Tournament progress line ("Tournament Progress: 3 / 5 matches won"). Hidden for every
## non-Tournament match; populated by show_results() from the tournament_info dictionary.
var _tournament_label: Label = null
var _reward_label: Label = null
var _stats_container: VBoxContainer = null
var _player_guild_color: Color = Color.WHITE
var _opponent_guild_color: Color = Color.WHITE

# Panel reference so the overlay can grow when the slot machine is shown.
var _panel: PanelContainer = null

# Button row, repopulated per match by _configure_buttons() — a single "Continue" everywhere
# (back_requested), or "Back to Menu" for a LAN player-client.
var _btn_row: HBoxContainer = null

## LAN PLAYER-client view: there is no local match to replay or reconfigure, so the button row is a
## single "Back to Menu" (wired to back_requested). Set before show_results().
var viewer_mode: bool = false

# Campaign-only post-victory slot machine + its rewards readout.
var _slot_section: VBoxContainer = null
var _slot_machine: SlotMachineController = null
var _rewards_doubloon_label: Label = null
## Fixed-size plain Control that reserves the rewards grid's footprint. See _reserve_rewards_space().
var _rewards_host: Control = null
var _rewards_row: HFlowContainer = null
var _won_cards: Array[CardDefinition] = []

## Won-card tile dimensions for the rewards readout. Mirrors the slot reel's
## art + caption presentation so reward cards stay legible (rather than the
## smushed full hand-card instance they used to render as).
const _REWARD_TILE_SIZE: Vector2 = Vector2(100, 140)
## Gap between reward tiles, on both axes.
const _REWARD_TILE_GAP: int = 10
## Panel minimum size with the slot machine up, and without it. The reserved rewards grid is
## measured against the slot panel's WIDTH so its column count is deterministic and known before
## the first spin — see _reserve_rewards_space().
const _SLOT_PANEL_MIN_SIZE: Vector2 = Vector2(780, 660)
const _COMPACT_PANEL_MIN_SIZE: Vector2 = Vector2(500, 350)
## Content margin baked into the centre panel's stylebox, on every side.
const _PANEL_CONTENT_MARGIN: float = 20.0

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
	panel.custom_minimum_size = _COMPACT_PANEL_MIN_SIZE
	var panel_style: StyleBoxFlat = StyleBoxFlat.new()
	panel_style.bg_color = Color("#1A1A2E")
	panel_style.set_border_width_all(2)
	panel_style.border_color = Color("#444466")
	panel_style.set_corner_radius_all(8)
	panel_style.set_content_margin_all(_PANEL_CONTENT_MARGIN)
	panel.add_theme_stylebox_override("panel", panel_style)
	center.add_child(panel)
	_panel = panel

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
	_subtitle_label.add_theme_font_size_override("font_size", 13)
	_subtitle_label.add_theme_color_override("font_color", Color(0.78, 0.78, 0.84))
	vbox.add_child(_subtitle_label)

	# Tournament progress line — how many of the gauntlet's matches have been won so far.
	# Hidden by default; show_results() reveals and colours it for Tournament matches only.
	_tournament_label = Label.new()
	_tournament_label.add_theme_font_size_override("font_size", 15)
	_tournament_label.add_theme_constant_override("outline_size", 2)
	_tournament_label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
	_tournament_label.visible = false
	vbox.add_child(_tournament_label)

	# Doubloon delta for this match — a reward earned (gold) or a Campaign loss penalty
	# charged (red). Hidden by default; show_results() reveals it when the match settled
	# a non-zero doubloon change.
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

	# Campaign-only slot machine + rewards (hidden unless a Campaign match is won).
	_build_slot_section(vbox)

	# Spacer
	var spacer: Control = Control.new()
	spacer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vbox.add_child(spacer)

	# Button row — populated by _configure_buttons() in show_results() with a single "Continue"
	# button (the host routes it back to the bracket / bounty board / menu as appropriate).
	_btn_row = HBoxContainer.new()
	_btn_row.add_theme_constant_override("separation", 12)
	_btn_row.alignment = BoxContainer.ALIGNMENT_CENTER
	vbox.add_child(_btn_row)

## (Re)builds the post-game button row. Every mode now collapses to a single "Continue" button —
## the Quickplay Play Again / Change Guild pair and the Tournament Next Match button were removed so
## one control drives the exit everywhere. Continue always emits back_requested; the host routes it:
## a Tournament match returns to the bracket overview (showing this match's result and the round it
## just revealed), a Campaign match returns to the bounty board, and a Quickplay match returns to the
## main menu. A LAN player-client keeps its own "Back to Menu" exit.
func _configure_buttons(_is_campaign: bool, _tournament_info: Dictionary = {}) -> void:
	for child: Node in _btn_row.get_children():
		child.queue_free()

	# LAN PLAYER-client: no local match to replay/reconfigure — a single "Back to Menu" exit.
	if viewer_mode:
		var menu_btn: Button = Button.new()
		menu_btn.text = "Back to Menu"
		menu_btn.custom_minimum_size = Vector2(160, 36)
		MenuStyle.style_menu_button(menu_btn, 16, 160, 36)
		MenuStyle.style_exit_button(menu_btn)
		menu_btn.pressed.connect(func() -> void: back_requested.emit())
		_btn_row.add_child(menu_btn)
		return

	var continue_btn: Button = Button.new()
	continue_btn.text = "Continue"
	continue_btn.custom_minimum_size = Vector2(160, 36)
	continue_btn.pressed.connect(func() -> void: back_requested.emit())
	_btn_row.add_child(continue_btn)

## Builds the (initially hidden) slot machine + rewards block. Only revealed by
## show_results() after a Campaign victory.
func _build_slot_section(vbox: VBoxContainer) -> void:
	_slot_section = VBoxContainer.new()
	_slot_section.add_theme_constant_override("separation", 10)
	_slot_section.visible = false
	vbox.add_child(_slot_section)

	_slot_section.add_child(HSeparator.new())

	_slot_machine = SlotMachineController.new()
	_slot_machine.card_won.connect(_on_slot_card_won)
	_slot_machine.collectable_won.connect(_on_slot_collectable_won)
	_slot_machine.jackpot_won.connect(_on_slot_jackpot_won)
	_slot_section.add_child(_slot_machine)

	_slot_section.add_child(HSeparator.new())

	var rewards_header: Label = Label.new()
	rewards_header.text = "Rewards"
	rewards_header.add_theme_font_size_override("font_size", 16)
	rewards_header.add_theme_color_override("font_color", Color.WHITE)
	_slot_section.add_child(rewards_header)

	_rewards_doubloon_label = Label.new()
	_rewards_doubloon_label.add_theme_font_size_override("font_size", 14)
	_rewards_doubloon_label.add_theme_color_override("font_color", Color("#FFD24A"))
	_slot_section.add_child(_rewards_doubloon_label)

	# Won cards render as compact slot-style tiles (art + small name caption), laid out
	# left-to-right from the left edge and wrapping onto a second line.
	#
	# The grid lives inside a plain Control whose height is RESERVED up front for every card the
	# tier can award (_reserve_rewards_space). Two things follow from that, and both are the point:
	# a Control reports no minimum size for its children, so a tile landing mid-animation cannot
	# push the victory panel taller; and wrapping means a long win streak cannot push it wider
	# either. Before this the row was an empty HBox that jumped from 0 to 140 px the instant the
	# first card was won, resizing and re-centring the whole screen under the player's cursor.
	_rewards_host = Control.new()
	_rewards_host.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_slot_section.add_child(_rewards_host)

	# Default alignment is already BEGIN (left), which is what the tiles want.
	_rewards_row = HFlowContainer.new()
	_rewards_row.set_anchors_preset(Control.PRESET_FULL_RECT)
	_rewards_row.add_theme_constant_override("h_separation", _REWARD_TILE_GAP)
	_rewards_row.add_theme_constant_override("v_separation", _REWARD_TILE_GAP)
	_rewards_host.add_child(_rewards_row)

func show_results(
	result: String,
	player_guild: Constants.GuildFaction,
	opponent_guild: Constants.GuildFaction,
	turn_count: int,
	board_state: TCGBoardState,
	p_match_stats: Dictionary,
	doubloons_won: int = 0,
	is_campaign: bool = false,
	campaign_tier: int = Constants.Rarity.COMMON,
	opponent_cards: Array = [],
	tournament_info: Dictionary = {},
	campaign_season: int = -1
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

	# Tournament progress: how many of the gauntlet's matches have been won so far. A win counts
	# the match just played; an elimination counts only the matches won before this loss.
	_refresh_tournament_progress(tournament_info)

	# Doubloon delta for this match, settled the moment the match concluded. A positive value
	# is a reward paid out (Quickplay win, or a Campaign win before the slot machine takes over
	# the readout below); a negative value is a Campaign loss penalty deducted from the player's
	# purse. Zero hides the line entirely.
	if doubloons_won > 0:
		_reward_label.text = "+%d Doubloons" % doubloons_won
		_reward_label.add_theme_color_override("font_color", Color("#FFD24A"))
		_reward_label.visible = true
	elif doubloons_won < 0:
		_reward_label.text = "-%d Doubloons" % absi(doubloons_won)
		_reward_label.add_theme_color_override("font_color", Color("#FF6B6B"))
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

	_setup_slot_machine(result, is_campaign, campaign_tier, opponent_cards, doubloons_won,
		campaign_season, tournament_info)

	# Every mode collapses to a single "Continue" button; the host routes it back to the bracket
	# (Tournament), the bounty board (Campaign), or the main menu (Quickplay).
	_configure_buttons(is_campaign, tournament_info)

	visible = true

## Populates the Tournament progress line from the host's tournament_info, or hides it entirely
## for a non-Tournament match. `match_number` is the 1-based match just played and `total` the
## gauntlet length; a win counts that match toward the tally, a loss counts only the matches won
## before it. The final win reads as "Complete", a loss as "Eliminated".
func _refresh_tournament_progress(tournament_info: Dictionary) -> void:
	if not tournament_info.get("active", false):
		_tournament_label.visible = false
		return
	# A double-elimination host supplies the exact line (and colour) — there's no single linear
	# "X / Y won" tally that captures the winners/losers split, championship, or elimination.
	var status_text: String = String(tournament_info.get("status_text", ""))
	if not status_text.is_empty():
		_tournament_label.text = status_text
		_tournament_label.add_theme_color_override("font_color",
			tournament_info.get("status_color", Color("#FFD24A")))
		_tournament_label.visible = true
		return
	var match_number: int = int(tournament_info.get("match_number", 0))
	var total: int = int(tournament_info.get("total", 0))
	var won: bool = tournament_info.get("won", false)
	var is_final: bool = tournament_info.get("is_final", false)
	var won_count: int = match_number if won else maxi(match_number - 1, 0)
	if won and is_final:
		_tournament_label.text = "TOURNAMENT COMPLETE — %d / %d matches won!" % [won_count, total]
		_tournament_label.add_theme_color_override("font_color", Color("#22CC22"))
	elif won:
		_tournament_label.text = "Tournament Progress: %d / %d matches won" % [won_count, total]
		_tournament_label.add_theme_color_override("font_color", Color("#FFD24A"))
	else:
		_tournament_label.text = "ELIMINATED — %d / %d matches won. No rewards." % [won_count, total]
		_tournament_label.add_theme_color_override("font_color", Color("#FF6B6B"))
	_tournament_label.visible = true

func _add_stat_row(label_text: String, player_val: String, opponent_val: String) -> void:
	var hbox: HBoxContainer = HBoxContainer.new()
	hbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hbox.add_theme_constant_override("separation", 8)
	_stats_container.add_child(hbox)

	var stat_label: Label = Label.new()
	stat_label.text = label_text + ":"
	stat_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	stat_label.add_theme_font_size_override("font_size", 13)
	stat_label.add_theme_color_override("font_color", Color(0.78, 0.78, 0.84))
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

# ---------------------------------------------------------------------------
# Slot machine (Campaign victories only)
# ---------------------------------------------------------------------------

## Reveals and arms the slot machine after a Campaign win; otherwise keeps it
## hidden and shrinks the panel back to its compact size.
func _setup_slot_machine(
	result: String,
	is_campaign: bool,
	campaign_tier: int,
	opponent_cards: Array,
	doubloons_won: int,
	campaign_season: int,
	tournament_info: Dictionary = {}
) -> void:
	_won_cards.clear()
	var show_slots: bool = is_campaign and result == "victory" and not opponent_cards.is_empty()
	_slot_section.visible = show_slots
	if not show_slots:
		_panel.custom_minimum_size = _COMPACT_PANEL_MIN_SIZE
		return

	# When the slot machine is up, the match doubloons are reported in the
	# Rewards section rather than on the top reward line.
	_reward_label.visible = false
	_rewards_doubloon_label.text = "Doubloons won: +%d" % doubloons_won
	# Claim the rewards grid's full footprint BEFORE the first spin, so the screen is already at the
	# size it will still be after the last card lands.
	_reserve_rewards_space(int(SlotMachineController.TIER_SPINS.get(campaign_tier, 1)))
	_refresh_rewards_hand()
	_panel.custom_minimum_size = _SLOT_PANEL_MIN_SIZE
	_slot_machine.configure(
		opponent_cards, campaign_tier, campaign_season,
		StringName(tournament_info.get("bounty_card_id", &"")),
		bool(tournament_info.get("through_losers", false)))

## Pins the rewards grid to the footprint of the most cards this tier can award — one card per
## spin, so the tier's spin count IS the ceiling. Columns are derived from the slot panel's minimum
## width rather than the panel's live width so the reservation is fixed before layout runs; a panel
## that ends up wider just wraps into fewer rows and leaves slack, which costs nothing. At the
## widest tier (Tournament, 10 spins) this is two rows.
func _reserve_rewards_space(max_cards: int) -> void:
	if _rewards_host == null:
		return
	var usable_w: float = _SLOT_PANEL_MIN_SIZE.x - _PANEL_CONTENT_MARGIN * 2.0
	var stride: float = _REWARD_TILE_SIZE.x + float(_REWARD_TILE_GAP)
	var columns: int = maxi(1, int((usable_w + float(_REWARD_TILE_GAP)) / stride))
	var rows: int = maxi(1, ceili(float(max_cards) / float(columns)))
	_rewards_host.custom_minimum_size.y = (
		float(rows) * _REWARD_TILE_SIZE.y + float(rows - 1) * float(_REWARD_TILE_GAP)
	)

## A reel match landed — bank the card and refresh the rewards hand view.
## A spin paid a collectable — the gallery art is already unlocked by the machine, so this only
## reports it. An empty path means every collectable was already owned.
func _on_slot_collectable_won(art_path: String) -> void:
	if art_path == "":
		_rewards_doubloon_label.text += "    Collectable: all found!"
		return
	_rewards_doubloon_label.text += "    Collectable unlocked: %s" % art_path.get_file().get_basename().capitalize()


## A spin paid the jackpot — the doubloons are already credited by the machine.
func _on_slot_jackpot_won(doubloons: int) -> void:
	_rewards_doubloon_label.text += "    JACKPOT +%d doubloons!" % doubloons


func _on_slot_card_won(card_def: CardDefinition) -> void:
	if card_def == null:
		return
	# All card acquisition flows through CardCollectionMgr.add_card().
	CardCollectionMgr.add_card(card_def.id, "tcg_reward")
	_won_cards.append(card_def)
	_refresh_rewards_hand()

## Rebuilds the rewards view from the cards won so far this screen. Each won card
## is shown as a compact slot-style tile (card art + small name caption) rather
## than a full hand-card instance, which rendered too smushed to read.
func _refresh_rewards_hand() -> void:
	for child: Node in _rewards_row.get_children():
		child.queue_free()
	for card_def: CardDefinition in _won_cards:
		_rewards_row.add_child(_build_reward_tile(card_def))

## Builds one won-card tile mirroring the slot machine reel's finalized look:
## card art filling the tile with a small name caption along the bottom.
func _build_reward_tile(card: CardDefinition) -> Control:
	var panel: PanelContainer = PanelContainer.new()
	panel.custom_minimum_size = _REWARD_TILE_SIZE
	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = Color("#0E0E16")
	style.set_border_width_all(2)
	# Border colored by the card's rarity (bronze/silver/gold/purple).
	style.border_color = Constants.RARITY_COLORS.get(card.rarity, Color("#444466"))
	style.set_corner_radius_all(6)
	panel.add_theme_stylebox_override("panel", style)

	# Non-container root so the layered children can use anchors freely.
	var root: Control = Control.new()
	root.clip_contents = true
	root.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	root.size_flags_vertical = Control.SIZE_EXPAND_FILL
	panel.add_child(root)

	var texture: Texture2D = CardDatabase.get_card_texture(card.id)

	var bg: ColorRect = ColorRect.new()
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	# Tint with the card's rarity color so art-less cards still read as distinct.
	bg.color = Constants.RARITY_COLORS.get(card.rarity, Color("#222233")).darkened(0.45)
	root.add_child(bg)

	var tex: TextureRect = TextureRect.new()
	tex.set_anchors_preset(Control.PRESET_FULL_RECT)
	tex.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tex.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	tex.texture = texture
	tex.visible = texture != null
	root.add_child(tex)

	var name_label: Label = Label.new()
	name_label.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	name_label.offset_top = -22.0
	name_label.text = card.card_name
	name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	name_label.add_theme_font_size_override("font_size", 12)
	name_label.add_theme_color_override("font_color", Color.WHITE)
	name_label.add_theme_constant_override("outline_size", 3)
	name_label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	root.add_child(name_label)

	return panel
