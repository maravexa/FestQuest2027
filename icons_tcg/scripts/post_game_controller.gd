## PostGameController — Icons TCG's end-of-match screen.
##
## Content only: the layout is VictoryScreenFrame's shared five-band screen (title band, three equal
## body columns, action bar), which every mini-game layer now draws. See `shared/ui/
## victory_screen_frame.gd` for why the columns are exact thirds and why nothing here scales by
## viewport height.
##
## This layer's three columns are:
##   POST GAME REVIEW — the match's quick stats as a STAT / YOU / OPPONENT table, values in each
##                      side's guild colour.
##   SPOILS OF WAR    — the Campaign slot machine, sized to the column and rescaled on resize.
##   REWARDS          — the doubloon settlement, then the won-card grid.
##
## A match that pays no spins — a defeat, or any non-Campaign match — keeps all three columns and
## says why they are empty, rather than collapsing the layout: the screen has one shape everywhere.
class_name PostGameController
extends VictoryScreenFrame

signal back_requested

## Theme context for every label here, so a committed tcg_play UITextStyle can retune the screen.
const TEXT_CONTEXT: StringName = &"tcg_play"

const _COLUMN_TITLES: PackedStringArray = ["POST GAME REVIEW", "SPOILS OF WAR", "REWARDS"]

## Won-card tiles are laid out to fill the rewards column exactly this many across; the tile size is
## derived from the column's real width so the grid has no slack on either edge.
const _REWARD_COLUMNS: int = 4
## Gap between reward tiles, on both axes.
const _REWARD_TILE_GAP: int = 12
## Aspect of a reward tile (matches the slot reel: 120 × 168).
const _REWARD_TILE_ASPECT: float = 168.0 / 120.0
## Width held back from the rewards grid for the ScrollContainer's own chrome — its vertical
## scrollbar once the grid overflows, plus the few px it keeps regardless. Deliberately generous:
## the alternative is the last tile in a row losing its right border the moment the bar appears,
## and a little slack at the column edge costs nothing.
const _SCROLLBAR_ALLOWANCE: float = 30.0
## Clamp on the derived tile width, so a very narrow or very wide window still reads sensibly.
const _REWARD_TILE_MIN_W: float = 84.0
const _REWARD_TILE_MAX_W: float = 150.0
## Fraction of the spoils column the no-spoils message may occupy before it wraps.
const _PLACEHOLDER_WIDTH_RATIO: float = 0.85
## Floor on the slot machine's reel scale. Below this the reel art stops reading as cards, so a
## window too small for even this gets a small machine that overflows rather than an unreadable
## one — the honest failure, and one the player can fix by resizing.
const _SLOT_MIN_SCALE: float = 0.55

# Left column — post game review.
var _stats_container: VBoxContainer = null

# Centre column — Spoils of War.
var _slot_machine: SlotMachineController = null
## Shown in place of the machine when the match awards no spins (a defeat, or any non-Campaign
## match) — the column keeps its third of the screen either way.
var _slot_placeholder: Label = null

# Right column — Rewards.
var _rewards_doubloon_label: Label = null
var _rewards_row: HFlowContainer = null
## Shown while no cards have been won, so the column is never blank.
var _rewards_empty_label: Label = null

var _player_guild_color: Color = Color.WHITE
var _opponent_guild_color: Color = Color.WHITE
var _won_cards: Array[CardDefinition] = []
## Reward tile footprint for the current window width. Recomputed by _on_frame_resized().
var _reward_tile_size: Vector2 = Vector2(120, 168)

## LAN PLAYER-client view: there is no local match to replay or reconfigure, so the action bar is a
## single "BACK TO MENU" (wired to back_requested). Set before show_results().
var viewer_mode: bool = false


func _ready() -> void:
	build_frame(_COLUMN_TITLES)
	_build_review_column()
	_build_spoils_column()
	_build_rewards_column()
	# Connects the window hook and runs the first _on_frame_resized().
	super()


func text_context() -> StringName:
	return TEXT_CONTEXT


# ---------------------------------------------------------------------------
# Column construction
# ---------------------------------------------------------------------------

