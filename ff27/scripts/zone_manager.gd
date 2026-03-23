## ZoneManager — tracks the player's current zone cell and emits signals on transitions.
## Overworld-specific; NOT an autoload. Added as a child of the overworld scene root.
## Handles the 5↔4 shortcut unlock when cell 4 is first visited.
class_name ZoneManager
extends Node

signal cell_changed(old_cell_id: int, new_cell_id: int)
signal territory_changed(old_territory: ZoneData.Territory, new_territory: ZoneData.Territory)

var current_cell: int = ZoneData.SPAWN_CELL
var visited_cells: Array[int] = [ZoneData.SPAWN_CELL]
var shortcut_unlocked: bool = false

var _player: CharacterBody3D

func _ready() -> void:
	add_to_group("zone_manager")
	_player = get_parent().get_node_or_null("Player")
	if not _player:
		push_warning("ZoneManager: could not find Player node in parent scene.")

func _physics_process(_delta: float) -> void:
	if not _player:
		return

	var detected_cell: int = ZoneData.get_cell_from_position(_player.global_position)
	if detected_cell < 1 or detected_cell > 9:
		return
	if detected_cell == current_cell:
		return

	_on_player_entered_cell(detected_cell)

func _on_player_entered_cell(new_cell: int) -> void:
	var old_cell: int = current_cell
	var old_territory: ZoneData.Territory = ZoneData.CELLS[old_cell].territory
	var new_territory: ZoneData.Territory = ZoneData.CELLS[new_cell].territory

	current_cell = new_cell

	if not visited_cells.has(new_cell):
		visited_cells.append(new_cell)
		if new_cell == 4 and not shortcut_unlocked:
			shortcut_unlocked = true

	cell_changed.emit(old_cell, new_cell)

	if new_territory != old_territory:
		territory_changed.emit(old_territory, new_territory)
