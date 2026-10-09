## PauseOverlay — the shared in-game pause menu for every mini-game play screen.
##
## A dimmed full-screen catcher behind a centered framed panel with Resume / Settings / Help / Quit,
## plus a Dev Settings submenu holding the developer entries (Theme, Particles, 3D Objects) when DEV TOOLS is
## on. The
## host play screen shows it on ESC (and pauses its own gameplay), then reacts to the `resumed` /
## `quit_requested` signals. Styled through MenuStyle, so it picks up theming automatically once
## MenuStyle reads from UIThemeMgr.
##
## Drop-in usage:
##   var pause := PauseOverlay.new()
##   pause.setup(&"tcg_play", "Quit Match")
##   add_child(pause)
##   pause.resumed.connect(_on_pause_resumed)
##   pause.quit_requested.connect(_on_pause_quit)
class_name PauseOverlay
extends Control

signal resumed
signal quit_requested

## The 3D Object Editor, referenced by path rather than by class name. See _on_objects().
const OBJECT_EDITOR_PATH: String = "res://shared/ui/object_editor/object_editor.gd"
const PARTICLE_EDITOR_PATH: String = "res://shared/ui/particle_editor/particle_editor.gd"

## Help readers by mini-game id. Only the card game has one so far — its content is the Icons 101
## hint script — and a context with no entry hides the button rather than opening an empty reader,
## which is why this is a table and not a bool. Adding Icons TD's own help later is one line.
##
## Referenced by PATH, not by class name, for the same reason as OBJECT_EDITOR_PATH: this overlay is
## shared by five mini-game play screens and must not hard-depend on any one layer's code.
const HELP_MENU_PATHS: Dictionary = {
	&"tcg": "res://icons_tcg/ui/help_menu.gd",
}

## Per-game credits screen, resolved by PATH for the same reason HELP_MENU_PATHS is: this overlay is
## shared by five mini-games and must not name a class that lives in one of them.
const CREDITS_SCREEN_PATHS: Dictionary = {
	&"tcg": "res://icons_tcg/ui/about_screen.gd",
}

## Draw order for the whole overlay. Play screens raise their own furniture well above 0 — the Icons
## TCG hand panel sits at z 10 and is anchored across the bottom of the screen — so an overlay left
## at the default z was painted UNDER it and lost its lowest rows, Quit included. The pause menu is
## modal: nothing a play screen owns may draw over it. It stays below ThemeEditor.OVERLAY_Z_INDEX and
## the ObjectEditor's CanvasLayer, both of which open FROM here and must land on top of it.
const OVERLAY_Z_INDEX: int = 500

var _context: StringName = &""
## The mini-game id derived from the context prefix (e.g. "tcg_play" → "tcg"), used to scope the
## Settings popup to this game. &"" when the context isn't a managed mini-game (Settings is hidden).
var _game: StringName = &""
var _panel: PanelContainer
var _vbox: VBoxContainer
## Number of host-supplied entries added through add_extra(), so successive extras keep the order
## they were added in rather than stacking in reverse.
var _extra_count: int = 0
## The host-supplied entries themselves, so the dev submenu can hide them along with the rest of the
## main list. add_extra() hands back arbitrary Controls, not just Buttons, so they are tracked here
## rather than being recognisable by type.
var _extras: Array[Control] = []
var _title_label: Label
var _resume_btn: Button
var _settings_btn: Button
var _help_btn: Button
var _credits_btn: Button
var _dev_btn: Button
var _theme_btn: Button
var _particles_btn: Button
var _objects_btn: Button
var _dev_back_btn: Button
var _quit_btn: Button
## True while the Dev Settings submenu is showing instead of the main list.
var _in_dev_menu: bool = false
## Whether the host wants a Quit row at all (see setup()).
var _show_quit: bool = true
## The per-game Settings popup while it is open (Controls / Audio / Video), else null.
var _settings_popup: MiniGameSettingsPopup = null
## The credits panel while it is open, else null — so a second press cannot stack two of them.
var _credits_screen: Control = null
## The help reader while it is open, else null. Typed loosely because the reader lives in a layer
## this shared overlay must not depend on — see HELP_MENU_PATHS.
var _help_menu: Control = null
var _particle_context: StringName = &"core"
var _particle_cards: Variant = []
var _particle_tile_factory: Callable
var _particle_backdrop_factory: Callable
var _particle_preview_factory: Callable
var _particle_color_texture_factory: Callable


