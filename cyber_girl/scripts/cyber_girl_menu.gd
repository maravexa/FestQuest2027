## CyberGirlMenu — triptych slide menu for the CyberGIRL overlay.
## Attached to cyber_girl/scenes/cyber_girl_menu.tscn (PanelContainer root).
## Handles panel sliding, tab indicators, boot overlay, and panel population.
## Input (Q/E/ESC) is handled upstream by CyberGirlController on the CanvasLayer.
class_name CyberGirlMenu
extends PanelContainer

const SLIDE_DURATION := 0.15
const BUMP_OVERSHOOT := 20.0
const BUMP_OUT_DURATION := 0.08
const BUMP_BACK_DURATION := 0.12
const TAB_COUNT := 3
const BOOT_DURATION := 0.8

const TCG_MAIN_PATH: StringName = "res://icons_tcg/scenes/tcg_main.tscn"
const FESTQUEST_MAIN_PATH: StringName = "res://festquest/scenes/festquest_main.tscn"
const InventoryScene: PackedScene = preload("res://cyber_girl/scenes/inventory_panel.tscn")
const SaveLoadScene: PackedScene = preload("res://cyber_girl/scenes/save_load_panel.tscn")

var current_tab: int = 1
var is_sliding: bool = false
var panel_width: float
var _active_detail: Control = null

@onready var _clip_container: Control = $MarginContainer/DeviceLayout/ClipContainer
@onready var _panel_strip: HBoxContainer = $MarginContainer/DeviceLayout/ClipContainer/PanelStrip
@onready var _minigames_panel: VBoxContainer = $MarginContainer/DeviceLayout/ClipContainer/PanelStrip/MiniGamesPanel
@onready var _inventory_panel: VBoxContainer = $MarginContainer/DeviceLayout/ClipContainer/PanelStrip/InventoryPanel
@onready var _controls_panel: VBoxContainer = $MarginContainer/DeviceLayout/ClipContainer/PanelStrip/ControlsPanel
@onready var _dot0: ColorRect = $MarginContainer/DeviceLayout/HeaderBar/TabIndicator/Dot0
@onready var _dot1: ColorRect = $MarginContainer/DeviceLayout/HeaderBar/TabIndicator/Dot1
@onready var _dot2: ColorRect = $MarginContainer/DeviceLayout/HeaderBar/TabIndicator/Dot2
@onready var _tab_btn0: Button = $MarginContainer/DeviceLayout/TabBar/Tab0Button
@onready var _tab_btn1: Button = $MarginContainer/DeviceLayout/TabBar/Tab1Button
@onready var _tab_btn2: Button = $MarginContainer/DeviceLayout/TabBar/Tab2Button
@onready var _detail_container: Control = $MarginContainer/DeviceLayout/ClipContainer/DetailContainer
@onready var _tab_bar: HBoxContainer = $MarginContainer/DeviceLayout/TabBar
@onready var _boot_overlay: ColorRect = $BootOverlay
@onready var _boot_label: Label = $BootOverlay/BootCenter/BootVBox/BootLabel
@onready var _boot_progress: ProgressBar = $BootOverlay/BootCenter/BootVBox/BootProgressBar

var _tab_dots: Array
var _tab_buttons: Array

const _BOOT_MESSAGES: Dictionary = {
	"icons_tcg": "LOADING CARD DATABASE...",
	"festquest": "INITIALIZING NEURAL LINK...",
	"inventory_detail": "SYNCING DATASHARD CACHE...",
	"save_load_detail": "ACCESSING SAVE ARCHIVE...",
	"map_detail": "LOADING FESTIVAL GRID...",
	"default": "BOOTING PROGRAM...",
}


func _ready() -> void:
	_tab_dots = [_dot0, _dot1, _dot2]
	_tab_buttons = [_tab_btn0, _tab_btn1, _tab_btn2]

	_apply_device_styling()
	_populate_panels()
	_setup_tab_buttons()

	_boot_overlay.visible = false
	_clip_container.resized.connect(_on_clip_container_resized)

	# Defer layout init so ClipContainer has a valid size after the first layout pass.
	call_deferred("_init_layout")


## Called by CyberGirlController every time CyberGIRL is opened.
func open() -> void:
	current_tab = 1
	_boot_overlay.visible = false
	_close_detail()
	if panel_width > 0.0:
		_panel_strip.position.x = -panel_width
	_update_tab_indicators()


## Public: slide one step left (toward panel 0).
func slide_left() -> void:
	_slide_to_tab(current_tab - 1)


## Public: slide one step right (toward panel 2).
func slide_right() -> void:
	_slide_to_tab(current_tab + 1)


# ---------------------------------------------------------------------------
# Layout init
# ---------------------------------------------------------------------------

func _init_layout() -> void:
	_on_clip_container_resized()


