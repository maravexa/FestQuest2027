## CyberGirlController — CanvasLayer controller for the CyberGIRL overlay.
## Attached to cyber_girl/scenes/cyber_girl_overlay.tscn (CanvasLayer root).
## Handles Q/E/ESC input and delegates all triptych logic to CyberGirlMenu.
##
## Back-navigation contract:
##   - Every scene pushed via GameLayerMgr must implement setup(context: Dictionary).
##   - Use GameLayerMgr.pop_layer() to go back — never queue_free() yourself.
##   - Never directly reference the parent layer — use signals or autoloads only.
class_name CyberGirlController
extends CanvasLayer

@onready var _menu: CyberGirlMenu = $PanelContainer/SubViewportContainer/SubViewport/CyberGirlMenu


func _ready() -> void:
	if GameLayerMgr.has_signal("cyber_girl_opened"):
		GameLayerMgr.cyber_girl_opened.connect(_on_cyber_girl_opened)


func _on_cyber_girl_opened() -> void:
	_menu.open()


func _unhandled_input(event: InputEvent) -> void:
	if not visible:
		return

	if event.is_action_pressed("cybergirl_tab_left"):
		_menu.slide_left()
		get_viewport().set_input_as_handled()

	elif event.is_action_pressed("cybergirl_tab_right"):
		_menu.slide_right()
		get_viewport().set_input_as_handled()

	elif event.is_action_pressed("ui_cancel"):
		_close_cybergirl()
		get_viewport().set_input_as_handled()


func _close_cybergirl() -> void:
	_menu.close_cleanup()
	GameLayerMgr.close_cyber_girl()
