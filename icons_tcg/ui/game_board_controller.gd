## GameBoardController — connects the visual board to TCGBoardState data.
## Handles display and click routing only. No game logic.
class_name GameBoardController
extends VBoxContainer

## Reaches ProfileMgr through the scene tree rather than its global autoload identifier.
## ProfileMgr anchors an autoload cluster whose cyclic dependency makes its compile-time
## global identifier resolve non-deterministically as "Identifier not found" (see
## profile_manager.gd::_sibling for the full rationale). The /root/ lookup resolves at
## runtime — ProfileMgr is always registered by the time the board is on screen.
func _profile() -> Node:
	return get_node("/root/ProfileMgr")

# ---------------------------------------------------------------------------
# Signals (bubbled up from sub-components)
# ---------------------------------------------------------------------------

signal board_slot_clicked(slot_index: int, is_front_row: bool, is_player: bool)
signal board_slot_right_clicked(slot_index: int, is_front_row: bool, is_player: bool)
signal board_slot_hovered(slot_index: int, is_front_row: bool, is_player: bool)
signal board_slot_hover_exited()
## The board itself was clicked, away from every slot / identity / support square. `side_is_player`
## says which HALF the click landed on (the centre divider is the boundary), so a whole-side special
## can treat bare board on a side as aiming at that side instead of as a click into nothing.
signal board_background_clicked(side_is_player: bool)
signal identity_clicked(is_player: bool)
signal identity_hovered(is_player: bool)
signal identity_hover_exited()
signal deck_clicked(is_player: bool)
signal graveyard_clicked(is_player: bool)

# ---------------------------------------------------------------------------
# Design constants
# ---------------------------------------------------------------------------

const BOARD_BG := Color("#1A1A2E")

# ---------------------------------------------------------------------------
# State
# ---------------------------------------------------------------------------

var board_state: TCGBoardState = null
var _environment_overlay: Node2D

# Slot arrays — indexed by slot position
var _player_front_slots: Array[CardSlot] = []
var _player_back_slots: Array[CardSlot] = []
var _opp_front_slots: Array[CardSlot] = []
var _opp_back_slots: Array[CardSlot] = []

# Special squares
var _player_identity: IdentitySquare = null
var _opp_identity: IdentitySquare = null
var _player_deck: DeckSquare = null
var _opp_deck: DeckSquare = null
var _player_graveyard: GraveyardSquare = null
var _opp_graveyard: GraveyardSquare = null
var _center_divider: ColorRect = null

## Squares currently painted as valid targets — see _mark_highlighted().
var _highlighted: Array[Control] = []

# Last-played-card flash: a transient square crop of the art of the card a side just played,
# hosted in the empty position beside that side's deck square. The opponent slot drives the
# single-player AI flash; the player slot lets multiplayer spectators see BOTH sides' plays.
var _opp_card_flash_slot: Control = null
var _player_card_flash_slot: Control = null
## Per-side transient flash card + its fade tween, keyed by is_player (bool).
var _flash_cards: Dictionary = {}
var _flash_tweens: Dictionary = {}

# Turn-clock timer squares — hosted in the empty position beside each side's graveyard (the
# opposite end of the back row from that side's last-played-card flash). Only the side whose turn
# it currently is shows its timer; the waiting side's stays hidden, so every view (host, guest,
# spectator) can read at a glance which player is acting. The square is framed with a thick border
# in that side's faction primary color, mirroring the flash preview, and its icon + seconds scale
# with the square to fill it.
var _player_timer_slot: Control = null
var _opp_timer_slot: Control = null
var _player_timer_frame: AspectRatioContainer = null
var _opp_timer_frame: AspectRatioContainer = null
var _player_timer_panel: PanelContainer = null
var _opp_timer_panel: PanelContainer = null
var _player_timer_border: StyleBoxFlat = null
var _opp_timer_border: StyleBoxFlat = null
var _player_timer_icon: Label = null
var _opp_timer_icon: Label = null
var _player_timer_value: Label = null
var _opp_timer_value: Label = null

# Stored guild factions for identity square transparency
var _player_guild: Constants.GuildFaction = Constants.GuildFaction.IMPERIAL_LEGION
var _opp_guild: Constants.GuildFaction = Constants.GuildFaction.IMPERIAL_LEGION

# Custom player-side board colors, read from ProfileMgr once at setup(). When _use_custom_player_colors
# is true the player's half of the board (slots, support squares, deck/identity borders + identity
# fill) is painted with these instead of the player deck's guild palette; the opponent side always
# keeps its guild palette. See profile_manager.gd::set_board_colors and the Profile → Colors tab.
var _use_custom_player_colors: bool = false
var _custom_player_primary: Color = Color.WHITE
var _custom_player_alt: Color = Color.WHITE

# ---------------------------------------------------------------------------
# Build
# ---------------------------------------------------------------------------

func _ready() -> void:
	_build_board()
	_environment_overlay = preload("res://icons_tcg/ui/environment_overlay.gd").new()
	_environment_overlay.set("board_controller", self)
	add_child(_environment_overlay)
	# Re-square the slots whenever the board is (re)laid out. The viewer-mode boards (LAN guest /
	# spectator) are sized later than the host's, so the single deferred pass in _build_board can run
	# while the board still has zero width — leaving the slots as flat lines. Reacting to `resized`
	# guarantees the square heights are (re)applied once the board gets a real size.
	resized.connect(_on_board_resized)

func _build_board() -> void:
	# Main container styling
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_theme_constant_override("separation", 2)

	# Row 1: Opponent back row — expands to fill its quarter of the board height
	var opp_back: HBoxContainer = _build_back_row(false)
	opp_back.size_flags_vertical = Control.SIZE_EXPAND_FILL
	opp_back.size_flags_stretch_ratio = 1.0
	add_child(opp_back)

	# Row 2: Opponent front row — expands to fill its quarter of the board height
	var opp_front: HBoxContainer = _build_front_row(false)
	opp_front.size_flags_vertical = Control.SIZE_EXPAND_FILL
	opp_front.size_flags_stretch_ratio = 1.0
	add_child(opp_front)

	# Center divider — very subtle separator, barely visible against the background
	_center_divider = ColorRect.new()
	_center_divider.color = Color(0.267, 0.267, 0.4, 0.15)
	_center_divider.custom_minimum_size = Vector2(0, 4)
	_center_divider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_center_divider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_center_divider.size_flags_stretch_ratio = 0.0
	_center_divider.mouse_filter = Control.MOUSE_FILTER_PASS
	add_child(_center_divider)

	# Row 3: Player front row — expands to fill its quarter of the board height
	var player_front: HBoxContainer = _build_front_row(true)
	player_front.size_flags_vertical = Control.SIZE_EXPAND_FILL
	player_front.size_flags_stretch_ratio = 1.0
	add_child(player_front)

	# Row 4: Player back row — expands to fill its quarter of the board height
	var player_back: HBoxContainer = _build_back_row(true)
	player_back.size_flags_vertical = Control.SIZE_EXPAND_FILL
	player_back.size_flags_stretch_ratio = 1.0
	add_child(player_back)

	_enforce_slot_squares()

