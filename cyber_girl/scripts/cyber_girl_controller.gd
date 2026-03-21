## CyberGirlController — UI controller for the CyberGIRL overlay.
## Attached to cyber_girl/scenes/cyber_girl_overlay.tscn (CanvasLayer root).
## Routes menu button presses to GameLayerMgr.push_layer() calls.
##
## Back-navigation contract:
##   - Every scene pushed via GameLayerMgr must implement setup(context: Dictionary).
##   - Use GameLayerMgr.pop_layer() to go back — never queue_free() yourself.
##   - Never directly reference the parent layer — use signals or autoloads only.
class_name CyberGirlController
extends CanvasLayer

const TCG_MAIN_PATH: String = "res://icons_tcg/scenes/tcg_main.tscn"
const FESTQUEST_MAIN_PATH: String = "res://festquest/scenes/festquest_main.tscn"

@onready var _heading_label: Label = $PanelContainer/SubViewportContainer/SubViewport/CyberGirlMenu/VBoxContainer/HeadingLabel
@onready var _build_label: Label = $PanelContainer/SubViewportContainer/SubViewport/CyberGirlMenu/VBoxContainer/BuildLabel
@onready var _icons_tcg_btn: Button = $PanelContainer/SubViewportContainer/SubViewport/CyberGirlMenu/VBoxContainer/IconsTCGButton
@onready var _festquest_btn: Button = $PanelContainer/SubViewportContainer/SubViewport/CyberGirlMenu/VBoxContainer/FestQuestButton
@onready var _datashards_btn: Button = $PanelContainer/SubViewportContainer/SubViewport/CyberGirlMenu/VBoxContainer/DatashardsButton
@onready var _close_btn: Button = $PanelContainer/SubViewportContainer/SubViewport/CyberGirlMenu/VBoxContainer/CloseButton

func _ready() -> void:
	_setup_heading()
	_icons_tcg_btn.pressed.connect(_on_icons_tcg_pressed)
	_festquest_btn.pressed.connect(_on_festquest_pressed)
	_datashards_btn.pressed.connect(_on_datashards_pressed)
	_close_btn.pressed.connect(_on_close_pressed)

func _setup_heading() -> void:
	const BASE_FONT_SIZE: int = 14
	const HEADING_FONT_SIZE: int = BASE_FONT_SIZE * 3

	_heading_label.text = "===== CyberGIRL ====="
	_heading_label.add_theme_font_size_override("font_size", HEADING_FONT_SIZE)
	_heading_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER

	_build_label.text = "Build: %s" % Constants.BUILD_VERSION
	_build_label.add_theme_font_size_override("font_size", BASE_FONT_SIZE)
	_build_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_build_label.add_theme_color_override("font_color", Color(0.5, 0.5, 0.5, 0.8))

	for btn: Button in [_icons_tcg_btn, _festquest_btn, _datashards_btn, _close_btn]:
		btn.add_theme_font_size_override("font_size", HEADING_FONT_SIZE)

# ---------------------------------------------------------------------------
# Button handlers
# ---------------------------------------------------------------------------

func _on_icons_tcg_pressed() -> void:
	# Full season access from the CyberGIRL (FF27 context or test harness).
	var filter: Array = [Constants.Season.S25, Constants.Season.S26, Constants.Season.S27]
	var context: Dictionary = {
		"season_filter": filter,
		"board_theme": "cyber",
		"mode": "menu",
	}
	GameLayerMgr.push_layer(TCG_MAIN_PATH, context)

func _on_festquest_pressed() -> void:
	var season_filter: Array = [Constants.Season.S25]  # Act 1 default. Act 2 adds S26.
	GameLayerMgr.push_layer(
		FESTQUEST_MAIN_PATH,
		{season_filter = season_filter, mode = "festquest"}
	)

func _on_datashards_pressed() -> void:
	push_warning("CyberGirlController: Datashards are coming in Phase 10")

func _on_close_pressed() -> void:
	GameLayerMgr.close_cyber_girl()
