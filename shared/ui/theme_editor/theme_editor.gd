## ThemeEditor — the single, context-aware Unified Theme Editor.
##
## One scene drives every themeable context. Open it with open(context_id); a dropdown
## at the top switches which context's UITheme is being edited (this is how button-less
## contexts like the profile bar are reached). Edits update an in-memory working copy and
## live-preview through UIThemeMgr.preview_theme(); "Save to Core" commits the working
## theme to res://shared/data/themes/<context>/<id>.tres (ResourceSaver), exactly like the
## Card/Deck editors, so it can be git-committed.
##
## Drop-in overlay: instantiate the scene, add it as a child of a high layer, then call
## open(context). It runs while the tree is paused (process_mode ALWAYS) so it works from
## a mini-game's pause screen. Emits `closed` when dismissed.
class_name ThemeEditor
extends Control

signal closed

## Draw order when opened over a live screen through open_for(). Above PauseOverlay.OVERLAY_Z_INDEX,
## because the pause menu is where this editor is opened FROM and must not paint over it.
const OVERLAY_Z_INDEX: int = 1000

var _context: StringName = &"main_title"
var _working: UITheme = null
var _context_ids: Array[StringName] = []

# Chrome references
var _context_dropdown: OptionButton
var _fields_container: VBoxContainer
var _status_label: Label

# Body layout references (the field list is hidden while the preview is fullscreen).
var _fields_scroll: ScrollContainer
var _preview_col: VBoxContainer

# Live preview. The ACTUAL scene for the selected context is instanced into an off-screen
# SubViewport (rendered at the project's design resolution) and shown scaled-to-fit via a
# TextureRect, so the docked view is a true thumbnail and the Fullscreen toggle just lets the same
# render grow. Because the real title / CyberGIRL / mini-game menu / profile-bar scenes already
# restyle on UIThemeMgr.theme_changed, every field edit updates the preview live with no per-widget
# mirroring. Contexts with no single previewable scene yet (the battle/_play screens) show a
# placeholder instead of a stand-in mock. The preview forwards ONLY mouse-motion into
# the viewport (remapped through the letterbox), so the wired widgets show their hover states live
# (button hovers, the SHOP/DECK border lift) — but clicks are never forwarded, so nothing navigates.
var _pv_frame: PanelContainer
var _pv_viewport: SubViewport
var _pv_texture: TextureRect
var _pv_placeholder: Control
var _pv_placeholder_label: Label
var _pv_scene_instance: Node = null
var _pv_loaded_path: String = ""
## Bumped per preview rebuild; an in-flight background scene load from a superseded rebuild
## sees the newer value on resume and discards itself.
var _pv_load_generation: int = 0
var _pv_fullscreen: bool = false
var _pv_fullscreen_btn: Button

## Maps an editor context to the real scene whose look it themes. Contexts NOT listed here (the
## battle/_play screens) have no single previewable scene yet and fall back to
## a placeholder. Profile-bar contexts reuse their game's menu scene, which already floats the
## themeable ProfileBar on top, so the bar is previewed in situ.
const _PREVIEW_SCENES: Dictionary = {
	&"main_title": "res://ff27/scenes/main_menu.tscn",
	&"cybergirl": "res://cyber_girl/scenes/cyber_girl_menu.tscn",
	&"tcg_menu": "res://icons_tcg/scenes/tcg_main.tscn",
	&"tcg_profile": "res://icons_tcg/scenes/tcg_main.tscn",
	&"td_menu": "res://icons_td/scenes/td_main.tscn",
	&"td_profile": "res://icons_td/scenes/td_main.tscn",
	&"empire_menu": "res://empire_icon/scenes/ei_main.tscn",
	&"empire_profile": "res://empire_icon/scenes/ei_main.tscn",
}


func _ready() -> void:
	preload("res://shared/ui/overlay_host.gd").own(self)
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	process_mode = Node.PROCESS_MODE_ALWAYS
	mouse_filter = Control.MOUSE_FILTER_STOP
	_context_ids = UIThemeMgr.get_context_ids()
	# The default context is the full game's title screen, which the portable Icons TCG standalone
	# does not offer. Fall back to the first context this build DOES list so the dropdown, the field
	# list, and the preview all open on a real selection rather than an unlisted one.
	if not _context_ids.is_empty() and not _context_ids.has(_context):
		_context = _context_ids[0]
	_build_ui()


## Public entry point — sets the context being edited and populates the editor.
func open(context_id: StringName) -> void:
	if context_id != &"":
		_context = context_id
	var idx := _context_ids.find(_context)
	if _context_dropdown != null and idx >= 0:
		_context_dropdown.select(idx)
	_load_working()
	_rebuild_fields()
	_refresh_preview()
	_set_status("Editing: %s" % UIThemeMgr.get_context_display_name(_context), false)


