## CyberGirlMenu — sliding tab menu for the CyberGIRL overlay (the "triptych" pattern,
## now four panels: Games | Mini-games | Inventory | Controls).
## Attached to cyber_girl/scenes/cyber_girl_menu.tscn (PanelContainer root).
## Handles panel sliding, tab indicators, boot overlay, and panel population.
## Input (Q/E/ESC) is handled upstream by CyberGirlController on the CanvasLayer.
class_name CyberGirlMenu
extends PanelContainer

## Theme context for this screen's text roles. CyberGIRL paints its own cyan palette through
## CyberDeckThemeMgr, so every role here is attached with `keep_color` — the role supplies the
## SIZE and outline, the palette keeps supplying the colour. Taking the role's neutral grey would
## turn the whole device off-palette.
const CG_TEXT_CONTEXT: StringName = &"cybergirl"

const SLIDE_DURATION := 0.15
const BUMP_OVERSHOOT := 20.0
const BUMP_OUT_DURATION := 0.08
const BUMP_BACK_DURATION := 0.12
const TAB_COUNT := 4
const BOOT_DURATION := 0.8

const TCG_MAIN_PATH: StringName = "res://icons_tcg/scenes/tcg_main.tscn"

## The Games tab launches the VR RPG games — full overworld maps, booted the same way the
## title screen does it (OverworldBootParams mailbox + a scene change to the overworld shell),
## NOT push_layer (which is only for nested mini-game layers inside the open CyberGIRL).
const OVERWORLD_SCENE_PATH: String = "res://ff27/scenes/overworld.tscn"
## Fixed seed for the Vampirates island so the Games tab always boots the same isles.
const VAMPIRATES_ISLAND_SEED: int = 26

## Non-plugin layers that appear in the MiniGames panel until they migrate to the plugin API.
## Keys must match the layer_id strings passed to _launch_layer().
## (FestQuest 2D was removed from the mini-games menu; IconsTD and Empire Icon are registered
## IMiniGame plugins, so they appear via PluginLoader and need no fallback entry here.)
const _NON_PLUGIN_LAYERS: Dictionary = {}
const InventoryScene: PackedScene      = preload("res://cyber_girl/scenes/inventory_panel.tscn")
const SaveMenuScene: PackedScene       = preload("res://cyber_girl/save_menu/save_menu.tscn")
const DataShardUIScene: PackedScene    = preload("res://cyber_girl/tabs/DataShardUI.tscn")
const ModsScene: PackedScene           = preload("res://cyber_girl/scenes/mods_panel.tscn")
const SettingsScene: PackedScene       = preload("res://cyber_girl/scenes/settings_panel.tscn")
const CraftingHubScene: PackedScene    = preload("res://cyber_girl/scenes/crafting_hub.tscn")

## Screen effect shaders.
const _CleanDigitalShader: Shader = preload("res://cyber_girl/theme/shaders/clean_digital.gdshader")
const _CRTScanlineShader: Shader = preload("res://cyber_girl/theme/shaders/crt_scanline.gdshader")
const _EInkShader: Shader = preload("res://cyber_girl/theme/shaders/e_ink.gdshader")

var current_tab: int = 2
var is_sliding: bool = false
var panel_width: float
var _active_detail: Control = null