func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		board_background_clicked.emit(_side_at((event as InputEventMouseButton).position.y))

## Which half of the board a LOCAL y coordinate falls on: the two rows above the centre divider are
## the opponent's, the two below are the player's. Falls back to the midpoint if the divider has not
## been laid out yet, which is the same line it sits on.
func _side_at(local_y: float) -> bool:
	var boundary: float = size.y * 0.5
	if _center_divider != null:
		boundary = _center_divider.position.y + _center_divider.size.y * 0.5
	return local_y >= boundary

func _make_placeholder() -> Control:
	var ph: Control = Control.new()
	ph.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ph.size_flags_vertical = Control.SIZE_EXPAND_FILL
	ph.size_flags_stretch_ratio = 1.0
	ph.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return ph

func _wrap_slot_in_arc(slot: CardSlot) -> AspectRatioContainer:
	var arc: AspectRatioContainer = AspectRatioContainer.new()
	arc.ratio = 1.0
	arc.stretch_mode = AspectRatioContainer.STRETCH_WIDTH_CONTROLS_HEIGHT
	arc.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	arc.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	arc.size_flags_stretch_ratio = 1.0
	# Height floor (DO NOT REMOVE): STRETCH_WIDTH_CONTROLS_HEIGHT does not contribute a
	# width-driven minimum height, so without this the wrapper collapses to ~0 px on exported
	# builds (the Linux x86_64 regression). _apply_slot_square_heights() raises it to the real
	# square side once the board is laid out. See docs/games/icons-tcg/presentation-and-input.md → "Board sizing invariant".
	arc.custom_minimum_size.y = CardSlot.MIN_SLOT_PX
	arc.add_child(slot)
	return arc

func _build_front_row(p_is_player: bool) -> HBoxContainer:
	var row: HBoxContainer = HBoxContainer.new()
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.mouse_filter = Control.MOUSE_FILTER_PASS
	row.add_theme_constant_override("separation", 4)

	var slots: Array[CardSlot] = []
	for i: int in range(Constants.FRONT_ROW_SIZE):
		var slot: CardSlot = CardSlot.new()
		slot.slot_index = i
		slot.is_front_row = true
		slot.is_player = p_is_player
		slot.slot_clicked.connect(_on_slot_clicked)
		slot.slot_right_clicked.connect(_on_slot_right_clicked)
		slot.slot_hovered.connect(_on_slot_hovered)
		slot.slot_hover_exited.connect(_on_slot_hover_exited)
		row.add_child(_wrap_slot_in_arc(slot))
		slots.append(slot)

	if p_is_player:
		_player_front_slots = slots
	else:
		_opp_front_slots = slots

	return row

func _build_back_row(p_is_player: bool) -> HBoxContainer:
	var row: HBoxContainer = HBoxContainer.new()
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.mouse_filter = Control.MOUSE_FILTER_PASS
	row.add_theme_constant_override("separation", 4)

	# Back row layout (9 positions, all 1x). The two end "empty" squares are not dead space: the one
	# beside each graveyard hosts that side's turn-clock timer, and the one at the far (deck) end
	# hosts that side's last-played-card flash — so timer and flash sit on opposite ends of the row.
	# Player:   [Timer] [GY] [Icon] [Icon] [Player] [Icon] [Icon] [Deck] [Flash]
	# Opponent: [Flash] [Deck] [Icon] [Icon] [Opponent] [Icon] [Icon] [GY] [Timer]

	var gy: GraveyardSquare = GraveyardSquare.new()
	gy.setup(p_is_player)
	gy.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	gy.size_flags_vertical = Control.SIZE_EXPAND_FILL
	gy.size_flags_stretch_ratio = 1.0
	gy.graveyard_clicked.connect(_on_graveyard_clicked)

	var dk: DeckSquare = DeckSquare.new()
	dk.setup(p_is_player)
	dk.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	dk.size_flags_vertical = Control.SIZE_EXPAND_FILL
	dk.size_flags_stretch_ratio = 1.0
	dk.deck_clicked.connect(_on_deck_clicked)

	var identity: IdentitySquare = IdentitySquare.new()
	identity.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	identity.size_flags_vertical = Control.SIZE_EXPAND_FILL
	identity.size_flags_stretch_ratio = 1.0
	identity.identity_clicked.connect(_on_identity_clicked)
	identity.identity_hovered.connect(_on_identity_hovered)
	identity.identity_hover_exited.connect(_on_identity_hover_exited)

	var slots: Array[CardSlot] = []
	for i: int in range(Constants.BACK_ROW_SIZE):
		var slot: CardSlot = CardSlot.new()
		slot.slot_index = i
		slot.is_front_row = false
		slot.is_player = p_is_player
		slot.slot_clicked.connect(_on_slot_clicked)
		slot.slot_right_clicked.connect(_on_slot_right_clicked)
		slot.slot_hovered.connect(_on_slot_hovered)
		slot.slot_hover_exited.connect(_on_slot_hover_exited)
		slots.append(slot)

	# Asymmetric layout: both graveyards face center, both decks face edges.
	# Placeholder spacers at each end bring total to 9 positions (matching front row).
	if p_is_player:
		# The leftmost placeholder (immediately left of the player's graveyard — the opposite end of
		# the row from the player's flash slot) hosts the player's turn-clock timer.
		_player_timer_slot = _make_placeholder()
		row.add_child(_player_timer_slot)
		_build_turn_timer(true, _player_timer_slot)
		row.add_child(gy)
		for i: int in range(Constants.BACK_ROW_SIZE):
			row.add_child(_wrap_slot_in_arc(slots[i]))
			if i == (Constants.BACK_ROW_SIZE >> 1) - 1:
				row.add_child(identity)
		row.add_child(dk)
		# The rightmost placeholder (immediately right of the player's deck) doubles as the host
		# for the player's last-played-card flash, mirroring the opponent's flash slot.
		_player_card_flash_slot = _make_placeholder()
		row.add_child(_player_card_flash_slot)
		_player_back_slots = slots
		_player_identity = identity
		_player_deck = dk
		_player_graveyard = gy
	else:
		# The leftmost placeholder (immediately left of the opponent's deck) doubles as
		# the host for the last-played-card flash.
		_opp_card_flash_slot = _make_placeholder()
		row.add_child(_opp_card_flash_slot)
		row.add_child(dk)
		for i: int in range(Constants.BACK_ROW_SIZE):
			row.add_child(_wrap_slot_in_arc(slots[i]))
			if i == (Constants.BACK_ROW_SIZE >> 1) - 1:
				row.add_child(identity)
		row.add_child(gy)
		# The rightmost placeholder (immediately right of the opponent's graveyard — the opposite
		# end of the row from the opponent's flash slot) hosts the opponent's turn-clock timer.
		_opp_timer_slot = _make_placeholder()
		row.add_child(_opp_timer_slot)
		_build_turn_timer(false, _opp_timer_slot)
		_opp_back_slots = slots
		_opp_identity = identity
		_opp_deck = dk
		_opp_graveyard = gy

	return row

# ---------------------------------------------------------------------------
# Public API
# ---------------------------------------------------------------------------

