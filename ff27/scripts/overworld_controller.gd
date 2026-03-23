## OverworldController — orchestrates the FF27 3D overworld.
## Handles I-key CyberGIRL open/close flow and wires ZoneHUD to ZoneManager.
extends Node

@onready var player: CharacterBody3D = $"../Player"
@onready var zone_manager: ZoneManager = $"../ZoneManager"
@onready var zone_hud: ZoneHUD = $"../ZoneHUD"

var _cyber_girl_open: bool = false

func _ready() -> void:
	# Register the interact input action if it doesn't exist yet.
	if not InputMap.has_action("interact"):
		InputMap.add_action("interact")
		var event := InputEventKey.new()
		event.keycode = KEY_E
		InputMap.action_add_event("interact", event)

	# Global shortcut to open CyberGIRL from anywhere in the overworld.
	if not InputMap.has_action("open_inventory"):
		InputMap.add_action("open_inventory")
		var inv_event := InputEventKey.new()
		inv_event.keycode = KEY_I
		InputMap.action_add_event("open_inventory", inv_event)

	# Register overworld root as the base layer for GameLayerMgr.
	GameLayerMgr.register_base_layer(get_parent())

	GameLayerMgr.cyber_girl_closed.connect(_on_cyber_girl_closed)

	# Connect the zone HUD to the zone manager so it receives zone-change signals.
	zone_hud.connect_to_zone_manager(zone_manager)

func _open_cyber_girl() -> void:
	_cyber_girl_open = true

	player.set_input_enabled(false)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

	# GameLayerMgr handles pausing the base layer and showing the overlay.
	GameLayerMgr.open_cyber_girl()

func _on_cyber_girl_closed() -> void:
	if not _cyber_girl_open:
		return

	_cyber_girl_open = false

	# GameLayerMgr already restored our process_mode. Re-enable player input.
	player.set_input_enabled(true)
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

func _process(_delta: float) -> void:
	if _cyber_girl_open:
		return

	# I key opens CyberGIRL from anywhere in the overworld.
	if Input.is_action_just_pressed("open_inventory"):
		_open_cyber_girl()
		return
