class_name AccessPoint
extends TerminalInteractable

## Hackable access point. Hold E to hack. Unlocks gates or drops loot.

@export var hack_duration: float = 3.5
@export var reward_type: String = "gate"  # "gate" or "loot"
@export var gate_target_from: int = -1
@export var gate_target_to: int = -1
@export var loot_table: Array[Dictionary] = []  # Each: {"item_id": "x", "quantity": 1}
@export var save_id: String = ""

var _hack_progress: float = 0.0
var _is_hacking: bool = false
var _is_hacked: bool = false

@onready var message_label: Label3D = $MessageLabel
@onready var progress_bg: MeshInstance3D = $ProgressBar/Background
@onready var progress_fill: MeshInstance3D = $ProgressBar/Fill
@onready var progress_bar: Node3D = $ProgressBar
@onready var emissive_panels: Array[MeshInstance3D] = [
	$MeshRoot/PanelFront,
	$MeshRoot/PanelBack,
	$MeshRoot/PanelLeft,
	$MeshRoot/PanelRight,
]


func _ready() -> void:
	super._ready()
	add_to_group("saveable_access_point")
	terminal_type = "access_point"
	prompt_text = "[Hold E] Hack Access Point"
	message_label.visible = false
	_hide_progress_bar()
	_set_emissive_state("locked")


func get_save_id() -> String:
	return save_id


func force_reset() -> void:
	## Reset access point to unhacked state.
	## Used by save/load to reset before applying saved state.
	_is_hacked = false
	_is_hacking = false
	_hack_progress = 0.0
	interaction_enabled = true
	_hide_progress_bar()
	_set_emissive_state("locked")
	prompt_label.visible = false


func force_hacked() -> void:
	## Set AP to hacked state without animation.
	## Used by save/load to restore state.
	_is_hacked = true
	_is_hacking = false
	interaction_enabled = false
	_hide_progress_bar()
	_set_emissive_state("hacked")
	prompt_label.visible = false
	if reward_type == "gate":
		_unlock_gate()


## Override base class input to handle hold-E mechanic.
func _unhandled_input(event: InputEvent) -> void:
	if not is_player_nearby or not interaction_enabled or _is_hacked:
		return
	if event.is_action_pressed("interact"):
		_start_hacking()
	elif event.is_action_released("interact"):
		if _is_hacking:
			_cancel_hacking()


func _physics_process(delta: float) -> void:
	if _is_hacking:
		_hack_progress += delta
		_update_progress_bar()
		if _hack_progress >= hack_duration:
			_complete_hack()


func _on_interaction_cancelled() -> void:
	if _is_hacking:
		_cancel_hacking()


func _start_hacking() -> void:
	_is_hacking = true
	_hack_progress = 0.0
	_show_progress_bar()
	_set_emissive_state("hacking")
	interaction_started.emit(self)


func _cancel_hacking() -> void:
	_is_hacking = false
	_hack_progress = 0.0
	_hide_progress_bar()
	_set_emissive_state("locked")


func _complete_hack() -> void:
	_is_hacking = false
	_is_hacked = true
	_hide_progress_bar()
	_set_emissive_state("hacked")
	interaction_enabled = false
	prompt_label.visible = false

	if reward_type == "gate":
		_unlock_gate()
	elif reward_type == "loot":
		_drop_loot()

	_complete_interaction()

	# Trigger auto-save after hack completes.
	FF27SaveManager.auto_save()


func _unlock_gate() -> void:
	var gates: Array[Node] = get_tree().get_nodes_in_group("hackable_gate")
	for gate: Node in gates:
		if gate.from_cell == gate_target_from and gate.to_cell == gate_target_to:
			gate._open_gate()
			_show_message("Gate Unlocked")
			break


func _drop_loot() -> void:
	if loot_table.is_empty():
		return
	var loot_text: String = "Found:\n"
	for entry: Dictionary in loot_table:
		var item: Dictionary = ItemDatabase.get_item(entry.item_id)
		if item.is_empty():
			continue
		InventoryManager.add_item(entry.item_id, entry.quantity)
		loot_text += "%s x%d\n" % [item.name, entry.quantity]
	_show_message(loot_text.strip_edges())


func _show_message(text: String) -> void:
	message_label.text = text
	message_label.visible = true
	message_label.modulate.a = 1.0

	var tween: Tween = create_tween()
	tween.tween_interval(3.0)
	tween.tween_property(message_label, "modulate:a", 0.0, 1.0)
	tween.tween_callback(func() -> void: message_label.visible = false)


func _show_progress_bar() -> void:
	progress_bar.visible = true
	progress_fill.scale.x = 0.01


func _hide_progress_bar() -> void:
	progress_bar.visible = false


func _update_progress_bar() -> void:
	var ratio: float = clampf(_hack_progress / hack_duration, 0.0, 1.0)
	progress_fill.scale.x = maxf(ratio, 0.01)
	# Offset fill to grow from the left edge
	progress_fill.position.x = -0.5 * (1.0 - ratio)


func _set_emissive_state(state: String) -> void:
	var emissive_shader: Shader = preload("res://ff27/shaders/emissive.gdshader")
	var color: Color
	var energy: float = 2.0
	var pulse_speed: float = 0.0
	var pulse_min: float = 0.7

	match state:
		"locked":
			color = Color(0.8, 0.1, 0.1)
			pulse_speed = 1.0
			pulse_min = 0.5
		"hacking":
			color = Color(0.9, 0.7, 0.1)
			pulse_speed = 4.0
			pulse_min = 0.3
		"hacked":
			color = Color(0.1, 0.8, 0.2)
			energy = 2.5
			pulse_speed = 0.0

	var mat: ShaderMaterial = ShaderMaterial.new()
	mat.shader = emissive_shader
	mat.set_shader_parameter("emission_color", color)
	mat.set_shader_parameter("emission_energy", energy)
	mat.set_shader_parameter("pulse_speed", pulse_speed)
	mat.set_shader_parameter("pulse_min", pulse_min)

	for panel: MeshInstance3D in emissive_panels:
		if panel:
			panel.material_override = mat