## Convenience: instantiate the editor into `host`'s viewport (so it overlays the same
## screen, viewport-correct) and open it at `context_id`. Returns the editor instance.
##
## The editor goes in at OVERLAY_Z_INDEX because it is a sibling of the whole host screen, and a
## play screen's own furniture is not at z 0 — the Icons TCG hand panel sits at z 10, which used to
## paint the bottom of this editor away, and the pause menu that opens it now sits at 500.
static func open_for(context_id: StringName, host: Node) -> ThemeEditor:
	var editor: ThemeEditor = (load("res://shared/ui/theme_editor/theme_editor.tscn") as PackedScene).instantiate() as ThemeEditor
	editor.z_index = OVERLAY_Z_INDEX
	editor.set_meta(&"overlay_owner", weakref(host))
	host.get_viewport().add_child(editor)
	editor.open(context_id)
	return editor


# ──────────────────────────────────────────────────────────────────────────
# UI construction
# ──────────────────────────────────────────────────────────────────────────

func _build_ui() -> void:
	# Dimmed backdrop that swallows clicks behind the editor.
	var backdrop := ColorRect.new()
	backdrop.color = Color(0, 0, 0, 0.6)
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	backdrop.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(backdrop)

	# Inset framed panel.
	var frame := PanelContainer.new()
	frame.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	frame.offset_left = 40
	frame.offset_top = 40
	frame.offset_right = -40
	frame.offset_bottom = -40
	var frame_style := StyleBoxFlat.new()
	frame_style.bg_color = Color(0.06, 0.06, 0.08, 0.98)
	frame_style.border_color = Color(0.8, 0.6, 0.0, 0.85)
	frame_style.set_border_width_all(2)
	frame_style.set_corner_radius_all(10)
	frame_style.content_margin_left = 18
	frame_style.content_margin_right = 18
	frame_style.content_margin_top = 14
	frame_style.content_margin_bottom = 14
	frame.add_theme_stylebox_override("panel", frame_style)
	add_child(frame)

	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 10)
	frame.add_child(col)

	_build_top_bar(col)
	col.add_child(HSeparator.new())
	_build_body(col)
	col.add_child(HSeparator.new())
	_build_bottom_bar(col)


func _build_top_bar(parent: VBoxContainer) -> void:
	var bar := HBoxContainer.new()
	bar.add_theme_constant_override("separation", 12)
	parent.add_child(bar)

	var title := Label.new()
	title.text = "THEME EDITOR"
	title.add_theme_font_size_override("font_size", 24)
	title.add_theme_color_override("font_color", Color(1.0, 0.823, 0.29))
	bar.add_child(title)

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.add_child(spacer)

	var ctx_label := Label.new()
	ctx_label.text = "Context:"
	ctx_label.add_theme_color_override("font_color", Color(0.8, 0.8, 0.85))
	bar.add_child(ctx_label)

	_context_dropdown = ThemedDropdown.new()
	_context_dropdown.custom_minimum_size = Vector2(260, 0)
	for ctx: StringName in _context_ids:
		_context_dropdown.add_item(UIThemeMgr.get_context_display_name(ctx))
	_context_dropdown.item_selected.connect(_on_context_selected)
	bar.add_child(_context_dropdown)

	var close_btn := Button.new()
	close_btn.text = "Close (Esc)"
	MenuStyle.style_menu_button(close_btn, 16, 130, 36)
	close_btn.pressed.connect(_on_close_pressed)
	bar.add_child(close_btn)


func _build_body(parent: VBoxContainer) -> void:
	var body := HBoxContainer.new()
	body.add_theme_constant_override("separation", 16)
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	parent.add_child(body)

	# Left: scrollable field list. Hidden while the preview is fullscreen.
	_fields_scroll = ScrollContainer.new()
	_fields_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_fields_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_fields_scroll.size_flags_stretch_ratio = 1.4
	body.add_child(_fields_scroll)

	_fields_container = VBoxContainer.new()
	_fields_container.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_fields_container.add_theme_constant_override("separation", 6)
	_fields_scroll.add_child(_fields_container)

	# Right: live preview. When the field list is hidden (fullscreen), this column keeps its
	# EXPAND_FILL and takes over the whole body, while the top and bottom bars stay put.
	_preview_col = VBoxContainer.new()
	_preview_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_preview_col.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_preview_col.size_flags_stretch_ratio = 1.0
	_preview_col.add_theme_constant_override("separation", 8)
	body.add_child(_preview_col)

	_build_preview_area(_preview_col)


