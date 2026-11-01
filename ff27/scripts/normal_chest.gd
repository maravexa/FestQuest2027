class_name NormalChest
extends TerminalInteractable

## One-time openable chest. Lid animates open, gives loot to InventoryManager, stays open.

@export var loot_table: Array[Dictionary] = []  # Each: {"item_id": "x", "quantity": 1}
@export var credits_reward: int = 0  # Credits granted on open, in addition to any loot_table items.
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
	var loot_text: String = "Found:\n"
	var any: bool = false

	# Currency reward (e.g. a gold cache) — granted as Credits, the FF27 / shipyard currency.
	if credits_reward > 0:
		CurrencyMgr.add_credits(credits_reward, "Chest reward", "ff27")
		loot_text += "%s Credits\n" % _format_thousands(credits_reward)
		any = true

	for entry: Dictionary in loot_table:
		var item: Dictionary = ItemDatabase.get_item(entry.item_id)
		if item.is_empty():
			continue
		InventoryManager.add_item(entry.item_id, entry.quantity)
		loot_text += "%s x%d\n" % [item.name, entry.quantity]
		any = true

	message_label.text = loot_text.strip_edges() if any else "Empty..."
	message_label.visible = true
	message_label.modulate.a = 1.0

	var tween: Tween = create_tween()
	tween.tween_interval(3.0)
	tween.tween_property(message_label, "modulate:a", 0.0, 1.0)
	tween.tween_callback(func() -> void: message_label.visible = false)


## Groups an integer's digits with commas for the loot readout (55555 -> "55,555").
func _format_thousands(value: int) -> String:
	var digits: String = str(absi(value))
	var out: String = ""
	var c: int = 0
	for idx in range(digits.length() - 1, -1, -1):
		out = digits[idx] + out
		c += 1
		if c % 3 == 0 and idx > 0:
			out = "," + out
	return ("-" + out) if value < 0 else out