func _on_clip_container_resized() -> void:
	panel_width = _clip_container.size.x
	if panel_width <= 0.0:
		return
	_set_panel_widths()
	_panel_strip.position.x = -current_tab * panel_width


func _set_panel_widths() -> void:
	for panel: VBoxContainer in [_minigames_panel, _inventory_panel, _controls_panel]:
		panel.custom_minimum_size.x = panel_width


# ---------------------------------------------------------------------------
# Slide logic
# ---------------------------------------------------------------------------

func _slide_to_tab(target: int) -> void:
	if target < 0 or target >= TAB_COUNT:
		_play_bump(target < 0)
		return
	if target == current_tab or is_sliding:
		return
	is_sliding = true
	current_tab = target

	var tween := create_tween()
	tween.tween_property(
		_panel_strip, "position:x",
		-current_tab * panel_width,
		SLIDE_DURATION
	).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tween.tween_callback(func() -> void: is_sliding = false)

	_update_tab_indicators()


func _play_bump(is_left: bool) -> void:
	if is_sliding:
		return
	is_sliding = true

	var base_x := -current_tab * panel_width
	var bump_dir := BUMP_OVERSHOOT if is_left else -BUMP_OVERSHOOT

	var tween := create_tween()
	tween.tween_property(
		_panel_strip, "position:x",
		base_x + bump_dir,
		BUMP_OUT_DURATION
	).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tween.tween_property(
		_panel_strip, "position:x",
		base_x,
		BUMP_BACK_DURATION
	).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tween.tween_callback(func() -> void: is_sliding = false)


# ---------------------------------------------------------------------------
# Tab indicators
# ---------------------------------------------------------------------------

func _update_tab_indicators() -> void:
	for i in TAB_COUNT:
		var dot: ColorRect = _tab_dots[i]
		var tab_btn: Button = _tab_buttons[i]
		if i == current_tab:
			dot.scale = Vector2(1.4, 1.4)
			dot.modulate = Color.WHITE
			tab_btn.add_theme_font_size_override("font_size", 14)
			tab_btn.add_theme_color_override("font_color", Color.WHITE)
		else:
			dot.scale = Vector2.ONE
			dot.modulate = Color(0.5, 0.5, 0.5, 0.4)
			tab_btn.add_theme_font_size_override("font_size", 13)
			tab_btn.add_theme_color_override("font_color", Color(0.6, 0.6, 0.6, 0.8))


# ---------------------------------------------------------------------------
# Boot overlay
# ---------------------------------------------------------------------------

func _launch_layer(layer_id: String) -> void:
	_play_boot_sequence(layer_id, func() -> void:
		match layer_id:
			"icons_tcg":
				var filter: Array = [Constants.Season.S25, Constants.Season.S26, Constants.Season.S27]
				GameLayerMgr.push_layer(TCG_MAIN_PATH, {
					"season_filter": filter,
					"board_theme": "cyber",
					"mode": "menu",
				})
			"festquest":
				GameLayerMgr.push_layer(FESTQUEST_MAIN_PATH, {
					"season_filter": [Constants.Season.S25],
					"mode": "festquest",
				})
			_:
				push_warning("CyberGirlMenu: unknown layer_id '%s'" % layer_id)
	)


func _open_detail(detail_id: String) -> void:
	var scene: PackedScene = null

	match detail_id:
		"inventory_detail":
			scene = InventoryScene
		"save_load_detail":
			scene = SaveLoadScene
		_:
			push_warning("CyberGirlMenu: unknown detail_id '%s'" % detail_id)
			return

	_play_boot_sequence(detail_id, func() -> void:
		_show_detail_scene(scene)
	)


func _show_detail_scene(scene: PackedScene) -> void:
	if _active_detail:
		_active_detail.queue_free()
		_active_detail = null

	_active_detail = scene.instantiate()
	_detail_container.add_child(_active_detail)

	if _active_detail is Control:
		_active_detail.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	if "back_callback" in _active_detail:
		_active_detail.back_callback = _close_detail

	_detail_container.visible = true
	_panel_strip.visible = false
	_tab_bar.visible = false


func _close_detail() -> void:
	if _active_detail:
		_active_detail.queue_free()
		_active_detail = null

	_detail_container.visible = false
	_panel_strip.visible = true
	_tab_bar.visible = true


## Called by CyberGirlController before closing so any open detail is cleaned up.
func close_cleanup() -> void:
	_close_detail()


# ---------------------------------------------------------------------------
# Save toast
# ---------------------------------------------------------------------------

func _on_save_pressed() -> void:
	var success: bool = SaveManager.save_game(0)
	if success:
		_show_save_toast("GAME SAVED", Color(0.3, 1.0, 0.6))
	else:
		_show_save_toast("SAVE FAILED", Color(1.0, 0.3, 0.3))