func _build_preview_area(parent: VBoxContainer) -> void:
	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 8)
	parent.add_child(header)

	var pv_title := Label.new()
	pv_title.text = "PREVIEW"
	pv_title.add_theme_color_override("font_color", Color(0.7, 0.7, 0.75))
	header.add_child(pv_title)

	var hint := Label.new()
	hint.text = "actual scene · live · hover preview (clicks inert)"
	hint.add_theme_font_size_override("font_size", 12)
	hint.add_theme_color_override("font_color", UITextStandard.COLOR_MUTED)
	header.add_child(hint)

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(spacer)

	_pv_fullscreen_btn = Button.new()
	_pv_fullscreen_btn.text = "⛶ Fullscreen"
	_pv_fullscreen_btn.focus_mode = Control.FOCUS_NONE
	MenuStyle.style_menu_button(_pv_fullscreen_btn, 14, 140, 32)
	_pv_fullscreen_btn.pressed.connect(_toggle_preview_fullscreen)
	header.add_child(_pv_fullscreen_btn)

	# The framed stage the preview is drawn into. Clips so the scaled render never spills past the
	# preview area in the small (docked) state.
	_pv_frame = PanelContainer.new()
	_pv_frame.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_pv_frame.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_pv_frame.clip_contents = true
	var frame_style := StyleBoxFlat.new()
	frame_style.bg_color = Color(0.02, 0.02, 0.03, 1.0)
	frame_style.border_color = Color(0.3, 0.3, 0.35, 0.8)
	frame_style.set_border_width_all(1)
	frame_style.set_corner_radius_all(6)
	_pv_frame.add_theme_stylebox_override("panel", frame_style)
	parent.add_child(_pv_frame)

	# The actual scene renders into an off-screen SubViewport sized to the project's design
	# resolution; the TextureRect shows that render scaled to fit (EXPAND_IGNORE_SIZE so the 1080p
	# texture doesn't impose a huge minimum size, KEEP_ASPECT_CENTERED so it letterboxes rather than
	# distorts). The viewport rides as a (non-laid-out) child of the TextureRect. mouse_filter STOP
	# lets the TextureRect catch the cursor so _on_preview_gui_input can forward motion (only) into the
	# viewport — the wired widgets show hover states but, with no button events forwarded, can't navigate.
	_pv_texture = TextureRect.new()
	_pv_texture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_pv_texture.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_pv_texture.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_pv_texture.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_pv_texture.mouse_filter = Control.MOUSE_FILTER_STOP
	_pv_texture.gui_input.connect(_on_preview_gui_input)
	_pv_texture.mouse_exited.connect(_on_preview_mouse_exited)
	_pv_frame.add_child(_pv_texture)

	_pv_viewport = SubViewport.new()
	_pv_viewport.size = _design_resolution()
	_pv_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	_pv_viewport.gui_embed_subwindows = true
	_pv_viewport.transparent_bg = false
	_pv_texture.add_child(_pv_viewport)
	_pv_texture.texture = _pv_viewport.get_texture()

	# Shown for contexts with no single previewable scene. Overlays the frame; toggled against the
	# texture so only one is visible at a time.
	_pv_placeholder = _make_placeholder()
	_pv_frame.add_child(_pv_placeholder)
	_pv_placeholder.visible = false


## Fullscreen toggle: hides the field list so the preview column (which keeps its EXPAND_FILL)
## takes over the whole body. The top bar (title / context / close) and bottom bar (Save to Core /
## Reset / Revert) stay visible, so edits are still reachable while previewing big. The SubViewport
## render size is unchanged — only the on-screen TextureRect grows — so this scales the same render
## up rather than re-laying-out the scene.
func _toggle_preview_fullscreen() -> void:
	_pv_fullscreen = not _pv_fullscreen
	if _fields_scroll != null:
		_fields_scroll.visible = not _pv_fullscreen
	_pv_fullscreen_btn.text = "⛶ Exit Fullscreen" if _pv_fullscreen else "⛶ Fullscreen"


func _build_bottom_bar(parent: VBoxContainer) -> void:
	var bar := HBoxContainer.new()
	bar.add_theme_constant_override("separation", 12)
	parent.add_child(bar)

	# Save to Core commits the working theme into the project's .tres. Builds that cannot write to
	# res:// (the portable Icons TCG standalone) omit it entirely — Reset / Revert and the live
	# user:// theme selection still work, so the editor stays useful without the commit action.
	if BuildProfile.allow_save_to_core():
		var save_btn := Button.new()
		save_btn.text = "Save to Core"
		MenuStyle.style_menu_button(save_btn, 16, 150, 40)
		MenuStyle.style_start_button(save_btn)
		save_btn.pressed.connect(_on_save_pressed)
		bar.add_child(save_btn)

	var reset_btn := Button.new()
	reset_btn.text = "Reset to Default"
	MenuStyle.style_menu_button(reset_btn, 16, 160, 40)
	reset_btn.pressed.connect(_on_reset_pressed)
	bar.add_child(reset_btn)

	var revert_btn := Button.new()
	revert_btn.text = "Revert"
	MenuStyle.style_menu_button(revert_btn, 16, 110, 40)
	revert_btn.pressed.connect(_on_revert_pressed)
	bar.add_child(revert_btn)

	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.add_child(spacer)

	_status_label = Label.new()
	_status_label.add_theme_color_override("font_color", Color(0.7, 0.85, 0.7))
	bar.add_child(_status_label)