func setup(p_board_state: TCGBoardState, player_guild: Constants.GuildFaction, opponent_guild: Constants.GuildFaction, player_deck: DeckDefinition = null, opponent_deck: DeckDefinition = null, opponent_profile_card_id: StringName = &"") -> void:
	board_state = p_board_state
	_player_guild = player_guild
	_opp_guild = opponent_guild
	# Pull the player's custom board-color override now, so every styling pass below paints a stable palette.
	_read_custom_player_colors()
	_player_identity.setup(player_guild, Constants.PLAYER_MAX_HP, true)
	_opp_identity.setup(opponent_guild, Constants.PLAYER_MAX_HP, false)
	# Repaint just the player identity square with the custom colors (the rest of the player side is
	# handled by the guild-color resolvers in _force_slot_transparency / the highlight restorers).
	if _use_custom_player_colors:
		_player_identity.apply_color_override(_custom_player_primary, _custom_player_alt)
	_apply_identity_profiles(player_deck, opponent_deck, opponent_profile_card_id)
	refresh_full_board()
	_force_slot_transparency()

## Reads the player's custom board-color override from ProfileMgr (off / deck-derived when no profile
## is active or the player hasn't enabled it on the Profile → Colors tab). Read once per setup so the
## whole match uses one stable palette even if the profile changes mid-match.
func _read_custom_player_colors() -> void:
	var profile: Node = _profile()
	if profile != null and profile.has_profile() and profile.use_custom_board_colors():
		_use_custom_player_colors = true
		_custom_player_primary = profile.get_board_primary_color()
		_custom_player_alt = profile.get_board_alt_color()
	else:
		_use_custom_player_colors = false

## The fill (primary) color for a board side: the custom player override when enabled (player side
## only), otherwise the side's guild fill color. `fallback` covers a guild with no palette entry.
func _side_fill_color(guild: Constants.GuildFaction, is_player: bool, fallback: Color) -> Color:
	if is_player and _use_custom_player_colors:
		return _custom_player_primary
	return Constants.GUILD_FILL_COLORS.get(guild, fallback)

## The alt (accent) color for a board side: the custom player override when enabled (player side
## only), otherwise the side's guild alt color. `fallback` covers a guild with no palette entry.
func _side_alt_color(guild: Constants.GuildFaction, is_player: bool, fallback: Color) -> Color:
	if is_player and _use_custom_player_colors:
		return _custom_player_alt
	return Constants.GUILD_ALT_COLORS.get(guild, fallback)

## Fills the two identity squares' profile pictures and the player's name label.
## The player square shows the account's profile picture and username; the AI square
## shows its deck's profile picture. opponent_profile_card_id, when supplied (e.g. a Campaign
## bounty), pins the AI face to the exact card art the player saw on the poster; otherwise the
## deck derives its own profile card (first of its tier, by rarity/class rules).
func _apply_identity_profiles(_player_deck_arg: DeckDefinition, opponent_deck: DeckDefinition, opponent_profile_card_id: StringName = &"") -> void:
	# Player: account profile picture + username.
	if _profile().has_profile():
		_player_identity.set_bottom_label(_profile().get_username())
		var pic_id: StringName = _profile().get_profile_picture()
		if pic_id != &"":
			# Resolve through ProfileMgr so both card pictures and achievement-photo pictures render.
			_player_identity.set_profile_texture(_profile().get_picture_source_texture(pic_id), _profile().get_picture_focus(pic_id))

	# AI: the bounty's chosen card art when one was handed in, else the deck's own profile card.
	var opp_pic_id: StringName = opponent_profile_card_id
	if opp_pic_id == &"" and opponent_deck != null:
		opp_pic_id = opponent_deck.get_profile_card_id(CardDatabase)
	if opp_pic_id != &"":
		_opp_identity.set_profile_texture(CardDatabase.get_card_texture(opp_pic_id), _profile_focus_for(opp_pic_id))

## Overrides one side's identity square with an explicit display name and profile-picture card id.
## Used by multiplayer so both squares show the two accounts' usernames + avatars instead of the
## faction name and the deck's derived face. Empty name / id leave the existing value untouched.
func set_side_identity(is_player: bool, display_name: String, picture_card_id: StringName) -> void:
	var identity: IdentitySquare = _player_identity if is_player else _opp_identity
	if identity == null:
		return
	if display_name != "":
		identity.set_bottom_label(display_name)
	if picture_card_id != &"":
		# A peer's avatar id may be a card or an achievement photo; resolve through ProfileMgr so
		# either kind renders (multiplayer sends whatever the player chose as their picture).
		identity.set_profile_texture(_profile().get_picture_source_texture(picture_card_id), _profile().get_picture_focus(picture_card_id))

## The current bottom-strip name shown on a side's identity square (used to prefill the
## sandbox player editor).
func get_side_name(is_player: bool) -> String:
	var identity: IdentitySquare = _player_identity if is_player else _opp_identity
	return identity.get_bottom_label() if identity != null else ""

## The authored crop for a profile-picture card id, or null (centered identity crop) when the card
## isn't found or has no authored framing.
func _profile_focus_for(card_id: StringName) -> ArtFocus:
	var card: CardDefinition = CardDatabase.get_card(card_id)
	return card.art_focus if card != null else null

## Re-derives every creature's aura bonuses and board awareness, and carries any change in effective
## shield into current_shield, so the stats bar reflects aura changes (INSPIRATION, FORMATION)
## immediately rather than waiting for the DRAW-phase shield reset.
##
## This MUTATES GAME STATE and is called from refresh_full_board() — which is otherwise a repaint.
## That is deliberate but worth knowing about: it is why two repaints in the same frame can produce
## different CardSlot display signatures, and it is the expensive half of a board refresh. It is
## idempotent (everything is re-derived from board_state), so extra calls are wasteful but never
## wrong. CardBattleController._refresh_all() coalesces the signal-driven refreshes to one per frame
## so an attack's ~22 engine signals no longer run this ~22 times.
##
## Split out under its own name so a caller that wants a PURE repaint has something to skip, and so
## the mutation is findable rather than buried in a function named "refresh".
## Delegates to TCGBoardState.refresh_all_auras(), which now OWNS this.
##
## The implementation used to live here, which meant a headless match — the AI-vs-AI simulator and
## every balance sweep run through it — never recomputed auras at all, because nothing instantiated
## this controller. TCGMatchManager now refreshes at each board mutation, so by the time a repaint
## reaches this function the caches are already current and this call is a cheap no-op reconcile.
##
## Kept rather than deleted because a repaint must still be correct if the UI is driven from a
## snapshot (the LAN spectator path) where no local manager ran the mutations.
func reconcile_aura_shields() -> void:
	if board_state == null:
		return
	board_state.refresh_all_auras()

## Presentation-only identity HP held while a resolved face volley is being animated. Combat has
## already advanced the authoritative board through every hit, so ordinary full-board refreshes
## must not jump the bar to that final value before the queued tracers reach the player square.
## The results presenter clears the entry after the last hit; no rules code reads this dictionary.
var _presented_identity_hp: Dictionary = {}

