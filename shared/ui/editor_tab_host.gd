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

var _content: Control = null
var _card_editor: Control = null
var _bar: HBoxContainer = null
# Parallel registries of every tab's button + its content control (primary, extras…, card).
var _tab_buttons: Array[Button] = []
var _tab_panes: Array[Control] = []
var _active: int = 0


func _ready() -> void:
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

	root.add_child(_build_tab_bar())

	_content = Control.new()
	_content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_content.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_content.clip_contents = true
	root.add_child(_content)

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

	# Trailing chrome (spacer pushes the Close button to the far right of the tab bar).
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_bar.add_child(spacer)

	var close := Button.new()
	close.text = "Close (Esc)"
	MenuStyle.style_menu_button(close, 16, 0, 38)
	MenuStyle.style_back_button(close)
	close.pressed.connect(request_close)
	_bar.add_child(close)


## Embeds an editor into the content area (hidden), registers its tab button, and wires it back to the
## host. Panes are shown one at a time via _show_tab().
func _add_pane(editor: Control, label: String) -> void:
	_embed(editor)
	editor.visible = false
	_content.add_child(editor)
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

	_bar = HBoxContainer.new()
	_bar.add_theme_constant_override("separation", 8)
	panel.add_child(_bar)
	return panel


func _make_tab(text: String) -> Button:
	var btn := Button.new()
	btn.text = text
	MenuStyle.style_menu_button(btn, 18, 180, 40)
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


## Asks the host menu to close us (it owns the freeing + restoring its own UI). Reached from the Close
## button and from the menu's handle_back() on Esc.
func request_close() -> void:
	closed.emit()