func _init() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	# Keep running while the host has paused gameplay (get_tree().paused or a disabled subtree).
	process_mode = Node.PROCESS_MODE_ALWAYS
	mouse_filter = Control.MOUSE_FILTER_IGNORE  # the catcher below decides what to swallow
	z_index = OVERLAY_Z_INDEX
	_build_ui()


func _ready() -> void:
	# Seed keyboard / controller focus. Godot's directional focus walk only moves from an existing
	# focus owner, and ui_focus_next has no default gamepad binding — so an overlay that opens with
	# nothing focused leaves a pad player able to press exactly one thing: B (ui_cancel, Resume).
	# Deferred so it lands after the first layout pass, matching StyledConfirmDialog.popup().
	_focus_first_entry.call_deferred()


## Puts focus on the first visible entry of whichever list is showing — Resume on the main menu,
## Back on the Dev Settings submenu.
func _focus_first_entry() -> void:
	if not is_inside_tree():
		return
	for child: Node in _vbox.get_children():
		var btn: Button = child as Button
		if btn != null and btn.visible and btn.focus_mode != Control.FOCUS_NONE:
			btn.grab_focus()
			return


func _build_ui() -> void:
	# Dimmed backdrop that swallows clicks so the screen behind stays inert.
	var catcher := ColorRect.new()
	catcher.color = Color(0, 0, 0, 0.55)
	catcher.set_anchors_preset(Control.PRESET_FULL_RECT)
	catcher.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(catcher)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center)

	_panel = PanelContainer.new()
	_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	_panel.custom_minimum_size = Vector2(360, 0)
	MenuStyle.apply_popup_panel(_panel)
	center.add_child(_panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 16)
	_panel.add_child(vbox)
	_vbox = vbox

	_title_label = Label.new()
	_title_label.text = "PAUSED"
	_title_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	UITextStandard.attach(_title_label, UITextStandard.Role.TITLE,
		{"base_size": 28, "color": MenuStyle.POPUP_BORDER_GOLD})
	vbox.add_child(_title_label)

	_resume_btn = _make_button(vbox, "Resume")
	_resume_btn.pressed.connect(_on_resume)

	# Per-game Controls / Audio / Video settings. Hidden until setup() resolves a managed mini-game.
	_settings_btn = _make_button(vbox, "Settings")
	_settings_btn.pressed.connect(_on_settings)
	_settings_btn.visible = false

	# The rules reader: every tutorial hint, browsable without waiting for a lesson to trigger it.
	# Hidden until setup() resolves a mini-game that has one (see HELP_MENU_PATHS).
	_help_btn = _make_button(vbox, "Help")
	_help_btn.pressed.connect(_on_help)
	_help_btn.visible = false

	# The credits roll on its own — no ProfileBar, no About heading, no Version or Licenses panels.
	# Same gating as Help: shown only for a game that has a credits screen to show (see
	# CREDITS_SCREEN_PATHS). A ProfileBar mid-match would offer DECK and SHOP chips that navigate
	# away from a game in progress, which is why this opens the panel rather than the About screen.
	_credits_btn = _make_button(vbox, "Credits")
	_credits_btn.pressed.connect(_on_credits)
	_credits_btn.visible = false

	# Everything below this point is a DEVELOPER entry, reached only through Dev Settings. Theme and
	# 3D Objects are authoring tools, not player-facing options, and a player who opened the pause
	# menu mid-match was being offered both between Resume and Quit. They now live one level down,
	# behind a button that is itself hidden unless DEV TOOLS is enabled in Mods.
	_dev_btn = _make_button(vbox, "Dev Settings")
	_dev_btn.pressed.connect(_set_dev_menu.bind(true))
	_dev_btn.visible = DevTools.is_dev_tools_enabled()

	_theme_btn = _make_button(vbox, "Theme")
	_theme_btn.pressed.connect(_on_theme)
	_particles_btn = _make_button(vbox, "Particles")
	_particles_btn.pressed.connect(_on_particles)

	# Dev tool: the shared 3D Object Editor, so it is reachable from every mini-game's pause screen.
	#
	# Hidden in the standalone Icons TCG build. Its export presets exclude ff27/assets, empire_icon/
	# assets, shared/3d/bodies and shared/data/outfits — which is every GLB the project owns — so the
	# pack contains ZERO .glb/.gltf files and the editor opens onto an empty library. A button that
	# can only ever show nothing is worse than no button.
	_objects_btn = _make_button(vbox, "3D Objects")
	_objects_btn.pressed.connect(_on_objects)

	_dev_back_btn = _make_button(vbox, "Back")
	_dev_back_btn.pressed.connect(_set_dev_menu.bind(false))

	_quit_btn = _make_button(vbox, "Quit")
	MenuStyle.style_exit_button(_quit_btn)
	_quit_btn.pressed.connect(_on_quit)

	_apply_menu_mode()