func present_identity_hp(is_player: bool, current_hp: int, max_hp: int) -> void:
	_presented_identity_hp[is_player] = {"current": current_hp, "max": max_hp}
	var identity: IdentitySquare = _player_identity if is_player else _opp_identity
	if identity != null:
		identity.update_hp(current_hp, max_hp)

func clear_presented_identity_hp(is_player: bool) -> void:
	_presented_identity_hp.erase(is_player)

func refresh_full_board() -> void:
	if board_state == null:
		return

	reconcile_aura_shields()
	if is_instance_valid(_environment_overlay):
		_environment_overlay.call("refresh")

	# Front rows
	_refresh_slot_array(_player_front_slots, board_state.player_front_row)
	_refresh_slot_array(_opp_front_slots, board_state.opponent_front_row)

	# Back rows
	_refresh_slot_array(_player_back_slots, board_state.player_back_row)
	_refresh_slot_array(_opp_back_slots, board_state.opponent_back_row)

	# Identity squares
	var player_hp: Dictionary = _presented_identity_hp.get(true, {
		"current": board_state.player_hp, "max": board_state.player_max_hp})
	var opponent_hp: Dictionary = _presented_identity_hp.get(false, {
		"current": board_state.opponent_hp, "max": board_state.opponent_max_hp})
	_player_identity.update_hp(int(player_hp.current), int(player_hp.max))
	_opp_identity.update_hp(int(opponent_hp.current), int(opponent_hp.max))

	# Deck counts
	_player_deck.update_count(board_state.player_deck.size())
	_opp_deck.update_count(board_state.opponent_deck.size())
	# Live local boards and recipient-filtered viewer boards use the same bottom-seat perspective.
	_opp_deck.update_revealed_card(board_state.get_revealed_enemy_deck_top(true))

	# Graveyards
	_player_graveyard.update_display(board_state.player_graveyard)
	_opp_graveyard.update_display(board_state.opponent_graveyard)

## Flashes a square crop of the art of the card the AI just played in the empty space
## to the left of the opponent's deck. At this scale a shrunken full hand-card reads
## poorly, so we show just the art cropped to a centered square. Holds at full opacity
## for 1 second, then fades out gracefully over another second. A new play replaces any
## in-progress flash cleanly.
func flash_opponent_card(card: TCGCardInstance) -> void:
	flash_card(false, card)

## Flashes a square crop of a card one side just played in the empty space beside that side's deck.
## is_player picks which flash slot hosts it; each side tracks its own transient card + fade tween,
## so a multiplayer spectator can see both players' plays flash at the same time.
func _flash_hold_duration() -> float: return MatchAnimation.duration(1.0)
func _flash_fade_duration() -> float: return MatchAnimation.duration(1.0)

func flash_card(is_player: bool, card: TCGCardInstance) -> void:
	var flash_slot: Control = _player_card_flash_slot if is_player else _opp_card_flash_slot
	if card == null or flash_slot == null:
		return

	# Cancel any flash still on screen for this side so the newest play takes over without popping.
	var prev_tween: Tween = _flash_tweens.get(is_player, null) as Tween
	if prev_tween != null and prev_tween.is_valid():
		prev_tween.kill()
	var prev_card: Control = _flash_cards.get(is_player, null) as Control
	if prev_card != null and is_instance_valid(prev_card):
		prev_card.queue_free()
	_flash_cards[is_player] = null
	if _flash_hold_duration() <= 0.0:
		return

	# Keep the crop square and centered inside the (possibly wider) host slot.
	var frame: AspectRatioContainer = AspectRatioContainer.new()
	frame.set_anchors_preset(Control.PRESET_FULL_RECT)
	frame.ratio = 1.0
	frame.stretch_mode = AspectRatioContainer.STRETCH_FIT
	frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	frame.modulate = Color.WHITE
	flash_slot.add_child(frame)

	_build_flash_content(frame, card)
	_flash_cards[is_player] = frame
	var tween: Tween = create_tween()
	_flash_tweens[is_player] = tween
	tween.tween_interval(_flash_hold_duration())
	tween.tween_property(frame, "modulate:a", 0.0, _flash_fade_duration())
	tween.tween_callback(func() -> void:
		if is_instance_valid(frame):
			frame.queue_free()
		if _flash_cards.get(is_player, null) == frame:
			_flash_cards[is_player] = null
	)

## Alternate rulesets fill the square without rebuilding discarded default flash widgets.
func _build_flash_content(frame: Control, card: TCGCardInstance) -> void:
	# Frame the flashed art with a border in the card's faction primary color.
	var border: PanelContainer = PanelContainer.new()
	border.mouse_filter = Control.MOUSE_FILTER_IGNORE
	border.clip_contents = true
	var border_style: StyleBoxFlat = StyleBoxFlat.new()
	border_style.bg_color = Color(0, 0, 0, 0)
	border_style.border_color = Constants.GUILD_FILL_COLORS.get(card.definition.faction, Color.WHITE)
	border_style.set_border_width_all(4)
	border_style.set_corner_radius_all(4)
	border.add_theme_stylebox_override("panel", border_style)
	frame.add_child(border)

	var texture: Texture2D = _flash_texture(card)
	if texture != null:
		var art: TextureRect = TextureRect.new()
		# Square region framed by the card's authored crop (null == centered identity crop), built by
		# the shared resolver; STRETCH_SCALE fills the square frame without distortion.
		art.texture = ArtFocus.make_atlas(texture, card.definition.art_focus)
		art.stretch_mode = TextureRect.STRETCH_SCALE
		art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		art.clip_contents = true
		art.mouse_filter = Control.MOUSE_FILTER_IGNORE
		border.add_child(art)
	else:
		# Art-less cards fall back to a flat guild-colored square, matching the
		# board's graceful fallback convention.
		var fallback: ColorRect = ColorRect.new()
		fallback.color = Constants.GUILD_COLORS.get(card.definition.faction, Color(0.08, 0.08, 0.12))
		fallback.mouse_filter = Control.MOUSE_FILTER_IGNORE
		border.add_child(fallback)

	# Caption the flash with the card's name: white text on a translucent black plate, hugging
	# the bottom-left corner of the square art. A full-rect layer (mouse-transparent, clipped by
	# the border) hosts the label so it overlays the art without disturbing the square ratio.
	var caption_layer: Control = Control.new()
	caption_layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	caption_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	border.add_child(caption_layer)

	var name_label: Label = Label.new()
	name_label.text = card.definition.card_name
	name_label.add_theme_color_override("font_color", Color.WHITE)
	name_label.add_theme_font_size_override("font_size", UITouch.font_px(16))
	name_label.add_theme_constant_override("outline_size", 3)
	name_label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	name_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var name_plate: StyleBoxFlat = StyleBoxFlat.new()
	name_plate.bg_color = Color(0, 0, 0, 0.55)
	name_plate.content_margin_left = 6
	name_plate.content_margin_right = 6
	name_plate.content_margin_top = 2
	name_plate.content_margin_bottom = 2
	name_label.add_theme_stylebox_override("normal", name_plate)
	# Bottom-left corner of the art; the plate sizes to the text and clips at the square edge.
	name_label.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	name_label.grow_horizontal = Control.GROW_DIRECTION_END
	name_label.grow_vertical = Control.GROW_DIRECTION_BEGIN
	caption_layer.add_child(name_label)


