class_name HarvestableBush
extends Interactable

## A thorn bush that grows berries. Press E to harvest the berries into the
## inventory; the berry meshes vanish and regrow after a cooldown. The visible
## geometry (thorn base + berry spheres) lives in the scene — this script only
## toggles the Berries node and runs the regrow timer.

## Item granted on harvest. Must exist in ItemDatabase.
@export var berry_item_id: String = "red_berries"
## Legacy yield bounds — the yield is now the plant's growth-unit count (see
## _harvest_units), which the prompt previews exactly. Kept only so existing scenes
## that override them still load cleanly.
@export var harvest_min: int = 1
@export var harvest_max: int = 3
## Seconds before the berries grow back after a harvest.
@export var respawn_seconds: float = 60.0

var _has_berries: bool = true
## The single live fade tween for the floating "+N" message, reused per harvest so rapid
## gathering never accumulates one tween per gather.
var _msg_tween: Tween = null

@onready var berries_node: Node3D = $Berries
@onready var message_label: Label3D = $MessageLabel


func _ready() -> void:
	super._ready()
	refresh_harvest_prompt()
	message_label.visible = false


## Track proximity even while the berries are regrowing (interaction disabled), so
## the prompt reappears the instant they're ready without the player stepping out
## and back in. The base class only flags proximity when interaction is enabled.
func _on_body_entered(body: Node3D) -> void:
	if body is CharacterBody3D:
		is_player_nearby = true
		if interaction_enabled:
			refresh_harvest_prompt()
			prompt_label.visible = true


func _on_interact() -> void:
	if not _has_berries:
		return
	# A palm drops its coconuts by SHAKING (they fall from the canopy) rather than vanishing off a tall
	# tree; ordinary bushes harvest in place.
	if has_meta(PalmMeshBuilder.PALM_MESH_META):
		_shake()
	else:
		_harvest()


func _harvest() -> void:
	_has_berries = false
	interaction_enabled = false
	berries_node.visible = false
	prompt_label.visible = false

	# The yield IS the plant's growth-unit count — exactly what the prompt previewed.
	var amount: int = _harvest_units()
	InventoryManager.add_item(berry_item_id, amount)
	_flash_message("+%d %s" % [amount, _item_name()])

	interaction_started.emit(self)
	_complete_interaction()
	_start_regrow_timer()


## Shakes a palm: spawns a falling coconut at each berry's canopy position (they bonk the player or land as
## pickups), clears the canopy berries, then regrows them after the cooldown (reusing the bush timer).
func _shake() -> void:
	_has_berries = false
	interaction_enabled = false
	prompt_label.visible = false
	var world: Node = get_parent()
	for child: Node in berries_node.get_children():
		var m: Node3D = child as Node3D
		if m == null or not m.visible:
			continue
		var faller: PalmFallingCoconut = PalmFallingCoconut.new()
		if world != null:
			world.add_child(faller)
			faller.setup(m.global_position, self, berry_item_id)
	berries_node.visible = false
	_flash_message("Shaken!")
	interaction_started.emit(self)
	_complete_interaction()
	_start_regrow_timer()


func _start_regrow_timer() -> void:
	get_tree().create_timer(respawn_seconds).timeout.connect(_regrow)


func _regrow() -> void:
	_has_berries = true
	interaction_enabled = true
	berries_node.visible = true
	refresh_harvest_prompt()
	if is_player_nearby:
		prompt_label.visible = true


## Rebuilds the prompt so it previews the exact yield ("[E] Harvest Berries (+3)") — a
## promise, not an estimate, since the yield is the unit count. Public so VegetationGrowth
## can refresh the readout when a growth pass resizes this plant.
func refresh_harvest_prompt() -> void:
	if has_meta(PalmMeshBuilder.PALM_MESH_META):
		prompt_text = "[E] Shake Palm"
	else:
		prompt_text = "[E] Harvest %s (+%d)" % [_item_name(), _harvest_units()]
	if prompt_label:
		prompt_label.text = prompt_text


## Yield in whole units, read straight from the plant's size: 50% scale = 1 unit … 500% = 10.
func _harvest_units() -> int:
	return SceneAssetRegistry.growth_units_for(_growth_mult())


## This plant's size multiplier for yield scaling: growth meta (scattered spawns), else
## build-placement scale, else 1.0 (authored default size).
func _growth_mult() -> float:
	if has_meta(SceneAssetRegistry.GROWTH_MULT_META):
		return float(get_meta(SceneAssetRegistry.GROWTH_MULT_META))
	return float(get_meta(&"build_scale_mult", 1.0))


func _item_name() -> String:
	var item: Dictionary = ItemDatabase.get_item(berry_item_id)
	return item.get("name", "Berries")


func _flash_message(text: String) -> void:
	message_label.text = text
	message_label.visible = true
	message_label.modulate.a = 1.0
	if _msg_tween != null and _msg_tween.is_valid():
		_msg_tween.kill()
	_msg_tween = create_tween()
	_msg_tween.tween_interval(1.5)
	_msg_tween.tween_property(message_label, "modulate:a", 0.0, 0.8)
	_msg_tween.tween_callback(func() -> void: message_label.visible = false)
