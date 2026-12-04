## ZoneManager — tracks the player's current zone cell and emits signals on transitions.
## Overworld-specific; NOT an autoload. Added as a child of the overworld scene root.
## Handles the 5↔4 shortcut unlock when cell 4 is first visited.
class_name ZoneManager
extends Node

signal cell_changed(old_cell_id: int, new_cell_id: int)
signal district_changed(name: String)
signal territory_changed(old_territory: ZoneData.Territory, new_territory: ZoneData.Territory)

var current_cell: int = ZoneData.SPAWN_CELL
var visited_cells: Array[int] = [ZoneData.SPAWN_CELL]
var shortcut_unlocked: bool = false

## The territory the player currently stands in, sampled through ZoneData.territory_at —
## so the Zone painter's repainted borders drive fog / HUD flavour, while cell tracking
## (progression, gates, visits) above stays strictly grid-based. -1 until first sampled.
var _current_territory: int = -1
var _district_name: String = ""

var _player: CharacterBody3D

func _ready() -> void:
	add_to_group("zone_manager")
	# The active map owns the spawn cell; pick it up here (after the map has registered with
	# MapContext in _enter_tree). The member initialisers above seed the built-in default so
	# the value is sane even before this runs.
	current_cell = ZoneData.spawn_cell()
	visited_cells = [current_cell]
	# Resolved through MapContext (falling back to the player group) so the zone manager
	# is not tied to the player being a fixed sibling in the scene tree.
	_player = MapContext.instance.player if MapContext.instance else get_tree().get_first_node_in_group("player") as CharacterBody3D
	if not _player:
		push_warning("ZoneManager: could not find Player node.")
	# Reset zone tracking onto the incoming map's layout when the router swaps maps.
	if MapContext.instance:
		MapContext.instance.map_changed.connect(_on_map_changed)


## A map swap brought in a new layout; reset to its spawn cell and refresh the HUD. The
## player was already reseated by the router, so position-driven tracking resumes correctly.
func _on_map_changed() -> void:
	_district_name = ""
	var new_cells: Dictionary = ZoneData.cells()
	current_cell = ZoneData.spawn_cell()
	visited_cells = [current_cell]
	shortcut_unlocked = false
	_current_territory = -1
	if new_cells.has(current_cell):
		var territory: ZoneData.Territory = new_cells[current_cell].territory
		_current_territory = territory
		territory_changed.emit(territory, territory)
	cell_changed.emit(current_cell, current_cell)

func _physics_process(_delta: float) -> void:
	if not _player:
		return

	var map: OverworldMap = MapContext.instance.active_map if MapContext.instance else null
	if map != null and map.has_method("district_at"):
		var district: String = map.district_at(_player.global_position)
		if district != _district_name:
			_district_name = district
			district_changed.emit(district)
		return
	# Territory flavour (fog, zone HUD) follows the SAMPLED territory — the painted
	# territory mask first, the cell grid where unpainted — so the Zone painter's
	# fine-tuned borders apply the moment the player crosses them.
	var sampled_territory: int = ZoneData.territory_at(_player.global_position)
	if sampled_territory >= 0 and sampled_territory != _current_territory:
		# Territory ids ARE the enum values, so the ints emit cleanly into the typed signal.
		var old_territory: int = _current_territory if _current_territory >= 0 else sampled_territory
		_current_territory = sampled_territory
		territory_changed.emit(old_territory, sampled_territory)

	var detected_cell: int = ZoneData.get_cell_from_position(_player.global_position)
	if detected_cell < 1 or detected_cell > 9:
		return
	if detected_cell == current_cell:
		return

	_on_player_entered_cell(detected_cell)

func _on_player_entered_cell(new_cell: int) -> void:
	var old_cell: int = current_cell

	current_cell = new_cell

	if not visited_cells.has(new_cell):
		visited_cells.append(new_cell)
		if new_cell == 4 and not shortcut_unlocked:
			shortcut_unlocked = true

	cell_changed.emit(old_cell, new_cell)