# ──────────────────────────────────────────────────────────────────────────
# Field list (rebuilt whenever the working theme or context changes)
# ──────────────────────────────────────────────────────────────────────────

## (Re)builds the left-panel field list for the current context. The set is context-specific: the
## profile-bar contexts show ONLY the widgets the bar actually themes (bottom rule + SHOP/DECK), so
## every field updates the live preview — the previous generic list was inert there. The title,
## CyberGIRL and mini-game-menu contexts get the full flat-token list; the mini-game menus
## additionally get a per-word Title Words section. The menus/title/CyberGIRL also keep the free-form
## Button/Label Text override editor.
func _rebuild_fields() -> void:
	for child: Node in _fields_container.get_children():
		child.queue_free()

	if String(_context).ends_with("_profile"):
		_build_profile_bar_fields()
		return

	_build_general_fields()
	if not UIThemeMgr.get_title_word_defs(_context).is_empty():
		_build_title_word_fields()
	_add_text_overrides_section()


## The full flat-token field list — background/text/border colours, fonts, borders, spacing. Shown
## for the title, CyberGIRL and the mini-game menu contexts (whose previews restyle live from these).
func _build_general_fields() -> void:
	_add_section("Background Colors")
	_add_color_field("Solid Background", _working.bg_solid, func(c: Color) -> void: _working.bg_solid = c)
	_add_color_field("Panel / Popup Fill", _working.bg_panel, func(c: Color) -> void: _working.bg_panel = c)
	_add_color_field("Cell / Button Fill", _working.bg_cell, func(c: Color) -> void: _working.bg_cell = c)
	_add_color_field("Hover Fill", _working.bg_hover, func(c: Color) -> void: _working.bg_hover = c)
	_add_color_field("Pressed Fill", _working.bg_pressed, func(c: Color) -> void: _working.bg_pressed = c)

	_add_section("Text Colors")
	_add_color_field("Primary Text", _working.text_primary, func(c: Color) -> void: _working.text_primary = c)
	_add_color_field("Dim Text", _working.text_dim, func(c: Color) -> void: _working.text_dim = c)
	_add_color_field("Faint Text", _working.text_faint, func(c: Color) -> void: _working.text_faint = c)
	_add_color_field("Hover Text", _working.text_hover, func(c: Color) -> void: _working.text_hover = c)
	_add_color_field("Disabled Text", _working.text_disabled, func(c: Color) -> void: _working.text_disabled = c)
	_add_color_field("Danger", _working.danger, func(c: Color) -> void: _working.danger = c)
	_add_color_field("Danger (dim)", _working.danger_dim, func(c: Color) -> void: _working.danger_dim = c)
	_add_color_field("Accent", _working.accent, func(c: Color) -> void: _working.accent = c)

	_add_section("Border Colors")
	_add_color_field("Border (normal)", _working.border_normal, func(c: Color) -> void: _working.border_normal = c)
	_add_color_field("Border (faint)", _working.border_faint, func(c: Color) -> void: _working.border_faint = c)
	_add_color_field("Border (accent)", _working.border_accent, func(c: Color) -> void: _working.border_accent = c)

	_add_section("Text / Fonts")
	_add_float_field("Font Weight (bold)", _working.font_weight, 0.0, 1.5, 0.05, func(v: float) -> void: _working.font_weight = v)
	_add_int_field("Heading Size", _working.heading_size, 8, 160, func(v: int) -> void: _working.heading_size = v)
	_add_int_field("Body Size", _working.body_size, 6, 96, func(v: int) -> void: _working.body_size = v)
	_add_int_field("Text Outline Size", _working.outline_size, 0, 16, func(v: int) -> void: _working.outline_size = v)
	_add_color_field("Text Outline Color", _working.outline_color, func(c: Color) -> void: _working.outline_color = c)

	_add_section("Borders")
	_add_int_field("Border Width (0 = off)", _working.border_width, 0, 16, func(v: int) -> void: _working.border_width = v)
	_add_int_field("Corner Radius (0 = square)", _working.corner_radius, 0, 40, func(v: int) -> void: _working.corner_radius = v)

	_add_section("Spacing")
	_add_int_field("Padding — Horizontal", _working.content_margin_h, 0, 80, func(v: int) -> void: _working.content_margin_h = v)
	_add_int_field("Padding — Vertical", _working.content_margin_v, 0, 80, func(v: int) -> void: _working.content_margin_v = v)
	_add_int_field("Item Separation", _working.separation, 0, 80, func(v: int) -> void: _working.separation = v)

	# Dropdowns — the shared ThemedDropdown's face + popup look (a UITextStyle) plus the item icon cap.
	_add_section("Dropdowns")
	_ensure_text_style(&"dropdown")
	_build_text_style_group("Dropdown", &"dropdown", true)
	_add_int_field("Item Icon Max (0 = auto)", _working.dropdown_icon_max, 0, 128, func(v: int) -> void: _working.dropdown_icon_max = v)

	# Text roles — the eight tiers every screen's text is built from (UITextStandard; see
	# docs/systems/ui/text.md). Editing one restyles every widget in this context that took
	# its text from that role. Size and outline default to 0 = "leave it to the role", which keeps
	# the responsive sizing; committing a non-zero size pins it instead.
	_add_section("Text Roles")
	for key: StringName in UITextStandard.ordered_style_keys():
		_ensure_text_style(key)
		_build_text_style_group(String(key).trim_prefix("text_").capitalize(), key, false, true)