func _show_save_toast(message: String, color: Color = Color(0.3, 1.0, 0.6)) -> void:
	_boot_overlay.visible = true
	_boot_label.text = message
	_boot_label.add_theme_color_override("font_color", color)
	_boot_progress.visible = false
	_boot_overlay.modulate.a = 0.0

	var tween := create_tween()
	tween.tween_property(_boot_overlay, "modulate:a", 1.0, 0.1)
	tween.tween_interval(0.6)
	tween.tween_property(_boot_overlay, "modulate:a", 0.0, 0.2)
	tween.tween_callback(func() -> void:
		_boot_overlay.visible = false
		_boot_progress.visible = true
		_boot_label.add_theme_color_override("font_color", Color(0.3, 1.0, 0.6))
	)


func _play_boot_sequence(context_id: String, on_complete: Callable) -> void:
	_boot_overlay.visible = true
	_boot_overlay.modulate.a = 0.0
	_boot_label.text = _BOOT_MESSAGES.get(context_id, _BOOT_MESSAGES["default"])
	_boot_progress.value = 0.0

	var tween := create_tween()
	tween.tween_property(_boot_overlay, "modulate:a", 1.0, 0.1)
	tween.tween_property(_boot_progress, "value", 100.0, BOOT_DURATION)\
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)
	tween.tween_interval(0.1)
	tween.tween_callback(func() -> void:
		_boot_overlay.visible = false
		on_complete.call()
	)


# ---------------------------------------------------------------------------
# Exit confirmation
# ---------------------------------------------------------------------------

func _show_exit_confirmation() -> void:
	var dialog := ConfirmationDialog.new()
	dialog.dialog_text = "SHUT DOWN CYBERGIRL?\nAll unsaved progress will be lost."
	dialog.ok_button_text = "POWER OFF"
	dialog.cancel_button_text = "CANCEL"
	dialog.confirmed.connect(func() -> void: get_tree().quit())
	dialog.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(dialog)
	dialog.popup_centered()


# ---------------------------------------------------------------------------
# Panel population
# ---------------------------------------------------------------------------

func _populate_panels() -> void:
	_populate_minigames_panel()
	_populate_inventory_panel()
	_populate_controls_panel()


func _populate_minigames_panel() -> void:
	var label := _make_panel_header("Mini-games")
	_minigames_panel.add_child(label)

	var tcg := _make_item("Icons & Minions", "Card game — 172 cards", "TCG",
		Color(0.2, 0.6, 1.0), Color(0.05, 0.15, 0.35))
	tcg.pressed.connect(func() -> void: _launch_layer("icons_tcg"))
	_minigames_panel.add_child(tcg)

	var fq := _make_item("FestQuest 2D", "Side-scrolling JRPG", "RPG",
		Color(0.3, 1.0, 0.5), Color(0.05, 0.25, 0.1))
	fq.pressed.connect(func() -> void: _launch_layer("festquest"))
	_minigames_panel.add_child(fq)

	var td := _make_item("Tower Defense", "Locked — coming soon", "TD",
		Color(0.5, 0.5, 0.5), Color(0.15, 0.15, 0.15))
	td.disabled = true
	_minigames_panel.add_child(td)

	_minigames_panel.add_child(_make_spacer())


func _populate_inventory_panel() -> void:
	var label := _make_panel_header("Inventory")
	_inventory_panel.add_child(label)

	var items: Array[Dictionary] = [
		{"title": "Inventory", "sub": "Items & equipment", "icon": "I",
			"detail": "inventory_detail", "ic": Color(0.9, 0.7, 0.2), "bg": Color(0.25, 0.18, 0.0)},
		{"title": "Datashards", "sub": "Lore fragments", "icon": "D",
			"detail": "datashard_detail", "ic": Color(0.4, 0.8, 1.0), "bg": Color(0.0, 0.15, 0.3)},
		{"title": "Crafting", "sub": "Portable — view only", "icon": "C",
			"detail": "crafting_detail", "ic": Color(0.8, 0.4, 1.0), "bg": Color(0.15, 0.05, 0.25)},
		{"title": "Map", "sub": "Festival grounds", "icon": "M",
			"detail": "map_detail", "ic": Color(0.3, 1.0, 0.6), "bg": Color(0.0, 0.2, 0.1)},
	]
	for entry: Dictionary in items:
		var item := _make_item(entry.title, entry.sub, entry.icon, entry.ic, entry.bg)
		var detail_id: String = entry.detail
		item.pressed.connect(func() -> void: _open_detail(detail_id))
		_inventory_panel.add_child(item)

	_inventory_panel.add_child(_make_spacer())


