## EditorTabHost — a full-screen, two-tab shell that hosts a layer-specific editor (the IconsTD Map
## Editor or the Empire Icon Faction Editor) alongside the shared Icons & Minions Card Editor.
##
## Replaces the old drop-in CanvasLayer overlay pattern: the layer menus now add this as a full-screen
## child screen (hiding the menu behind it), exactly like their other sub-screens (campaign / level
## select). The primary editor is supplied by the caller and shown in EMBEDDED mode (no backdrop / own
## close button); the Card Editor is built here, also embedded. A tab bar across the top switches
## between them. Close (or the host menu's Esc → handle_back → request_close) emits `closed`, and the
## menu frees the screen and restores itself.
class_name EditorTabHost
extends Control

const CARD_EDITOR_PATH: String = "res://icons_tcg/scenes/card_editor.tscn"

## Emitted when the user asks to leave the editor (Close button, or the menu's request_close()). The
## host menu owns the actual freeing (mirrors the campaign / level-select sub-screen contract).
signal closed

## Set by the caller BEFORE add_child(): the layer-specific editor (TDMapEditor / EIFactionEditor) and
## the label for its tab.
var primary_editor: Control = null
var primary_label: String = "EDITOR"

var _content: Control = null
var _card_editor: Control = null
var _primary_btn: Button = null
var _card_btn: Button = null
var _showing_card: bool = false


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	_build_ui()
	_set_showing_card(false)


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

	# Primary editor (embedded), filling the content area.
	if primary_editor != null:
		_embed(primary_editor)
		_content.add_child(primary_editor)
		# Let the primary editor reach back into the host (e.g. the Faction Editor's "Edit in Card
		# Editor →" jumps to the Card Editor tab instead of closing).
		if primary_editor.has_method("set_tab_host"):
			primary_editor.set_tab_host(self)

	# Card editor (embedded), filling the content area, hidden until its tab is picked.
	var scene: PackedScene = load(CARD_EDITOR_PATH)
	if scene != null:
		_card_editor = scene.instantiate()
		_embed(_card_editor)
		_card_editor.visible = false
		_content.add_child(_card_editor)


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

	var bar := HBoxContainer.new()
	bar.add_theme_constant_override("separation", 8)
	panel.add_child(bar)

	_primary_btn = _make_tab(primary_label)
	_primary_btn.pressed.connect(func() -> void: _set_showing_card(false))
	bar.add_child(_primary_btn)

	_card_btn = _make_tab("CARD EDITOR")
	_card_btn.pressed.connect(func() -> void: _set_showing_card(true))
	bar.add_child(_card_btn)

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.add_child(spacer)

	var close := Button.new()
	close.text = "Close (Esc)"
	MenuStyle.style_menu_button(close, 16, 0, 38)
	MenuStyle.style_back_button(close)
	close.pressed.connect(request_close)
	bar.add_child(close)
	return panel


func _make_tab(text: String) -> Button:
	var btn := Button.new()
	btn.text = text
	MenuStyle.style_menu_button(btn, 18, 180, 40)
	btn.clip_text = true
	return btn


## Switches the visible tab and restyles the two tab buttons (active = bright, inactive = dim).
func _set_showing_card(card: bool) -> void:
	_showing_card = card
	if primary_editor != null:
		primary_editor.visible = not card
	if _card_editor != null:
		_card_editor.visible = card
	if _primary_btn != null:
		_primary_btn.modulate = Color(0.55, 0.55, 0.6) if card else Color.WHITE
	if _card_btn != null:
		_card_btn.modulate = Color.WHITE if card else Color(0.55, 0.55, 0.6)


## Jumps to the Card Editor tab focused on a card — the hand-off target for the Faction Editor's
## "Edit in Card Editor →" button (replacing the old close-and-reopen-through-the-menu path).
func switch_to_card(card_id: StringName) -> void:
	_set_showing_card(true)
	if _card_editor != null and _card_editor.has_method("select_core_card"):
		_card_editor.select_core_card(card_id)


## Asks the host menu to close us (it owns the freeing + restoring its own UI). Reached from the Close
## button and from the menu's handle_back() on Esc.
func request_close() -> void:
	closed.emit()