func _build_review_column() -> void:
	var body: VBoxContainer = column_bodies[0]
	make_stat_header(body, ["STAT", "YOU", "OPPONENT"])
	body.add_child(HSeparator.new())

	_stats_container = VBoxContainer.new()
	_stats_container.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_stats_container.add_theme_constant_override("separation", 2)
	body.add_child(_stats_container)


func _build_spoils_column() -> void:
	var body: VBoxContainer = column_bodies[1]

	# The machine sits vertically centred rather than pinned to the top — its height is fixed by the
	# reel art, and a top-pinned machine left the column bottom-heavy.
	var centre: CenterContainer = CenterContainer.new()
	centre.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_child(centre)

	var stack: VBoxContainer = VBoxContainer.new()
	stack.add_theme_constant_override("separation", 10)
	centre.add_child(stack)

	_slot_machine = SlotMachineController.new()
	# The column header above already says SPOILS OF WAR — the machine must not repeat it.
	_slot_machine.show_header = false
	_slot_machine.card_won.connect(_on_slot_card_won)
	_slot_machine.collectable_won.connect(_on_slot_collectable_won)
	_slot_machine.jackpot_won.connect(_on_slot_jackpot_won)
	_slot_machine.visible = false
	stack.add_child(_slot_machine)

	# Width is set from the real column width by _on_frame_resized().
	_slot_placeholder = make_body_line(stack, "", UITextStandard.Role.SUBTITLE,
		Color(0, 0, 0, 0), EMPTY_LINE_PX, true)


func _build_rewards_column() -> void:
	var body: VBoxContainer = column_bodies[2]

	_rewards_doubloon_label = make_body_line(body, "", UITextStandard.Role.SUBTITLE,
		Color("#FFD24A"), BODY_LINE_PX)
	_rewards_empty_label = make_body_line(body, "", UITextStandard.Role.CAPTION,
		Color(0, 0, 0, 0), EMPTY_LINE_PX)

	# Won cards render as compact slot-style tiles (art + small name caption), laid out
	# left-to-right and wrapping. The grid scrolls rather than resizing anything: the screen is
	# full-bleed, so a long Tournament win streak can no longer push the layout around — it fills
	# the column and then scrolls. (This is what retired the old centred panel's up-front footprint
	# reservation; see docs/ICONS_AND_MINIONS.md.)
	var scroll: ScrollContainer = ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	body.add_child(scroll)

	_rewards_row = HFlowContainer.new()
	_rewards_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_rewards_row.add_theme_constant_override("h_separation", _REWARD_TILE_GAP)
	_rewards_row.add_theme_constant_override("v_separation", _REWARD_TILE_GAP)
	scroll.add_child(_rewards_row)


## Sizes the two art-driven grids (slot reels, reward tiles) to the width a third actually is.
func _on_frame_resized() -> void:
	var usable: float = column_content_width()

	if _slot_placeholder != null:
		_slot_placeholder.custom_minimum_size.x = usable * _PLACEHOLDER_WIDTH_RATIO

	if _slot_machine != null:
		# Fit BOTH axes. Width alone was the old rule, and it is why the Spin button could vanish:
		# the column panel clips, so whenever the column was shorter than the machine the bottom of
		# the machine — the button — was simply cropped away with no warning. The binding axis is
		# whichever is tighter.
		var natural_w: float = SlotMachineController.REEL_SIZE.x * 3.0 + 24.0
		var natural_h: float = SlotMachineController.natural_height()
		var fit: float = minf(usable / natural_w, column_content_height() / natural_h)
		_slot_machine.set_reel_scale(
			clampf(fit, _SLOT_MIN_SCALE, SlotMachineController.REEL_SCALE_FULL))

	# Tiles are sized so exactly _REWARD_COLUMNS of them span the column with no slack.
	var grid_w: float = usable - _SCROLLBAR_ALLOWANCE
	var tile_w: float = clampf(
		(grid_w - float(_REWARD_TILE_GAP) * float(_REWARD_COLUMNS - 1)) / float(_REWARD_COLUMNS),
		_REWARD_TILE_MIN_W, _REWARD_TILE_MAX_W)
	var next: Vector2 = Vector2(floorf(tile_w), floorf(tile_w * _REWARD_TILE_ASPECT))
	if next != _reward_tile_size:
		_reward_tile_size = next
		_refresh_rewards_hand()


