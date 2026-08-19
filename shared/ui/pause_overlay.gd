## PauseOverlay — the shared in-game pause menu for every mini-game play screen.
##
## A dimmed full-screen catcher behind a centered framed panel with Resume / Theme / Quit.
## The host play screen shows it on ESC (and pauses its own gameplay), then reacts to the
## `resumed` / `quit_requested` signals. The "Theme" button opens the Unified Theme Editor at
## the host's play context, so players can restyle the screen they're on. Styled through
## MenuStyle, so it picks up theming automatically once MenuStyle reads from UIThemeMgr.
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

var _context: StringName = &""
## The mini-game id derived from the context prefix (e.g. "tcg_play" → "tcg"), used to scope the
## Settings popup to this game. &"" when the context isn't a managed mini-game (Settings is hidden).
var _game: StringName = &""
var _panel: PanelContainer
var _vbox: VBoxContainer
## Number of host-supplied entries added through add_extra(), so successive extras keep the order
## they were added in rather than stacking in reverse.
var _extra_count: int = 0
var _title_label: Label
var _resume_btn: Button
var _settings_btn: Button
var _theme_btn: Button
var _objects_btn: Button
var _quit_btn: Button
## The per-game Settings popup while it is open (Controls / Audio / Video), else null.
var _settings_popup: MiniGameSettingsPopup = null


func _init() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	# Keep running while the host has paused gameplay (get_tree().paused or a disabled subtree).
	process_mode = Node.PROCESS_MODE_ALWAYS
	mouse_filter = Control.MOUSE_FILTER_IGNORE  # the catcher below decides what to swallow
	_build_ui()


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

	_theme_btn = _make_button(vbox, "Theme")
	_theme_btn.pressed.connect(_on_theme)

	# Dev tool: the shared 3D Object Editor, so it is reachable from every mini-game's pause screen.
	#
	# Hidden in the standalone Icons TCG build. Its export presets exclude ff27/assets, empire_icon/
	# assets, shared/3d/bodies and shared/data/outfits — which is every GLB the project owns — so the
	# pack contains ZERO .glb/.gltf files and the editor opens onto an empty library. A button that
	# can only ever show nothing is worse than no button.
	_objects_btn = _make_button(vbox, "3D Objects")
	_objects_btn.pressed.connect(_on_objects)
	_objects_btn.visible = BuildProfile.has_3d()

	_quit_btn = _make_button(vbox, "Quit")
	MenuStyle.style_exit_button(_quit_btn)
	_quit_btn.pressed.connect(_on_quit)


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
	return control


## Configures the overlay for a play context, an optional quit-button label, and whether the
## Quit button is shown at all (a context with no exit flow can hide Quit).
func setup(context_id: StringName, quit_label: String = "Quit", show_quit: bool = true) -> void:
	_context = context_id
	_quit_btn.text = quit_label
	_quit_btn.visible = show_quit
	# The context's prefix is the mini-game id ("tcg_play" → "tcg"). Show Settings only when that
	# game actually has settings registered, so a context without a settings slice hides the button.
	_game = StringName(str(context_id).get_slice("_", 0))
	_settings_btn.visible = MiniGameSettings.has_game(_game)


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


func _on_theme() -> void:
	ThemeEditor.open_for(_context, self)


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


## Escape resumes. accept_event() consumes it so a host's own Esc handler doesn't also fire.
## (Hosts additionally guard their Esc handler while an overlay is open — see the play
## controllers — which covers the _input phase that runs before this _unhandled_input.)
func _unhandled_input(event: InputEvent) -> void:
	# While the Settings popup is open it consumes Esc itself (in _input, before this runs), so this
	# guard is just belt-and-braces: never resume out from under an open popup.
	if _settings_popup != null and is_instance_valid(_settings_popup):
		return
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_ESCAPE:
		accept_event()
		_on_resume()