# ──────────────────────────────────────────────────────────────────────────
# Context-specific field groups — title words + profile-bar branded buttons.
# Both edit UITextStyle resources held in the working theme's text_styles dict.
# ──────────────────────────────────────────────────────────────────────────

## One editable group per mini-game title word (ICONS / & / MINIONS …), bound to the working theme's
## title_word_<i> UITextStyle. The word's glyph colour, outline ("font-border") colour + width, font
## size, and an (off-by-default) box behind it are all editable.
func _build_title_word_fields() -> void:
	_add_section("Title Words")
	var defs: Array = UIThemeMgr.get_title_word_defs(_context)
	for i: int in defs.size():
		var word_def: Dictionary = defs[i]
		var key: StringName = StringName("title_word_%d" % i)
		_ensure_text_style(key)
		_build_text_style_group("“%s”" % String(word_def.get("text", "Word %d" % i)), key, false)


## The profile-bar field set: the bar's bottom rule colour plus the SHOP and DECK branded buttons.
## These are the only things the bar themes, so each field updates the live preview (unlike the
## generic token list, which the floating bar ignored — the complaint that prompted this).
func _build_profile_bar_fields() -> void:
	_add_section("Profile Bar")
	_add_color_field("Bottom Rule Color", _working.border_normal, func(c: Color) -> void: _working.border_normal = c)

	_ensure_text_style(&"shop_button")
	_ensure_text_style(&"deck_button")
	_build_text_style_group("SHOP Button", &"shop_button", true)
	_build_text_style_group("DECK Button", &"deck_button", true)


## Builds the editable fields for one UITextStyle (a title word or a branded button), bound directly
## to the resource in _working.text_styles[key] so edits flow into the live preview. `show_hover` adds
## the box's hover-border field (the SHOP/DECK buttons light up; the title words have no hover state).
## `role_mode` marks a text-role style (&"text_title", &"text_body", …): those keys have no box, and
## a zero in their size / outline fields means "defer to the role" rather than "none", so the labels
## say so. See UITextStandard.default_role_styles().
func _build_text_style_group(title: String, key: StringName, show_hover: bool, role_mode: bool = false) -> void:
	_add_subsection(title)
	var style: UITextStyle = _working.text_styles[key]
	_add_color_field("  Text Color", style.text_color, func(c: Color) -> void: style.text_color = c)
	_add_color_field("  Outline (font-border)", style.outline_color, func(c: Color) -> void: style.outline_color = c)
	var outline_hint: String = "  Outline Width (0 = role default)" if role_mode else "  Outline Width"
	_add_int_field(outline_hint, style.outline_width, 0, 40, func(v: int) -> void: style.outline_width = v)
	var size_hint: String = "  Font Size (0 = responsive)" if role_mode else "  Font Size (0 = default)"
	_add_int_field(size_hint, style.font_size, 0, 200, func(v: int) -> void: style.font_size = v)
	if role_mode:
		return
	_add_color_field("  Box Fill", style.fill_color, func(c: Color) -> void: style.fill_color = c)
	_add_color_field("  Box Border", style.border_color, func(c: Color) -> void: style.border_color = c)
	if show_hover:
		_add_color_field("  Box Border (hover)", style.border_hover_color, func(c: Color) -> void: style.border_hover_color = c)
	_add_int_field("  Box Border Width", style.border_width, 0, 16, func(v: int) -> void: style.border_width = v)
	_add_int_field("  Box Corner Radius", style.corner_radius, 0, 40, func(v: int) -> void: style.corner_radius = v)


## Ensures _working.text_styles[key] is a live UITextStyle: if the working theme has none for this key
## yet (an older/blank committed theme), seeds a clone of the context's code default so the editor
## shows — and Save to Core persists — the current look rather than empty fields.
func _ensure_text_style(key: StringName) -> void:
	var existing: Variant = _working.text_styles.get(key, null)
	if existing is UITextStyle:
		return
	var defaults: Dictionary = UIThemeMgr.default_text_styles(_context)
	var base_style: Variant = defaults.get(key, null)
	if base_style == null:
		# Text-role keys (&"text_body", …) are owned by UITextStandard rather than UIThemeMgr —
		# see the note in UIThemeMgr.default_text_styles for why the autoload does not seed them.
		base_style = UITextStandard.default_role_styles().get(key, null)
	_working.text_styles[key] = (base_style as UITextStyle).clone() if base_style is UITextStyle else UITextStyle.new()


