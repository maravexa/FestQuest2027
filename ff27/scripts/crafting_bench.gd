class_name CraftingBench
extends TerminalInteractable

## Crafting bench terminal — opens the Crafting Station menu (StationMenu, "craft" mode).
## The overworld controller listens for SignalBus.open_crafting_requested and shows the menu.

@onready var message_label: Label3D = $MessageLabel


func _ready() -> void:
	super._ready()
	terminal_type = "crafting_bench"
	prompt_text = "[E] Crafting Bench"
	message_label.visible = false


func _on_interact() -> void:
	super._on_interact()
	SignalBus.open_crafting_requested.emit()
	_complete_interaction()
