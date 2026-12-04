## MapManager — manages map/compass unlock state and HUD mode cycling.
## Add as a child node of the overworld scene.
extends Node

signal compass_unlocked()
signal minimap_unlocked()
signal hud_mode_changed(mode: int)

# 0 = off, 1 = compass only, 2 = compass + minimap
enum HudMode { OFF = 0, COMPASS_ONLY = 1, COMPASS_AND_MINIMAP = 2 }

var compass_available: bool = false
var minimap_available: bool = false
var current_hud_mode: int = HudMode.OFF


func _ready() -> void:
	add_to_group("map_manager")
	_check_unlocks()
	InventoryManager.item_added.connect(_on_item_added)

	# Register M key input action if not already defined
	if not InputMap.has_action("toggle_map"):
		InputMap.add_action("toggle_map")
		var key: InputEventKey = InputEventKey.new()
		key.keycode = KEY_M
		InputMap.action_add_event("toggle_map", key)


func _check_unlocks() -> void:
	var had_compass: bool = compass_available
	var had_minimap: bool = minimap_available

	compass_available = InventoryManager.has_item("cybergirl_compass_module")
	minimap_available = InventoryManager.has_item("cybergirl_map_module")

	if compass_available and not had_compass:
		current_hud_mode = HudMode.COMPASS_ONLY
		compass_unlocked.emit()
		hud_mode_changed.emit(current_hud_mode)

	if minimap_available and not had_minimap:
		current_hud_mode = HudMode.COMPASS_AND_MINIMAP
		minimap_unlocked.emit()
		hud_mode_changed.emit(current_hud_mode)


func _on_item_added(item_id: String, _quantity: int, _new_total: int) -> void:
	if item_id in ["cybergirl_compass_module", "cybergirl_map_module"]:
		_check_unlocks()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("toggle_map"):
		if MapContext.instance and MapContext.instance.active_map \
				and MapContext.instance.active_map.has_method("open_rochester_map"):
			return # Rochester owns M without changing legacy compass unlock state.
		_cycle_hud_mode()


func _cycle_hud_mode() -> void:
	if not compass_available:
		return

	if minimap_available:
		# off → compass → compass+minimap → off
		current_hud_mode = (current_hud_mode + 1) % 3
	else:
		# off → compass → off
		current_hud_mode = HudMode.OFF if current_hud_mode == HudMode.COMPASS_ONLY else HudMode.COMPASS_ONLY

	hud_mode_changed.emit(current_hud_mode)


func set_hud_mode(mode: int) -> void:
	current_hud_mode = mode
	hud_mode_changed.emit(current_hud_mode)
