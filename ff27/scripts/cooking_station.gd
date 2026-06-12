class_name CookingStation
extends TerminalInteractable

## Cooking station terminal — opens the Cooking Station menu (StationMenu, "cook" mode).
## The overworld controller listens for SignalBus.open_cooking_requested and shows the menu.

@onready var message_label: Label3D = $MessageLabel


func _ready() -> void:
	super._ready()
	terminal_type = "cooking_station"
	prompt_text = "[E] Cooking Station"
	message_label.visible = false


func _on_interact() -> void:
	super._on_interact()
	SignalBus.open_cooking_requested.emit()
	_complete_interaction()