@onready var _clip_container: Control = $MarginContainer/DeviceLayout/ClipContainer
@onready var _panel_strip: HBoxContainer = $MarginContainer/DeviceLayout/ClipContainer/PanelStrip
@onready var _games_panel: VBoxContainer = $MarginContainer/DeviceLayout/ClipContainer/PanelStrip/GamesPanel
@onready var _minigames_panel: VBoxContainer = $MarginContainer/DeviceLayout/ClipContainer/PanelStrip/MiniGamesPanel
@onready var _inventory_panel: VBoxContainer = $MarginContainer/DeviceLayout/ClipContainer/PanelStrip/InventoryPanel
@onready var _controls_panel: VBoxContainer = $MarginContainer/DeviceLayout/ClipContainer/PanelStrip/ControlsPanel
@onready var _dot_games: ColorRect = $MarginContainer/DeviceLayout/HeaderBar/TabIndicator/DotGames
@onready var _dot0: ColorRect = $MarginContainer/DeviceLayout/HeaderBar/TabIndicator/Dot0
@onready var _dot1: ColorRect = $MarginContainer/DeviceLayout/HeaderBar/TabIndicator/Dot1
@onready var _dot2: ColorRect = $MarginContainer/DeviceLayout/HeaderBar/TabIndicator/Dot2
@onready var _tab_btn_games: Button = $MarginContainer/DeviceLayout/TabBar/TabGamesButton
@onready var _tab_btn0: Button = $MarginContainer/DeviceLayout/TabBar/Tab0Button
@onready var _tab_btn1: Button = $MarginContainer/DeviceLayout/TabBar/Tab1Button
@onready var _tab_btn2: Button = $MarginContainer/DeviceLayout/TabBar/Tab2Button
@onready var _detail_container: Control = $MarginContainer/DeviceLayout/ClipContainer/DetailContainer
@onready var _tab_bar: HBoxContainer = $MarginContainer/DeviceLayout/TabBar
@onready var _boot_overlay: ColorRect = $BootOverlay
@onready var _boot_label: Label = $BootOverlay/BootCenter/BootVBox/BootLabel
@onready var _boot_progress: ProgressBar = $BootOverlay/BootCenter/BootVBox/BootProgressBar
@onready var _screen_effect_layer: ColorRect = $ScreenEffectLayer

var _tab_dots: Array
var _tab_buttons: Array

## Stored style instances for hot-swap support.
var _device_bg_style: StyleBoxFlat
var _boot_pb_fill_style: StyleBoxFlat
var _boot_pb_bg_style: StyleBoxFlat

## Panel header labels for re-coloring on theme change.
var _panel_header_labels: Array[Label] = []

## Screen effect ShaderMaterial instances, keyed by effect StringName.
var _shader_map: Dictionary = {}

const _BOOT_MESSAGES: Dictionary = {
	"vr_younger_scrolls": "ENTERING VR — THE YOUNGER SCROLLS...",
	"vr_vampirates": "ENTERING VR — VAMPIRATES...",
	"icons_tcg": "LOADING CARD DATABASE...",
	"inventory_detail": "SYNCING DATASHARD CACHE...",
	"datashard_detail": "DECRYPTING LORE FRAGMENTS...",
	"crafting_detail": "SPINNING UP FABRICATION UNITS...",
	"mods_detail": "SCANNING MOD REGISTRY...",
	"settings_detail": "LOADING PREFERENCES...",
	"save_menu": "ACCESSING SAVE ARCHIVE...",
	"map_detail": "LOADING FESTIVAL GRID...",
	"default": "BOOTING PROGRAM...",
}


func _ready() -> void:
	_tab_dots = [_dot_games, _dot0, _dot1, _dot2]
	_tab_buttons = [_tab_btn_games, _tab_btn0, _tab_btn1, _tab_btn2]

	_create_panel_styles()
	_init_screen_effects()
	_populate_panels()
	_setup_tab_buttons()

	_boot_overlay.visible = false
	_clip_container.resized.connect(_on_clip_container_resized)

	# Defer layout init so ClipContainer has a valid size after the first layout pass.
	call_deferred("_init_layout")

	CyberDeckThemeMgr.theme_changed.connect(_apply_theme)
	_apply_theme()

	PluginLoader.plugin_registered.connect(_on_plugin_registered)


## Called by CyberGirlController every time CyberGIRL is opened. Opens on the Inventory tab.
func open() -> void:
	current_tab = 2
	_boot_overlay.visible = false
	_close_detail()
	if panel_width > 0.0:
		_panel_strip.position.x = -current_tab * panel_width
	_update_tab_indicators()


## Public: slide one step left (toward panel 0). No-op while a detail scene is open (its panel strip
## is hidden, and the detail — e.g. the inventory loadout preview — owns Q / E for its own use).
func slide_left() -> void:
	if _active_detail != null:
		return
	_slide_to_tab(current_tab - 1)


