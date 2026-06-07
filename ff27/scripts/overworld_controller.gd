## OverworldController — orchestrates the FF27 3D overworld.
## Handles I-key CyberGIRL open/close flow, wires ZoneHUD to ZoneManager,
## and connects auto-save triggers to FF27SaveManager.
extends Node

@export var auto_load_on_start: bool = false

@onready var player: CharacterBody3D = $"../Player"
@onready var zone_manager: ZoneManager = $"../ZoneManager"
@onready var hud: OverworldHUD = $"../OverworldHUD"
@onready var build_mode: BuildModeController = $"../BuildModeController"

var _cyber_girl_open: bool = false

# --- Pause / quit screen ---
# Reuses the Icons & Minions Esc-menu chrome (StyledConfirmDialog: gold-bordered,
# translucent-black panel) so the overworld's pause screen reads identically.
var _pause_layer: CanvasLayer = null
var _pause_dialog: StyledConfirmDialog = null
var _paused: bool = false
var _mouse_mode_before_pause: int = Input.MOUSE_MODE_CAPTURED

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

	# V cycles the camera view playlist: orbit → isometric RTS → full-map birds-eye
	# → orbit (handled in PlayerController).
	if not InputMap.has_action("toggle_camera_mode"):
		InputMap.add_action("toggle_camera_mode")
		var cam_event := InputEventKey.new()
		cam_event.keycode = KEY_V
		InputMap.action_add_event("toggle_camera_mode", cam_event)

	# Register overworld root as the base layer for GameLayerMgr.
	GameLayerMgr.register_base_layer(get_parent())

	GameLayerMgr.cyber_girl_closed.connect(_on_cyber_girl_closed)

	# The map owns the spawn point now; place the persistent player there on start. Runs
	# in _ready (before the first physics frame), so the player is positioned before it
	# moves. The map registers itself with MapContext as it enters the tree.
	_spawn_player_at_map_start()

	# Host CanvasLayer for the pause screen. PROCESS_MODE_ALWAYS so the dialog keeps
	# receiving input while the rest of the tree is paused; a high layer index keeps it
	# above the HUD/compass/loot CanvasLayers.
	_pause_layer = CanvasLayer.new()
	_pause_layer.name = "PauseLayer"
	_pause_layer.layer = 100
	_pause_layer.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(_pause_layer)

	InventoryManager.open_trade_requested.connect(_on_trade_requested)

	# Connect the zone HUD to the zone manager so it receives zone-change signals.
	hud.bind_zone_manager(zone_manager)

	# Connect auto-save triggers to FF27SaveManager.
	zone_manager.cell_changed.connect(func(_old: int, _new: int) -> void: FF27SaveManager.auto_save())

	# Auto-load last save if available and enabled.
	if auto_load_on_start and FF27SaveManager.has_save(FF27SaveManager.AUTO_SAVE_SLOT):
		await get_tree().create_timer(0.5).timeout
		FF27SaveManager.load_game(FF27SaveManager.AUTO_SAVE_SLOT)

## Positions the persistent player at the active map's default spawn. The player node lives
## in the shell (it is reused across maps), while the spawn point travels with the map, so a
## map swap (later) repositions the player through this same path.
func _spawn_player_at_map_start() -> void:
	var active_map: OverworldMap = MapContext.instance.active_map if MapContext.instance else null
	if active_map:
		player.global_transform = active_map.get_default_spawn()
	else:
		push_warning("OverworldController: no active map found; player keeps its scene spawn.")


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


## Escape opens the pause / quit screen. Handled in _input (not _unhandled_input) and
## marked handled so the PlayerController's Esc → mouse-capture toggle never also fires on
## the same press — in the overworld, Escape means "pause".
func _input(event: InputEvent) -> void:
	if not event.is_action_pressed("ui_cancel"):
		return
	# CyberGIRL drives its own Esc handling; while it's open the base layer (and this
	# controller) are disabled, so this is belt-and-suspenders. Build mode owns input
	# while engaged. When already paused, the dialog handles its own Esc (Resume).
	if _cyber_girl_open or _paused:
		return
	if build_mode and build_mode.active:
		return
	get_viewport().set_input_as_handled()
	_open_pause()


## Freezes the world and shows the gold-framed quit dialog (the Icons & Minions Esc-menu
## chrome). Built once, then reused — mirrors card_battle_controller's quit confirmation.
func _open_pause() -> void:
	if _paused:
		return
	_paused = true

	if _pause_dialog == null:
		_pause_dialog = StyledConfirmDialog.new()
		_pause_dialog.process_mode = Node.PROCESS_MODE_ALWAYS
		_pause_dialog.setup(
			"Paused",
			"Quit FestQuest 2027 and return to the desktop?\nYour progress is auto-saved.",
			"Quit to Desktop",
			"Resume"
		)
		_pause_dialog.confirmed.connect(_on_pause_confirmed)
		_pause_dialog.canceled.connect(_on_pause_canceled)
		_pause_layer.add_child(_pause_dialog)

	# Free the cursor so the dialog is clickable, then pause the tree. The dialog (and its
	# host CanvasLayer) are PROCESS_MODE_ALWAYS, so they keep running while paused.
	_mouse_mode_before_pause = Input.mouse_mode
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	get_tree().paused = true
	_pause_dialog.popup()


## Resume button / Escape on the dialog: unpause and restore the prior cursor mode.
func _on_pause_canceled() -> void:
	if not _paused:
		return
	_paused = false
	get_tree().paused = false
	Input.mouse_mode = _mouse_mode_before_pause


## Quit button: the overworld is the game's root scene, so "exit" quits the application.
## Persist progress first, matching the overworld's auto-save-on-leave behaviour.
func _on_pause_confirmed() -> void:
	_paused = false
	get_tree().paused = false
	FF27SaveManager.auto_save()
	get_tree().quit()