## A dimmer, smaller sub-header titling a UITextStyle group within a section.
func _add_subsection(title: String) -> void:
	var lbl := Label.new()
	lbl.text = title
	lbl.add_theme_font_size_override("font_size", 12)
	lbl.add_theme_color_override("font_color", Color(0.7, 0.82, 1.0))
	_fields_container.add_child(lbl)


func _add_section(title: String) -> void:
	var lbl := Label.new()
	lbl.text = title.to_upper()
	lbl.add_theme_font_size_override("font_size", 13)
	lbl.add_theme_color_override("font_color", Color(1.0, 0.823, 0.29))
	_fields_container.add_child(lbl)


func _add_color_field(label_text: String, value: Color, setter: Callable) -> void:
	var row := _make_field_row(label_text)
	var picker := ColorPickerButton.new()
	picker.custom_minimum_size = Vector2(140, 28)
	picker.color = value
	picker.edit_alpha = true
	picker.color_changed.connect(func(c: Color) -> void:
		setter.call(c)
		_on_field_changed()
	)
	row.add_child(picker)


func _add_int_field(label_text: String, value: int, min_v: int, max_v: int, setter: Callable) -> void:
	var row := _make_field_row(label_text)
	var spin := SpinBox.new()
	spin.min_value = min_v
	spin.max_value = max_v
	spin.step = 1
	spin.value = value
	spin.custom_minimum_size = Vector2(120, 0)
	spin.value_changed.connect(func(v: float) -> void:
		setter.call(int(round(v)))
		_on_field_changed()
	)
	row.add_child(spin)


func _add_float_field(label_text: String, value: float, min_v: float, max_v: float, step: float, setter: Callable) -> void:
	var row := _make_field_row(label_text)
	var spin := SpinBox.new()
	spin.min_value = min_v
	spin.max_value = max_v
	spin.step = step
	spin.value = value
	spin.custom_minimum_size = Vector2(120, 0)
	spin.value_changed.connect(func(v: float) -> void:
		setter.call(v)
		_on_field_changed()
	)
	row.add_child(spin)


func _make_field_row(label_text: String) -> HBoxContainer:
	var row := FormBuilder.field_row(label_text, 210)
	_fields_container.add_child(row)
	return row


func _add_text_overrides_section() -> void:
	_add_section("Button / Label Text")
	var hint := Label.new()
	hint.text = "Override visible text for tagged widgets (theme_key → text)."
	hint.add_theme_font_size_override("font_size", 12)
	hint.add_theme_color_override("font_color", Color(0.6, 0.6, 0.65))
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_fields_container.add_child(hint)

	for key: StringName in _working.text_overrides.keys():
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)
		row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		var key_lbl := Label.new()
		key_lbl.text = String(key)
		key_lbl.custom_minimum_size = Vector2(180, 0)
		key_lbl.add_theme_color_override("font_color", Color(0.8, 0.8, 0.85))
		row.add_child(key_lbl)
		var val_edit := LineEdit.new()
		val_edit.text = String(_working.text_overrides[key])
		val_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		val_edit.text_changed.connect(func(t: String) -> void:
			_working.text_overrides[key] = t
			_on_field_changed()
		)
		row.add_child(val_edit)
		var rm := Button.new()
		rm.text = "✕"
		rm.pressed.connect(func() -> void:
			_working.text_overrides.erase(key)
			_rebuild_fields()
			_on_field_changed()
		)
		row.add_child(rm)
		_fields_container.add_child(row)

	var add_row := HBoxContainer.new()
	add_row.add_theme_constant_override("separation", 8)
	add_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var new_key := LineEdit.new()
	new_key.placeholder_text = "theme_key"
	new_key.custom_minimum_size = Vector2(180, 0)
	add_row.add_child(new_key)
	var new_val := LineEdit.new()
	new_val.placeholder_text = "text"
	new_val.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_row.add_child(new_val)
	var add_btn := Button.new()
	add_btn.text = "Add"
	add_btn.pressed.connect(func() -> void:
		var k := new_key.text.strip_edges()
		if k.is_empty():
			return
		_working.text_overrides[StringName(k)] = new_val.text
		_rebuild_fields()
		_on_field_changed()
	)
	add_row.add_child(add_btn)
	_fields_container.add_child(add_row)


# ──────────────────────────────────────────────────────────────────────────
# Live preview — the real scene, rendered into a SubViewport and shown scaled
# ──────────────────────────────────────────────────────────────────────────