## Public: slide one step right (toward the last panel). No-op while a detail scene is open (see slide_left).
func slide_right() -> void:
	if _active_detail != null:
		return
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
	for panel: VBoxContainer in [_games_panel, _minigames_panel, _inventory_panel, _controls_panel]:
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
			dot.modulate = CyberDeckThemeMgr.get_color(&"primary")
			UITextStandard.attach(tab_btn, UITextStandard.Role.HEADER,
				{"keep_color": true, "scale": 1.1, "context": CG_TEXT_CONTEXT})
			tab_btn.add_theme_color_override("font_color", CyberDeckThemeMgr.get_color(&"primary"))
		else:
			dot.scale = Vector2.ONE
			dot.modulate = CyberDeckThemeMgr.get_color(&"faint")
			UITextStandard.attach(tab_btn, UITextStandard.Role.HEADER,
				{"keep_color": true, "context": CG_TEXT_CONTEXT})
			tab_btn.add_theme_color_override("font_color", CyberDeckThemeMgr.get_color(&"dim"))


# ---------------------------------------------------------------------------
# Boot overlay
# ---------------------------------------------------------------------------

func _launch_layer(layer_id: String) -> void:
	_play_boot_sequence(layer_id, func() -> void:
		# Route registered plugins through PluginLoader — their start() handles push_layer().
		var sn_id := StringName(layer_id)
		if PluginLoader.is_registered(sn_id):
			var ctx := GameContext.new()
			# Only the seasons the profile has unlocked: a fresh save launches every mini-game with
			# Season 25 alone, S26 arrives with the Tournament campaign unlock, S27 with the
			# `opensesame` cheat. Typed copy — GameContext.season_filter is an Array[int].
			var seasons: Array[int] = []
			seasons.assign(StatsMgr.get_unlocked_seasons())
			ctx.season_filter = seasons
			ctx.launch_mode = "menu"
			PluginLoader.start_game(sn_id, ctx)
			return
		# Every mini-game is now a registered IMiniGame plugin; any other id is unexpected.
		push_warning("CyberGirlMenu: unknown layer_id '%s'" % layer_id)
	)


func _open_detail(detail_id: String) -> void:
	var scene: PackedScene = null

	match detail_id:
		"inventory_detail":
			scene = InventoryScene
		"save_menu":
			scene = SaveMenuScene
		"datashard_detail":
			scene = DataShardUIScene
		"mods_detail":
			scene = ModsScene
		"settings_detail":
			scene = SettingsScene
		"crafting_detail":
			scene = CraftingHubScene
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
	var dialog := StyledConfirmDialog.new()
	dialog.setup("Power Off", "SHUT DOWN CYBERGIRL?\nAll unsaved progress will be lost.", "POWER OFF", "CANCEL")
	dialog.process_mode = Node.PROCESS_MODE_ALWAYS
	dialog.confirmed.connect(func() -> void: AudioMgr.request_quit())
	dialog.canceled.connect(dialog.queue_free)
	add_child(dialog)
	dialog.popup()


# ---------------------------------------------------------------------------
# Panel population
# ---------------------------------------------------------------------------

func _populate_panels() -> void:
	_populate_games_panel()
	_populate_minigames_panel()
	_populate_inventory_panel()
	_populate_controls_panel()


## The Games tab: the full VR RPG games the FQ meta layer's resident plays from home. Each
## entry boots the overworld shell onto its map — a scene change (the MainMenu pattern), so it
## works identically whether CyberGIRL was opened from the title screen, the FQ apartment, or
## inside a VR game already.
func _populate_games_panel() -> void:
	var label := _make_panel_header("Games")
	_games_panel.add_child(label)

	var scrolls_item := _make_item("The Younger Scrolls", "S25 VR RPG — the festival overworld", "25")
	scrolls_item.pressed.connect(func() -> void:
		_launch_vr_game("vr_younger_scrolls", &"festival"))
	_games_panel.add_child(scrolls_item)

	var vampirates_item := _make_item("Vampirates", "S26 VR RPG — the Crimson Cove isles", "26")
	vampirates_item.pressed.connect(func() -> void:
		_launch_vr_game("vr_vampirates",
				ProceduralMapRegistry.make_island_id(VAMPIRATES_ISLAND_SEED, &"crimson")))
	_games_panel.add_child(vampirates_item)