## Alternate card presentations may supply generated art while preserving the shared flash lifecycle.
func _flash_texture(card: TCGCardInstance) -> Texture2D:
	return CardDatabase.get_active_card_texture(card.definition.id)

# ---------------------------------------------------------------------------
# Turn-clock timer squares
# ---------------------------------------------------------------------------

## Builds the (initially hidden) turn-clock square inside the empty slot beside a side's graveyard.
## It mirrors the last-played-card flash framing — a centered square with a thick border in that
## side's faction primary color — and stacks a clock icon over the remaining seconds, both scaling
## with the square so they fill it responsively (see _on_timer_resized).
func _build_turn_timer(is_player: bool, host: Control) -> void:
	var frame: AspectRatioContainer = AspectRatioContainer.new()
	frame.set_anchors_preset(Control.PRESET_FULL_RECT)
	frame.ratio = 1.0
	frame.stretch_mode = AspectRatioContainer.STRETCH_FIT
	frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	frame.visible = false
	host.add_child(frame)

	var border: PanelContainer = PanelContainer.new()
	border.mouse_filter = Control.MOUSE_FILTER_IGNORE
	border.clip_contents = true
	var border_style: StyleBoxFlat = StyleBoxFlat.new()
	border_style.bg_color = Color(0, 0, 0, 0.55)
	border_style.border_color = Color.WHITE
	border_style.set_border_width_all(4)
	border_style.set_corner_radius_all(4)
	border.add_theme_stylebox_override("panel", border_style)
	frame.add_child(border)

	var vbox: VBoxContainer = VBoxContainer.new()
	vbox.alignment = BoxContainer.ALIGNMENT_CENTER
	vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vbox.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vbox.add_theme_constant_override("separation", 0)
	border.add_child(vbox)

	var icon: Label = Label.new()
	icon.text = "⏱"
	icon.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	icon.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	icon.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	icon.size_flags_vertical = Control.SIZE_EXPAND_FILL
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vbox.add_child(icon)

	var value: Label = Label.new()
	value.text = ""
	value.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	value.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	value.add_theme_color_override("font_color", Color.WHITE)
	value.add_theme_constant_override("outline_size", 3)
	value.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	value.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	value.size_flags_vertical = Control.SIZE_EXPAND_FILL
	value.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vbox.add_child(value)

	# Rescale the glyph + number whenever the framed square is (re)sized.
	border.resized.connect(_on_timer_resized.bind(is_player))

	if is_player:
		_player_timer_frame = frame
		_player_timer_panel = border
		_player_timer_border = border_style
		_player_timer_icon = icon
		_player_timer_value = value
	else:
		_opp_timer_frame = frame
		_opp_timer_panel = border
		_opp_timer_border = border_style
		_opp_timer_icon = icon
		_opp_timer_value = value

## Scales the clock icon + seconds to fill the framed square — the icon takes the upper portion,
## the number the lower, so together they read large from across the board on any screen size.
func _on_timer_resized(is_player: bool) -> void:
	var panel: PanelContainer = _player_timer_panel if is_player else _opp_timer_panel
	var icon: Label = _player_timer_icon if is_player else _opp_timer_icon
	var value: Label = _player_timer_value if is_player else _opp_timer_value
	if panel == null or icon == null or value == null:
		return
	var side: float = minf(panel.size.x, panel.size.y)
	if side <= 0.0:
		return
	# The floor is a guard for the frame's first, un-laid-out pass, not a size anything renders at:
	# the square tracks the board slot, so `side` is tens of px and these resolve to ~20-40. Held at
	# the text standard's 12px floor so even that transient state cannot paint sub-legible text.
	icon.add_theme_font_size_override("font_size", maxi(12, int(side * 0.40)))
	value.add_theme_font_size_override("font_size", maxi(12, int(side * 0.34)))

## Drives the turn-clock squares for all three views (host, guest, spectator). `seconds < 0`
## (single-player / untimed) hides both squares; otherwise only the active side's square is shown —
## framed in that side's faction color — and the waiting side's is hidden, so every view can see
## which player is currently acting. The seconds switch sides automatically as turns alternate.
func set_turn_timer(seconds: float, active_is_player: bool) -> void:
	var show: bool = seconds >= 0.0
	var text: String = "%ds" % int(ceil(maxf(seconds, 0.0)))
	_update_timer_side(true, show and active_is_player, text)
	_update_timer_side(false, show and not active_is_player, text)

func _update_timer_side(is_player: bool, p_visible: bool, text: String) -> void:
	var frame: AspectRatioContainer = _player_timer_frame if is_player else _opp_timer_frame
	if frame == null:
		return
	frame.visible = p_visible
	if not p_visible:
		return
	var value: Label = _player_timer_value if is_player else _opp_timer_value
	if value != null:
		value.text = text
	# Match the flash preview: a thick border in this side's faction primary color. Re-apply the
	# stylebox here because the board's setup-time transparency pass (_make_transparent_recursive)
	# blanks every PanelContainer's panel stylebox, which would otherwise wipe this border.
	var border_style: StyleBoxFlat = _player_timer_border if is_player else _opp_timer_border
	var panel: PanelContainer = _player_timer_panel if is_player else _opp_timer_panel
	if border_style != null:
		var guild: Constants.GuildFaction = _player_guild if is_player else _opp_guild
		border_style.border_color = _side_fill_color(guild, is_player, Color.WHITE)
		if panel != null:
			panel.add_theme_stylebox_override("panel", border_style)
	# Make sure the glyph + number are sized for the square the moment it appears (the `resized`
	# signal may not fire if the host slot was already laid out while the timer was hidden).
	_on_timer_resized(is_player)

func refresh_slot(row: Constants.BoardRow, slot: int, p_is_player: bool) -> void:
	var slots: Array[CardSlot]
	var data_row: Array
	if row == Constants.BoardRow.FRONT:
		slots = _player_front_slots if p_is_player else _opp_front_slots
		data_row = board_state.get_front_row(p_is_player)
	else:
		slots = _player_back_slots if p_is_player else _opp_back_slots
		data_row = board_state.get_back_row(p_is_player)

	if slot >= 0 and slot < slots.size() and slot < data_row.size():
		var card: TCGCardInstance = data_row[slot] as TCGCardInstance
		if card != null:
			slots[slot].update_display(card)
		else:
			slots[slot].clear_display()

func highlight_valid_targets(targets: Array[TCGCardInstance], highlight_type: String) -> void:
	for target: TCGCardInstance in targets:
		var slot_info: Dictionary = get_slot_for_card(target)
		if slot_info.is_empty():
			continue
		var slots: Array[CardSlot] = slot_info["slots"]
		var idx: int = slot_info["index"]
		if idx >= 0 and idx < slots.size():
			slots[idx].set_highlight(highlight_type)
			_mark_highlighted(slots[idx])

