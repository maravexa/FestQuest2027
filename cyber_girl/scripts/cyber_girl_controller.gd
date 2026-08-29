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
	# Esc must reach this fallback even while something has paused the tree (the station-trade
	# flow opens the CyberGIRL over a paused overworld). The layers' own EscapeClosers consume the
	# press first in normal play; this hop only ever acts when nothing deeper did.
	process_mode = Node.PROCESS_MODE_ALWAYS
	if GameLayerMgr.has_signal("cyber_girl_opened"):
		GameLayerMgr.cyber_girl_opened.connect(_on_cyber_girl_opened)


func _on_cyber_girl_opened() -> void:
	_menu.open()


func _unhandled_input(event: InputEvent) -> void:

	# The triptych tab keys (Q / E) only navigate while the bare CyberGIRL menu is showing. When a
	# child layer is pushed on top (e.g. the inventory loadout preview, where Q / E rotate the 3D
	# model) the triptych is hidden — don't slide it underneath, and let the pushed layer own Q / E.
	if _menu != null and _menu.visible:
		if event.is_action_pressed("cybergirl_tab_left"):
			_menu.slide_left()
			get_viewport().set_input_as_handled()
			return
		elif event.is_action_pressed("cybergirl_tab_right"):
			_menu.slide_right()
			get_viewport().set_input_as_handled()
			return

	if event.is_action_pressed("ui_cancel"):
		_go_back_one_level()
		get_viewport().set_input_as_handled()


## Esc goes back exactly one level, mirroring the active screen's Back button rather than
## closing the whole CyberGIRL outright. It first asks the active pushed layer (e.g. Icons TCG)
## to back out one of its own internal screens; if that layer reports it is already at its root
## (or has no such hook), the layer itself is popped off the stack; and only when nothing is
## pushed — i.e. the bare CyberGIRL menu is showing — does the CyberGIRL close to the overworld.
func _go_back_one_level() -> void:
	var active: Node = GameLayerMgr.get_active_layer()
	if active != null and active.has_method("handle_back"):
		var consumed: bool = active.call("handle_back")
		if not consumed:
			GameLayerMgr.pop_layer()
		return
	if GameLayerMgr.get_stack_depth() > 0:
		GameLayerMgr.pop_layer()
		return
	_close_cybergirl()


func _close_cybergirl() -> void:
	_menu.close_cleanup()
	GameLayerMgr.close_cyber_girl()
