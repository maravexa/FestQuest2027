class_name NormalChest
extends TerminalInteractable

## One-time openable chest. Lid animates open, shows contents, stays open.

@export var contents: PackedStringArray = []

var _is_opened: bool = false
var _lid_tween: Tween

@onready var message_label: Label3D = $MessageLabel
@onready var lid: Node3D = $MeshRoot/Lid
@onready var emissive_lock: MeshInstance3D = $MeshRoot/EmissiveLock


func _ready() -> void:
	super._ready()
	terminal_type = "chest"
	prompt_text = "[E] Open Chest"
	message_label.visible = false


func _on_interact() -> void:
	if _is_opened:
		return
	super._on_interact()
	_open_chest()


func _open_chest() -> void:
	_is_opened = true
	interaction_enabled = false
	prompt_label.visible = false

	# Animate lid open
	if lid:
		_lid_tween = create_tween()
		_lid_tween.tween_property(lid, "rotation_degrees:x", -100.0, 0.5).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_BACK)

	# Turn off emissive lock glow
	if emissive_lock:
		emissive_lock.visible = false

	# Show contents
	_show_contents()
	_complete_interaction()


func _show_contents() -> void:
	if contents.is_empty():
		message_label.text = "Empty..."
	else:
		var text: String = "Found:\n"
		for item: String in contents:
			text += item + "\n"
		message_label.text = text.strip_edges()

	message_label.visible = true
	message_label.modulate.a = 1.0

	var tween: Tween = create_tween()
	tween.tween_interval(3.0)
	tween.tween_property(message_label, "modulate:a", 0.0, 1.0)
	tween.tween_callback(func() -> void: message_label.visible = false)
