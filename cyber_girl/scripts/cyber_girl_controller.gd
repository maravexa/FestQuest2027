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

const INVENTORY_PANEL_PATH: String = "res://cyber_girl/scenes/inventory_panel.tscn"
const TCG_MAIN_PATH: String = "res://icons_tcg/scenes/tcg_main.tscn"
const FESTQUEST_MAIN_PATH: String = "res://festquest/scenes/festquest_main.tscn"
const SAVE_LOAD_PANEL_PATH: String = "res://cyber_girl/scenes/save_load_panel.tscn"

@onready var _root_panel: PanelContainer = $PanelContainer/SubViewportContainer/SubViewport/CyberGirlMenu
@onready var _content_column: VBoxContainer = $PanelContainer/SubViewportContainer/SubViewport/CyberGirlMenu/CenterContainer/ContentColumn
@onready var _heading_label: Label = $PanelContainer/SubViewportContainer/SubViewport/CyberGirlMenu/CenterContainer/ContentColumn/HeadingLabel
@onready var _build_label: Label = $PanelContainer/SubViewportContainer/SubViewport/CyberGirlMenu/CenterContainer/ContentColumn/BuildLabel
@onready var _inventory_btn: Button = $PanelContainer/SubViewportContainer/SubViewport/CyberGirlMenu/CenterContainer/ContentColumn/InventoryButton
@onready var _icons_tcg_btn: Button = $PanelContainer/SubViewportContainer/SubViewport/CyberGirlMenu/CenterContainer/ContentColumn/IconsTCGButton
@onready var _festquest_btn: Button = $PanelContainer/SubViewportContainer/SubViewport/CyberGirlMenu/CenterContainer/ContentColumn/FestQuestButton
@onready var _datashards_btn: Button = $PanelContainer/SubViewportContainer/SubViewport/CyberGirlMenu/CenterContainer/ContentColumn/DatashardsButton
@onready var _close_btn: Button = $PanelContainer/SubViewportContainer/SubViewport/CyberGirlMenu/CenterContainer/ContentColumn/BackButton
var _save_load_btn: Button

func _ready() -> void:
	_setup_menu_styling()
	_inventory_btn.pressed.connect(_on_inventory_pressed)
	_icons_tcg_btn.pressed.connect(_on_icons_tcg_pressed)
	_festquest_btn.pressed.connect(_on_festquest_pressed)
	_datashards_btn.pressed.connect(_on_datashards_pressed)
	_close_btn.pressed.connect(_on_close_pressed)

	# Add Save/Load button before the Back button.
	_save_load_btn = Button.new()
	_save_load_btn.text = "Save / Load"
	_content_column.add_child(_save_load_btn)
	_content_column.move_child(_save_load_btn, _close_btn.get_index())
	MenuStyle.style_menu_button(_save_load_btn, 22, 350, 50)
	_save_load_btn.pressed.connect(_on_save_load_pressed)

func _setup_menu_styling() -> void:
	# Black background
	MenuStyle.apply_black_background(_root_panel)

	# Heading — large, centered
	MenuStyle.style_heading(_heading_label, "===== CyberGIRL =====", 36)

	# Build number — smaller, right-aligned, dimmed
	_build_label.text = "Build: %s" % Constants.BUILD_VERSION
	_build_label.add_theme_font_size_override("font_size", 12)
	_build_label.add_theme_color_override("font_color", Color(0.5, 0.5, 0.5, 0.8))
	_build_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT

	# Menu buttons — large, uniform width, centered
	for btn: Button in [_inventory_btn, _icons_tcg_btn, _festquest_btn, _datashards_btn, _close_btn]:
		MenuStyle.style_menu_button(btn, 22, 350, 50)

	# Content column spacing
	_content_column.add_theme_constant_override("separation", 12)

# ---------------------------------------------------------------------------
# Button handlers
# ---------------------------------------------------------------------------

func _on_inventory_pressed() -> void:
	GameLayerMgr.push_layer(INVENTORY_PANEL_PATH, {"mode": "inventory"})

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

func _on_save_load_pressed() -> void:
	GameLayerMgr.push_layer(SAVE_LOAD_PANEL_PATH, {"mode": "save_load"})

func _on_close_pressed() -> void:
	GameLayerMgr.close_cyber_girl()