func _make_button(parent: VBoxContainer, text: String) -> Button:
	var btn := Button.new()
	btn.text = text
	MenuStyle.style_menu_button(btn, 20, 240, 48)
	parent.add_child(btn)
	return btn


## Adds a host-supplied entry to the menu, directly under Resume — the slot for the one or two
## controls a particular match screen needs that the others do not (Icon Arena's third-/first-person
## toggle, Icon Brawl's AI-opponent switch). A Button gets the standard menu-button styling so it
## cannot be told apart from the built-in entries; anything else (a CheckButton, a row) is added as
## given. Returns the control so the caller can keep driving it.
##
## This hook is why the three match screens could stop hand-rolling their own pause menus: what
## actually differed between them was never the panel, the dimmer or the buttons — it was one extra
## control each.
func add_extra(control: Control) -> Control:
	if control == null:
		return null
	var btn: Button = control as Button
	if btn != null:
		MenuStyle.style_menu_button(btn, 20, 240, 48)
	_vbox.add_child(control)
	_vbox.move_child(control, _resume_btn.get_index() + 1 + _extra_count)
	_extra_count += 1
	_extras.append(control)
	_apply_menu_mode()
	return control


## Configures the overlay for a play context, an optional quit-button label, and whether the
## Quit button is shown at all (a context with no exit flow can hide Quit).
func setup(context_id: StringName, quit_label: String = "Quit", show_quit: bool = true,
		particle_context: StringName = &"core", particle_cards: Variant = [],
		particle_tile_factory: Callable = Callable(), particle_backdrop_factory: Callable = Callable(),
		particle_preview_factory: Callable = Callable(), particle_color_texture_factory: Callable = Callable(),
		settings_game: StringName = &"") -> void:
	_context = context_id
	_particle_context = particle_context
	_particle_cards = particle_cards
	_particle_tile_factory = particle_tile_factory
	_particle_backdrop_factory = particle_backdrop_factory
	_particle_preview_factory = particle_preview_factory
	_particle_color_texture_factory = particle_color_texture_factory
	_quit_btn.text = quit_label
	_show_quit = show_quit
	# The context's prefix is the mini-game id ("tcg_play" → "tcg"). Show Settings only when that
	# game actually has settings registered, so a context without a settings slice hides the button.
	_game = settings_game if settings_game != &"" else StringName(str(context_id).get_slice("_", 0))
	# Every row's visibility is decided in one place, so setup() and the submenu swap can never
	# disagree about which list is showing.
	_apply_menu_mode()


## Swaps the panel between the main list and the Dev Settings submenu. One panel, two sets of rows —
## rather than a second modal over the first, which would stack two dimmers over the paused match.
func _set_dev_menu(on: bool) -> void:
	if _in_dev_menu == on:
		return
	_in_dev_menu = on
	_apply_menu_mode()


func _apply_menu_mode() -> void:
	_title_label.text = "DEV SETTINGS" if _in_dev_menu else "PAUSED"
	_resume_btn.visible = not _in_dev_menu
	for extra: Control in _extras:
		if is_instance_valid(extra):
			extra.visible = not _in_dev_menu
	_settings_btn.visible = not _in_dev_menu and MiniGameSettings.has_game(_game)
	_help_btn.visible = not _in_dev_menu and HELP_MENU_PATHS.has(_game)
	_credits_btn.visible = not _in_dev_menu and CREDITS_SCREEN_PATHS.has(_game)
	# Re-read the flag on every swap rather than only at build time, so toggling DEV TOOLS from the
	# Mods menu behind this overlay is reflected without the player having to re-open the pause menu.
	_dev_btn.visible = not _in_dev_menu and DevTools.is_dev_tools_enabled()
	_theme_btn.visible = _in_dev_menu
	_particles_btn.visible = _in_dev_menu
	_objects_btn.visible = _in_dev_menu and BuildProfile.has_3d()
	_dev_back_btn.visible = _in_dev_menu
	_quit_btn.visible = not _in_dev_menu and _show_quit
	# Swapping lists hides whatever was focused (Resume ↔ Back), and a hidden focus owner strands a
	# controller exactly as an unfocused overlay does. Hand focus to the new list's first entry.
	# (Skipped before the overlay is in the tree — the documented usage calls setup() first, and
	# _ready() seeds the initial focus.)
	if is_inside_tree():
		var focused: Control = get_viewport().gui_get_focus_owner()
		if focused == null or not focused.visible:
			_focus_first_entry.call_deferred()