func _populate_controls_panel() -> void:
	var label := _make_panel_header("Controls")
	_controls_panel.add_child(label)

	var save_item := _make_item("Save", "Write to slot", "S",
		Color(0.3, 1.0, 0.4), Color(0.0, 0.2, 0.05))
	save_item.pressed.connect(_on_save_pressed)
	_controls_panel.add_child(save_item)

	var load_item := _make_item("Load", "Restore from slot", "L",
		Color(0.3, 0.7, 1.0), Color(0.0, 0.1, 0.25))
	load_item.pressed.connect(func() -> void: _open_detail("save_load_detail"))
	_controls_panel.add_child(load_item)

	var settings_item := _make_item("Settings", "Audio, display, controls", "G",
		Color(0.8, 0.8, 0.8), Color(0.18, 0.18, 0.18))
	settings_item.pressed.connect(func() -> void: _open_detail("settings_detail"))
	_controls_panel.add_child(settings_item)

	var power_item := _make_item("Power Off", "Exit to desktop", "X",
		Color(1.0, 0.3, 0.3), Color(0.3, 0.05, 0.05))
	power_item.pressed.connect(func() -> void: _show_exit_confirmation())
	_controls_panel.add_child(power_item)

	_controls_panel.add_child(_make_spacer())


# ---------------------------------------------------------------------------
# Panel helpers
# ---------------------------------------------------------------------------

func _make_panel_header(text: String) -> Label:
	var lbl := Label.new()
	lbl.text = text.to_upper()
	lbl.add_theme_font_size_override("font_size", 11)
	lbl.add_theme_color_override("font_color", Color(0.5, 0.5, 0.6, 0.8))
	lbl.add_theme_constant_override("outline_size", 0)
	return lbl


func _make_item(
	title: String, subtitle: String, icon: String,
	ic: Color, bg: Color
) -> CyberGirlMenuItem:
	var item := CyberGirlMenuItem.new()
	item.title_text = title
	item.subtitle_text = subtitle
	item.icon_text = icon
	item.icon_color = ic
	item.icon_bg_color = bg
	return item


func _make_spacer() -> Control:
	var spacer := Control.new()
	spacer.size_flags_vertical = SIZE_EXPAND_FILL
	return spacer


# ---------------------------------------------------------------------------
# Tab buttons
# ---------------------------------------------------------------------------

func _setup_tab_buttons() -> void:
	_tab_btn0.pressed.connect(func() -> void: _slide_to_tab(0))
	_tab_btn1.pressed.connect(func() -> void: _slide_to_tab(1))
	_tab_btn2.pressed.connect(func() -> void: _slide_to_tab(2))
	_update_tab_indicators()


# ---------------------------------------------------------------------------
# Device styling
# ---------------------------------------------------------------------------

func _apply_device_styling() -> void:
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(0.05, 0.05, 0.08, 1.0)
	bg.border_color = Color(0.2, 0.4, 0.6, 0.6)
	bg.set_border_width_all(1)
	add_theme_stylebox_override("panel", bg)

	# Heading label
	var heading: Label = $MarginContainer/DeviceLayout/HeaderBar/HeadingLabel
	MenuStyle.style_heading(heading, "CyberGIRL", 28)

	# Tab bar hint labels
	var q_hint: Label = $MarginContainer/DeviceLayout/TabBar/QHint
	var e_hint: Label = $MarginContainer/DeviceLayout/TabBar/EHint
	for hint: Label in [q_hint, e_hint]:
		hint.add_theme_font_size_override("font_size", 12)
		hint.add_theme_color_override("font_color", Color(0.4, 0.6, 0.8, 0.7))

	# Tab buttons
	for btn: Button in _tab_buttons:
		btn.add_theme_font_size_override("font_size", 13)
		btn.add_theme_color_override("font_color", Color(0.6, 0.6, 0.6, 0.8))
		btn.add_theme_color_override("font_hover_color", Color.WHITE)
		btn.add_theme_color_override("font_pressed_color", Color(0.8, 0.9, 1.0))

	# Footer hint
	var hint_label: Label = $MarginContainer/DeviceLayout/FooterBar/HintLabel
	hint_label.add_theme_font_size_override("font_size", 11)
	hint_label.add_theme_color_override("font_color", Color(0.35, 0.35, 0.45, 0.7))

	# Boot label
	_boot_label.add_theme_font_size_override("font_size", 14)
	_boot_label.add_theme_color_override("font_color", Color(0.3, 1.0, 0.6))

	# Boot progress bar — style to match device aesthetic
	var pb_style := StyleBoxFlat.new()
	pb_style.bg_color = Color(0.1, 0.6, 0.3, 0.9)
	pb_style.set_corner_radius_all(2)
	_boot_progress.add_theme_stylebox_override("fill", pb_style)
	var pb_bg := StyleBoxFlat.new()
	pb_bg.bg_color = Color(0.05, 0.15, 0.1, 0.8)
	pb_bg.set_corner_radius_all(2)
	_boot_progress.add_theme_stylebox_override("background", pb_bg)