## Paints creatures that are visible in the targeting context but cannot currently be selected.
## Unlike highlight_valid_targets(), these controls are intentionally NOT added to `_highlighted`:
## keyboard/controller navigation and click routing must continue to visit legal targets only.
func highlight_invalid_targets(targets: Array[TCGCardInstance]) -> void:
	for target: TCGCardInstance in targets:
		var slot_info: Dictionary = get_slot_for_card(target)
		if slot_info.is_empty():
			continue
		var slots: Array[CardSlot] = slot_info["slots"]
		var idx: int = slot_info["index"]
		if idx >= 0 and idx < slots.size():
			slots[idx].set_highlight("invalid_target")

## Records that `control` is currently painted as a live target. The highlight itself is a StyleBox
## override, which cannot be read back reliably (clear_all_highlights repaints via a different path
## than set_highlight, so a slot's own `_highlight_type` goes stale). The keyboard cursor needs an
## exact answer to "which squares can I move between right now", so the set is tracked explicitly
## alongside the painting rather than inferred from it.
func _mark_highlighted(control: Control) -> void:
	if control != null and not _highlighted.has(control):
		_highlighted.append(control)

## The squares currently painted as valid targets, in board order. Freed controls are dropped on the
## way out, so a caller never has to validity-check the result.
func get_highlighted_controls() -> Array[Control]:
	var live: Array[Control] = []
	for control: Control in _highlighted:
		if is_instance_valid(control):
			live.append(control)
	return live

func clear_all_highlights() -> void:
	_highlighted.clear()
	for slot: CardSlot in _player_front_slots + _player_back_slots + _opp_front_slots + _opp_back_slots:
		_restore_default_slot_style(slot)
	# Restore graveyard squares too (they can be highlighted as a Conjure Minion target).
	if _player_graveyard != null:
		_style_support_square(_player_graveyard, _player_guild, true)
	if _opp_graveyard != null:
		_style_support_square(_opp_graveyard, _opp_guild, false)
	# Restore identity squares (they can be highlighted as a face-targeting special target).
	if _player_identity != null:
		_style_identity_square(_player_identity, _player_guild, true)
	if _opp_identity != null:
		_style_identity_square(_opp_identity, _opp_guild, false)

## Highlights a graveyard square as a Conjure Minion ("attack the graveyard") target.
## Pass any non-"conjure" type to restore the default support-square style.
func highlight_graveyard(is_player: bool, highlight_type: String) -> void:
	var gy: GraveyardSquare = _player_graveyard if is_player else _opp_graveyard
	if gy == null:
		return
	if highlight_type != "conjure":
		_highlighted.erase(gy)
		_style_support_square(gy, _player_guild if is_player else _opp_guild, is_player)
		return
	_mark_highlighted(gy)
	var style := StyleBoxFlat.new()
	# Undead-purple highlight to read as "raise the dead" rather than a damage target.
	style.bg_color = Color(0.5, 0.1, 0.8, 0.25)
	style.border_color = Color(0.6, 0.2, 0.9, 0.8)
	style.set_border_width_all(2)
	style.set_corner_radius_all(2)
	gy.add_theme_stylebox_override("panel", style)

func highlight_slot(slot: Control, highlight_type: String) -> void:
	var style := StyleBoxFlat.new()
	match highlight_type:
		"spawn_valid":
			style.bg_color = Color(1.0, 1.0, 0.0, 0.25)
			style.border_color = Color(1.0, 1.0, 0.0, 0.6)
		"valid_target":
			style.bg_color = Color(0.8, 0.1, 0.1, 0.25)
			style.border_color = Color(0.8, 0.1, 0.1, 0.6)
		"heal_living":
			style.bg_color = Color(0.1, 0.8, 0.1, 0.25)
			style.border_color = Color(0.1, 0.8, 0.1, 0.6)
		"selected":
			style.bg_color = Color(1.0, 0.95, 0.7, 0.3)
			style.border_color = Color(1.0, 0.95, 0.7, 0.7)
		"attackable":
			style.bg_color = Color(1.0, 1.0, 0.0, 0.15)
			style.border_color = Color(1.0, 1.0, 0.0, 0.4)
		_:
			_highlighted.erase(slot)
			_restore_default_slot_style(slot)
			return
	_mark_highlighted(slot)
	style.border_width_left = 2
	style.border_width_right = 2
	style.border_width_top = 2
	style.border_width_bottom = 2
	style.corner_radius_top_left = 3
	style.corner_radius_top_right = 3
	style.corner_radius_bottom_left = 3
	style.corner_radius_bottom_right = 3
	slot.add_theme_stylebox_override("panel", style)

func highlight_identity(is_player: bool, highlight_type: String) -> void:
	var identity: IdentitySquare = _player_identity if is_player else _opp_identity
	if identity == null:
		return
	var style := StyleBoxFlat.new()
	match highlight_type:
		"valid_target":
			style.bg_color = Color(0.8, 0.1, 0.1, 0.25)
			style.border_color = Color(0.8, 0.1, 0.1, 0.6)
		_:
			_highlighted.erase(identity)
			_style_identity_square(identity, _player_guild if is_player else _opp_guild, is_player)
			return
	_mark_highlighted(identity)
	style.border_width_left = 2
	style.border_width_right = 2
	style.border_width_top = 2
	style.border_width_bottom = 2
	identity.add_theme_stylebox_override("panel", style)

func _restore_default_slot_style(slot: Control) -> void:
	var guild: Constants.GuildFaction = _player_guild
	var is_player: bool = true
	if slot is CardSlot:
		is_player = slot.is_player
		guild = _player_guild if is_player else _opp_guild
	var fill: Color = _side_fill_color(guild, is_player, Color(0.2, 0.2, 0.2))
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.133, 0.133, 0.133, 0.35)
	style.border_color = Color(fill.r, fill.g, fill.b, 0.3)
	style.border_width_left = 2
	style.border_width_right = 2
	style.border_width_top = 2
	style.border_width_bottom = 2
	style.corner_radius_top_left = 2
	style.corner_radius_top_right = 2
	style.corner_radius_bottom_left = 2
	style.corner_radius_bottom_right = 2
	slot.add_theme_stylebox_override("panel", style)

func highlight_attackable_creatures(p_is_player: bool) -> void:
	var front_data: Array = board_state.get_front_row(p_is_player)
	var back_data: Array = board_state.get_back_row(p_is_player)
	var front_slots: Array[CardSlot] = _player_front_slots if p_is_player else _opp_front_slots
	var back_slots: Array[CardSlot] = _player_back_slots if p_is_player else _opp_back_slots

	for i: int in range(front_data.size()):
		if i < front_slots.size():
			var card: TCGCardInstance = front_data[i] as TCGCardInstance
			if card != null and card.can_attack():
				front_slots[i].set_attackable(true)
			else:
				front_slots[i].set_attackable(false)

	for i: int in range(back_data.size()):
		if i < back_slots.size():
			var card: TCGCardInstance = back_data[i] as TCGCardInstance
			if card != null and card.can_attack():
				back_slots[i].set_attackable(true)
			else:
				back_slots[i].set_attackable(false)

