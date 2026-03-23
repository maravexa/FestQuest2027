## OverworldController — orchestrates the FF27 3D overworld.
## Registers as the GameLayerMgr base layer, handles terminal interaction to open CyberGIRL,
## listens for cyber_girl_closed to resume player control, and wires ZoneHUD to ZoneManager.
extends Node

@onready var player: CharacterBody3D = $"../Player"
@onready var terminal: StaticBody3D = $"../Terminal"
@onready var interaction_prompt: Label = $"../UILayer/InteractionPrompt"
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

	terminal.interaction_requested.connect(_on_terminal_interact)
	GameLayerMgr.cyber_girl_closed.connect(_on_cyber_girl_closed)

	# Connect the zone HUD to the zone manager so it receives zone-change signals.
	zone_hud.connect_to_zone_manager(zone_manager)

	interaction_prompt.visible = false
	_setup_interaction_prompt()

func _on_terminal_interact() -> void:
	if _cyber_girl_open:
		return
	_open_cyber_girl()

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
		interaction_prompt.visible = false
		return

	# I key opens CyberGIRL from anywhere in the overworld.
	if Input.is_action_just_pressed("open_inventory"):
		_open_cyber_girl()
		return

	var near_terminal: bool = terminal._player_in_range if terminal else false
	interaction_prompt.visible = near_terminal

	if near_terminal:
		interaction_prompt.text = "Press E \u2014 CyberGIRL"

func _setup_interaction_prompt() -> void:
	interaction_prompt.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	interaction_prompt.anchors_preset = Control.PRESET_CENTER_BOTTOM
	interaction_prompt.offset_top = -60
	interaction_prompt.add_theme_font_size_override("font_size", 18)
	interaction_prompt.add_theme_color_override("font_color", Color(0, 0.8, 0.6))
	interaction_prompt.add_theme_constant_override("outline_size", 3)
	interaction_prompt.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