## Boots a VR RPG game: plays the boot animation, hands the target map to the overworld via
## the OverworldBootParams mailbox, closes the CyberGIRL (which frees this menu — the tree
## reference is captured first), and swaps the root scene to the overworld shell.
func _launch_vr_game(boot_id: String, map_id: StringName) -> void:
	_play_boot_sequence(boot_id, func() -> void:
		var tree: SceneTree = get_tree()
		OverworldBootParams.initial_map_id = map_id
		GameLayerMgr.close_cyber_girl()
		tree.change_scene_to_file(OVERWORLD_SCENE_PATH)
	)


func _populate_minigames_panel() -> void:
	_clear_minigame_entries()

	var label := _make_panel_header("Mini-games")
	_minigames_panel.add_child(label)

	# --- Dynamic: registered IMiniGame plugins ---
	for game_id: StringName in PluginLoader.get_all_game_ids():
		var plugin: IMiniGame = PluginLoader.get_plugin(game_id)
		if plugin == null:
			continue
		_add_minigame_entry(
			str(game_id),
			_get_plugin_display_name(plugin, game_id),
			_get_plugin_description(plugin, game_id),
			_get_plugin_icon_hint(plugin, game_id),
			true
		)

	# --- Static: non-plugin layers (fallback until they migrate) ---
	var registered_ids: Array[StringName] = PluginLoader.get_all_game_ids()
	for layer_id: String in _NON_PLUGIN_LAYERS:
		# Skip if this layer already registered as a plugin (migration overlap guard).
		if StringName(layer_id) in registered_ids:
			continue
		var info: Dictionary = _NON_PLUGIN_LAYERS[layer_id]
		_add_minigame_entry(
			layer_id,
			info["display_name"],
			info["description"],
			info["icon_hint"],
			info["enabled"]
		)


## Clear all children from the MiniGames panel and remove their header labels from tracking.
func _clear_minigame_entries() -> void:
	_panel_header_labels = _panel_header_labels.filter(
		func(lbl: Label) -> bool: return lbl.get_parent() != _minigames_panel
	)
	for child: Node in _minigames_panel.get_children():
		child.free()


## Add one entry to the MiniGames panel using the same node pattern as other panels.
func _add_minigame_entry(layer_id: String, display_name: String,
		description: String, icon_hint: String, enabled: bool) -> void:
	var item := _make_item(display_name, description, icon_hint)
	if enabled:
		item.pressed.connect(func() -> void: _launch_layer(layer_id))
	else:
		item.disabled = true
	_minigames_panel.add_child(item)


## Repopulate when a new plugin registers so hot-loaded mods appear immediately.
func _on_plugin_registered(_game_id: StringName) -> void:
	_populate_minigames_panel()


## Extract display name from plugin with humanized fallback.
func _get_plugin_display_name(plugin: IMiniGame, game_id: StringName) -> String:
	if plugin.has_method("get_display_name"):
		return plugin.call("get_display_name")
	return str(game_id).replace("_", " ").capitalize()


## Extract description from plugin with empty fallback.
func _get_plugin_description(plugin: IMiniGame, _game_id: StringName) -> String:
	if plugin.has_method("get_description"):
		return plugin.call("get_description")
	return ""


## Extract icon hint from plugin with "?" fallback.
func _get_plugin_icon_hint(plugin: IMiniGame, _game_id: StringName) -> String:
	if plugin.has_method("get_icon_hint"):
		return plugin.call("get_icon_hint")
	return "?"


