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
	size_flags_vertical = Control.SIZE_EXPAND_FILL

	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = Color("#1A1A2E")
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
	_hand_container.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_hand_container.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_hand_container.add_theme_constant_override("separation", 8)
	_hand_container.alignment = BoxContainer.ALIGNMENT_CENTER
	margin.add_child(_hand_container)

# ---------------------------------------------------------------------------
# Public API
# ---------------------------------------------------------------------------

func update_hand(hand: Array[TCGCardInstance], current_phase: Constants.TurnPhase, spawn_points: int) -> void:
	# Clear existing (free ARC wrappers, which also frees their HandCard children)
	for child: Node in _hand_container.get_children():
		child.queue_free()
	_hand_cards.clear()
	_selected_index = -1

	# Update hand container margins to ~5% viewport width on each side
	var viewport_width: float = get_viewport_rect().size.x
	var side_margin: int = int(viewport_width * 0.05)
	var parent_margin: MarginContainer = _hand_container.get_parent() as MarginContainer
	if parent_margin != null:
		parent_margin.add_theme_constant_override("margin_left", side_margin)
		parent_margin.add_theme_constant_override("margin_right", side_margin)

	for i: int in range(hand.size()):
		var card: TCGCardInstance = hand[i]
		var hand_card: HandCard = HandCard.new()
		# Wrap in AspectRatioContainer to enforce 2:3 portrait ratio
		var arc: AspectRatioContainer = AspectRatioContainer.new()
		arc.ratio = 0.667
		arc.stretch_mode = AspectRatioContainer.STRETCH_HEIGHT_CONTROLS_WIDTH
		arc.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		arc.size_flags_vertical = Control.SIZE_EXPAND_FILL
		arc.add_child(hand_card)
		_hand_container.add_child(arc)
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
