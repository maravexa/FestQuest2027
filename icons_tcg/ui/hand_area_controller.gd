## HandAreaController — horizontal row of hand cards below the board.
class_name HandAreaController
extends PanelContainer

signal hand_card_clicked(hand_index: int)
signal hand_card_right_clicked(hand_index: int)
signal hand_card_hovered(hand_index: int)
signal hand_card_hover_exited()

var _hand_container: HBoxContainer = null
var _hand_cards: Array[HandCard] = []
var _selected_index: int = -1

func _ready() -> void:
	_build_ui()

func _build_ui() -> void:
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL

	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = Color(0.133, 0.133, 0.133, 0.5)  # #222222 at 50%
	style.border_color = Color(0.3, 0.3, 0.3, 0.6)
	style.border_width_top = 2
	style.corner_radius_top_left = 6
	style.corner_radius_top_right = 6
	style.content_margin_left = 8
	style.content_margin_right = 8
	style.content_margin_top = 4
	style.content_margin_bottom = 4
	add_theme_stylebox_override("panel", style)

	# Outer margin container for ~5% padding on each side
	var margin: MarginContainer = MarginContainer.new()
	margin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	margin.size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_child(margin)

	_hand_container = HBoxContainer.new()
	_hand_container.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_hand_container.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_hand_container.add_theme_constant_override("separation", 6)
	_hand_container.alignment = BoxContainer.ALIGNMENT_CENTER
	_hand_container.clip_contents = false
	margin.add_child(_hand_container)

# ---------------------------------------------------------------------------
# Public API
# ---------------------------------------------------------------------------

func update_hand(hand: Array[TCGCardInstance], current_phase: Constants.TurnPhase, spawn_points: int) -> void:
	# Clear existing hand cards — remove_child first so the container is empty
	# before the await, preventing duplicates when update_hand() is called twice.
	for child: Node in _hand_container.get_children():
		_hand_container.remove_child(child)
		child.queue_free()
	_hand_cards.clear()
	_selected_index = -1

	if hand.is_empty():
		return

	# Wait one frame so the panel has its final size after becoming visible.
	await get_tree().process_frame

	# Cards fill the available height of the hand panel minus 8px padding (4px top + 4px bottom).
	const CARD_ASPECT_RATIO: float = 5.0 / 7.0  # width / height (standard card)
	var available_height: float = size.y - 8.0
	if available_height <= 10.0:
		available_height = get_viewport_rect().size.y * 0.25 - 8.0
	var card_height: float = available_height
	var card_width: float = card_height * CARD_ASPECT_RATIO

	for i: int in range(hand.size()):
		var card: TCGCardInstance = hand[i]
		var hand_card: HandCard = HandCard.new()
		hand_card.custom_minimum_size = Vector2(card_width, card_height)
		hand_card.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		hand_card.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		_hand_container.add_child(hand_card)
		hand_card.setup(card, i)
		hand_card.hand_card_clicked.connect(_on_card_clicked)
		hand_card.hand_card_right_clicked.connect(_on_card_right_clicked)
		hand_card.hand_card_hovered.connect(_on_card_hovered)
		hand_card.hand_card_hover_exited.connect(_on_card_hover_exited)

		# Dim logic
		var should_dim: bool = false
		if current_phase == Constants.TurnPhase.COMBAT:
			should_dim = true
		elif current_phase == Constants.TurnPhase.PLAY:
			match card.definition.card_class:
				Constants.CardClass.ICON, Constants.CardClass.MINION:
					if card.get_spawn_cost() > spawn_points:
						should_dim = true
		elif current_phase != Constants.TurnPhase.PLAY:
			should_dim = true

		hand_card.set_dimmed(should_dim)
		_hand_cards.append(hand_card)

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