func get_slot_global_position(slot_index: int, is_front_row: bool, is_player: bool) -> Vector2:
	var slots: Array[CardSlot]
	if is_front_row:
		slots = _player_front_slots if is_player else _opp_front_slots
	else:
		slots = _player_back_slots if is_player else _opp_back_slots
	if slot_index >= 0 and slot_index < slots.size():
		return slots[slot_index].get_global_rect().get_center()
	return Vector2.ZERO

func get_card_global_center(card: TCGCardInstance) -> Vector2:
	if board_state == null:
		return Vector2.ZERO
	var pos: Dictionary = board_state.find_card_position(card)
	if pos.is_empty():
		return Vector2.ZERO
	var slots: Array[CardSlot]
	if pos["row"] == Constants.BoardRow.FRONT:
		slots = _player_front_slots if pos["is_player"] else _opp_front_slots
	else:
		slots = _player_back_slots if pos["is_player"] else _opp_back_slots
	var idx: int = pos["slot"]
	if idx >= 0 and idx < slots.size():
		return slots[idx].get_global_rect().get_center()
	return Vector2.ZERO

func get_identity_global_center(is_player: bool) -> Vector2:
	var identity: IdentitySquare = _player_identity if is_player else _opp_identity
	if identity == null:
		return Vector2.ZERO
	return identity.get_global_rect().get_center()

func get_slot_for_card(card: TCGCardInstance) -> Dictionary:
	if board_state == null:
		return {}
	var pos: Dictionary = board_state.find_card_position(card)
	if pos.is_empty():
		return {}

	var slots: Array[CardSlot]
	if pos["row"] == Constants.BoardRow.FRONT:
		slots = _player_front_slots if pos["is_player"] else _opp_front_slots
	else:
		slots = _player_back_slots if pos["is_player"] else _opp_back_slots

	return {"slots": slots, "index": pos["slot"]}

# ---------------------------------------------------------------------------
# Keyboard / controller focus model
# ---------------------------------------------------------------------------

## Every square a keyboard or controller cursor can land on, in reading order: opponent back row,
## opponent front row, player front row, player back row. This board owns the slot arrays, so it —
## not the battle controller — is the honest place to enumerate them.
##
## Each cell is `{control, kind, row, slot_index, is_front_row, is_player}` where `kind` is one of
## "slot" / "identity" / "deck" / "graveyard" and `row` is 0–3 top-to-bottom. The two placeholder
## positions at each end of a back row (the turn clock and the last-played-card flash) are NOT
## included: they are decoration with nothing to select.
##
## `slot_index` is meaningful only for "slot" cells; the support squares carry -1 and are addressed
## by `kind` + `is_player`.
func get_focus_cells() -> Array[Dictionary]:
	var cells: Array[Dictionary] = []
	cells.append_array(_back_row_cells(false, 0))
	cells.append_array(_front_row_cells(false, 1))
	cells.append_array(_front_row_cells(true, 2))
	cells.append_array(_back_row_cells(true, 3))
	return cells

func _front_row_cells(p_is_player: bool, row: int) -> Array[Dictionary]:
	var cells: Array[Dictionary] = []
	var slots: Array[CardSlot] = _player_front_slots if p_is_player else _opp_front_slots
	for i: int in range(slots.size()):
		cells.append({
			"control": slots[i], "kind": "slot", "row": row,
			"slot_index": i, "is_front_row": true, "is_player": p_is_player,
		})
	return cells

## Back-row cells in LEFT-TO-RIGHT SCREEN ORDER, which differs by side: both graveyards face the
## centre line and both decks face the screen edge, so the player's row runs GY → icons → deck while
## the opponent's runs deck → icons → GY. Sorting by the control's x position would be the obvious
## alternative, but the cells are enumerated before the board has been laid out on the first frame,
## when every rect is still zero — so the order is stated structurally instead.
func _back_row_cells(p_is_player: bool, row: int) -> Array[Dictionary]:
	var cells: Array[Dictionary] = []
	var slots: Array[CardSlot] = _player_back_slots if p_is_player else _opp_back_slots
	var identity: IdentitySquare = _player_identity if p_is_player else _opp_identity
	var deck: DeckSquare = _player_deck if p_is_player else _opp_deck
	var gy: GraveyardSquare = _player_graveyard if p_is_player else _opp_graveyard

	var lead: Control = gy if p_is_player else deck
	var lead_kind: String = "graveyard" if p_is_player else "deck"
	var tail: Control = deck if p_is_player else gy
	var tail_kind: String = "deck" if p_is_player else "graveyard"

	if lead != null:
		cells.append(_support_cell(lead, lead_kind, row, p_is_player))
	for i: int in range(slots.size()):
		cells.append({
			"control": slots[i], "kind": "slot", "row": row,
			"slot_index": i, "is_front_row": false, "is_player": p_is_player,
		})
		# The identity square sits in the middle of the icon slots on both sides — same split point
		# _build_back_row() uses when it inserts the square.
		if i == (Constants.BACK_ROW_SIZE >> 1) - 1 and identity != null:
			cells.append(_support_cell(identity, "identity", row, p_is_player))
	if tail != null:
		cells.append(_support_cell(tail, tail_kind, row, p_is_player))
	return cells

func _support_cell(control: Control, kind: String, row: int, p_is_player: bool) -> Dictionary:
	return {
		"control": control, "kind": kind, "row": row,
		"slot_index": -1, "is_front_row": false, "is_player": p_is_player,
	}

# ---------------------------------------------------------------------------
# Internal helpers
# ---------------------------------------------------------------------------

func _enforce_slot_squares() -> void:
	# First pass after the board is added to the tree. Wait one layout pass so the size is valid,
	# then apply. Subsequent relayouts are handled by the `resized` connection in _ready.
	await get_tree().process_frame  # wait for layout pass so size is valid
	_apply_slot_square_heights()

## Re-squares the slots after a board resize. The slots are re-laid-out by their HBox/AspectRatio
## containers on a deferred sort pass, so reading their width synchronously in the `resized` callback
## can return a stale (or zero) value — wait one process frame for the layout to settle first. The
## guard coalesces the burst of resizes during a continuous relayout into a single apply.
var _resquare_queued: bool = false
func _on_board_resized() -> void:
	if _resquare_queued:
		return
	_resquare_queued = true
	await get_tree().process_frame
	_resquare_queued = false
	_apply_slot_square_heights()
	_check_slot_collapse()

## Dev-only safety net: after the board has a real size and the squaring pass has run, warn loudly
## if any creature slot still resolved below half the minimum square. Catches a re-introduced sizing
## regression in QA/dev runs instead of letting it ship. See docs/games/icons-tcg/presentation-and-input.md.
func _check_slot_collapse() -> void:
	if not OS.is_debug_build() or size.x <= 0.0:
		return
	for slot: CardSlot in _player_front_slots + _opp_front_slots:
		if slot != null and slot.size.y < CardSlot.MIN_SLOT_PX * 0.5:
			push_warning("Icons TCG board: creature slot %d collapsed to %.0f px height (sizing floor failed)" % [slot.slot_index, slot.size.y])
			break

