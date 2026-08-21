## HandAreaController — horizontal row of hand cards below the board.
class_name HandAreaController
extends PanelContainer

signal hand_card_clicked(hand_index: int)
signal hand_card_right_clicked(hand_index: int)
signal hand_card_hovered(hand_index: int)
signal hand_card_hover_exited()
## Emitted once the card tiles have actually been rebuilt. update_hand() awaits a frame before it can
## size the cards, so anything holding a reference INTO the hand (the keyboard cursor) has to wait for
## this rather than for update_hand() to return — the tiles do not exist yet when it does.
signal hand_rebuilt()

## Amber, matching the "Spawn Cost" tile in the card summary panel so the same resource is the same
## colour everywhere it is shown.
const SP_COLOR: Color = Color("#FFC23B")

var _hand_container: HBoxContainer = null
var _hand_cards: Array[HandCard] = []
var _selected_index: int = -1
## Spawn-point readout pinned to the far left of the hand, so the number you are spending against
## is in the same glance as the cards you are spending it on.
var _sp_value_label: Label = null
var _sp_caption_label: Label = null
## Monotonic rebuild ticket. update_hand() parks on an `await` before it can size and build the card
## tiles, so two calls landing in the same frame both get past the clear at the top and then BOTH
## build a full row on the far side — leaving a container of 14 tiles for a 7-card hand, the second
## batch a mirror of the first and every one of its `hand_index` values a duplicate of an earlier
## tile's. Clicking one of those mirrors played whatever card sat at the repeated index, and the
## repaint that followed collapsed the row back to 7, reading as several cards vanishing at once.
## Each call takes a ticket; on the far side of the await, a call whose ticket is no longer the
## latest drops out and lets the newest one own the row.
var _rebuild_ticket: int = 0

func _ready() -> void:
	_build_ui()

func _build_ui() -> void:
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL

	# Transparent style — outer _hand_panel already provides the visible panel styling.
	var style: StyleBoxEmpty = StyleBoxEmpty.new()
	add_theme_stylebox_override("panel", style)

	# Row: [SP counter][cards]. The counter is a fixed-width column so the card strip's centring
	# does not shift as the number changes width.
	var row := HBoxContainer.new()
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	row.add_theme_constant_override("separation", 10)
	row.clip_contents = false
	add_child(row)
	row.add_child(_build_sp_counter())

	_hand_container = HBoxContainer.new()
	_hand_container.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_hand_container.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_hand_container.add_theme_constant_override("separation", 6)
	_hand_container.alignment = BoxContainer.ALIGNMENT_CENTER
	_hand_container.clip_contents = false
	row.add_child(_hand_container)

## The far-left spawn-point column: a very large live number over a "SPAWN PTS" caption. Sized to
## fill the height the hand panel already has spare — spawn points are now the only limit on every
## card class, so this is the single most consulted number on the screen. Labelled rather than
## colour-coded alone: the number IS the readout, and the caption says what it counts.
func _build_sp_counter() -> Control:
	var box := VBoxContainer.new()
	box.custom_minimum_size = Vector2(150, 0)
	box.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_theme_constant_override("separation", 0)

	_sp_value_label = Label.new()
	_sp_value_label.text = "0"
	_sp_value_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_sp_value_label.add_theme_font_size_override("font_size", 102)
	_sp_value_label.add_theme_color_override("font_color", SP_COLOR)
	_sp_value_label.add_theme_color_override("font_outline_color", Color.BLACK)
	_sp_value_label.add_theme_constant_override("outline_size", 8)
	box.add_child(_sp_value_label)

	_sp_caption_label = Label.new()
	_sp_caption_label.text = "SPAWN PTS"
	_sp_caption_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_sp_caption_label.add_theme_font_size_override("font_size", 16)
	_sp_caption_label.add_theme_color_override("font_color", Color(0.78, 0.78, 0.84))
	box.add_child(_sp_caption_label)
	return box

## Repaints the spawn-point readout. Dimmed to grey at zero so "nothing left to spend" reads at a
## glance without relying on the colour alone — the number is still the primary channel.
func set_spawn_points(spawn_points: int) -> void:
	if _sp_value_label == null:
		return
	_sp_value_label.text = str(spawn_points)
	_sp_value_label.add_theme_color_override(
		"font_color", SP_COLOR if spawn_points > 0 else Color(0.55, 0.55, 0.6))

# ---------------------------------------------------------------------------
# Public API
# ---------------------------------------------------------------------------

