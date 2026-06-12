class_name HarvestableMushroom
extends Interactable

## A cluster of wild mushrooms that can be gathered. Press E to harvest the cluster
## into the inventory; the mushroom meshes vanish (leaving the bare soil patch) and
## regrow after a cooldown. Mirrors HarvestableFlower / HarvestableBush — the visible
## geometry (soil patch + mushroom caps) lives in the scene and this script only
## toggles the Mushrooms node and runs the regrow timer.

## Item granted on harvest. Must exist in ItemDatabase.
@export var mushroom_item_id: String = "imperial_toadstool"
## Inclusive range of mushrooms yielded per harvest.
@export var harvest_min: int = 1
@export var harvest_max: int = 2
## Seconds before the mushrooms grow back after a harvest.
@export var respawn_seconds: float = 80.0

var _has_mushrooms: bool = true

@onready var mushrooms_node: Node3D = $Mushrooms
@onready var message_label: Label3D = $MessageLabel


func _ready() -> void:
	super._ready()
	prompt_text = "[E] Gather %s" % _item_name()
	message_label.visible = false


## Track proximity even while the mushrooms are regrowing (interaction disabled), so
## the prompt reappears the instant they're ready without the player stepping out and
## back in. The base class only flags proximity when interaction is enabled.
func _on_body_entered(body: Node3D) -> void:
	if body is CharacterBody3D:
		is_player_nearby = true
		if interaction_enabled:
			prompt_label.text = prompt_text
			prompt_label.visible = true


func _on_interact() -> void:
	if not _has_mushrooms:
		return
	_harvest()


func _harvest() -> void:
	_has_mushrooms = false
	interaction_enabled = false
	mushrooms_node.visible = false
	prompt_label.visible = false

	var amount: int = harvest_min if harvest_max <= harvest_min else randi_range(harvest_min, harvest_max)
	# Bigger clusters yield more: scale by the growth multiplier stamped at spawn (and
	# advanced over time by VegetationGrowth), or the build-mode placement scale.
	amount = maxi(1, int(round(float(amount) * _growth_mult())))
	InventoryManager.add_item(mushroom_item_id, amount)
	_flash_message("+%d %s" % [amount, _item_name()])

	interaction_started.emit(self)
	_complete_interaction()
	_start_regrow_timer()


func _start_regrow_timer() -> void:
	get_tree().create_timer(respawn_seconds).timeout.connect(_regrow)


func _regrow() -> void:
	_has_mushrooms = true
	interaction_enabled = true
	mushrooms_node.visible = true
	if is_player_nearby:
		prompt_label.text = prompt_text
		prompt_label.visible = true


## This cluster's size multiplier for yield scaling: growth meta (scattered spawns), else
## build-placement scale, else 1.0 (authored default size).
func _growth_mult() -> float:
	if has_meta(SceneAssetRegistry.GROWTH_MULT_META):
		return float(get_meta(SceneAssetRegistry.GROWTH_MULT_META))
	return float(get_meta(&"build_scale_mult", 1.0))


func _item_name() -> String:
	var item: Dictionary = ItemDatabase.get_item(mushroom_item_id)
	return item.get("name", "Mushrooms")


func _flash_message(text: String) -> void:
	message_label.text = text
	message_label.visible = true
	message_label.modulate.a = 1.0
	var tween: Tween = create_tween()
	tween.tween_interval(1.5)
	tween.tween_property(message_label, "modulate:a", 0.0, 0.8)
	tween.tween_callback(func() -> void: message_label.visible = false)