## Pins an explicit square HEIGHT on every board square — both the arc-wrapped creature slots
## (front and back) and the un-wrapped identity/deck/graveyard squares.
##
## Why creature slots need this pin: their AspectRatioContainer wrapper (STRETCH_WIDTH_CONTROLS_HEIGHT,
## SIZE_SHRINK_CENTER) does NOT report a width-driven minimum height, so the wrapper takes only its
## content's minimum height — ~0 px for an empty slot, tiny for an occupied one. That is the recurring
## Linux x86_64 regression (empty slots un-droppable, field cards tiny/squished). Pinning the height
## to the current slot WIDTH makes each one a real square. Only the height is pinned; width stays
## driven by EXPAND_FILL, so this can never overflow the row horizontally.
##
## Pinning creature slots is safe now that the card frame is layout-driven (CardSlot._frame_arc) and
## no longer reads custom_minimum_size.y — befc199's reason for removing the pin no longer applies.
## See docs/games/icons-tcg/presentation-and-input.md → "Board sizing invariant".
##
## Synchronous and idempotent — safe to call from the `resized` signal. Falls back to CardSlot.MIN_SLOT_PX
## while the board has no real size yet, so a premature call is a harmless (still non-collapsing) no-op.
func _apply_slot_square_heights() -> void:
	# Reference width = a front-row slot's current allotted width (already accounts for HBox
	# separation), used as the square side for the whole board. Clamp to the row height so an
	# ultra-wide window can't pin squares taller than their row and overflow the board vertically.
	var ref_w: float = 0.0
	var row_h: float = 0.0
	if not _player_front_slots.is_empty():
		var arc0: Control = _player_front_slots[0].get_parent() as Control  # AspectRatioContainer wrapper
		if arc0 != null:
			ref_w = arc0.size.x
			var row: Control = arc0.get_parent() as Control  # HBox row
			if row != null:
				row_h = row.size.y
	var side: float = maxf(CardSlot.MIN_SLOT_PX, ref_w)
	if row_h > CardSlot.MIN_SLOT_PX:
		side = minf(side, row_h)
	# Arc-wrapped creature slots: pin both the slot and its wrapper so neither can collapse.
	for slot: CardSlot in _player_front_slots + _opp_front_slots + _player_back_slots + _opp_back_slots:
		if slot == null:
			continue
		slot.custom_minimum_size.y = side
		var arc: AspectRatioContainer = slot.get_parent() as AspectRatioContainer
		if arc != null:
			arc.custom_minimum_size.y = side
	# Un-wrapped support squares share the same side length to read as squares.
	for square: Control in [_player_identity, _opp_identity, _player_deck, _opp_deck, _player_graveyard, _opp_graveyard]:
		if square != null:
			square.custom_minimum_size.y = side

func _force_slot_transparency() -> void:
	for slot: CardSlot in _player_front_slots + _opp_front_slots + _player_back_slots + _opp_back_slots:
		_restore_default_slot_style(slot)

	var player_deck_alt: Color = _side_alt_color(_player_guild, true, Color(0.5, 0.5, 0.5))
	_player_deck.set_guild_border(Color(player_deck_alt.r, player_deck_alt.g, player_deck_alt.b, 0.6), 2)
	var opp_deck_alt: Color = _side_alt_color(_opp_guild, false, Color(0.5, 0.5, 0.5))
	_opp_deck.set_guild_border(Color(opp_deck_alt.r, opp_deck_alt.g, opp_deck_alt.b, 0.6), 2)

	_style_support_square(_player_graveyard, _player_guild, true)
	_style_support_square(_opp_graveyard, _opp_guild, false)

	_style_identity_square(_player_identity, _player_guild, true)
	_style_identity_square(_opp_identity, _opp_guild, false)

	if _center_divider != null:
		_center_divider.modulate = Color(1, 1, 1, 0.1)

func _style_identity_transparent(identity: IdentitySquare, guild: Constants.GuildFaction, is_player: bool) -> void:
	_style_identity_square(identity, guild, is_player)

func _style_support_square(square: Control, guild: Constants.GuildFaction, is_player: bool) -> void:
	var alt: Color = _side_alt_color(guild, is_player, Color(0.5, 0.5, 0.5))
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0, 0, 0, 0)
	style.border_color = Color(alt.r, alt.g, alt.b, 0.6)
	style.border_width_left = 2
	style.border_width_right = 2
	style.border_width_top = 2
	style.border_width_bottom = 2
	style.corner_radius_top_left = 2
	style.corner_radius_top_right = 2
	style.corner_radius_bottom_left = 2
	style.corner_radius_bottom_right = 2
	square.add_theme_stylebox_override("panel", style)

func _style_identity_square(identity: IdentitySquare, guild: Constants.GuildFaction, is_player: bool) -> void:
	var alt_color: Color = _side_alt_color(guild, is_player, Color.GRAY)
	identity.set_outer_border(alt_color, 3)

func _refresh_slot_array(slots: Array[CardSlot], data_row: Array) -> void:
	for i: int in range(slots.size()):
		if i < data_row.size():
			var card: TCGCardInstance = data_row[i] as TCGCardInstance
			if card != null:
				slots[i].update_display(card)
			else:
				slots[i].clear_display()
		else:
			slots[i].clear_display()

# ---------------------------------------------------------------------------
# Signal routing
# ---------------------------------------------------------------------------

func _on_slot_clicked(slot_index: int, is_front_row: bool, p_is_player: bool) -> void:
	board_slot_clicked.emit(slot_index, is_front_row, p_is_player)

func _on_slot_right_clicked(slot_index: int, is_front_row: bool, p_is_player: bool) -> void:
	board_slot_right_clicked.emit(slot_index, is_front_row, p_is_player)

func _on_slot_hovered(slot_index: int, is_front_row: bool, p_is_player: bool) -> void:
	board_slot_hovered.emit(slot_index, is_front_row, p_is_player)

func _on_slot_hover_exited(_slot_index: int, _is_front_row: bool, _is_player: bool) -> void:
	board_slot_hover_exited.emit()

func _on_identity_clicked(p_is_player: bool) -> void:
	identity_clicked.emit(p_is_player)

func _on_identity_hovered(p_is_player: bool) -> void:
	identity_hovered.emit(p_is_player)

func _on_identity_hover_exited() -> void:
	identity_hover_exited.emit()

func _on_deck_clicked(p_is_player: bool) -> void:
	deck_clicked.emit(p_is_player)

func _on_graveyard_clicked(p_is_player: bool) -> void:
	graveyard_clicked.emit(p_is_player)

## Board cells, including empty creature positions and the identity, share side protection.
func environment_cells(side: bool) -> Array[Control]:
	var cells: Array[Control] = []
	if side:
		cells.append_array(_player_front_slots)
		cells.append_array(_player_back_slots)
		if _player_identity != null: cells.append(_player_identity)
	else:
		cells.append_array(_opp_front_slots)
		cells.append_array(_opp_back_slots)
		if _opp_identity != null: cells.append(_opp_identity)
	return cells

func pulse_environment(side: bool) -> void:
	if is_instance_valid(_environment_overlay):
		_environment_overlay.call("pulse", side)