func update_hand(hand: Array[TCGCardInstance], current_phase: Constants.TurnPhase, spawn_points: int) -> void:
	set_spawn_points(spawn_points)
	_rebuild_ticket += 1
	var ticket: int = _rebuild_ticket
	# Clear existing hand cards — remove_child first so the container is empty
	# before the await, so the row is never presented holding tiles for a hand that has moved on.
	for child: Node in _hand_container.get_children():
		_hand_container.remove_child(child)
		child.queue_free()
	_hand_cards.clear()
	_selected_index = -1

	if hand.is_empty():
		hand_rebuilt.emit()
		return

	# Wait one frame so the panel has its final size after becoming visible.
	await get_tree().process_frame

	# Superseded while parked: a later update_hand() has taken the ticket, already cleared the row
	# and will build the current hand itself. Building ours now would append a second batch of tiles
	# to the same container with a second run of hand_index values — the duplicated-hand bug. Bail
	# without emitting hand_rebuilt, since the winning call emits it for the row that survives.
	if ticket != _rebuild_ticket:
		return
	# The battle can be torn down across the await (match end, layer pop).
	if not is_inside_tree() or _hand_container == null or not is_instance_valid(_hand_container):
		return

	# Cards fill the available height of the hand panel minus outer panel padding (2px top + 2px bottom).
	const CARD_ASPECT_RATIO: float = 5.0 / 7.0  # width / height (standard card)
	var available_height: float = size.y - 4.0
	if available_height <= 10.0:
		available_height = get_viewport_rect().size.y * 0.30 - 4.0
	var card_height: float = available_height
	var card_width: float = card_height * CARD_ASPECT_RATIO

	for i: int in range(hand.size()):
		var card: TCGCardInstance = hand[i]
		var hand_card: HandCard = HandCard.new()
		_hand_container.add_child(hand_card)
		# Set size AFTER add_child so _build_ui() (called from _ready()) doesn't overwrite it.
		hand_card.custom_minimum_size = Vector2(card_width, card_height)
		hand_card.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		hand_card.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		hand_card.setup(card, i)
		hand_card.hand_card_clicked.connect(_on_card_clicked)
		hand_card.hand_card_right_clicked.connect(_on_card_right_clicked)
		hand_card.hand_card_hovered.connect(_on_card_hovered)
		hand_card.hand_card_hover_exited.connect(_on_card_hover_exited)

		# Dim logic. PLAY is the only phase a card is ever playable in — COMBAT no longer exists as
		# a separate phase, so anything that is not PLAY dims wholesale.
		var should_dim: bool = current_phase != Constants.TurnPhase.PLAY
		if not should_dim and card.get_spawn_cost() > spawn_points:
			# Gear and Specials spend from the same pool as bodies, so the unaffordable dim applies
			# to every class rather than only to creatures.
			should_dim = true

		hand_card.set_dimmed(should_dim)
		_hand_cards.append(hand_card)

	hand_rebuilt.emit()

## How many card tiles are currently built. Not the same as the logical hand size during the frame
## between update_hand() clearing the row and its await rebuilding it — callers that drive a cursor
## want the tiles that actually exist.
func card_count() -> int:
	return _hand_cards.size()

## The card tile at `hand_index`, for anything that needs to point at it (the keyboard cursor frames
## this control). Null when the index is out of range.
func get_card_control(hand_index: int) -> Control:
	if hand_index >= 0 and hand_index < _hand_cards.size():
		return _hand_cards[hand_index]
	return null

## Returns the global center position of the card at hand_index (for preview positioning).
func get_card_global_position(hand_index: int) -> Vector2:
	if hand_index >= 0 and hand_index < _hand_cards.size():
		return _hand_cards[hand_index].get_global_rect().get_center()
	return Vector2.ZERO

func select_card(index: int) -> void:
	deselect_all()
	_selected_index = index
	if index >= 0 and index < _hand_cards.size():
		_hand_cards[index].set_selected(true)

func deselect_all() -> void:
	_selected_index = -1
	for card_ui: HandCard in _hand_cards:
		card_ui.set_selected(false)

# ---------------------------------------------------------------------------
# Signal routing
# ---------------------------------------------------------------------------

func _on_card_clicked(hand_index: int) -> void:
	hand_card_clicked.emit(hand_index)

func _on_card_right_clicked(hand_index: int) -> void:
	hand_card_right_clicked.emit(hand_index)

func _on_card_hovered(hand_index: int) -> void:
	hand_card_hovered.emit(hand_index)

func _on_card_hover_exited() -> void:
	hand_card_hover_exited.emit()
