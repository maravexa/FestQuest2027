## OverworldController — orchestrates the FF27 3D overworld.
## Handles I-key CyberGIRL open/close flow, wires ZoneHUD to ZoneManager,
## and connects auto-save triggers to FF27SaveManager.
extends Node

@export var auto_load_on_start: bool = false

@onready var player: CharacterBody3D = $"../Player"
@onready var zone_manager: ZoneManager = $"../ZoneManager"
@onready var zone_hud: ZoneHUD = $"../ZoneHUD"
@onready var build_mode: BuildModeController = $"../BuildModeController"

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

	# V toggles the top-down isometric RTS camera (handled in PlayerController).
	if not InputMap.has_action("toggle_camera_mode"):
		InputMap.add_action("toggle_camera_mode")
		var cam_event := InputEventKey.new()
		cam_event.keycode = KEY_V
		InputMap.action_add_event("toggle_camera_mode", cam_event)

	# Register overworld root as the base layer for GameLayerMgr.
	GameLayerMgr.register_base_layer(get_parent())

	GameLayerMgr.cyber_girl_closed.connect(_on_cyber_girl_closed)

	InventoryManager.open_trade_requested.connect(_on_trade_requested)

	# Connect the zone HUD to the zone manager so it receives zone-change signals.
	zone_hud.connect_to_zone_manager(zone_manager)

	# Connect auto-save triggers to FF27SaveManager.
	zone_manager.cell_changed.connect(func(_old: int, _new: int) -> void: FF27SaveManager.auto_save())

	# Auto-load last save if available and enabled.
	if auto_load_on_start and FF27SaveManager.has_save(FF27SaveManager.AUTO_SAVE_SLOT):
		await get_tree().create_timer(0.5).timeout
		FF27SaveManager.load_game(FF27SaveManager.AUTO_SAVE_SLOT)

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

	# Auto-save when returning to gameplay.
	FF27SaveManager.auto_save()

func _on_trade_requested(shop_id: String, shop_name: String, shop_items: Array) -> void:
	if not _cyber_girl_open:
		_open_cyber_girl()
	await get_tree().process_frame
	await get_tree().process_frame
	GameLayerMgr.push_layer(
		"res://cyber_girl/scenes/inventory_panel.tscn",
		{
			"mode": "trade",
			"shop_id": shop_id,
			"shop_name": shop_name,
			"shop_items": shop_items
		}
	)


func _process(_delta: float) -> void:
	if _cyber_girl_open:
		return

	# Build mode owns mouse + input while engaged — let B exit it before I works.
	if build_mode and build_mode.active:
		return

	# I key opens CyberGIRL from anywhere in the overworld.
	if Input.is_action_just_pressed("open_inventory"):
		_open_cyber_girl()
		return
