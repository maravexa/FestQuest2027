## HandAreaController — horizontal row of hand cards below the board.
class_name HandAreaController
extends PanelContainer

signal hand_card_clicked(hand_index: int)
signal hand_card_right_clicked(hand_index: int)

var _hand_container: HBoxContainer = null
var _hand_cards: Array[HandCard] = []
var _selected_index: int = -1

func _ready() -> void:
	_build_ui()

func _build_ui() -> void:
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	custom_minimum_size = Vector2(0, 80)

	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = Color("#1A1A2E")
	style.set_content_margin_all(4)
	style.set_corner_radius_all(3)
	add_theme_stylebox_override("panel", style)

	_hand_container = HBoxContainer.new()
	_hand_container.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_hand_container.add_theme_constant_override("separation", 3)
	_hand_container.alignment = BoxContainer.ALIGNMENT_CENTER
	add_child(_hand_container)

# ---------------------------------------------------------------------------
# Public API
# ---------------------------------------------------------------------------

func update_hand(hand: Array[TCGCardInstance], current_phase: Constants.TurnPhase, spawn_points: int) -> void:
	# Clear existing
	for card_ui: HandCard in _hand_cards:
		card_ui.queue_free()
	_hand_cards.clear()
	_selected_index = -1

	for i: int in range(hand.size()):
		var card: TCGCardInstance = hand[i]
		var hand_card: HandCard = HandCard.new()
		_hand_container.add_child(hand_card)
		hand_card.setup(card, i)
		hand_card.hand_card_clicked.connect(_on_card_clicked)
		hand_card.hand_card_right_clicked.connect(_on_card_right_clicked)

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

		# Compress hand if exceeding max hand size
		if hand.size() > Constants.MAX_HAND_SIZE:
			hand_card.custom_minimum_size.x = 70
		_hand_cards.append(hand_card)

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
