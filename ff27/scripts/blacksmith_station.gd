class_name BlacksmithStation
extends TerminalInteractable

## Blacksmith station terminal — opens the Blacksmith forge (BlacksmithEditor in crafting mode), where the
## player assembles weapons from owned components and disassembles gear into components. The overworld
## controller listens for SignalBus.open_blacksmith_requested and shows the forge over the paused world.

@onready var message_label: Label3D = $MessageLabel


func _ready() -> void:
	super._ready()
	terminal_type = "blacksmith"
	prompt_text = "[E] Blacksmith"
	message_label.visible = false


func _on_interact() -> void:
	super._on_interact()
	SignalBus.open_blacksmith_requested.emit()
	_complete_interaction()
