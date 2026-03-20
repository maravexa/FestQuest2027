## GameboyController — UI controller for the Gameboy overlay.
## Attached to gameboy_overlay.tscn (CanvasLayer root).
## Routes menu button presses to GameLayerMgr.push_layer() calls.
##
## Back-navigation contract:
##   - Every scene pushed via GameLayerMgr must implement setup(context: Dictionary).
##   - Use GameLayerMgr.pop_layer() to go back — never queue_free() yourself.
##   - Never directly reference the parent layer — use signals or autoloads only.
class_name GameboyController
extends CanvasLayer

const TCG_MAIN_PATH: String = "res://icons_tcg/scenes/tcg_main.tscn"

@onready var _menu: Control = $PanelContainer/SubViewportContainer/SubViewport/GameboyMenu
@onready var _icons_tcg_btn: Button = $PanelContainer/SubViewportContainer/SubViewport/GameboyMenu/VBoxContainer/IconsTCGButton
@onready var _festquest_btn: Button = $PanelContainer/SubViewportContainer/SubViewport/GameboyMenu/VBoxContainer/FestQuestButton
@onready var _datashards_btn: Button = $PanelContainer/SubViewportContainer/SubViewport/GameboyMenu/VBoxContainer/DatashardsButton
@onready var _close_btn: Button = $PanelContainer/SubViewportContainer/SubViewport/GameboyMenu/VBoxContainer/CloseButton

func _ready() -> void:
	_icons_tcg_btn.pressed.connect(_on_icons_tcg_pressed)
	_festquest_btn.pressed.connect(_on_festquest_pressed)
	_datashards_btn.pressed.connect(_on_datashards_pressed)
	_close_btn.pressed.connect(_on_close_pressed)

# ---------------------------------------------------------------------------
# Button handlers
# ---------------------------------------------------------------------------

func _on_icons_tcg_pressed() -> void:
	# Full season access from the Gameboy (FF27 context or test harness).
	var filter: Array = [Constants.Season.S25, Constants.Season.S26, Constants.Season.S27]
	var context: Dictionary = {
		"season_filter": filter,
		"mode": "menu",
	}
	GameLayerMgr.push_layer(TCG_MAIN_PATH, context)

func _on_festquest_pressed() -> void:
	push_warning("GameboyController: FestQuest RPG is coming in Phase 6")

func _on_datashards_pressed() -> void:
	push_warning("GameboyController: Datashards are coming in Phase 10")

func _on_close_pressed() -> void:
	GameLayerMgr.close_gameboy()
