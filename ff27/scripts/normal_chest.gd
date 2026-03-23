class_name NormalChest
extends TerminalInteractable

## One-time openable chest. Lid animates open, gives loot to InventoryManager, stays open.

@export var loot_table: Array[Dictionary] = []  # Each: {"item_id": "x", "quantity": 1}
@export var save_id: String = ""

var _is_opened: bool = false
var _lid_tween: Tween

@onready var message_label: Label3D = $MessageLabel
@onready var lid: Node3D = $MeshRoot/Lid
@onready var emissive_lock: MeshInstance3D = $MeshRoot/EmissiveLock


func _ready() -> void:
	super._ready()
	add_to_group("saveable_chest")
	terminal_type = "chest"
	prompt_text = "[E] Open Chest"
	message_label.visible = false


func get_save_id() -> String:
	return save_id


func force_closed() -> void:
	## Reset chest to closed/unopened state.
	## Used by save/load to reset before applying saved state.
	_is_opened = false
	interaction_enabled = true
	if lid:
		lid.rotation_degrees.x = 0.0
	if emissive_lock:
		emissive_lock.visible = true
	prompt_label.visible = false


func force_open() -> void:
	## Set chest to opened state without animation or loot drop.
	## Used by save/load to restore state.
	_is_opened = true
	interaction_enabled = false
	if lid:
		lid.rotation_degrees.x = -100.0
	if emissive_lock:
		emissive_lock.visible = false
	prompt_label.visible = false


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

	_give_loot()
	_complete_interaction()

	# Trigger auto-save after chest loot is added to inventory.
	FF27SaveManager.auto_save()


func _give_loot() -> void:
	if loot_table.is_empty():
		message_label.text = "Empty..."
		message_label.visible = true
		message_label.modulate.a = 1.0
		var tween: Tween = create_tween()
		tween.tween_interval(3.0)
		tween.tween_property(message_label, "modulate:a", 0.0, 1.0)
		tween.tween_callback(func() -> void: message_label.visible = false)
		return

	var loot_text: String = "Found:\n"
	for entry: Dictionary in loot_table:
		var item: Dictionary = ItemDatabase.get_item(entry.item_id)
		if item.is_empty():
			continue
		InventoryManager.add_item(entry.item_id, entry.quantity)
		loot_text += "%s x%d\n" % [item.name, entry.quantity]

	message_label.text = loot_text.strip_edges()
	message_label.visible = true
	message_label.modulate.a = 1.0

	var tween: Tween = create_tween()
	tween.tween_interval(3.0)
	tween.tween_property(message_label, "modulate:a", 0.0, 1.0)
	tween.tween_callback(func() -> void: message_label.visible = false)