func _populate_inventory_panel() -> void:
	var label := _make_panel_header("Inventory")
	_inventory_panel.add_child(label)

	var items: Array[Dictionary] = [
		{"title": "Inventory", "sub": "Items & equipment", "icon": "I",
			"detail": "inventory_detail"},
		{"title": "Datashards", "sub": "Lore fragments", "icon": "D",
			"detail": "datashard_detail"},
		{"title": "Crafting", "sub": "Craft, cook & script", "icon": "C",
			"detail": "crafting_detail"},
		{"title": "Map", "sub": "Festival grounds", "icon": "M",
			"detail": "map_detail"},
	]
	for entry: Dictionary in items:
		var item := _make_item(entry.title, entry.sub, entry.icon)
		var detail_id: String = entry.detail
		item.pressed.connect(func() -> void: _open_detail(detail_id))
		_inventory_panel.add_child(item)


func _populate_controls_panel() -> void:
	var label := _make_panel_header("Controls")
	_controls_panel.add_child(label)

	var save_load_item := _make_item("Save / Load", "Manage save slots", "S")
	save_load_item.pressed.connect(func() -> void: _open_detail("save_menu"))
	_controls_panel.add_child(save_load_item)

	var settings_item := _make_item("Settings", "Audio, display, controls", "G")
	settings_item.pressed.connect(func() -> void: _open_detail("settings_detail"))
	_controls_panel.add_child(settings_item)

	var mods_item := _make_item("Mods", "Toggles & developer tools", "M")
	mods_item.pressed.connect(func() -> void: _open_detail("mods_detail"))
	_controls_panel.add_child(mods_item)

	var power_item := _make_item("Power Off", "Exit to desktop", "X")
	power_item.is_danger = true
	power_item.pressed.connect(func() -> void: _show_exit_confirmation())
	_controls_panel.add_child(power_item)


# ---------------------------------------------------------------------------
# Panel helpers
# ---------------------------------------------------------------------------

func _make_panel_header(text: String) -> Label:
	var lbl := Label.new()
	lbl.text = text
	UITextStandard.attach(lbl, UITextStandard.Role.SECTION,
		{"keep_color": true, "context": CG_TEXT_CONTEXT})
	lbl.add_theme_color_override("font_color", CyberDeckThemeMgr.get_color(&"dim"))
	_panel_header_labels.append(lbl)
	return lbl


func _make_item(title: String, subtitle: String, icon: String) -> CyberGirlMenuItem:
	var item := CyberGirlMenuItem.new()
	item.title_text = title
	item.subtitle_text = subtitle
	item.icon_text = icon
	item.size_flags_vertical = Control.SIZE_EXPAND_FILL
	return item


# ---------------------------------------------------------------------------
# Tab buttons
# ---------------------------------------------------------------------------

func _setup_tab_buttons() -> void:
	_tab_btn_games.pressed.connect(func() -> void: _slide_to_tab(0))
	_tab_btn0.pressed.connect(func() -> void: _slide_to_tab(1))
	_tab_btn1.pressed.connect(func() -> void: _slide_to_tab(2))
	_tab_btn2.pressed.connect(func() -> void: _slide_to_tab(3))
	_update_tab_indicators()


# ---------------------------------------------------------------------------
# Device styling — create and apply theme
# ---------------------------------------------------------------------------

func _create_panel_styles() -> void:
	## Creates StyleBoxFlat instances attached to UI nodes.
	## Call once from _ready(). Colors are populated by _apply_theme().
	_device_bg_style = StyleBoxFlat.new()
	_device_bg_style.set_border_width_all(1)
	add_theme_stylebox_override("panel", _device_bg_style)

	_boot_pb_fill_style = StyleBoxFlat.new()
	_boot_pb_fill_style.set_corner_radius_all(2)
	_boot_progress.add_theme_stylebox_override("fill", _boot_pb_fill_style)

	_boot_pb_bg_style = StyleBoxFlat.new()
	_boot_pb_bg_style.set_corner_radius_all(2)
	_boot_progress.add_theme_stylebox_override("background", _boot_pb_bg_style)