## A field edit: push the working theme. The previewed scene IS the real screen and restyles itself
## on UIThemeMgr.theme_changed, so there's nothing else to repaint here.
func _on_field_changed() -> void:
	UIThemeMgr.preview_theme(_working)


## (Re)loads the preview for the current context: make the working theme active (so the scene paints
## from the in-progress edits), then (re)instance the scene — or show the placeholder. Called on open
## and on context switch; plain field edits only need _on_field_changed().
func _refresh_preview() -> void:
	if _working == null or _pv_frame == null:
		return
	UIThemeMgr.preview_theme(_working)
	_rebuild_preview_scene()


## Instances the actual scene for the current context into the preview SubViewport. Reuses the live
## instance when the new context maps to the same scene (a menu and its profile bar share one), so
## toggling between them doesn't flash. Contexts with no mapped scene show the placeholder.
func _rebuild_preview_scene() -> void:
	var path: String = _preview_scene_path(_context)

	# Same scene as already loaded (e.g. *_menu ↔ *_profile): keep it; the theme push repaints it.
	if path != "" and path == _pv_loaded_path and _pv_scene_instance != null and is_instance_valid(_pv_scene_instance):
		_hide_placeholder()
		return

	if _pv_scene_instance != null and is_instance_valid(_pv_scene_instance):
		_pv_viewport.remove_child(_pv_scene_instance)
		_pv_scene_instance.queue_free()
	_pv_scene_instance = null
	_pv_loaded_path = ""

	if path == "":
		_pv_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
		_show_placeholder(_placeholder_text(_context))
		return

	# Background-load the preview scene so switching contexts never stalls the editor frame.
	# The generation guard discards this load when a newer rebuild superseded it mid-read.
	_pv_load_generation += 1
	var generation: int = _pv_load_generation
	_pv_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	_show_placeholder("Loading preview…")
	var packed: PackedScene = await ThreadedLoads.load_async(get_tree(), path, "PackedScene") as PackedScene
	if not is_inside_tree() or generation != _pv_load_generation:
		return
	var inst: Node = packed.instantiate() if packed != null else null
	if inst == null:
		_pv_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
		_show_placeholder("Preview scene unavailable:\n%s" % path)
		return

	_pv_scene_instance = inst
	_pv_loaded_path = path
	_pv_viewport.add_child(inst)
	if inst is Control:
		(inst as Control).set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_pv_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_hide_placeholder()


## The real scene whose look a context themes, or "" when none is previewable yet.
func _preview_scene_path(context: StringName) -> String:
	return String(_PREVIEW_SCENES.get(context, ""))


## Message shown when a context has no previewable scene.
func _placeholder_text(context: StringName) -> String:
	var name_str: String = UIThemeMgr.get_context_display_name(context)
	if String(context).ends_with("_play"):
		return "Live preview not available yet for\n“%s”\n\nThe battle screens aren't theme-wired yet — your edits still Save to Core and will apply in-match once those screens adopt the theme." % name_str
	return "No preview scene mapped for\n“%s”." % name_str


func _make_placeholder() -> Control:
	var center := CenterContainer.new()
	var lbl := Label.new()
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	lbl.custom_minimum_size = Vector2(440, 0)
	lbl.add_theme_color_override("font_color", Color(0.62, 0.62, 0.68))
	lbl.add_theme_font_size_override("font_size", 16)
	center.add_child(lbl)
	_pv_placeholder_label = lbl
	return center


func _show_placeholder(text: String) -> void:
	if _pv_placeholder_label != null:
		_pv_placeholder_label.text = text
	if _pv_placeholder != null:
		_pv_placeholder.visible = true
	if _pv_texture != null:
		_pv_texture.visible = false


func _hide_placeholder() -> void:
	if _pv_placeholder != null:
		_pv_placeholder.visible = false
	if _pv_texture != null:
		_pv_texture.visible = true


## The viewport renders at the project's design resolution so the preview is pixel-faithful when
## fullscreened (and a clean downscale when docked).
func _design_resolution() -> Vector2i:
	var w: int = int(ProjectSettings.get_setting("display/window/size/viewport_width", 1920))
	var h: int = int(ProjectSettings.get_setting("display/window/size/viewport_height", 1080))
	return Vector2i(maxi(w, 320), maxi(h, 240))


## Forwards ONLY mouse-motion into the preview SubViewport so the loaded scene shows its hover states
## live (menu-button hovers, the SHOP/DECK border lift). Button presses are never forwarded, so the
## wired widgets light up but can't navigate — a faithful, inert hover preview. The position is
## remapped from the TextureRect through the letterbox (KEEP_ASPECT_CENTERED) into viewport space.
func _on_preview_gui_input(event: InputEvent) -> void:
	if _pv_viewport == null or _pv_scene_instance == null or not is_instance_valid(_pv_scene_instance):
		return
	if event is InputEventMouseMotion:
		var vp_pos: Vector2 = _texture_to_viewport((event as InputEventMouseMotion).position)
		var motion := InputEventMouseMotion.new()
		# Points on the letterbox bars (outside the render) clear hover rather than sticking on it.
		motion.position = vp_pos if vp_pos.x >= 0.0 else Vector2(-1000, -1000)
		motion.global_position = motion.position
		_pv_viewport.push_input(motion, true)