# ---------------------------------------------------------------------------
# Public entry point
# ---------------------------------------------------------------------------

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

	set_result(result == "victory")

	var p_name: String = Constants.GUILD_DISPLAY_NAMES.get(player_guild, "?")
	var o_name: String = Constants.GUILD_DISPLAY_NAMES.get(opponent_guild, "?")
	set_subtitle("%s vs %s — %d turns" % [p_name, o_name, turn_count])

	# Tournament progress: how many of the gauntlet's matches have been won so far. A win counts
	# the match just played; an elimination counts only the matches won before this loss.
	_refresh_tournament_progress(tournament_info)

	for child: Node in _stats_container.get_children():
		_stats_container.remove_child(child)
		child.queue_free()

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

	_configure_actions()

	visible = true


## (Re)builds the action bar. Every mode collapses to a single oversized green bar — CONTINUE
## everywhere, or BACK TO MENU for a LAN player-client, which has no local match to replay or
## reconfigure. Both emit back_requested; the host routes it: a Tournament match returns to the
## bracket overview, a Campaign match to the bounty board, a Quickplay match to the main menu.
func _configure_actions() -> void:
	clear_actions()
	var btn: Button = add_action("Back to Menu" if viewer_mode else "Continue", true)
	btn.pressed.connect(func() -> void: back_requested.emit())


## Populates the Tournament progress line from the host's tournament_info, or hides it entirely for
## a non-Tournament match. `match_number` is the 1-based match just played and `total` the gauntlet
## length; a win counts that match toward the tally, a loss counts only the matches won before it.
## The final win reads as "Complete", a loss as "Eliminated".
func _refresh_tournament_progress(tournament_info: Dictionary) -> void:
	if not tournament_info.get("active", false):
		set_note("")
		return
	# A double-elimination host supplies the exact line (and colour) — there's no single linear
	# "X / Y won" tally that captures the winners/losers split, championship, or elimination.
	var status_text: String = String(tournament_info.get("status_text", ""))
	if not status_text.is_empty():
		set_note(status_text, tournament_info.get("status_color", Color("#FFD24A")))
		return
	var match_number: int = int(tournament_info.get("match_number", 0))
	var total: int = int(tournament_info.get("total", 0))
	var won: bool = tournament_info.get("won", false)
	var is_final: bool = tournament_info.get("is_final", false)
	var won_count: int = match_number if won else maxi(match_number - 1, 0)
	if won and is_final:
		set_note("TOURNAMENT COMPLETE — %d / %d matches won!" % [won_count, total], WIN_COLOR)
	elif won:
		set_note("Tournament Progress: %d / %d matches won" % [won_count, total], Color("#FFD24A"))
	else:
		set_note("ELIMINATED — %d / %d matches won. No rewards." % [won_count, total], LOSE_COLOR)


func _add_stat_row(label_text: String, player_val: String, opponent_val: String) -> void:
	make_stat_row(_stats_container, [label_text, player_val, opponent_val],
		[_player_guild_color, _opponent_guild_color] as Array[Color])


# ---------------------------------------------------------------------------
# Slot machine (Campaign victories only)
# ---------------------------------------------------------------------------

