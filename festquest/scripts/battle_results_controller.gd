## BattleResultsController — shown after winning any battle.
## Displays doubloons earned and card dropped (if any).
class_name BattleResultsController
extends Control

signal results_acknowledged(was_boss: bool)

@onready var _title_label: Label = $PanelContainer/VBoxContainer/TitleLabel
@onready var _doubloon_label: Label = $PanelContainer/VBoxContainer/DoubloonLabel
@onready var _card_container: HBoxContainer = $PanelContainer/VBoxContainer/CardContainer
@onready var _card_name_label: Label = $PanelContainer/VBoxContainer/CardContainer/CardNameLabel
@onready var _card_rarity_badge: ColorRect = $PanelContainer/VBoxContainer/CardContainer/RarityBadge
@onready var _no_card_label: Label = $PanelContainer/VBoxContainer/NoCardLabel
@onready var _continue_btn: Button = $PanelContainer/VBoxContainer/ContinueButton

var _was_boss: bool = false


func _ready() -> void:
	_continue_btn.pressed.connect(_on_continue_pressed)
	visible = false


## Sets up the results display.
## loot: {doubloons_earned: int, card_dropped: CardDefinition or null}
func setup(loot: Dictionary, is_boss: bool) -> void:
	_was_boss = is_boss
	_title_label.text = "Victory!"

	# Doubloons display
	var doubloons: int = int(loot.get("doubloons_earned", 0))
	_doubloon_label.text = "Doubloons: %s" % CurrencyFormatter.format_doubloons(doubloons)

	# Card display
	var card: CardDefinition = loot.get("card_dropped")
	if card != null:
		_card_container.visible = true
		_no_card_label.visible = false
		_card_name_label.text = "%s [%s]" % [card.card_name, RarityBadge.get_rarity_display_name(card.rarity)]
		_card_rarity_badge.color = RarityBadge.get_rarity_color(card.rarity)
	else:
		_card_container.visible = false
		_no_card_label.visible = true
		_no_card_label.text = "No card dropped."

	visible = true


func _on_continue_pressed() -> void:
	visible = false
	results_acknowledged.emit(_was_boss)
