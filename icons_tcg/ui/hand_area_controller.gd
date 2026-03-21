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
	style.bg_color = Color(0.08, 0.08, 0.15, 1.0)
	# 5% padding on left and right via content margins
	style.content_margin_left = 0
	style.content_margin_right = 0
	style.content_margin_top = 4
	style.content_margin_bottom = 4
	style.set_corner_radius_all(3)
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
	# Clear existing hand cards
	for child: Node in _hand_container.get_children():
		child.queue_free()
	_hand_cards.clear()
	_selected_index = -1

	# Calculate card width: fit all cards with 8px gaps, capped at 120px each.
	# When 8+ cards are in hand the cards compress proportionally so all remain visible.
	const MAX_CARD_WIDTH: float = 120.0
	const CARD_HEIGHT: float = 130.0
	const GAP: float = 8.0
	var card_count: int = hand.size()
	var available_width: float = _hand_container.size.x
	if available_width <= 0.0:
		# Fall back to viewport width minus ~10% side margins if container not yet laid out
		available_width = get_viewport_rect().size.x * 0.9
	var total_gaps: float = GAP * max(0, card_count - 1)
	var card_width: float = min(MAX_CARD_WIDTH, (available_width - total_gaps) / max(1, card_count))

	for i: int in range(hand.size()):
		var card: TCGCardInstance = hand[i]
		var hand_card: HandCard = HandCard.new()
		hand_card.custom_minimum_size = Vector2(card_width, CARD_HEIGHT)
		hand_card.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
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