## Clears the preview's hover state when the cursor leaves the preview frame, so a button doesn't stay
## lit after the mouse moves onto the field list.
func _on_preview_mouse_exited() -> void:
	if _pv_viewport == null:
		return
	var motion := InputEventMouseMotion.new()
	motion.position = Vector2(-1000, -1000)
	motion.global_position = motion.position
	_pv_viewport.push_input(motion, true)


## Maps a point in the preview TextureRect's local space to the SubViewport's coordinate space,
## undoing the scaled-to-fit, centered letterbox. Returns Vector2(-1, -1) for points on the letterbox
## bars (outside the rendered scene).
func _texture_to_viewport(local_pos: Vector2) -> Vector2:
	if _pv_texture == null or _pv_viewport == null:
		return Vector2(-1, -1)
	var tex_size: Vector2 = _pv_texture.size
	var vp_size: Vector2 = Vector2(_pv_viewport.size)
	if vp_size.x <= 0.0 or vp_size.y <= 0.0 or tex_size.x <= 0.0 or tex_size.y <= 0.0:
		return Vector2(-1, -1)
	var fit_scale: float = minf(tex_size.x / vp_size.x, tex_size.y / vp_size.y)
	if fit_scale <= 0.0:
		return Vector2(-1, -1)
	var shown: Vector2 = vp_size * fit_scale
	var offset: Vector2 = (tex_size - shown) * 0.5
	var p: Vector2 = (local_pos - offset) / fit_scale
	if p.x < 0.0 or p.y < 0.0 or p.x > vp_size.x or p.y > vp_size.y:
		return Vector2(-1, -1)
	return p


# ──────────────────────────────────────────────────────────────────────────
# Actions
# ──────────────────────────────────────────────────────────────────────────

func _load_working() -> void:
	_working = UIThemeMgr.get_theme(_context).clone()
	_working.context_id = _context
	if _working.theme_id == &"":
		_working.theme_id = &"default"


func _on_context_selected(index: int) -> void:
	if index < 0 or index >= _context_ids.size():
		return
	# Discard any uncommitted preview on the context we're leaving.
	UIThemeMgr.revert_to_committed(_context)
	_context = _context_ids[index]
	_load_working()
	_rebuild_fields()
	_refresh_preview()
	_set_status("Editing: %s" % UIThemeMgr.get_context_display_name(_context), false)


func _on_save_pressed() -> void:
	var err := UIThemeMgr.save_theme_to_core(_working)
	if err == OK:
		_set_status("Saved to core → %s" % _path_hint(), false)
		# Re-clone from the now-committed baseline so further edits stack cleanly.
		_working = UIThemeMgr.get_theme(_context).clone()
		_working.context_id = _context
	else:
		_set_status("Save to core failed (err %d). Project files may be read-only." % err, true)


func _on_reset_pressed() -> void:
	_working = UIThemeMgr.make_default_theme(_context)
	_working.context_id = _context
	# The previewed scene restyles itself from the pushed theme; no need to reinstance it.
	UIThemeMgr.preview_theme(_working)
	_rebuild_fields()
	_set_status("Reset to built-in default (not yet saved).", false)


func _on_revert_pressed() -> void:
	# revert_to_committed re-emits theme_changed, so the previewed scene repaints to the committed
	# look on its own; we just resync the working copy + field list.
	UIThemeMgr.revert_to_committed(_context)
	_load_working()
	_rebuild_fields()
	_set_status("Reverted to last committed theme.", false)


func _on_close_pressed() -> void:
	# Drop any uncommitted preview so closing without saving doesn't leave it active.
	UIThemeMgr.revert_to_committed(_context)
	closed.emit()
	queue_free()


func _set_status(text: String, is_error: bool) -> void:
	if _status_label == null:
		return
	_status_label.text = text
	_status_label.add_theme_color_override(
		"font_color", Color(0.95, 0.55, 0.35) if is_error else Color(0.7, 0.85, 0.7))


func _path_hint() -> String:
	return "res://shared/data/themes/%s/%s.tres" % [_context, _working.theme_id]


## Escape closes the editor. Handled at the _input phase (not _unhandled_input) and consumed,
## so it intercepts hosts that read Escape in their own _input (Icons TCG, Empire Icon) — the
## editor is the last-added node in the viewport, so its _input runs first.
func _input(event: InputEvent) -> void:
	if not preload("res://shared/ui/overlay_host.gd").is_active(self): return
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_ESCAPE:
		get_viewport().set_input_as_handled()
		_on_close_pressed()