## Reveals and arms the slot machine after a Campaign win. Otherwise the centre column keeps its
## third of the screen and explains why there is nothing to spin — the layout never collapses.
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
	_refresh_rewards_hand()

	var show_slots: bool = is_campaign and result == "victory" and not opponent_cards.is_empty()
	_slot_machine.visible = show_slots
	_slot_placeholder.visible = not show_slots

	if not show_slots:
		# The doubloon delta for this match, settled the moment the match concluded: a reward paid
		# out (Quickplay win) or a Campaign loss penalty charged.
		if doubloons_won > 0:
			_set_doubloon_line("+%d Doubloons" % doubloons_won, Color("#FFD24A"))
		elif doubloons_won < 0:
			_set_doubloon_line("-%d Doubloons" % absi(doubloons_won), LOSE_COLOR)
		else:
			_set_doubloon_line("No doubloons this match.", Color("#FFD24A"))
		if result != "victory":
			_slot_placeholder.text = "No spoils — the defeated leave the field empty-handed."
		elif not is_campaign:
			_slot_placeholder.text = "Spoils are drawn from a Campaign opponent's deck."
		else:
			_slot_placeholder.text = "This opponent's deck left no spoils to spin for."
		_rewards_empty_label.text = "Cards are won on the Spoils of War reels."
		return

	_set_doubloon_line("Doubloons won: +%d" % doubloons_won, Color("#FFD24A"))
	_rewards_empty_label.text = "Spin the reels to claim your spoils."
	_slot_machine.configure(
		opponent_cards, campaign_tier, campaign_season,
		StringName(tournament_info.get("bounty_card_id", &"")),
		bool(tournament_info.get("through_losers", false)))


func _set_doubloon_line(text: String, color: Color) -> void:
	_rewards_doubloon_label.text = text
	UITextStandard.attach(_rewards_doubloon_label, UITextStandard.Role.SUBTITLE,
		{"context": TEXT_CONTEXT, "color": color, "base_size": BODY_LINE_PX})


## A spin paid a collectable — the gallery art is already unlocked by the machine, so this only
## reports it. An empty path means every collectable was already owned.
func _on_slot_collectable_won(art_path: String) -> void:
	if art_path == "":
		_rewards_doubloon_label.text += "\nCollectable: all found!"
		return
	_rewards_doubloon_label.text += "\nCollectable unlocked: %s" % \
		art_path.get_file().get_basename().capitalize()


## A spin paid the jackpot — the doubloons are already credited by the machine.
func _on_slot_jackpot_won(doubloons: int) -> void:
	_rewards_doubloon_label.text += "\nJACKPOT +%d doubloons!" % doubloons


func _on_slot_card_won(card_def: CardDefinition) -> void:
	if card_def == null:
		return
	# All card acquisition flows through CardCollectionMgr.add_card().
	CardCollectionMgr.add_card(card_def.id, "tcg_reward")
	_won_cards.append(card_def)
	_refresh_rewards_hand()


## Rebuilds the rewards view from the cards won so far this screen. Each won card is shown as a
## compact slot-style tile (card art + small name caption) rather than a full hand-card instance,
## which rendered too smushed to read.
func _refresh_rewards_hand() -> void:
	if _rewards_row == null:
		return
	for child: Node in _rewards_row.get_children():
		_rewards_row.remove_child(child)
		child.queue_free()
	for card_def: CardDefinition in _won_cards:
		_rewards_row.add_child(_build_reward_tile(card_def))
	if _rewards_empty_label != null:
		_rewards_empty_label.visible = _won_cards.is_empty()


## Builds one won-card tile mirroring the slot machine reel's finalized look:
## card art filling the tile with a small name caption along the bottom.
func _build_reward_tile(card: CardDefinition) -> Control:
	var panel: PanelContainer = PanelContainer.new()
	panel.custom_minimum_size = _reward_tile_size
	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = Color("#0E0E16")
	style.set_border_width_all(2)
	# Border colored by the card's rarity (bronze/silver/gold/purple).
	style.border_color = Constants.RARITY_COLORS.get(card.rarity, PANEL_BORDER)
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

	# Caption band tracks the tile, which is itself sized to the column — so it stays proportional
	# instead of shrinking into a hairline as the tiles grow.
	var tile_scale: float = _reward_tile_size.x / 120.0
	var name_label: Label = Label.new()
	name_label.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	name_label.offset_top = -24.0 * tile_scale
	name_label.text = card.card_name
	name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	name_label.clip_text = true
	UITextStandard.attach(name_label, UITextStandard.Role.CAPTION,
		{"context": TEXT_CONTEXT, "color": Color.WHITE, "outlined": true, "scale": tile_scale})
	root.add_child(name_label)

	return panel