func _on_resume() -> void:
	resumed.emit()
	queue_free()


## Opens the per-game Settings popup (Controls / Audio / Video) over the pause panel, scoped to this
## mini-game. It floats on top of this overlay and runs while the tree is paused; this overlay stays
## underneath. Reuses the existing popup if it is somehow still around.
func _on_settings() -> void:
	if _settings_popup != null and is_instance_valid(_settings_popup):
		return
	var popup := MiniGameSettingsPopup.new()
	popup.closed.connect(func() -> void: _settings_popup = null)
	add_child(popup)
	popup.open(_game)
	_settings_popup = popup


## Opens this game's help reader over the paused match. Like the Theme and 3D Object editors it
## floats on the host's viewport and runs while the tree is paused; this overlay stays underneath.
func _on_help() -> void:
	if _help_menu != null and is_instance_valid(_help_menu):
		return
	var path: String = str(HELP_MENU_PATHS.get(_game, ""))
	if path.is_empty():
		return
	var reader: GDScript = load(path) as GDScript
	if reader == null:
		return
	_help_menu = reader.open_for(self) as Control


## Opens the credits panel alone over the paused match. Loaded by path (never named) so this shared
## overlay carries no dependency on the card game's screens — the same rule _on_help follows.
func _on_credits() -> void:
	if _credits_screen != null and is_instance_valid(_credits_screen):
		return
	var script: GDScript = load(str(CREDITS_SCREEN_PATHS.get(_game, ""))) as GDScript
	if script == null:
		return
	_credits_screen = script.open_credits_for(self) as Control


func _on_theme() -> void:
	ThemeEditor.open_for(_context, self)

func _on_particles() -> void:
	var editor: GDScript = load(PARTICLE_EDITOR_PATH) as GDScript
	if editor != null:
		var cards: Array = _particle_cards.call() if _particle_cards is Callable else _particle_cards
		editor.open_for(self, _particle_context, cards, _particle_tile_factory, _particle_backdrop_factory,
			_particle_preview_factory, _particle_color_texture_factory)


## Opens the shared 3D Object Editor over the paused mini-game (dev tool). It floats on the host's
## viewport like the Theme editor and runs while the tree is paused; this overlay stays underneath.
##
## ObjectEditor is loaded by PATH, not named: it browses GLB rigs through Node3D, and PauseOverlay is
## on the Icons TCG boot path, whose standalone runs on a disable_3d engine template (see
## BuildProfile.has_3d). The button that reaches here is hidden in that build — the editor would have
## no models to browse anyway, since the rigs are excluded from the standalone export.
func _on_objects() -> void:
	if not BuildProfile.has_3d():
		return
	var editor: GDScript = load(OBJECT_EDITOR_PATH) as GDScript
	if editor == null:
		return
	editor.open_for(self)


func _on_quit() -> void:
	quit_requested.emit()
	queue_free()


## Escape resumes — or, inside the Dev Settings submenu, backs out of it, so the key that opened the
## pause menu unwinds it one level at a time instead of dropping straight back into the match.
## accept_event() consumes it so a host's own Esc handler doesn't also fire.
## (Hosts additionally guard their Esc handler while an overlay is open — see the play
## controllers — which covers the _input phase that runs before this _unhandled_input.)
func _unhandled_input(event: InputEvent) -> void:
	# While the Settings popup, the help reader or the credits panel is open it consumes Esc
	# itself, so these guards are belt-and-braces: never resume out from under an open overlay.
	if _settings_popup != null and is_instance_valid(_settings_popup):
		return
	if _help_menu != null and is_instance_valid(_help_menu):
		return
	if _credits_screen != null and is_instance_valid(_credits_screen):
		return
	# ui_cancel rather than a raw KEY_ESCAPE, so a gamepad's B resumes exactly like Esc does.
	if event.is_action_pressed(&"ui_cancel"):
		accept_event()
		if _in_dev_menu:
			_set_dev_menu(false)
			return
		_on_resume()
