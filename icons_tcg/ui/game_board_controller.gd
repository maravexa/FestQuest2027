## GameBoardController — connects the visual board to TCGBoardState data.
## Handles display and click routing only. No game logic.
class_name GameBoardController
extends VBoxContainer

# ---------------------------------------------------------------------------
# Signals (bubbled up from sub-components)
# ---------------------------------------------------------------------------

signal board_slot_clicked(slot_index: int, is_front_row: bool, is_player: bool)
signal board_slot_right_clicked(slot_index: int, is_front_row: bool, is_player: bool)
signal board_slot_hovered(slot_index: int, is_front_row: bool, is_player: bool)
signal board_slot_hover_exited()
signal board_background_clicked()
signal identity_clicked(is_player: bool)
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

# ---------------------------------------------------------------------------
# Build
# ---------------------------------------------------------------------------

func _ready() -> void:
	_build_board()

func _build_board() -> void:
	# Main container styling
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_theme_constant_override("separation", 2)

	# Row 1: Opponent back row — shrinks to its square slot height
	var opp_back: HBoxContainer = _build_back_row(false)
	opp_back.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	add_child(opp_back)

	# Row 2: Opponent front row — shrinks to its square slot height
	var opp_front: HBoxContainer = _build_front_row(false)
	opp_front.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	add_child(opp_front)

	# Center divider — thin separator, does not grow
	var divider: ColorRect = ColorRect.new()
	divider.color = Color("#444466")
	divider.custom_minimum_size = Vector2(0, 4)
	divider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	divider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	divider.size_flags_stretch_ratio = 0.0
	divider.mouse_filter = Control.MOUSE_FILTER_PASS
	add_child(divider)

	# Row 3: Player front row — shrinks to its square slot height
	var player_front: HBoxContainer = _build_front_row(true)
	player_front.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	add_child(player_front)

	# Row 4: Player back row — shrinks to its square slot height
	var player_back: HBoxContainer = _build_back_row(true)
	player_back.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	add_child(player_back)

func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		board_background_clicked.emit()

func _make_placeholder() -> Panel:
	var ph: Panel = Panel.new()
	ph.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ph.size_flags_vertical = Control.SIZE_EXPAND_FILL
	ph.size_flags_stretch_ratio = 1.0
	ph.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var ph_style: StyleBoxFlat = StyleBoxFlat.new()
	ph_style.bg_color = BOARD_BG
	ph.add_theme_stylebox_override("panel", ph_style)
	return ph

func _wrap_slot_in_arc(slot: CardSlot) -> AspectRatioContainer:
	var arc: AspectRatioContainer = AspectRatioContainer.new()
	arc.ratio = 1.0
	arc.stretch_mode = AspectRatioContainer.STRETCH_WIDTH_CONTROLS_HEIGHT
	arc.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	arc.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	arc.size_flags_stretch_ratio = 1.0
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

	# Back row layout (9 positions, all 1x):
	# Player:   [Empty] [GY] [Icon] [Icon] [Player] [Icon] [Icon] [Deck] [Empty]
	# Opponent: [Empty] [Deck] [Icon] [Icon] [Opponent] [Icon] [Icon] [GY] [Empty]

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
		row.add_child(_make_placeholder())
		row.add_child(gy)
		for i: int in range(Constants.BACK_ROW_SIZE):
			row.add_child(_wrap_slot_in_arc(slots[i]))
			if i == (Constants.BACK_ROW_SIZE >> 1) - 1:
				row.add_child(identity)
		row.add_child(dk)
		row.add_child(_make_placeholder())
		_player_back_slots = slots
		_player_identity = identity
		_player_deck = dk
		_player_graveyard = gy
	else:
		row.add_child(_make_placeholder())
		row.add_child(dk)
		for i: int in range(Constants.BACK_ROW_SIZE):
			row.add_child(_wrap_slot_in_arc(slots[i]))
			if i == (Constants.BACK_ROW_SIZE >> 1) - 1:
				row.add_child(identity)
		row.add_child(gy)
		row.add_child(_make_placeholder())
		_opp_back_slots = slots
		_opp_identity = identity
		_opp_deck = dk
		_opp_graveyard = gy

	return row

# ---------------------------------------------------------------------------
# Public API
# ---------------------------------------------------------------------------

func setup(p_board_state: TCGBoardState, player_guild: Constants.GuildFaction, opponent_guild: Constants.GuildFaction) -> void:
	board_state = p_board_state
	_player_identity.setup(player_guild, Constants.PLAYER_MAX_HP, true)
	_opp_identity.setup(opponent_guild, Constants.PLAYER_MAX_HP, false)
	refresh_full_board()

func refresh_full_board() -> void:
	if board_state == null:
		return

	# Front rows
	_refresh_slot_array(_player_front_slots, board_state.player_front_row)
	_refresh_slot_array(_opp_front_slots, board_state.opponent_front_row)

	# Back rows
	_refresh_slot_array(_player_back_slots, board_state.player_back_row)
	_refresh_slot_array(_opp_back_slots, board_state.opponent_back_row)

	# Identity squares
	_player_identity.update_hp(board_state.player_hp, Constants.PLAYER_MAX_HP)
	_opp_identity.update_hp(board_state.opponent_hp, Constants.PLAYER_MAX_HP)

	# Deck counts
	_player_deck.update_count(board_state.player_deck.size())
	_opp_deck.update_count(board_state.opponent_deck.size())

	# Graveyards
	_player_graveyard.update_display(board_state.player_graveyard)
	_opp_graveyard.update_display(board_state.opponent_graveyard)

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

func clear_all_highlights() -> void:
	for slot: CardSlot in _player_front_slots:
		slot.set_highlight("none")
	for slot: CardSlot in _player_back_slots:
		slot.set_highlight("none")
	for slot: CardSlot in _opp_front_slots:
		slot.set_highlight("none")
	for slot: CardSlot in _opp_back_slots:
		slot.set_highlight("none")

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
# Internal helpers
# ---------------------------------------------------------------------------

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

func _on_deck_clicked(p_is_player: bool) -> void:
	deck_clicked.emit(p_is_player)

func _on_graveyard_clicked(p_is_player: bool) -> void:
	graveyard_clicked.emit(p_is_player)
