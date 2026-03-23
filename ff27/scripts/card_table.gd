class_name CardTable
extends TerminalInteractable

## Card table terminal — stub for future card game integration.

var _message_tween: Tween
@onready var message_label: Label3D = $MessageLabel


func _ready() -> void:
	super._ready()
	terminal_type = "card_table"
	prompt_text = "[E] Card Table"
	message_label.visible = false


func _on_interact() -> void:
	super._on_interact()
	_show_message("Card Table — Coming Soon")


func _show_message(text: String) -> void:
	if _message_tween and _message_tween.is_running():
		_message_tween.kill()

	message_label.text = text
	message_label.visible = true
	message_label.modulate.a = 1.0

	_message_tween = create_tween()
	_message_tween.tween_interval(2.0)
	_message_tween.tween_property(message_label, "modulate:a", 0.0, 0.5)
	_message_tween.tween_callback(func() -> void: message_label.visible = false)
	_complete_interaction()
