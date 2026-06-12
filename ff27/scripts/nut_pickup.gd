class_name NutPickup
extends Interactable

## A small pile of nuts dropped near a fully grown tall tree (VegetationGrowth spawns
## these). Press E to gather the whole pile into the inventory — unlike the harvestable
## plants this is a one-shot pickup: it never regrows, it just disappears. An untouched
## pile despawns on its own after a while so the ground never accumulates clutter.

## Item granted on pickup. Must exist in ItemDatabase.
@export var item_id: String = "nuts"
## How many items the pile grants.
@export var amount: int = 2
## Seconds before an ungathered pile quietly despawns (~2 day/night cycles at the
## default 600 s cycle). 0 disables the despawn.
@export var despawn_seconds: float = 1200.0


func _ready() -> void:
	super._ready()
	prompt_text = "[E] Gather %s (+%d)" % [_item_name(), amount]
	if despawn_seconds > 0.0:
		# The timer's callable auto-disconnects if the pile is gathered (freed) first.
		get_tree().create_timer(despawn_seconds).timeout.connect(queue_free)


func _on_interact() -> void:
	InventoryManager.add_item(item_id, amount)
	interaction_started.emit(self)
	_complete_interaction()
	queue_free()


func _item_name() -> String:
	var item: Dictionary = ItemDatabase.get_item(item_id)
	return item.get("name", "Nuts")
