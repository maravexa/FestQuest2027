class_name QuestNPCDion
extends NPCInteractable

## Quest NPC — Scribe Dion (imperial_clerk, Cell 2).
## Gives compass module on first interaction; gives map module after player visits Cell 8.

var _compass_given: bool = false
var _map_given: bool = false


func _ready() -> void:
	super._ready()
	# Check inventory for already-owned upgrades (handles save/load)
	_compass_given = InventoryManager.has_item("cybergirl_compass_module")
	_map_given = InventoryManager.has_item("cybergirl_map_module")
	_update_prompt()


func _on_interact() -> void:
	if not _compass_given:
		_give_compass()
	elif not _map_given and _can_give_map():
		_give_map()
	else:
		# Normal bark cycle
		super._on_interact()


func _give_compass() -> void:
	_compass_given = true
	InventoryManager.add_item("cybergirl_compass_module", 1)
	_show_bark("Here — I've loaded a compass module onto your CyberGIRL. Should help you navigate the faire. Press M to toggle it.")
	_update_prompt()


func _can_give_map() -> bool:
	var zm_nodes: Array[Node] = get_tree().get_nodes_in_group("zone_manager")
	if zm_nodes.size() > 0:
		return 8 in zm_nodes[0].visited_cells
	return false


func _give_map() -> void:
	_map_given = true
	InventoryManager.add_item("cybergirl_map_module", 1)
	_show_bark("You've been out exploring! I've compiled the survey data into a map module for your CyberGIRL. Press M to cycle through display modes.")
	_update_prompt()


func _update_prompt() -> void:
	if not _compass_given:
		prompt_text = "[E] Talk to Scribe Dion (has something for you)"
	elif not _map_given and _can_give_map():
		prompt_text = "[E] Talk to Scribe Dion (has an upgrade)"
	else:
		prompt_text = "[E] Talk to Scribe Dion"
