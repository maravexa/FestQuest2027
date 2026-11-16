## EditorTabHost — a full-screen, multi-tab shell that hosts a layer-specific editor (the IconsTD Map
## Editor or the Empire Icon Faction Editor) alongside the shared Icons & Minions Card Editor, plus any
## number of extra layer editors (e.g. the Empire Icon Research Tree Editor).
##
## Replaces the old drop-in CanvasLayer overlay pattern: the layer menus now add this as a full-screen
## child screen (hiding the menu behind it), exactly like their other sub-screens (campaign / level
## select). The primary editor is supplied by the caller and shown in EMBEDDED mode (no backdrop / own
## close button); each extra editor + the Card Editor is built here, also embedded. A tab bar across the
## top switches between them. Close (or the host menu's Esc → handle_back → request_close) emits
## `closed`, and the menu frees the screen and restores itself.
class_name EditorTabHost
extends Control

const CARD_EDITOR_PATH: String = "res://icons_tcg/scenes/card_editor.tscn"

## Emitted when the user asks to leave the editor (Close button, or the menu's request_close()). The
## host menu owns the actual freeing (mirrors the campaign / level-select sub-screen contract).
signal closed

## Set by the caller BEFORE add_child(): the layer-specific primary editor and its tab label.
var primary_editor: Control = null
var primary_label: String = "EDITOR"

## Optional ADDITIONAL embedded editors, shown as their own tabs between the primary editor and the
## Card Editor. Each entry: {"editor": Control, "label": String}. Set by the caller BEFORE add_child().
## Empty (the default) reproduces the original two-tab behavior, so existing callers are unaffected.
var extra_editors: Array = []

## Set by the caller BEFORE add_child(): a factory returning the host game's configured ProfileBar
## (every menu already has one — `_make_profile_bar`). When valid, the bar is mounted on top of the
## editor exactly like every other mini-game screen carries it, its red ✕ becomes the close
## control, and the tab bar drops its own ✕. Left invalid, the tab bar keeps a corner ✕ instead.
var make_profile_bar: Callable = Callable()

## Editor content scale. Dev tools are authored dense — 28 px spinboxes, 12 px captions — so the
## panes render DOUBLED by default: the pane subtree is scaled up and laid out in a
## correspondingly smaller logical space. The tab bar and ProfileBar stay 1:1 (they are already
## sized chrome).
const DEV_UI_SCALE: float = 2.0
var content_scale: float = DEV_UI_SCALE

## The scaled inner host every pane actually lives in (see content_scale).
var _scale_host: Control = null

var _content: Control = null
var _card_editor: Control = null
var _bar: Container = null
var adaptive_tools := false
# Parallel registries of every tab's button + its content control (primary, extras…, card).
var _tab_buttons: Array[Button] = []
var _tab_panes: Array[Control] = []
var _active: int = 0


func _ready() -> void:
	preload("res://shared/ui/overlay_host.gd").own(self)
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	_build_ui()
	if not _tab_panes.is_empty():
		_show_tab(0)


func _build_ui() -> void:
	# Opaque backdrop so the menu behind us never shows through (this is a full screen, not a popup).
	var bg := ColorRect.new()
	bg.color = Color(0.04, 0.05, 0.07, 1.0)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(bg)

	var root := VBoxContainer.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_theme_constant_override("separation", 0)
	add_child(root)

	# Clearance for the ProfileBar overlay (ProfileBar.BAR_BOTTOM = 134), matching the 150 every
	# bar-carrying menu reserves. Only when a bar is actually mounted (see make_profile_bar).
	if make_profile_bar.is_valid():
		var bar_gap := Control.new()
		bar_gap.custom_minimum_size = Vector2(0, 150)
		root.add_child(bar_gap)

	root.add_child(_build_tab_bar())

	_content = Control.new()
	_content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_content.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_content.clip_contents = true
	root.add_child(_content)

	# The panes live in a scaled inner host: rendered at content_scale, laid out in a
	# correspondingly smaller logical rect (Godot's gui transforms input through the scale, so
	# clicks land where they look like they land).
	_scale_host = Control.new()
	_scale_host.position = Vector2.ZERO
	_content.add_child(_scale_host)
	_content.resized.connect(_sync_scale_host)
	_sync_scale_host.call_deferred()

	# Primary editor (embedded), filling the content area. It can reach back into the host (e.g. the
	# Faction Editor's "Edit in Card Editor →" jumps to the Card Editor tab instead of closing).
	if primary_editor != null:
		_add_pane(primary_editor, primary_label)

	# Extra layer editors (embedded), each its own tab.
	for spec: Dictionary in extra_editors:
		var ed: Control = spec.get("editor", null)
		if ed != null:
			_add_pane(ed, String(spec.get("label", "EDITOR")))

	# Card editor (embedded), built from its scene; the right-most tab.
	var scene: PackedScene = load(CARD_EDITOR_PATH)
	if scene != null:
		_card_editor = scene.instantiate()
		_add_pane(_card_editor, "CARD EDITOR")

	# Trailing chrome (spacer keeps the tab buttons left even when no corner ✕ follows).
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_bar.add_child(spacer)

	if make_profile_bar.is_valid():
		# The same top bar every mini-game screen carries, mounted LAST so it draws over the
		# backdrop. Its red ✕ is the close control (confirmed — see request_close).
		var profile_bar: Control = make_profile_bar.call()
		if profile_bar != null:
			profile_bar.set("exit_action", request_close)
			add_child(profile_bar)
	else:
		# No bar to host the ✕ — keep one at the tab bar's far right instead.
		var close := ExitButton.make_square(44)
		close.pressed.connect(request_close)
		_bar.add_child(close)


