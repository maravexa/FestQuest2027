extends HandAreaController
## Dormant compatibility adapter; Original matches use vertical_hand.gd.
## Retains the standard expanding hand, peek/collapse controls, and both END buttons.
const ElementsHandCard = preload("res://mods/iconic_elements/scripts/hand_card.gd")

func _create_hand_card() -> HandCard:
	return ElementsHandCard.new()

func _ready() -> void:
	super._ready()
	_sp_caption_label.text = "QUANTA"
	_end_button.tooltip_text = "End your turn"
	_bar_end_button.tooltip_text = "End your turn"

func set_discard_mode(active: bool) -> void:
	_end_button.text = "P\nI\nC\nK" if active else "E\nN\nD"
	_bar_end_button.text = "DISCARD" if active else "END"
	_end_button.tooltip_text = "Choose a hand card to discard" if active else "End your turn"
	_bar_end_button.tooltip_text = _end_button.tooltip_text

func set_quanta_summary(amount: int, hand_count: int) -> void:
	_bar_sp_label.text = "%d · %d quanta" % [hand_count, amount]