func _apply_theme() -> void:
	if not _device_bg_style:
		return
	# Panel frame
	_device_bg_style.bg_color = CyberDeckThemeMgr.get_color(&"bg_solid")
	_device_bg_style.border_color = CyberDeckThemeMgr.get_color(&"faint")

	# Boot overlay background
	_boot_overlay.color = CyberDeckThemeMgr.get_color(&"bg_solid")

	# Heading label
	var heading: Label = $MarginContainer/DeviceLayout/HeaderBar/HeadingLabel
	MenuStyle.style_heading(heading, "CyberGIRL", 28)
	heading.add_theme_color_override("font_color", CyberDeckThemeMgr.get_color(&"dim"))

	# Tab bar hint labels
	var q_hint: Label = $MarginContainer/DeviceLayout/TabBar/QHint
	var e_hint: Label = $MarginContainer/DeviceLayout/TabBar/EHint
	for hint: Label in [q_hint, e_hint]:
		UITextStandard.attach(hint, UITextStandard.Role.CAPTION,
			{"keep_color": true, "context": CG_TEXT_CONTEXT})
		hint.add_theme_color_override("font_color", CyberDeckThemeMgr.get_color(&"dim"))

	# Tab buttons (base colors — _update_tab_indicators overwrites active tab)
	for btn: Button in _tab_buttons:
		UITextStandard.attach(btn, UITextStandard.Role.HEADER,
			{"keep_color": true, "context": CG_TEXT_CONTEXT})
		btn.add_theme_color_override("font_color", CyberDeckThemeMgr.get_color(&"dim"))
		btn.add_theme_color_override("font_hover_color", CyberDeckThemeMgr.get_color(&"primary"))
		btn.add_theme_color_override("font_pressed_color", CyberDeckThemeMgr.get_color(&"primary"))

	# Footer hint
	var hint_label: Label = $MarginContainer/DeviceLayout/FooterBar/HintLabel
	UITextStandard.attach(hint_label, UITextStandard.Role.CAPTION,
		{"keep_color": true, "context": CG_TEXT_CONTEXT})
	hint_label.add_theme_color_override("font_color", CyberDeckThemeMgr.get_color(&"dim"))

	# Boot label
	UITextStandard.attach(_boot_label, UITextStandard.Role.DISPLAY,
		{"keep_color": true, "context": CG_TEXT_CONTEXT})
	_boot_label.add_theme_color_override("font_color", CyberDeckThemeMgr.get_color(&"primary"))

	# Boot progress bar
	_boot_pb_fill_style.bg_color = CyberDeckThemeMgr.get_color(&"primary")
	_boot_pb_bg_style.bg_color = CyberDeckThemeMgr.get_color(&"bg_cell")

	# Tab indicators (respects current active tab)
	_update_tab_indicators()

	# Panel section headers
	for lbl: Label in _panel_header_labels:
		lbl.add_theme_color_override("font_color", CyberDeckThemeMgr.get_color(&"dim"))

	# Screen effect (applied last so it's always in sync with color scheme)
	_apply_screen_effect()


# ---------------------------------------------------------------------------
# Screen effects
# ---------------------------------------------------------------------------

func _init_screen_effects() -> void:
	## Build the shader material map once on startup.
	_shader_map[&"clean_digital"] = _create_shader_material(_CleanDigitalShader)
	_shader_map[&"crt_scanline"] = _create_shader_material(_CRTScanlineShader)
	_shader_map[&"e_ink"] = _create_shader_material(_EInkShader)


func _create_shader_material(shader: Shader) -> ShaderMaterial:
	var mat := ShaderMaterial.new()
	mat.shader = shader
	return mat


func _apply_screen_effect() -> void:
	if not _screen_effect_layer or _shader_map.is_empty():
		return
	var effect_id := CyberDeckThemeMgr.get_screen_effect()
	var mat: ShaderMaterial = _shader_map.get(effect_id,
		_shader_map.get(&"clean_digital"))
	_screen_effect_layer.material = mat