## Embeds an editor into the content area (hidden), registers its tab button, and wires it back to the
## host. Panes are shown one at a time via _show_tab().
func _add_pane(editor: Control, label: String) -> void:
	_embed(editor)
	editor.visible = false
	_scale_host.add_child(editor)
	if editor.has_method("set_tab_host"):
		editor.set_tab_host(self)

	var idx: int = _tab_panes.size()
	var btn := _make_tab(label)
	btn.pressed.connect(_show_tab.bind(idx))
	_bar.add_child(btn)

	_tab_buttons.append(btn)
	_tab_panes.append(editor)


## Marks an editor as embedded and anchors it to fill the content area.
func _embed(editor: Control) -> void:
	if "embedded" in editor:
		editor.set("embedded", true)
	editor.set_anchors_preset(Control.PRESET_FULL_RECT)


func _build_tab_bar() -> Control:
	var panel := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.07, 0.08, 0.11, 1.0)
	sb.border_color = Color(0.22, 0.25, 0.32)
	sb.border_width_bottom = 2
	sb.content_margin_left = 12
	sb.content_margin_right = 12
	sb.content_margin_top = 8
	sb.content_margin_bottom = 8
	panel.add_theme_stylebox_override("panel", sb)

	_bar = HFlowContainer.new() if adaptive_tools else HBoxContainer.new()
	_bar.add_theme_constant_override("separation", 8)
	panel.add_child(_bar)
	return panel


func _make_tab(text: String) -> Button:
	var btn := Button.new()
	btn.text = text
	MenuStyle.style_menu_button(btn, 18, 180, 40)
	if adaptive_tools:
		preload("res://shared/ui/design/compatibility.gd").action(btn)
		btn.custom_minimum_size.x = 120
	btn.clip_text = true
	return btn


## Switches the visible tab and restyles the tab buttons (active = bright, inactive = dim).
func _show_tab(index: int) -> void:
	if index < 0 or index >= _tab_panes.size():
		return
	_active = index
	for i: int in _tab_panes.size():
		_tab_panes[i].visible = i == index
		_tab_buttons[i].modulate = Color.WHITE if i == index else Color(0.55, 0.55, 0.6)


## Jumps to the Card Editor tab focused on a card — the hand-off target for a layer editor's "Edit in
## Card Editor →" button (replacing the old close-and-reopen-through-the-menu path).
func switch_to_card(card_id: StringName) -> void:
	var idx: int = _tab_panes.find(_card_editor)
	if idx >= 0:
		_show_tab(idx)
	if _card_editor != null and _card_editor.has_method("select_core_card"):
		_card_editor.select_core_card(card_id)


## Fits the scaled pane host to the content rect: rendered at content_scale, laid out at 1/scale.
func _sync_scale_host() -> void:
	if _scale_host == null or _content == null:
		return
	var s: float = maxf(0.5, content_scale)
	_scale_host.scale = Vector2(s, s)
	_scale_host.size = _content.size / s


## Asks to leave the editor — behind a confirmation, because an editor window can hold unsaved
## work and this is one of the three exits that warrant a prompt (leave the game, forfeit a match,
## close an editor). Reached from the ✕ and from the menu's handle_back() on Esc.
func request_close() -> void:
	var dialog := StyledConfirmDialog.new()
	dialog.setup("Close the editor?", "Unsaved changes will be lost.", "Close", "Keep Editing")
	dialog.confirmed.connect(func() -> void: closed.emit())
	add_child(dialog)
	dialog.popup()
