## CardEditorController — card creation/editing tool launched from the Icons TCG menu.
## Attached to icons_tcg/scenes/card_editor.tscn.
##
## Built on the Deck Editor's scaffold so the two developer tools share a chrome: the ProfileBar
## overlay on top, a controls row (card picker + name + the save / reload / clear / new / delete
## actions), three columns, and the shared EditorNavBar at the bottom. The columns map to:
##   - Left  (~20%): the card-art selector (Core / My Art tabs, art grid, import).
##   - Center (~40%): the big card-detail preview, filling the whole panel.
##   - Right (~40%): the editor form — every stat / identity / ability input.
## All form changes update the live preview in real time.
class_name CardEditorController
extends PanelContainer

signal back_requested
## Requests navigation to another EditorNavBar view; bubbled up to the host ProfileBar, which
## frees this editor and loads the target screen.
signal nav_requested(view: int)

## Reaches ProfileMgr through the scene tree rather than its global autoload identifier.
## ProfileMgr anchors an autoload cluster whose cyclic dependency makes its compile-time
## global identifier resolve non-deterministically as "Identifier not found" (see
## profile_manager.gd::_sibling for the full rationale). The /root/ lookup resolves at runtime.
func _profile() -> Node:
	return get_node("/root/ProfileMgr")

## Top margin that clears the ProfileBar overlay (matches the Deck Editor / Deck Builder screens).
const TOP_BAR_CLEARANCE: float = 150.0

# -- Preview state --
var _preview_definition: CardDefinition
var _preview_instance: TCGCardInstance

# -- Right-panel top bar (Load card) --
var _load_card_btn: Button            # green "Load card" — opens the card-grid picker popup

# -- Load-card picker popup (a filtered card grid like the shop / deck builder) --
const _CARD_BROWSER_SCENE: PackedScene = preload("res://icons_tcg/ui/card_browser.tscn")
var _card_picker_overlay: Control = null          # full-screen dim + centered popup panel
var _card_picker_panel: PanelContainer = null     # the centered framed popup (sized on open)
var _card_picker_browser: CardBrowserController = null
## What a picked card does: "load" (default) loads it into the editor; "compare" feeds it to the
## summary panel as the second card without disturbing the card being edited.
var _picker_mode: String = "load"

# -- Summary panel (the card stat-overview + 1-vs-1 comparison) --
var _summary_btn: Button                          # right side of the split top bar — opens the summary
var _summary_panel: CardSummaryPanel = null

## Transient overlays (summary panel + asset fullscreen) live on this CanvasLayer so they draw ABOVE
## the card preview's top_level golden highlight and inline editor, and any popup composes over them.
var _overlay_layer: CanvasLayer = null

# -- Asset fullscreen overlay: a box (2D crop editor / 3D turntable) reparented to a near-full-screen
#    panel, then reparented back on exit (so all its wiring is preserved). --
var _fullscreen_overlay: Control = null
var _fullscreen_host: VBoxContainer = null        # where the box is reparented while enlarged
var _fullscreen_box: PanelContainer = null        # the box currently enlarged, or null
var _fullscreen_box_parent: Node = null           # its home parent, to restore on exit
var _fullscreen_box_index: int = -1
var _fullscreen_box_hflags: int = 0
var _fullscreen_box_vflags: int = 0

## Golden region-highlight suppression. The highlight is a top_level overlay that can otherwise sit
## over a dropdown popup / overlay; while any of those are open it is parked. `_active_region` is the
## region the editor wants highlighted when nothing is suppressing it.
var _active_region: StringName = &""
var _highlight_suppress: int = 0

# -- Right-panel bottom action bar (the former top-bar actions) --
var _save_core_btn: Button
var _save_btn: Button
var _reload_button: Button
var _clear_button: Button
var _new_btn: Button
var _delete_btn: Button
var _save_status_label: Label

# -- Two-panel layout --
var _main_content: HBoxContainer        # left preview panel | right editor panel
var _preview_host: AspectRatioContainer # left — full-height card-detail preview at the card aspect
var _editor_panel: VBoxContainer        # right — top bar / live edit container / action bar
var _edit_host: Control                 # right — the swappable "live edit container"
# -- ASSETS panel (the 2D/3D static selector) --
var _mode_assets: VBoxContainer         # row 1: [2D crop framing | 3D object] · row 2: the asset grid
var _box_2d: PanelContainer             # clickable "2D" box hosting the crop-framing editor
var _box_3d: PanelContainer             # clickable "3D" box hosting the turntable preview
var _asset_grid: AssetPickerGrid        # the shared asset-loader grid (card art in 2D, GLBs in 3D)
var _asset_mode: int = 0                # 0 = 2D (card art), 1 = 3D (models)

# -- The live edit container's panels (one visible at a time, swapped by clicking a card region) --
## The right "dynamic" panel shows the settings for whatever region was clicked on the card preview
## (CardDetailCreaturePanel.region_clicked → _on_preview_region_clicked), and the clicked region is
## highlighted on the card:
##   STATS    — base stats (HP / DMG / SHD / SPD spinners).            ← top stats bar
##   ASSETS   — the 2D/3D selector: [2D crop framing | 3D object] + a shared asset grid.  ← card art
##   IDENTITY — card name + identity (guild/type/rarity/living/season/subclass/tag) + keywords.
##              ← name row beneath the art, and the type/guild footer bar
##   ABILITY_ATK / ABILITY_DEF — one stance editor each.              ← the ATK / DEF cells
##   CLASS    — the class-ability editor + flavor text.                ← the CLASS cell
## Base stats are ALSO edited inline on the card's top bar (compact stat-coloured textboxes + −/+).
enum EditMode { STATS, ASSETS, IDENTITY, ABILITY_ATK, ABILITY_DEF, CLASS }
var _edit_mode: int = EditMode.ASSETS
var _mode_stats: ScrollContainer
var _mode_identity: ScrollContainer
var _mode_atk: ScrollContainer
var _mode_def: ScrollContainer
var _mode_class: ScrollContainer

## The shared four-view navigation bar (SHOP / DECK BUILDER / DECK EDITOR / CARD EDITOR + BACK),
## pinned at the bottom so it matches the other card-tooling screens.
var _nav_bar: EditorNavBar

# -- Card3D (3D-object editor) state --
## A small orbit/turntable SubViewport that renders the card's 3D model (UnitModelFactory output —
## the same Empire Icon units use). The 3D object is now chosen by clicking a thumbnail in the shared
## asset grid (no more "Select Object" menu). Mirrors the Empire Icon Faction Editor's 3D preview feel.
var _v3d_viewport: SubViewport = null
var _v3d_cam: Camera3D = null
var _v3d_model_root: Node3D = null
var _v3d_model: Node3D = null
var _v3d_yaw: float = 0.6
var _v3d_pitch: float = -0.32
var _v3d_distance: float = 4.0
var _v3d_dist_min: float = 0.5
var _v3d_dist_max: float = 40.0
var _v3d_focus: Vector3 = Vector3.ZERO
var _v3d_turntable: bool = true
## Orbit / zoom / pan tuning (mirrors the shared Object Editor + EI faction editor viewer feel).
const V3D_ORBIT_SENS: float = 0.01
const V3D_ZOOM_STEP: float = 0.9
const V3D_PAN_SENS: float = 0.0016
const V3D_PITCH_MIN: float = -1.4
const V3D_PITCH_MAX: float = 1.4
const V3D_TURNTABLE_SPEED: float = 0.35

# -- Art selector state --
var _selected_art_id: StringName = &""
var _selected_art_texture: Texture2D = null

## Custom cards are per-profile: they live under the active profile directory
## (ProfileMgr.get_custom_cards_dir()) so each account keeps its own custom cards.
## These were formerly fixed user://mods/_custom_cards/ paths; they are now resolved
## per-call from ProfileMgr via _custom_mod_path() / _custom_art_dir().
const CUSTOM_MOD_ID := "_custom_cards"

## Active profile's custom-card mod directory (e.g. user://profiles/<id>/_custom_cards/).
func _custom_mod_path() -> String:
	return _profile().get_custom_cards_dir()

## Active profile's custom-card art directory.
func _custom_art_dir() -> String:
	return _profile().get_custom_cards_dir() + "art/"

var _editing_card_id: String = ""

## Core-card editing state. When a core card is loaded from the Load Core dropdown, these track
## its source .tres path and id so "Save to Core" updates that file in place (preserving editor-
## omitted fields). Both empty when the current card isn't a loaded core card — then "Save to Core"
## derives a fresh id + path from the card's name, season, and guild.
var _loaded_core_path: String = ""
var _loaded_core_id: StringName = &""

## Optional: a shipped card id to open focused on (set by a host before add_child; consumed in _ready).
## Used by the Empire Icon Faction Editor's "Edit in Card Editor" hand-off.
var preselect_card_id: StringName = &""

## When true the editor is mounted inside another screen (the EditorTabHost's "Card Editor" tab) rather
## than standalone: it drops its own ProfileBar top bar and the EditorNavBar bottom bar (the host owns
## the chrome) and clears the top margin those needed. Set before add_child() so _ready() sees it.
var embedded: bool = false

# -- Focus editor (authored crop) nodes --
## Sits atop the art column. Drag the focal point over the full art and adjust zoom; the crop box drawn
## on the source art is the WYSIWYG (the redundant square preview was removed). Edits are STAGED in
## _focus_pending and only written to the card on Apply, so framing never commits until the user asks.
## _focus_subpanel is the bordered top sub-panel that hosts _focus_editor; its visibility (not the
## editor's) is toggled so the whole panel collapses when there is no art.
var _focus_subpanel: PanelContainer
var _focus_editor: VBoxContainer
var _focus_source_frame: AspectRatioContainer
var _focus_source_rect: TextureRect
var _focus_overlay: FocusFramingOverlay
var _focus_zoom_slider: HSlider
var _focus_zoom_value: Label
var _focus_apply_btn: Button
## The staged framing being edited. Mirrors the card's committed art_focus until the user drags / zooms;
## _on_focus_apply writes it back to _preview_definition.art_focus (or null when it equals identity).
var _focus_pending: ArtFocus
var _focus_dragging: bool = false

# -- Detail view (center column) — creature-only detail (no gear column) --
var _card_preview: CardDetailCreaturePanel = null

# -- Form inputs --
var _name_input: LineEdit
var _guild_dropdown: OptionButton
var _type_dropdown: OptionButton
var _rarity_dropdown: OptionButton
var _living_dropdown: OptionButton

var _hp_spin: Dictionary   # {container, spin}
var _dmg_spin: Dictionary
var _shd_spin: Dictionary
var _spd_spin: Dictionary

var _atk_data: Dictionary  # stance ability input refs
var _def_data: Dictionary

# Class ability — full data dict matching _atk_data/_def_data structure
var _class_data: Dictionary = {}

# Keywords read-only display — updated by _rebuild_keywords_from_abilities()
var _keywords_display: Label = null

# Additional identity fields
var _season_dropdown: OptionButton = null
var _subclass_input: LineEdit = null
var _creature_tag_input: LineEdit = null

var _flavor_input: TextEdit

# -- Responsive fonts --
## Form-column controls whose font scales with the column's live width. Each entry is
## {node, base}: base is the font size at REFERENCE_FORM_WIDTH (the form's width at 1920×1080),
## and _apply_responsive_fonts scales it linearly with the current width so all form text stays
## "twice as large" at the design resolution and proportional as the window resizes.
const REFERENCE_FORM_WIDTH: float = 740.0
## A flat shrink applied on top of the width scale so the form text reads a notch smaller and the
## rows (dropdowns, stat spinners, labels) fit inside the 40% form column without clipping off its
## right edge. Tuned down from the original full-size fit, which overflowed the column.
const FORM_FONT_SCALE: float = 0.74
var _font_registry: Array[Dictionary] = []
var _last_font_scale: float = -1.0

func _ready() -> void:
	_build_layout()
	_save_btn.pressed.connect(_on_save_pressed)
	_save_core_btn.pressed.connect(_on_save_to_core_pressed)
	_reload_button.pressed.connect(_on_reload_pressed)
	_clear_button.pressed.connect(_on_clear_pressed)
	_load_card_btn.pressed.connect(_on_load_card_pressed)
	_summary_btn.pressed.connect(_on_summary_pressed)
	_delete_btn.pressed.connect(_on_delete_pressed)
	_new_btn.pressed.connect(_on_new_pressed)
	_init_preview_data()
	_build_edit_modes()
	_setup_previews()
	_apply_all_fields()  # sync form defaults into _preview_definition before first render
	_refresh_all_previews()
	# The right "dynamic" panel lands on the 2D/3D selector; clicking a card region swaps it. Highlight
	# the matching region once the card has been laid out (deferred so its rect is valid).
	_show_edit_mode(EditMode.ASSETS)
	_active_region = &"art"
	_apply_region_highlight.call_deferred()
	# Size the form text to the edit container's first laid-out width (resized keeps it proportional).
	_apply_responsive_fonts.call_deferred()
	# Hand-off from another tool (e.g. the Empire Icon Faction Editor): open already focused on a card.
	if preselect_card_id != &"":
		select_core_card(preselect_card_id)
		preselect_card_id = &""

# ===========================================================================
# Layout construction
# ===========================================================================

func _build_layout() -> void:
	MenuStyle.apply_black_background(self)

	# Outer margins frame the screen; the top margin clears the ProfileBar overlay (matches the
	# Deck Editor / Deck Builder screens).
	var frame := MarginContainer.new()
	frame.set_anchors_preset(Control.PRESET_FULL_RECT)
	frame.add_theme_constant_override("margin_left", 16)
	frame.add_theme_constant_override("margin_right", 16)
	# Embedded in the EditorTabHost there is no ProfileBar overlay to clear, so the form starts near
	# the top (just below the host's tab bar) instead of 150px down.
	frame.add_theme_constant_override("margin_top", 12 if embedded else int(TOP_BAR_CLEARANCE))
	frame.add_theme_constant_override("margin_bottom", 12)
	add_child(frame)

	var root_vbox := VBoxContainer.new()
	root_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	root_vbox.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root_vbox.add_theme_constant_override("separation", 8)
	frame.add_child(root_vbox)

	# Two panels (left preview | right editor) fill the body; the action buttons + card picker that
	# used to sit in a top strip now live inside the right editor panel (top bar + bottom bar).
	_setup_main_content(root_vbox)
	_setup_bottom_bar(root_vbox)

	# Identical top bar (profile left, Shop button right) overlaid on top of everything. The Shop
	# button is a no-op here — this is the developer card editor; navigation goes through the nav bar.
	# Skipped when embedded: the EditorTabHost owns the top chrome (the tab bar), so a second top bar
	# would only collide with it.
	if not embedded:
		var profile_bar := ProfileBar.new()
		profile_bar.shop_navigation_enabled = false
		add_child(profile_bar)

## Right-panel TOP bar: split into the green "Load card" button (left, opens the card-grid picker) and
## the gold "Summary" button (right, opens the stat-overview / comparison panel). The right panel's
## contents are still switched by clicking a region on the card preview, not from here.
func _setup_editor_top_bar(parent: VBoxContainer) -> void:
	var row := HBoxContainer.new()
	row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_theme_constant_override("separation", 8)

	_load_card_btn = Button.new()
	_load_card_btn.text = "Load card"
	MenuStyle.style_menu_button(_load_card_btn, 16, 0, 40)
	# style_menu_button sets SHRINK_CENTER + min size; set EXPAND_FILL after so the button fills its half.
	_load_card_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for state: String in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
		_load_card_btn.add_theme_color_override(state, Color("#3FBF3F"))
	row.add_child(_load_card_btn)

	_summary_btn = Button.new()
	_summary_btn.text = "Summary"
	_summary_btn.tooltip_text = "Stat overview — damage / defense potential, stance profile, and card comparison."
	MenuStyle.style_menu_button(_summary_btn, 16, 0, 40)
	_summary_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for state: String in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
		_summary_btn.add_theme_color_override(state, Color("#FFC23B"))
	row.add_child(_summary_btn)

	parent.add_child(row)

## Right-panel BOTTOM bar: every former top-strip action (Save to Core, Save Mod, Reload, Clear All,
## + New, Delete) in a wrapping button bar, with the transient save-status line beneath it.
func _setup_action_bar(parent: VBoxContainer) -> void:
	var bar := VBoxContainer.new()
	bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.add_theme_constant_override("separation", 6)

	# A FlowContainer so the six actions wrap onto a second line when the panel is narrow rather than
	# clipping off its right edge.
	var actions := FlowContainer.new()
	actions.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	actions.add_theme_constant_override("h_separation", 8)
	actions.add_theme_constant_override("v_separation", 6)

	# Save to Core writes the card back to the shipped .tres — green = commits to disk. Save Mod saves
	# a per-profile custom card.
	_save_core_btn = Button.new()
	_save_core_btn.text = "Save to Core"
	MenuStyle.style_menu_button(_save_core_btn, 15, 0, 40)
	_apply_button_palette(_save_core_btn, Color("#2E8B2E"), Color("#36A336"), Color("#236B23"), Color("#2A4A2A"))
	actions.add_child(_save_core_btn)

	_save_btn = Button.new()
	_save_btn.text = "Save Mod"
	MenuStyle.style_menu_button(_save_btn, 15, 0, 40)
	actions.add_child(_save_btn)

	_reload_button = Button.new()
	_reload_button.text = "Reload"
	_reload_button.tooltip_text = "Reload the loaded card from disk, discarding unsaved edits."
	MenuStyle.style_menu_button(_reload_button, 15, 0, 40)
	actions.add_child(_reload_button)

	_clear_button = Button.new()
	_clear_button.text = "Clear All"
	MenuStyle.style_menu_button(_clear_button, 15, 0, 40)
	# Clear All blanks every field — color it red so it reads as destructive.
	_apply_button_palette(_clear_button, Color("#A02323"), Color("#C62F2F"), Color("#7A1A1A"), Color("#5A2A2A"))
	actions.add_child(_clear_button)

	_new_btn = Button.new()
	_new_btn.text = "+ New"
	MenuStyle.style_menu_button(_new_btn, 15, 0, 40)
	actions.add_child(_new_btn)

	_delete_btn = Button.new()
	_delete_btn.text = "Delete"
	MenuStyle.style_menu_button(_delete_btn, 15, 0, 40)
	# Delete removes the custom card — color it red so it reads as destructive.
	_apply_button_palette(_delete_btn, Color("#A02323"), Color("#C62F2F"), Color("#7A1A1A"), Color("#5A2A2A"))
	actions.add_child(_delete_btn)

	bar.add_child(actions)

	# Transient save feedback below the actions.
	_save_status_label = Label.new()
	_save_status_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_save_status_label.add_theme_font_size_override("font_size", 12)
	_save_status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_save_status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	bar.add_child(_save_status_label)

	parent.add_child(bar)

## The body: a left preview panel and a right editor panel. The LEFT panel is the full card-detail
## preview — it fills the body's full height and is only as wide as a 5:7 card needs at that height
## (the row's remaining width goes to the editor). The RIGHT panel stacks the top bar (Load card +
## Card3D), the swappable live edit container, and the bottom action bar.
func _setup_main_content(parent: VBoxContainer) -> void:
	_main_content = HBoxContainer.new()
	_main_content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_main_content.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_main_content.add_theme_constant_override("separation", 12)
	parent.add_child(_main_content)

	# LEFT — the card-detail preview at the standard 5:7 portrait aspect. SHRINK horizontally so it
	# takes only the width its full height implies (set in _resize_preview_host); the editor panel
	# claims the remainder. The CardDetailCreaturePanel is added into it by _setup_previews().
	_preview_host = AspectRatioContainer.new()
	_preview_host.ratio = 5.0 / 7.0
	_preview_host.stretch_mode = AspectRatioContainer.STRETCH_FIT
	_preview_host.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_preview_host.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_preview_host.resized.connect(_resize_preview_host)
	_main_content.add_child(_preview_host)

	# RIGHT — the editor panel (top bar / live edit container / action bar).
	_setup_editor_panel(_main_content)

## Keeps the left preview panel exactly as wide as a 5:7 card at the current body height, so it grabs
## no more of the row than the card needs (the editor takes the rest). Driven by the host's resized
## signal; guarded so the custom_minimum_size write it triggers settles instead of looping.
func _resize_preview_host() -> void:
	if _preview_host == null:
		return
	var want: float = floorf(_preview_host.size.y * (5.0 / 7.0))
	if want > 0.0 and absf(_preview_host.custom_minimum_size.x - want) > 1.0:
		_preview_host.custom_minimum_size.x = want

## RIGHT editor panel: Load card + Card3D across the top, the swappable live edit container in the
## middle (filling the height), and the action button bar across the bottom.
func _setup_editor_panel(parent: HBoxContainer) -> void:
	_editor_panel = VBoxContainer.new()
	_editor_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_editor_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_editor_panel.add_theme_constant_override("separation", 8)
	parent.add_child(_editor_panel)

	_setup_editor_top_bar(_editor_panel)

	# The live edit container: a plain Control the mode panels each anchor full-rect inside (one
	# visible at a time). clip_contents keeps a tall panel from spilling over the action bar.
	_edit_host = Control.new()
	_edit_host.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_edit_host.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_edit_host.clip_contents = true
	# Re-fit every registered form font whenever the container's width changes (responsive text).
	_edit_host.resized.connect(_apply_responsive_fonts)
	_editor_panel.add_child(_edit_host)

	_setup_action_bar(_editor_panel)

## ASSETS panel — the static 2D/3D selector that replaced the old card-click mode switching. Row 1 is
## two side-by-side selectable boxes: the Crop Framing editor (labelled "2D") on the left and the 3D
## object turntable (labelled "3D") on the right. Row 2 is the shared AssetPickerGrid, which loads card
## art when the 2D box is active and 3D-model thumbnails when the 3D box is active. Clicking a box (or
## its header) selects which the grid shows; clicking a grid cell assigns it to the card.
func _build_assets_panel(parent: Control) -> void:
	_mode_assets = VBoxContainer.new()
	_mode_assets.set_anchors_preset(Control.PRESET_FULL_RECT)
	_mode_assets.add_theme_constant_override("separation", 8)
	parent.add_child(_mode_assets)

	# Row 1 — the two selectable preview boxes.
	var boxes := HBoxContainer.new()
	boxes.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	boxes.size_flags_vertical = Control.SIZE_EXPAND_FILL
	boxes.size_flags_stretch_ratio = 1.0
	boxes.add_theme_constant_override("separation", 8)
	_mode_assets.add_child(boxes)

	# 2D box — header + the crop-framing editor.
	_box_2d = _make_asset_box("2D — Card Art", boxes, 0)
	_setup_focus_editor(_box_2d_body)

	# 3D box — header + the turntable viewer.
	_box_3d = _make_asset_box("3D — Object", boxes, 1)
	_build_card3d_viewer(_box_3d_body)

	# Row 2 — the shared asset grid. Loads card art (2D) or model thumbnails (3D) per the active box.
	_asset_grid = AssetPickerGrid.new()
	_asset_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_asset_grid.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_asset_grid.size_flags_stretch_ratio = 1.1
	_asset_grid.entry_selected.connect(_on_asset_entry_selected)
	# Configure BEFORE entering the tree so the grid's _ready builds the 2D card-art view directly,
	# instead of the default all-asset-types scan. Default the view to Images from All Sources.
	_asset_grid.configure_catalog(
		[AssetCatalog.AssetType.CARD, AssetCatalog.AssetType.IMAGE], [], true,
		_custom_art_dir(), "card_art", AssetCatalog.AssetType.IMAGE)
	_mode_assets.add_child(_asset_grid)

	# Default to 2D; the grid is configured when the ASSETS panel is first shown (_show_edit_mode →
	# _set_asset_mode), so it isn't built twice at startup.
	_asset_mode = 0
	_highlight_asset_box()

## Body container of the box being built, captured so _build_assets_panel can fill each box after
## _make_asset_box returns (a box's header switches the asset mode; its body holds the preview).
var _box_2d_body: VBoxContainer = null
var _box_3d_body: VBoxContainer = null
## A full-box transparent click-catcher per box. STOP while its box is the INACTIVE selection (catches
## every click to switch to it), IGNORE while active (so the inner preview is editable) — see
## _apply_asset_box_interactivity. This is what makes clicking anywhere on the inactive box switch modes.
var _box_2d_catcher: Control = null
var _box_3d_catcher: Control = null

## Builds one selectable box: a clickable header label over a body container, plus a click-catcher
## overlay. Clicking the box (header or anywhere, via the catcher) selects `mode` (0 = 2D, 1 = 3D).
## Returns the box; its body is stashed in _box_*_body and its catcher in _box_*_catcher.
func _make_asset_box(title: String, parent: HBoxContainer, mode: int) -> PanelContainer:
	var box := PanelContainer.new()
	box.add_theme_stylebox_override("panel", _art_subpanel_style())
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	box.mouse_filter = Control.MOUSE_FILTER_STOP
	box.gui_input.connect(func(event: InputEvent) -> void:
		if event is InputEventMouseButton and (event as InputEventMouseButton).pressed \
				and (event as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
			_set_asset_mode(mode))
	parent.add_child(box)

	var body := VBoxContainer.new()
	body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 6)
	# Transparent to the mouse so a click on empty box space falls through to the box's select handler;
	# the header button and the preview controls (focus overlay / 3D viewer) still catch their own areas.
	body.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(body)

	var header := Button.new()
	header.text = title
	header.flat = true
	header.focus_mode = Control.FOCUS_NONE
	header.clip_text = true
	header.add_theme_font_size_override("font_size", 15)
	header.pressed.connect(func() -> void: _set_asset_mode(mode))
	body.add_child(header)

	# Click-catcher overlaying the whole box (added last → on top of the body). When this box is the
	# INACTIVE selection it is set mouse-STOP and swallows every click to switch to this mode, so the
	# 2D crop overlay / 3D orbit handler underneath can't eat it; while active it is IGNORE so the inner
	# preview is fully editable. Toggled by _apply_asset_box_interactivity().
	var catcher := Control.new()
	catcher.mouse_filter = Control.MOUSE_FILTER_IGNORE
	catcher.gui_input.connect(func(event: InputEvent) -> void:
		if event is InputEventMouseButton and (event as InputEventMouseButton).pressed \
				and (event as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
			_set_asset_mode(mode))
	box.add_child(catcher)

	# Fullscreen button docked at the box's top-right corner. It lives on the catcher (a non-container
	# Control, so it honours anchors) ABOVE everything, so it stays clickable whether the box is active
	# (catcher IGNORE) or inactive (catcher STOP) — a child button is hit-tested before its parent.
	var fullscreen_btn := Button.new()
	fullscreen_btn.icon = _make_fullscreen_icon()  # procedural glyph (no font dependency)
	fullscreen_btn.expand_icon = true
	fullscreen_btn.tooltip_text = "Fullscreen this panel"
	fullscreen_btn.focus_mode = Control.FOCUS_NONE
	fullscreen_btn.custom_minimum_size = Vector2(28, 28)
	fullscreen_btn.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	fullscreen_btn.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	fullscreen_btn.pressed.connect(func() -> void: _open_asset_fullscreen(mode))
	catcher.add_child(fullscreen_btn)

	if mode == 0:
		_box_2d_body = body
		_box_2d_catcher = catcher
	else:
		_box_3d_body = body
		_box_3d_catcher = catcher
	return box

## A bordered sub-panel stylebox for the asset boxes (matches the old art column's panels).
func _art_subpanel_style() -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.1, 0.1, 0.14, 0.6)
	style.border_color = Color(0.3, 0.3, 0.4, 0.6)
	style.set_border_width_all(1)
	style.set_corner_radius_all(6)
	style.set_content_margin_all(6)
	return style

## Selects which asset the grid shows (0 = 2D card art, 1 = 3D models), highlights the active box with a
## golden border, configures the shared grid for that asset type, and runs the 3D turntable only in 3D.
func _set_asset_mode(mode: int) -> void:
	_asset_mode = mode
	_highlight_asset_box()
	_apply_asset_box_interactivity()
	if _asset_grid != null:
		if mode == 0:
			# Card art: the game's cards (their art via CardDatabase) plus raw images; uploads land in the
			# per-profile custom-art dir so "My Art" imports still work. Default to Images from All Sources.
			_asset_grid.configure_catalog(
				[AssetCatalog.AssetType.CARD, AssetCatalog.AssetType.IMAGE], [], true,
				_custom_art_dir(), "card_art", AssetCatalog.AssetType.IMAGE)
		else:
			# 3D objects: every GLB/GLTF in the project, rendered to thumbnails by ModelThumbnailer.
			_asset_grid.configure_catalog([AssetCatalog.AssetType.MODEL], [], false)
	# The turntable only renders/spins while the 3D box is the active selection (and ASSETS is shown).
	var run_3d: bool = mode == 1 and _edit_mode == EditMode.ASSETS
	if run_3d:
		_refresh_card3d_preview()
	if _v3d_viewport != null:
		_v3d_viewport.render_target_update_mode = \
			SubViewport.UPDATE_ALWAYS if run_3d else SubViewport.UPDATE_DISABLED
	_v3d_turntable = run_3d
	set_process(run_3d)

## Paints the active asset box with a golden border, the inactive one with the plain sub-panel border.
func _highlight_asset_box() -> void:
	for i: int in 2:
		var box: PanelContainer = _box_2d if i == 0 else _box_3d
		if box == null:
			continue
		var style: StyleBoxFlat = _art_subpanel_style()
		if i == _asset_mode:
			style.border_color = Color("#FFC23B")
			style.set_border_width_all(3)
		box.add_theme_stylebox_override("panel", style)

## Arms each box's click-catcher: the INACTIVE box's catcher is mouse-STOP (it swallows any click on the
## box and switches to that mode), the ACTIVE box's catcher is IGNORE (so its inner preview — the 2D crop
## overlay or the 3D turntable — is editable). Without this the inner preview's own mouse handling ate the
## click and clicking the inactive box never switched the grid (the "clicking 2D stays stuck on 3D" bug).
func _apply_asset_box_interactivity() -> void:
	if _box_2d_catcher != null:
		_box_2d_catcher.mouse_filter = Control.MOUSE_FILTER_IGNORE if _asset_mode == 0 else Control.MOUSE_FILTER_STOP
	if _box_3d_catcher != null:
		_box_3d_catcher.mouse_filter = Control.MOUSE_FILTER_IGNORE if _asset_mode == 1 else Control.MOUSE_FILTER_STOP

## A grid cell was chosen: in 2D it becomes the card's art; in 3D it becomes the card's model_scene.
func _on_asset_entry_selected(entry: AssetEntry) -> void:
	if entry == null:
		return
	if _asset_mode == 0:
		var tex: Texture2D = null
		var aid: StringName = &""
		if entry.card_id != &"":
			tex = CardDatabase.get_card_texture(entry.card_id)
			aid = entry.card_id
		elif entry.runtime_texture != null:
			tex = entry.runtime_texture
			aid = StringName(entry.name)
		elif entry.path != "":
			tex = load(entry.path) as Texture2D
			aid = StringName(entry.path.get_file().get_basename())
		if tex != null:
			_select_art(aid, tex)
	else:
		_set_card_model_from_path(entry.path)

## Maps a chosen GLB onto the card (clearing any character override), or reverts to the procedural
## primitive when the path is empty/invalid. Refreshes the 3D preview.
func _set_card_model_from_path(path: String) -> void:
	if path != "" and ResourceLoader.exists(path):
		_preview_definition.model_scene = load(path) as PackedScene
		_preview_definition.model_character_id = &""
		_set_save_status("Mapped 3D object '%s' — Save to persist." % path.get_file(), true)
	else:
		_preview_definition.model_scene = null
		_set_save_status("Could not load 3D object '%s'." % path.get_file(), false)
	_refresh_card3d_preview()

# ===========================================================================
# Focus editor (authored crop) — top of the art column
# ===========================================================================

## Builds the FocusEditor block at the top of the art column: the full-art source with a draggable
## focal overlay, a zoom slider, and Reset / Apply buttons. Hidden until a card with art is selected.
## The crop box drawn over the source art is the WYSIWYG; the source art fills the panel responsively
## (no fixed pixel sizes), so the whole block scales with the resolution and always fits without
## clipping. Framing edits are STAGED — only Apply writes them onto the card definition.
func _setup_focus_editor(parent: Control) -> void:
	# A bordered region holding the crop-framing editor inside the 2D box, hidden until a card with art is
	# selected. The editor fills this panel directly — its dominant element (the source art) is an
	# AspectRatioContainer that fits inside whatever space it is given, so the block adapts to the panel's
	# height instead of overflowing it; no ScrollContainer is needed.
	_focus_subpanel = PanelContainer.new()
	_focus_subpanel.add_theme_stylebox_override("panel", _art_subpanel_style())
	_focus_subpanel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_focus_subpanel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_focus_subpanel.size_flags_stretch_ratio = 1.0
	_focus_subpanel.clip_contents = true
	_focus_subpanel.visible = false
	parent.add_child(_focus_subpanel)

	_focus_editor = VBoxContainer.new()
	_focus_editor.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_focus_editor.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_focus_editor.add_theme_constant_override("separation", 6)
	_focus_subpanel.add_child(_focus_editor)

	var header := Label.new()
	header.text = "Crop Framing"
	header.add_theme_font_size_override("font_size", 15)
	header.add_theme_color_override("font_color", Color.WHITE)
	header.clip_text = true
	_focus_editor.add_child(header)

	# Source art with the draggable focal overlay. AspectRatioContainer (STRETCH_FIT) keeps the art's
	# native shape AND always fits inside its box, so the art can never clip; SIZE_EXPAND_FILL lets it
	# absorb whatever height the panel has left after the small rows below. No fixed pixel size — the
	# frame takes the leftover column space and shrinks to fit so nothing overflows the panel.
	_focus_source_frame = AspectRatioContainer.new()
	_focus_source_frame.ratio = 1.0  # replaced with sw/sh on card load
	_focus_source_frame.stretch_mode = AspectRatioContainer.STRETCH_FIT
	_focus_source_frame.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_focus_source_frame.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_focus_editor.add_child(_focus_source_frame)

	_focus_source_rect = TextureRect.new()
	_focus_source_rect.stretch_mode = TextureRect.STRETCH_SCALE
	# EXPAND_IGNORE_SIZE zeroes the TextureRect's minimum size; without it the rect reports the full
	# 756×512 texture as its minimum, which forces the AspectRatioContainer wider than the narrow art
	# column and clips the framing editor off the right edge. Ignoring it lets the frame shrink to fit.
	_focus_source_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_focus_source_rect.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_focus_source_rect.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_focus_source_frame.add_child(_focus_source_rect)

	_focus_overlay = FocusFramingOverlay.new()
	_focus_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	_focus_overlay.focus_changed.connect(_on_focus_point_changed)
	_focus_source_rect.add_child(_focus_overlay)

	var zoom_row := HBoxContainer.new()
	zoom_row.add_theme_constant_override("separation", 6)
	_focus_editor.add_child(zoom_row)

	var zoom_label := Label.new()
	zoom_label.text = "Zoom"
	zoom_label.add_theme_font_size_override("font_size", 13)
	zoom_label.add_theme_color_override("font_color", Color.WHITE)
	zoom_row.add_child(zoom_label)

	_focus_zoom_slider = HSlider.new()
	_focus_zoom_slider.min_value = 1.0
	_focus_zoom_slider.max_value = 3.0
	_focus_zoom_slider.step = 0.05
	_focus_zoom_slider.value = 1.0
	_focus_zoom_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_focus_zoom_slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_focus_zoom_slider.value_changed.connect(_on_focus_zoom_changed)
	zoom_row.add_child(_focus_zoom_slider)

	_focus_zoom_value = Label.new()
	_focus_zoom_value.text = "1.00"
	_focus_zoom_value.add_theme_font_size_override("font_size", 13)
	_focus_zoom_value.add_theme_color_override("font_color", Color(0.7, 0.7, 0.8))
	zoom_row.add_child(_focus_zoom_value)

	# Reset / Apply share a row; both expand to fill the width and clip their text so neither ever spills
	# past the narrow column. Apply is the only thing that commits the framing to the card definition.
	var button_row := HBoxContainer.new()
	button_row.add_theme_constant_override("separation", 6)
	_focus_editor.add_child(button_row)

	var reset_btn := Button.new()
	reset_btn.text = "Reset"
	reset_btn.add_theme_font_size_override("font_size", 13)
	reset_btn.clip_text = true
	reset_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	reset_btn.pressed.connect(_on_focus_reset)
	button_row.add_child(reset_btn)

	_focus_apply_btn = Button.new()
	_focus_apply_btn.text = "Apply"
	_focus_apply_btn.add_theme_font_size_override("font_size", 13)
	_focus_apply_btn.clip_text = true
	_focus_apply_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_apply_button_palette(_focus_apply_btn,
		Color(0.18, 0.42, 0.22), Color(0.24, 0.54, 0.28), Color(0.13, 0.32, 0.16), Color(0.16, 0.18, 0.16))
	_focus_apply_btn.pressed.connect(_on_focus_apply)
	button_row.add_child(_focus_apply_btn)

## Points the focus editor at the currently selected art and the card's committed ArtFocus. Seeds the
## staged _focus_pending from the committed framing so dragging starts where the saved crop left off,
## and hides the whole block when there is no art to frame.
func _refresh_focus_editor() -> void:
	if _focus_editor == null or _focus_subpanel == null:
		return
	# Toggle the whole top sub-panel (not just the inner editor) so it collapses out of the column
	# when there is no art, handing the full height back to the art grid below.
	if _selected_art_texture == null:
		_focus_subpanel.visible = false
		return
	_focus_subpanel.visible = true

	var sw := float(_selected_art_texture.get_width())
	var sh := float(_selected_art_texture.get_height())
	_focus_source_frame.ratio = (sw / sh) if sh > 0.0 else 1.0
	_focus_source_rect.texture = _selected_art_texture

	# Seed the staged framing from whatever is committed on the card (identity when unset).
	_focus_pending = _committed_focus_copy()

	_focus_zoom_slider.set_value_no_signal(_focus_pending.zoom)
	_focus_zoom_value.text = "%.2f" % _focus_pending.zoom
	_focus_overlay.set_framing(Vector2(sw, sh), _focus_pending.focal_point, _focus_pending.zoom)
	_update_focus_apply_enabled()

## A fresh ArtFocus copying the card's currently committed framing (identity defaults when none is set).
## Used to seed the staged edit and to compare against it so Apply only lights up on real changes.
func _committed_focus_copy() -> ArtFocus:
	var copy := ArtFocus.new()
	if _preview_definition.art_focus != null:
		copy.focal_point = _preview_definition.art_focus.focal_point
		copy.zoom = _preview_definition.art_focus.zoom
	return copy

## True when a framing equals the identity crop (centered, no zoom) — i.e. nothing worth persisting.
func _focus_is_identity(focus: ArtFocus) -> bool:
	return focus == null or (focus.focal_point == Vector2(0.5, 0.5) and is_equal_approx(focus.zoom, 1.0))

## Enables Apply only when the staged framing differs from what is committed on the card, so the button
## visibly signals "you have unsaved framing changes" and reads as a no-op otherwise.
func _update_focus_apply_enabled() -> void:
	if _focus_apply_btn == null:
		return
	var committed := _committed_focus_copy()
	var changed := _focus_pending == null or _focus_pending.focal_point != committed.focal_point \
		or not is_equal_approx(_focus_pending.zoom, committed.zoom)
	_focus_apply_btn.disabled = not changed

func _on_focus_point_changed(focal_point: Vector2) -> void:
	if _focus_pending == null:
		_focus_pending = _committed_focus_copy()
	_focus_pending.focal_point = focal_point
	_update_focus_apply_enabled()

func _on_focus_zoom_changed(value: float) -> void:
	if _focus_pending == null:
		_focus_pending = _committed_focus_copy()
	_focus_pending.zoom = value
	_focus_zoom_value.text = "%.2f" % value
	if _selected_art_texture != null:
		var src := Vector2(float(_selected_art_texture.get_width()), float(_selected_art_texture.get_height()))
		_focus_overlay.set_framing(src, _focus_pending.focal_point, value)
	_update_focus_apply_enabled()

## Stages a reset to the identity crop (centered, no zoom). Like every other edit here, it does not
## touch the card until Apply is pressed — it only updates the staged framing and the overlay.
func _on_focus_reset() -> void:
	_focus_pending = ArtFocus.new()  # identity defaults: focal (0.5, 0.5), zoom 1.0
	_focus_zoom_slider.set_value_no_signal(1.0)
	_focus_zoom_value.text = "1.00"
	if _selected_art_texture != null:
		var src := Vector2(float(_selected_art_texture.get_width()), float(_selected_art_texture.get_height()))
		_focus_overlay.set_framing(src, Vector2(0.5, 0.5), 1.0)
	_update_focus_apply_enabled()

## Commits the staged framing onto the card definition. Identity framing is stored as null so the saved
## .tres / cards.json stay clean. This is the only path that writes the focal point / zoom to the card,
## so framing never persists until the user clicks Apply.
func _on_focus_apply() -> void:
	if _focus_pending == null or _focus_is_identity(_focus_pending):
		_preview_definition.art_focus = null
	else:
		var committed := ArtFocus.new()
		committed.focal_point = _focus_pending.focal_point
		committed.zoom = _focus_pending.zoom
		_preview_definition.art_focus = committed
	_refresh_all_previews()
	_update_focus_apply_enabled()

## Nulls art_focus when it equals the exact identity defaults, keeping persisted data clean.
func _normalize_art_focus() -> void:
	var f: ArtFocus = _preview_definition.art_focus
	if f != null and f.focal_point == Vector2(0.5, 0.5) and is_equal_approx(f.zoom, 1.0):
		_preview_definition.art_focus = null

## Builds an ArtFocus from a cards.json "art_focus" block (mirrors ModLoader's loader).
func _art_focus_from_json(json_focus: Dictionary) -> ArtFocus:
	var focus := ArtFocus.new()
	var fp: Variant = json_focus.get("focal_point", [0.5, 0.5])
	if fp is Array and fp.size() >= 2:
		focus.focal_point = Vector2(float(fp[0]), float(fp[1]))
	focus.zoom = float(json_focus.get("zoom", 1.0))
	return focus

## Bottom bar: the shared EditorNavBar, marking CARD EDITOR as the active view. Navigation to
## another view bubbles up via nav_requested; BACK closes the whole card-tooling flow.
## Skipped when embedded in the EditorTabHost — that shell owns navigation (its tab bar + Close), and
## the SHOP / DECK BUILDER views the nav bar offers aren't reachable from a layer's editor screen.
func _setup_bottom_bar(parent: VBoxContainer) -> void:
	if embedded:
		return
	_nav_bar = EditorNavBar.new()
	_nav_bar.set_current_view(EditorNavBar.View.CARD_EDITOR)
	_nav_bar.nav_requested.connect(func(view: int) -> void: nav_requested.emit(view))
	_nav_bar.back_requested.connect(func() -> void: back_requested.emit())
	parent.add_child(_nav_bar)

## Paints a button's normal/hover/pressed/disabled fills (keeping white text in every state).
## Ported from the Deck Editor so the save/clear/delete actions read as commit / destructive.
func _apply_button_palette(button: Button, normal_col: Color, hover_col: Color, pressed_col: Color, disabled_col: Color) -> void:
	var make_style: Callable = func(bg: Color) -> StyleBoxFlat:
		var s := StyleBoxFlat.new()
		s.bg_color = bg
		s.border_color = bg.lightened(0.25)
		s.set_border_width_all(1)
		s.set_corner_radius_all(6)
		s.content_margin_left = 12
		s.content_margin_right = 12
		s.content_margin_top = 6
		s.content_margin_bottom = 6
		return s
	button.add_theme_stylebox_override("normal", make_style.call(normal_col))
	button.add_theme_stylebox_override("hover", make_style.call(hover_col))
	button.add_theme_stylebox_override("pressed", make_style.call(pressed_col))
	button.add_theme_stylebox_override("focus", make_style.call(hover_col))
	button.add_theme_stylebox_override("disabled", make_style.call(disabled_col))
	button.add_theme_color_override("font_color", Color.WHITE)
	button.add_theme_color_override("font_hover_color", Color.WHITE)
	button.add_theme_color_override("font_pressed_color", Color.WHITE)
	button.add_theme_color_override("font_disabled_color", Color(1, 1, 1, 0.5))

# ===========================================================================
# Preview setup
# ===========================================================================

func _init_preview_data() -> void:
	_preview_definition = CardDefinition.new()
	_preview_definition.id = StringName("editor_preview")
	_preview_definition.card_name = "New Card"
	_preview_definition.faction = Constants.GuildFaction.IMPERIAL_LEGION
	_preview_definition.card_class = Constants.CardClass.MINION
	_preview_definition.rarity = Constants.Rarity.COMMON
	_preview_definition.living_type = Constants.LivingType.LIVING
	_preview_definition.hp = 3
	_preview_definition.attack = 2
	_preview_definition.defense = 1
	_preview_definition.speed = 1
	_preview_definition.season = Constants.Season.MOD
	_preview_definition.keywords = []
	# Abilities will be populated by _apply_all_fields() after the form is built.

func _setup_previews() -> void:
	# The big card-detail preview is the whole LEFT panel. Use CardDetailCreaturePanel directly (no
	# gear column needed in the editor); _preview_host (an AspectRatioContainer, 5:7 STRETCH_FIT) keeps
	# it at the standard portrait shape. Editable mode turns the card face into the live-edit surface:
	# clicking text/stat/footer/badge elements opens an inline editor right on the card, reported back
	# through edit_committed for us to apply to the live definition.
	_card_preview = CardDetailCreaturePanel.new()
	_preview_host.add_child(_card_preview)
	# Inline base-stat editing on the card's top bar (compact stat-coloured textboxes + −/+ buttons).
	_card_preview.set_editable(true)
	_card_preview.edit_committed.connect(_on_inline_edit_committed)
	# The "dynamic" right panel: clicking a card region opens that region's settings + highlights it.
	_card_preview.set_interactive(true)
	_card_preview.region_clicked.connect(_on_preview_region_clicked)

## Applies a base-stat edit committed inline on the card's top bar — the only fields edited on the card
## face. Each drives its form spinner (still the source of truth for the load / apply / save pipeline),
## then re-syncs the whole definition and refreshes so the inline edit and the right-panel form stay in
## lockstep. Everything else (name, identity, abilities, class) is edited in the right "dynamic" panel.
func _on_inline_edit_committed(path: StringName, value: Variant) -> void:
	match str(path):
		"hp":
			_hp_spin.spin.value = int(value)
		"attack":
			_dmg_spin.spin.value = int(value)
		"defense":
			_shd_spin.spin.value = int(value)
		"speed":
			_spd_spin.spin.value = int(value)
	_apply_all_fields()
	_refresh_all_previews()

## Swaps the right "dynamic" panel to the settings for the clicked card region and highlights that
## region on the preview. The name row and the type/guild footer both open the IDENTITY settings.
func _on_preview_region_clicked(region: StringName) -> void:
	match str(region):
		"stats":
			_show_edit_mode(EditMode.STATS)
		"art":
			_show_edit_mode(EditMode.ASSETS)
		"atk":
			_show_edit_mode(EditMode.ABILITY_ATK)
		"def":
			_show_edit_mode(EditMode.ABILITY_DEF)
		"class":
			_show_edit_mode(EditMode.CLASS)
		"name", "footer":
			_show_edit_mode(EditMode.IDENTITY)
		_:
			return
	_active_region = region
	_apply_region_highlight()

# ===========================================================================
# Golden region-highlight suppression + transient-overlay CanvasLayer
# ===========================================================================

## Applies the desired region highlight unless something (a popup / overlay) is suppressing it, in
## which case the highlight is parked so it can never draw over the top of that popup/overlay.
func _apply_region_highlight() -> void:
	if _card_preview == null:
		return
	_card_preview.set_highlighted_region(&"" if _highlight_suppress > 0 else _active_region)

## Begins suppressing the golden highlight (a dropdown popup opened, or an overlay shown). Reference-
## counted so overlapping suppressors each release cleanly.
func _push_highlight_suppress() -> void:
	_highlight_suppress += 1
	_apply_region_highlight()

func _pop_highlight_suppress() -> void:
	_highlight_suppress = maxi(0, _highlight_suppress - 1)
	_apply_region_highlight()

## The CanvasLayer transient overlays mount on, built lazily. A high layer keeps them above the card
## preview's top_level golden highlight (canvas layer 0) so the overlay/its popups always win.
func _ensure_overlay_layer() -> CanvasLayer:
	if _overlay_layer == null or not is_instance_valid(_overlay_layer):
		_overlay_layer = CanvasLayer.new()
		_overlay_layer.layer = 50
		add_child(_overlay_layer)
	return _overlay_layer

# ===========================================================================
# Summary panel (stat overview + card comparison)
# ===========================================================================

## Opens the summary panel for the card currently being edited. Syncs the form into the preview
## definition first so the overview reflects unsaved edits.
func _on_summary_pressed() -> void:
	_card_preview.cancel_inline_edit()
	_apply_all_fields()
	_ensure_summary_panel()
	_summary_panel.show_profiles(CardSummaryProfile.from_definition(_preview_definition))
	_push_highlight_suppress()

## Builds the summary overlay once, on the transient CanvasLayer (so it sits above the card preview's
## golden highlight). Compare opens the card picker in "compare" mode; closing pops the suppression.
func _ensure_summary_panel() -> void:
	if _summary_panel != null and is_instance_valid(_summary_panel):
		return
	_summary_panel = CardSummaryPanel.new()
	_summary_panel.compare_requested.connect(_on_summary_compare_requested)
	_summary_panel.closed.connect(_pop_highlight_suppress)
	_ensure_overlay_layer().add_child(_summary_panel)

## The summary asked for a second card to compare: tuck the summary under the picker (it lives on the
## CanvasLayer, which would otherwise draw over the picker), then open the picker in compare mode.
func _on_summary_compare_requested() -> void:
	_picker_mode = "compare"
	if _summary_panel != null:
		_summary_panel.visible = false
	_show_card_picker()

# ===========================================================================
# Asset fullscreen overlay (enlarge the 2D crop editor / 3D turntable)
# ===========================================================================

## Enlarges the chosen asset box (0 = 2D crop framing, 1 = 3D object) to a near-full-screen overlay by
## reparenting the box itself, so all its wiring (crop overlay, turntable viewport) is preserved. The
## box is made the active asset mode first so its editor / turntable is live while enlarged.
func _open_asset_fullscreen(mode: int) -> void:
	if _fullscreen_box != null:
		return
	if _asset_mode != mode:
		_set_asset_mode(mode)
	var box: PanelContainer = _box_2d if mode == 0 else _box_3d
	if box == null:
		return
	_ensure_fullscreen_overlay()
	_fullscreen_box = box
	_fullscreen_box_parent = box.get_parent()
	_fullscreen_box_index = box.get_index()
	_fullscreen_box_hflags = box.size_flags_horizontal
	_fullscreen_box_vflags = box.size_flags_vertical
	# keep_global_transform = false: the destination container owns the box's layout.
	box.reparent(_fullscreen_host, false)
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_fullscreen_overlay.visible = true
	_push_highlight_suppress()

## Returns the enlarged box to its home slot and hides the overlay.
func _close_asset_fullscreen() -> void:
	if _fullscreen_box == null:
		return
	var box: PanelContainer = _fullscreen_box
	_fullscreen_box = null
	if _fullscreen_box_parent != null and is_instance_valid(_fullscreen_box_parent):
		box.reparent(_fullscreen_box_parent, false)
		var parent: Node = _fullscreen_box_parent
		parent.move_child(box, clampi(_fullscreen_box_index, 0, parent.get_child_count() - 1))
		box.size_flags_horizontal = _fullscreen_box_hflags
		box.size_flags_vertical = _fullscreen_box_vflags
	if _fullscreen_overlay != null:
		_fullscreen_overlay.visible = false
	_pop_highlight_suppress()
	# Re-assert the box chrome / interactivity now that it is home again.
	_highlight_asset_box()
	_apply_asset_box_interactivity()

## Builds the fullscreen overlay shell once (dim backdrop + framed panel + Exit button + a host the box
## is reparented into).
func _ensure_fullscreen_overlay() -> void:
	if _fullscreen_overlay != null and is_instance_valid(_fullscreen_overlay):
		return
	_fullscreen_overlay = Control.new()
	_fullscreen_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	_fullscreen_overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	_fullscreen_overlay.visible = false
	_ensure_overlay_layer().add_child(_fullscreen_overlay)

	var dim := ColorRect.new()
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.color = Color(0.0, 0.0, 0.0, 0.72)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	_fullscreen_overlay.add_child(dim)

	var margin := MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	for m: String in ["margin_left", "margin_right", "margin_top", "margin_bottom"]:
		margin.add_theme_constant_override(m, 24)
	_fullscreen_overlay.add_child(margin)

	var panel := PanelContainer.new()
	MenuStyle.apply_popup_panel(panel)
	margin.add_child(panel)

	var vbox := VBoxContainer.new()
	vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vbox.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vbox.add_theme_constant_override("separation", 8)
	panel.add_child(vbox)

	var header := HBoxContainer.new()
	header.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(spacer)
	var exit_btn := Button.new()
	exit_btn.text = "Exit Fullscreen"
	MenuStyle.style_menu_button(exit_btn, 15, 0, 36)
	exit_btn.pressed.connect(_close_asset_fullscreen)
	header.add_child(exit_btn)
	vbox.add_child(header)

	_fullscreen_host = VBoxContainer.new()
	_fullscreen_host.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_fullscreen_host.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vbox.add_child(_fullscreen_host)

# ===========================================================================
# Preview refresh
# ===========================================================================

func _rebuild_preview_instance() -> void:
	_preview_instance = TCGCardInstance.create_from_definition(_preview_definition, true)
	# Fix face-down bug: force AWAKE state so editor previews always show face-up.
	# Without this, ICONs get PORTAL (sickness=2) and show the card-back overlay.
	_preview_instance.creature_state = Constants.CreatureState.AWAKE
	_preview_instance.turns_until_active = 0

func _refresh_all_previews() -> void:
	_rebuild_preview_instance()

	if _selected_art_texture:
		CardDatabase._texture_cache[_preview_definition.id] = _selected_art_texture
	else:
		CardDatabase._texture_cache.erase(_preview_definition.id)

	# The big left card-detail preview.
	_update_detail_preview()

	# Keep the color-coded dropdowns (guild / rarity / element) in sync with the current values —
	# covers both live edits and programmatic loads.
	_refresh_dynamic_colors()

	# Keep the 3D preview in step while the 3D box is the active selection (a load, or a faction / rarity
	# / shape edit, changes the rendered model). Guarded so ordinary text edits stay cheap.
	if _edit_mode == EditMode.ASSETS and _asset_mode == 1 and _v3d_model_root != null:
		_refresh_card3d_preview()

func _update_detail_preview() -> void:
	if _card_preview == null:
		return
	_card_preview.update_card(_preview_instance)
	_card_preview.apply_guild_style(_preview_definition.faction)

# ===========================================================================
# Editor form construction
# ===========================================================================

## Builds the six live-edit mode panels into the container and leaves them hidden — _ready() reveals
## the default via _show_edit_mode(), and clicking a card region swaps which shows. Each panel reuses
## the existing section builders, so the whole load / apply / save pipeline (and every widget
## reference) is unchanged; only WHERE the sections live moved. STATS/IDENTITY/ATK/DEF/CLASS are
## vertical scrolls (their forms can be tall); ASSETS fills the bounded container so its grid / 3D
## viewport size correctly. Every section builder must run so _apply_all_fields() finds its widgets.
func _build_edit_modes() -> void:
	# STATS — the base stats (HP / DMG / SHD / SPD). Reached by clicking the card's top bar.
	var stats_form := _make_scroll_mode()
	_mode_stats = stats_form.get_parent() as ScrollContainer
	stats_form.add_child(_build_stats_section())

	# IDENTITY — card name + identity dropdowns + the derived keywords readout. Reached by clicking the
	# name row beneath the art, or the type/guild footer bar.
	var id_form := _make_scroll_mode()
	_mode_identity = id_form.get_parent() as ScrollContainer
	id_form.add_child(_build_name_row())
	id_form.add_child(_build_identity_section())
	id_form.add_child(_build_keywords_display_section())

	# ATK / DEF — one stance editor each. Reached by clicking the matching ability cell.
	var atk_form := _make_scroll_mode()
	_mode_atk = atk_form.get_parent() as ScrollContainer
	var atk_section := _build_ability_section(true)
	atk_section.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	atk_form.add_child(atk_section)

	var def_form := _make_scroll_mode()
	_mode_def = def_form.get_parent() as ScrollContainer
	var def_section := _build_ability_section(false)
	def_section.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	def_form.add_child(def_section)

	# CLASS — the class-ability editor + the card's flavor text. Reached by clicking the CLASS cell.
	var class_form := _make_scroll_mode()
	_mode_class = class_form.get_parent() as ScrollContainer
	class_form.add_child(_build_class_ability_section())
	class_form.add_child(_build_flavor_section())

	# ASSETS — the static 2D/3D selector (crop framing + 3D object on top, the shared asset grid below).
	_build_assets_panel(_edit_host)

	for panel: Control in [_mode_stats, _mode_identity, _mode_atk, _mode_def, _mode_class, _mode_assets]:
		panel.visible = false

## A live-edit mode panel: a vertical ScrollContainer (h-scroll disabled so responsive fonts shrink the
## text to width instead of overflowing) anchored full-rect in the container, holding one form VBox
## child. Returns the form VBox to fill; its parent is the ScrollContainer (the mode panel itself).
func _make_scroll_mode() -> VBoxContainer:
	var scroll := ScrollContainer.new()
	scroll.set_anchors_preset(Control.PRESET_FULL_RECT)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_edit_host.add_child(scroll)
	var form := VBoxContainer.new()
	form.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	form.add_theme_constant_override("separation", 16)
	scroll.add_child(form)
	return form

## The card-name row for the IDENTITY panel (the name field used to live in the old top strip). Edits
## flow straight into the live preview, like every other identity field.
func _build_name_row() -> HBoxContainer:
	_name_input = LineEdit.new()
	_name_input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_name_input.placeholder_text = "Card name"
	_name_input.text = "New Card"
	_name_input.select_all_on_focus = true
	_reg_font(_name_input, 26)
	_name_input.text_changed.connect(func(text: String) -> void:
		_preview_definition.card_name = text
		_refresh_all_previews())
	return _make_labeled_row("Name:", _name_input)

## Reveals exactly one live-edit mode panel and hides the rest. Entering ASSETS refreshes the crop
## editor and re-applies the active 2D/3D sub-mode (which drives the turntable on/off); leaving ASSETS
## parks the viewport so it stops rendering. The turntable only processes while ASSETS is showing.
func _show_edit_mode(mode: int) -> void:
	_edit_mode = mode
	if _mode_stats != null:
		_mode_stats.visible = mode == EditMode.STATS
	if _mode_identity != null:
		_mode_identity.visible = mode == EditMode.IDENTITY
	if _mode_atk != null:
		_mode_atk.visible = mode == EditMode.ABILITY_ATK
	if _mode_def != null:
		_mode_def.visible = mode == EditMode.ABILITY_DEF
	if _mode_class != null:
		_mode_class.visible = mode == EditMode.CLASS
	if _mode_assets != null:
		_mode_assets.visible = mode == EditMode.ASSETS
	if mode == EditMode.ASSETS:
		_refresh_focus_editor()
		# Re-apply the active 2D/3D sub-mode (configures the grid + drives the turntable on/off).
		_set_asset_mode(_asset_mode)
	else:
		# Leaving the assets panel — stop the turntable so it isn't rendering off-screen.
		if _v3d_viewport != null:
			_v3d_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
		_v3d_turntable = false
		set_process(false)

# ===========================================================================
# Card3D — the 3D-object turntable (inside the ASSETS panel's 3D box)
# ===========================================================================

## Builds the turntable SubViewport that renders the card's 3D model (UnitModelFactory output — exactly
## what Empire Icon spawns) into the 3D box. The object is chosen from the shared asset grid, so there
## is no Select Object menu. Mirrors the EI Faction Editor viewer.
func _build_card3d_viewer(parent: Control) -> void:
	# The live 3D preview (the object is chosen from the asset grid, so there is no Select Object menu).
	var viewer := Panel.new()
	viewer.custom_minimum_size = Vector2(0, 160)
	viewer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	viewer.size_flags_vertical = Control.SIZE_EXPAND_FILL
	viewer.clip_contents = true
	viewer.gui_input.connect(_on_card3d_viewer_input)
	parent.add_child(viewer)

	var svc := SubViewportContainer.new()
	svc.set_anchors_preset(Control.PRESET_FULL_RECT)
	svc.stretch = true
	svc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	viewer.add_child(svc)

	_v3d_viewport = SubViewport.new()
	_v3d_viewport.own_world_3d = true
	_v3d_viewport.transparent_bg = false
	_v3d_viewport.msaa_3d = Viewport.MSAA_2X
	_v3d_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	svc.add_child(_v3d_viewport)
	_build_card3d_viewport_scene()

	var hint := Label.new()
	hint.text = "Drag to orbit · wheel to zoom · double-click to reset"
	hint.add_theme_color_override("font_color", Color(0.55, 0.58, 0.66))
	_reg_font(hint, 18)
	parent.add_child(hint)

## The SubViewport contents: environment, key + fill lights, an orbit camera, and the model root.
func _build_card3d_viewport_scene() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.10, 0.11, 0.14)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.5, 0.52, 0.58)
	env.ambient_light_energy = 1.0
	var we := WorldEnvironment.new()
	we.environment = env
	_v3d_viewport.add_child(we)

	var key := DirectionalLight3D.new()
	key.rotation_degrees = Vector3(-45.0, 40.0, 0.0)
	key.light_energy = 1.15
	_v3d_viewport.add_child(key)
	var fill := DirectionalLight3D.new()
	fill.rotation_degrees = Vector3(-20.0, -130.0, 0.0)
	fill.light_energy = 0.45
	_v3d_viewport.add_child(fill)

	_v3d_cam = Camera3D.new()
	_v3d_cam.fov = 45.0
	_v3d_cam.current = true
	_v3d_viewport.add_child(_v3d_cam)

	_v3d_model_root = Node3D.new()
	_v3d_model_root.name = "ModelRoot"
	_v3d_viewport.add_child(_v3d_model_root)
	_update_card3d_camera()

## (Re)builds the previewed model from the current card definition and frames the camera on it. Built
## via UnitModelFactory.build_fresh so faction / rarity / shape changes aren't masked by its cache.
func _refresh_card3d_preview() -> void:
	if _v3d_model_root == null:
		return
	if _v3d_model != null and is_instance_valid(_v3d_model):
		_v3d_model.queue_free()
	_v3d_model = UnitModelFactory.build_fresh(_preview_definition)
	_v3d_model_root.add_child(_v3d_model)
	_frame_card3d_model(GlbLibrary.merged_aabb(_v3d_model))

## Frames the orbit camera on a model's bounds (mirrors the EI faction editor's _frame_model).
func _frame_card3d_model(aabb: AABB) -> void:
	var diag: float = maxf(aabb.size.length(), 0.5)
	_v3d_focus = aabb.position + aabb.size * 0.5
	_v3d_distance = diag * 1.5
	_v3d_dist_min = diag * 0.15
	_v3d_dist_max = diag * 8.0
	_v3d_yaw = 0.6
	_v3d_pitch = -0.32
	_update_card3d_camera()

func _update_card3d_camera() -> void:
	if _v3d_cam == null:
		return
	var basis := Basis.from_euler(Vector3(_v3d_pitch, _v3d_yaw, 0.0))
	_v3d_cam.position = _v3d_focus + basis * Vector3(0.0, 0.0, _v3d_distance)
	_v3d_cam.look_at(_v3d_focus, Vector3.UP)
	_v3d_cam.near = maxf(0.01, _v3d_distance * 0.01)
	_v3d_cam.far = _v3d_distance * 4.0 + 100.0

func _on_card3d_viewer_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if not mb.pressed:
			return
		# A click on the 3D preview also selects the 3D box (the viewer sits on top of the box, so the
		# box's own click-to-select never sees it). A plain click won't orbit (that needs drag), so this
		# is a safe place to switch.
		if mb.button_index == MOUSE_BUTTON_LEFT and _asset_mode != 1:
			_set_asset_mode(1)
		if mb.double_click:
			if _v3d_model != null:
				_frame_card3d_model(GlbLibrary.merged_aabb(_v3d_model))
		elif mb.button_index == MOUSE_BUTTON_WHEEL_UP:
			_v3d_distance = clampf(_v3d_distance * V3D_ZOOM_STEP, _v3d_dist_min, _v3d_dist_max)
			_update_card3d_camera()
		elif mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_v3d_distance = clampf(_v3d_distance / V3D_ZOOM_STEP, _v3d_dist_min, _v3d_dist_max)
			_update_card3d_camera()
	elif event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		if mm.button_mask & MOUSE_BUTTON_MASK_LEFT:
			_v3d_turntable = false
			_v3d_yaw -= mm.relative.x * V3D_ORBIT_SENS
			_v3d_pitch = clampf(_v3d_pitch - mm.relative.y * V3D_ORBIT_SENS, V3D_PITCH_MIN, V3D_PITCH_MAX)
			_update_card3d_camera()
		elif mm.button_mask & MOUSE_BUTTON_MASK_RIGHT:
			var basis := Basis.from_euler(Vector3(_v3d_pitch, _v3d_yaw, 0.0))
			_v3d_focus += basis * Vector3(-mm.relative.x, mm.relative.y, 0.0) * _v3d_distance * V3D_PAN_SENS
			_update_card3d_camera()

func _process(delta: float) -> void:
	if _edit_mode == EditMode.ASSETS and _asset_mode == 1 and _v3d_turntable and _v3d_cam != null:
		_v3d_yaw += V3D_TURNTABLE_SPEED * delta
		_update_card3d_camera()

# ---------------------------------------------------------------------------
# Card Identity section
# ---------------------------------------------------------------------------

func _build_identity_section() -> VBoxContainer:
	var section := VBoxContainer.new()
	section.add_theme_constant_override("separation", 8)
	section.add_child(_make_section_header("Card Identity"))

	# The card name is the row above this section (built by _build_name_row, added to the IDENTITY
	# panel before this), so it sits with the rest of the identity settings.

	# Two columns to use the space to the right of a single column: Guild / Type / Rarity / Living on
	# the left, Season / Subclass / Tag on the right.
	var cols := HBoxContainer.new()
	cols.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cols.add_theme_constant_override("separation", 16)
	section.add_child(cols)

	var left_col := VBoxContainer.new()
	left_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left_col.add_theme_constant_override("separation", 8)
	cols.add_child(left_col)

	var right_col := VBoxContainer.new()
	right_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right_col.add_theme_constant_override("separation", 8)
	cols.add_child(right_col)

	# --- Left column ---
	# Guild — custom popup so each row's TEXT reads in that guild's primary (fill) colour (lifted for
	# legibility on the dark popup), with a matching colour swatch; the selected face is tinted to match.
	_guild_dropdown = ThemedDropdown.new()
	for guild: int in Constants.GuildFaction.values():
		_guild_dropdown.add_icon_item(
			_make_color_swatch(Constants.GUILD_FILL_COLORS.get(guild, Color.GRAY)),
			Constants.GUILD_DISPLAY_NAMES.get(guild, "Unknown"), guild)
	_reg_option(_guild_dropdown, 26)
	_guild_dropdown.use_custom_popup = true
	for i: int in range(_guild_dropdown.get_item_count()):
		_guild_dropdown.set_item_text_color(i,
			_readable_on_dark(Constants.GUILD_FILL_COLORS.get(_guild_dropdown.get_item_id(i), Color.GRAY)))
	_guild_dropdown.item_selected.connect(func(idx: int):
		_preview_definition.faction = _guild_dropdown.get_item_id(idx)
		# Auto-set season based on guild using GUILD_SEASON_MAP
		var guild_id: int = _guild_dropdown.get_item_id(idx)
		if Constants.GUILD_SEASON_MAP.has(guild_id):
			var mapped_season: int = Constants.GUILD_SEASON_MAP[guild_id]
			_preview_definition.season = mapped_season
			for si: int in range(_season_dropdown.get_item_count()):
				if _season_dropdown.get_item_id(si) == mapped_season:
					_season_dropdown.selected = si
					break
		_refresh_all_previews()
	)
	left_col.add_child(_make_labeled_row("Guild:", _guild_dropdown))

	# Card type
	_type_dropdown = ThemedDropdown.new()
	_type_dropdown.add_item("Minion", Constants.CardClass.MINION)
	_type_dropdown.add_item("Icon", Constants.CardClass.ICON)
	_type_dropdown.add_item("Gear", Constants.CardClass.GEAR)
	_type_dropdown.add_item("Special", Constants.CardClass.SPECIAL)
	_reg_option(_type_dropdown, 26)
	_type_dropdown.item_selected.connect(func(idx: int):
		_preview_definition.card_class = _type_dropdown.get_item_id(idx)
		_refresh_all_previews()
	)
	left_col.add_child(_make_labeled_row("Type:", _type_dropdown))

	# Rarity — custom popup so each row's TEXT reads in its rarity colour (lifted for legibility), with a
	# matching swatch; the selected face is tinted to match.
	_rarity_dropdown = ThemedDropdown.new()
	for rarity: int in [Constants.Rarity.COMMON, Constants.Rarity.ODD, Constants.Rarity.RARE, Constants.Rarity.EXOTIC]:
		_rarity_dropdown.add_icon_item(
			_make_color_swatch(Constants.RARITY_COLORS.get(rarity, Color.GRAY)),
			Constants.Rarity.keys()[rarity].capitalize(), rarity)
	_reg_option(_rarity_dropdown, 26)
	_rarity_dropdown.use_custom_popup = true
	for i: int in range(_rarity_dropdown.get_item_count()):
		_rarity_dropdown.set_item_text_color(i,
			_readable_on_dark(Constants.RARITY_COLORS.get(_rarity_dropdown.get_item_id(i), Color.GRAY)))
	_rarity_dropdown.item_selected.connect(func(idx: int):
		_preview_definition.rarity = _rarity_dropdown.get_item_id(idx)
		_refresh_all_previews()
	)
	left_col.add_child(_make_labeled_row("Rarity:", _rarity_dropdown))

	# Living type — each item carries the same name-line badge the card detail view shows (heart = Living,
	# skull = Undead, cog = Mech), composited onto its light-grey backing so it reads as a thumbnail.
	_living_dropdown = ThemedDropdown.new()
	_living_dropdown.add_icon_item(_make_badge_thumbnail(Constants.get_living_type_icon(Constants.LivingType.LIVING)), "Living", Constants.LivingType.LIVING)
	_living_dropdown.add_icon_item(_make_badge_thumbnail(Constants.get_living_type_icon(Constants.LivingType.UNDEAD)), "Undead", Constants.LivingType.UNDEAD)
	# Mech is S27-exclusive but core S27 cards use it, so the editor must be able to represent it.
	_living_dropdown.add_icon_item(_make_badge_thumbnail(Constants.get_living_type_icon(Constants.LivingType.MECH)), "Mech", Constants.LivingType.MECH)
	_reg_option(_living_dropdown, 26)
	_living_dropdown.item_selected.connect(func(idx: int):
		_preview_definition.living_type = _living_dropdown.get_item_id(idx)
		_refresh_all_previews()
	)
	left_col.add_child(_make_labeled_row("Living:", _living_dropdown))

	# --- Right column ---
	# Season — custom cards are MOD; other values usable for specialized mods
	_season_dropdown = ThemedDropdown.new()
	for s: int in Constants.Season.values():
		_season_dropdown.add_item(Constants.Season.keys()[s], s)
	_reg_option(_season_dropdown, 26)
	# Default to MOD
	for i: int in range(_season_dropdown.get_item_count()):
		if _season_dropdown.get_item_id(i) == Constants.Season.MOD:
			_season_dropdown.selected = i
			break
	_season_dropdown.item_selected.connect(func(_idx: int):
		_preview_definition.season = _season_dropdown.get_selected_id()
		_refresh_all_previews()
	)
	right_col.add_child(_make_labeled_row("Season:", _season_dropdown))

	# Subclass — display label tied to class ability (e.g. "Arch Mage", "Pit Fighter")
	_subclass_input = LineEdit.new()
	_subclass_input.placeholder_text = "e.g. Arch Mage"
	_reg_font(_subclass_input, 26)
	_subclass_input.text_changed.connect(func(t: String):
		_preview_definition.subclass = t
		_refresh_all_previews()
	)
	right_col.add_child(_make_labeled_row("Subclass:", _subclass_input))

	# Creature tag — StringName used for loot table matching
	_creature_tag_input = LineEdit.new()
	_creature_tag_input.placeholder_text = "e.g. scraphopper"
	_reg_font(_creature_tag_input, 26)
	_creature_tag_input.text_changed.connect(func(t: String):
		_preview_definition.creature_tag = StringName(t)
		_refresh_all_previews()
	)
	right_col.add_child(_make_labeled_row("Tag:", _creature_tag_input))

	return section

# ---------------------------------------------------------------------------
# Base Stats section
# ---------------------------------------------------------------------------

func _build_stats_section() -> VBoxContainer:
	var section := VBoxContainer.new()
	section.add_theme_constant_override("separation", 8)
	section.add_child(_make_section_header("Base Stats"))

	# A FlowContainer (not an HBox) so the four stat spinners wrap onto a second line when the form
	# column is too narrow to hold them all, rather than overflowing and clipping off the right edge.
	var stats_row := FlowContainer.new()
	stats_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	stats_row.add_theme_constant_override("h_separation", 16)
	stats_row.add_theme_constant_override("v_separation", 8)

	# Minimums are 0 (not 1) so loading GEAR/SPECIAL core cards — which carry hp=0 / speed=0 — and
	# re-saving them doesn't clamp those stats up to 1. Maxima sit above the highest shipped values.
	_hp_spin = _make_stat_spin("HP", Constants.STAT_COLORS.hp, 0, 20, 3)
	_dmg_spin = _make_stat_spin("DMG", Constants.STAT_COLORS.dmg, 0, 10, 2)
	_shd_spin = _make_stat_spin("SHD", Constants.STAT_COLORS.shd, 0, 10, 1)
	_spd_spin = _make_stat_spin("SPD", Constants.STAT_COLORS.spd, 0, 5, 1)

	stats_row.add_child(_hp_spin.container)
	stats_row.add_child(_dmg_spin.container)
	stats_row.add_child(_shd_spin.container)
	stats_row.add_child(_spd_spin.container)

	section.add_child(stats_row)
	return section

func _make_stat_spin(label_text: String, color: Color, min_val: int, max_val: int, default_val: int) -> Dictionary:
	var container := HBoxContainer.new()
	container.add_theme_constant_override("separation", 4)

	var label := Label.new()
	label.text = label_text + ":"
	label.add_theme_color_override("font_color", color)
	_reg_font(label, 26)
	container.add_child(label)

	var spin := SpinBox.new()
	spin.min_value = min_val
	spin.max_value = max_val
	spin.value = default_val
	spin.custom_minimum_size.x = 74
	# The value text reads in the stat's color too (not just the label).
	spin.add_theme_color_override("font_color", color)
	_reg_font(spin, 24)
	spin.value_changed.connect(func(_val: float):
		_apply_stats()
		_refresh_all_previews()
	)
	container.add_child(spin)

	return {container = container, spin = spin}

func _apply_stats() -> void:
	_preview_definition.hp = int(_hp_spin.spin.value)
	_preview_definition.attack = int(_dmg_spin.spin.value)
	_preview_definition.defense = int(_shd_spin.spin.value)
	_preview_definition.speed = int(_spd_spin.spin.value)

# ---------------------------------------------------------------------------
# Keywords read-only display
# ---------------------------------------------------------------------------

func _build_keywords_display_section() -> VBoxContainer:
	var section := VBoxContainer.new()
	section.add_theme_constant_override("separation", 4)
	section.add_child(_make_section_header("Keywords"))
	_keywords_display = Label.new()
	_keywords_display.text = "(none)"
	_keywords_display.add_theme_color_override("font_color", Color(0.6, 0.6, 0.7))
	_keywords_display.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_reg_font(_keywords_display, 22)
	section.add_child(_keywords_display)
	return section

# ---------------------------------------------------------------------------
# Stance Ability sections
# (ATK and DEF each live in their own dynamic-panel mode — see _build_edit_modes)
# ---------------------------------------------------------------------------

func _build_ability_section(is_attack: bool) -> Control:
	# A thick red (ATK) / blue (DEF) border wraps the whole stance section.
	var border_color := Color("#CC2222") if is_attack else Color("#4488FF")
	var panel := PanelContainer.new()
	var box_style := StyleBoxFlat.new()
	box_style.bg_color = Color(0.08, 0.08, 0.11, 0.5)
	box_style.border_color = border_color
	box_style.set_border_width_all(4)
	box_style.set_corner_radius_all(6)
	box_style.set_content_margin_all(8)
	panel.add_theme_stylebox_override("panel", box_style)

	var section := VBoxContainer.new()
	section.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	section.add_theme_constant_override("separation", 6)
	panel.add_child(section)
	# Renamed: "Attack Stance"/"Defense Stance" → "ATK"/"DEF", tinted to match the border.
	section.add_child(_make_section_header("ATK" if is_attack else "DEF", border_color))

	var data := {}

	# Ability name
	data.ability_name_input = LineEdit.new()
	data.ability_name_input.placeholder_text = "Basic Attack" if is_attack else "Basic Defense"
	data.ability_name_input.text = "Basic Attack" if is_attack else "Basic Defense"
	_reg_font(data.ability_name_input, 24)
	data.ability_name_input.text_changed.connect(func(_t: String): _apply_ability(is_attack, data); _refresh_all_previews())
	section.add_child(_make_labeled_row("Name:", data.ability_name_input))

	# Description
	data.description_input = TextEdit.new()
	data.description_input.placeholder_text = "Ability description..."
	data.description_input.text = "A standard attack." if is_attack else "A standard defense."
	data.description_input.custom_minimum_size.y = 56
	# Wrap at the field's edge so a long description stays inside the narrow stance panel rather than
	# scrolling sideways or clipping off its right edge.
	data.description_input.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	_reg_font(data.description_input, 22)
	data.description_input.text_changed.connect(func(): _apply_ability(is_attack, data); _refresh_all_previews())
	section.add_child(data.description_input)

	# Element — value text reads in the element's color (see _refresh_dynamic_colors).
	data.element = ThemedDropdown.new()
	for element: int in Constants.ElementType.values():
		data.element.add_item(Constants.ElementType.keys()[element], element)
	_reg_option(data.element, 24)
	data.element.item_selected.connect(func(_idx: int): _apply_ability(is_attack, data); _refresh_all_previews())
	section.add_child(_make_labeled_row("Element:", data.element))

	# Elemental chance — sits directly below the element line.
	data.ele_chance = SpinBox.new()
	data.ele_chance.min_value = 0
	data.ele_chance.max_value = 100
	data.ele_chance.suffix = "%"
	data.ele_chance.custom_minimum_size.x = 78
	_reg_font(data.ele_chance, 24)
	data.ele_chance.value_changed.connect(func(_val: float): _apply_ability(is_attack, data); _refresh_all_previews())
	section.add_child(_make_labeled_row("Ele %:", data.ele_chance))

	# Attack type — each item carries the same badge the ability cell shows (sword / bow / pentagram),
	# composited onto its light-grey backing so it reads as a thumbnail on the dark dropdown.
	data.atk_type = ThemedDropdown.new()
	data.atk_type.add_icon_item(_make_badge_thumbnail(Constants.get_attack_type_icon(Constants.AttackType.MELEE)), "Melee", Constants.AttackType.MELEE)
	data.atk_type.add_icon_item(_make_badge_thumbnail(Constants.get_attack_type_icon(Constants.AttackType.RANGED)), "Ranged", Constants.AttackType.RANGED)
	data.atk_type.add_icon_item(_make_badge_thumbnail(Constants.get_attack_type_icon(Constants.AttackType.SPELL)), "Spell", Constants.AttackType.SPELL)
	_reg_option(data.atk_type, 24)
	data.atk_type.item_selected.connect(func(_idx: int): _apply_ability(is_attack, data); _refresh_all_previews())
	section.add_child(_make_labeled_row("Type:", data.atk_type))

	# Modifier row — a FlowContainer so the DMG / SHD / SPD spinners wrap instead of overflowing the
	# narrow half-width stance panel and clipping off its right edge.
	var mod_row := FlowContainer.new()
	mod_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mod_row.add_theme_constant_override("h_separation", 12)
	mod_row.add_theme_constant_override("v_separation", 6)

	data.dmg_mod = _make_small_spin("DMG", Constants.STAT_COLORS.dmg, -5, 10, 2 if is_attack else 0)
	data.shd_mod = _make_small_spin("SHD", Constants.STAT_COLORS.shd, -5, 10, 0 if is_attack else 1)
	data.spd_mod = _make_small_spin("SPD", Constants.STAT_COLORS.spd, -3, 3, 0)

	mod_row.add_child(data.dmg_mod.container)
	mod_row.add_child(data.shd_mod.container)
	mod_row.add_child(data.spd_mod.container)
	section.add_child(mod_row)

	for spin_data: Dictionary in [data.dmg_mod, data.shd_mod, data.spd_mod]:
		spin_data.spin.value_changed.connect(func(_val: float): _apply_ability(is_attack, data); _refresh_all_previews())

	# Keyword
	data.keyword = ThemedDropdown.new()
	data.keyword.add_item("(none)", 0)
	for i: int in range(Constants.ALL_KEYWORDS.size()):
		data.keyword.add_item(str(Constants.ALL_KEYWORDS[i]), i + 1)
	_reg_option(data.keyword, 24)
	data.keyword.item_selected.connect(func(_idx: int): _update_keyword_param_row(data); _apply_ability(is_attack, data); _refresh_all_previews())
	section.add_child(_make_labeled_row("Keyword:", data.keyword))

	# Keyword parameter — the percentage a parametric keyword takes (DODGE / STUN / RESIST*). Hidden
	# until such a keyword is selected (see _update_keyword_param_row); written to ability.keyword_value.
	data.kw_value = SpinBox.new()
	data.kw_value.min_value = 0
	data.kw_value.max_value = 100
	data.kw_value.suffix = "%"
	data.kw_value.custom_minimum_size.x = 78
	_reg_font(data.kw_value, 24)
	data.kw_value.value_changed.connect(func(_v: float): _apply_ability(is_attack, data); _refresh_all_previews())
	data.kw_value_row = _make_labeled_row("Dodge %:", data.kw_value)
	data.kw_value_label = data.kw_value_row.get_child(0) as Label
	data.kw_value_row.visible = false
	section.add_child(data.kw_value_row)

	# Elemental resistances — one CheckBox per ElementType, each labelled in its element's color.
	var resist_label := Label.new()
	resist_label.text = "Resistances:"
	resist_label.add_theme_color_override("font_color", Color(0.7, 0.7, 0.7))
	resist_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_reg_font(resist_label, 22)
	section.add_child(resist_label)

	var resist_flow := FlowContainer.new()
	resist_flow.add_theme_constant_override("h_separation", 4)
	resist_flow.add_theme_constant_override("v_separation", 2)
	data.resist_checks = []
	for elem: int in Constants.ElementType.values():
		var cb := CheckBox.new()
		cb.text = Constants.ElementType.keys()[elem].capitalize()
		# Element-coloured label with a white outline so dark element colours (POISON = black, …) read.
		_apply_element_text_style(cb, elem)
		_reg_font(cb, 22)
		cb.toggled.connect(func(_on: bool): _apply_ability(is_attack, data); _refresh_all_previews())
		resist_flow.add_child(cb)
		data.resist_checks.append(cb)
	section.add_child(resist_flow)

	if is_attack:
		_atk_data = data
	else:
		_def_data = data

	return panel

func _apply_ability(is_attack: bool, data: Dictionary) -> void:
	var existing: CardAbility = _preview_definition.attack_ability if is_attack else _preview_definition.defense_ability
	var ability: CardAbility = existing if existing != null else CardAbility.new()
	ability.ability_name = data.ability_name_input.text.strip_edges()
	ability.description = data.description_input.text.strip_edges()
	ability.element = data.element.get_selected_id()
	ability.attack_type = data.atk_type.get_selected_id()
	ability.damage_modifier = int(data.dmg_mod.spin.value)
	ability.shield_modifier = int(data.shd_mod.spin.value)
	ability.speed_modifier = int(data.spd_mod.spin.value)
	ability.elemental_chance = int(data.ele_chance.value)
	var kw_idx: int = data.keyword.selected
	ability.keyword = Constants.ALL_KEYWORDS[kw_idx - 1] if kw_idx > 0 else &""
	# Standardized keyword parameter (0-100), only for parametric keywords; -1 (unset) otherwise so a
	# non-parametric keyword never carries a stray value.
	ability.keyword_value = int(data.kw_value.value) if (_keyword_is_parametric(ability.keyword) and data.has("kw_value")) else -1
	ability.elemental_resistances.clear()
	for i: int in range(data.resist_checks.size()):
		if data.resist_checks[i].button_pressed:
			ability.elemental_resistances.append(Constants.ElementType.values()[i])
	if is_attack:
		_preview_definition.attack_ability = ability
	else:
		_preview_definition.defense_ability = ability
	_rebuild_keywords_from_abilities()

# ---------------------------------------------------------------------------
# Class Ability section
# ---------------------------------------------------------------------------

func _build_class_ability_section() -> VBoxContainer:
	var section := VBoxContainer.new()
	section.add_theme_constant_override("separation", 6)
	# Renamed: "Class Ability" → "CLASS".
	section.add_child(_make_section_header("Class"))

	# All same fields as attack/defense, stored in _class_data
	_class_data = {}

	# Ability name
	_class_data.ability_name_input = LineEdit.new()
	_class_data.ability_name_input.placeholder_text = "Class Ability"
	_class_data.ability_name_input.text = "Class Ability"
	_reg_font(_class_data.ability_name_input, 24)
	_class_data.ability_name_input.text_changed.connect(func(_t: String): _apply_class_ability(); _refresh_all_previews())
	section.add_child(_make_labeled_row("Name:", _class_data.ability_name_input))

	# Description
	_class_data.description_input = TextEdit.new()
	_class_data.description_input.placeholder_text = "Ability description..."
	_class_data.description_input.text = "A passive ability unique to this creature."
	_class_data.description_input.custom_minimum_size.y = 56
	# Wrap at the field's edge so a long description stays inside the form column.
	_class_data.description_input.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	_reg_font(_class_data.description_input, 22)
	_class_data.description_input.text_changed.connect(func(): _apply_class_ability(); _refresh_all_previews())
	section.add_child(_class_data.description_input)

	# Element — value text reads in the element's color (see _refresh_dynamic_colors).
	_class_data.element = ThemedDropdown.new()
	for element: int in Constants.ElementType.values():
		_class_data.element.add_item(Constants.ElementType.keys()[element], element)
	_reg_option(_class_data.element, 24)
	_class_data.element.item_selected.connect(func(_idx: int): _apply_class_ability(); _refresh_all_previews())
	section.add_child(_make_labeled_row("Element:", _class_data.element))

	# Elemental chance — sits directly below the element line.
	_class_data.ele_chance = SpinBox.new()
	_class_data.ele_chance.min_value = 0
	_class_data.ele_chance.max_value = 100
	_class_data.ele_chance.suffix = "%"
	_class_data.ele_chance.custom_minimum_size.x = 78
	_reg_font(_class_data.ele_chance, 24)
	_class_data.ele_chance.value_changed.connect(func(_v: float): _apply_class_ability(); _refresh_all_previews())
	section.add_child(_make_labeled_row("Ele %:", _class_data.ele_chance))

	# Attack type — each item carries the same badge the ability cell shows (sword / bow / pentagram),
	# composited onto its light-grey backing so it reads as a thumbnail on the dark dropdown.
	_class_data.atk_type = ThemedDropdown.new()
	_class_data.atk_type.add_icon_item(_make_badge_thumbnail(Constants.get_attack_type_icon(Constants.AttackType.MELEE)), "Melee", Constants.AttackType.MELEE)
	_class_data.atk_type.add_icon_item(_make_badge_thumbnail(Constants.get_attack_type_icon(Constants.AttackType.RANGED)), "Ranged", Constants.AttackType.RANGED)
	_class_data.atk_type.add_icon_item(_make_badge_thumbnail(Constants.get_attack_type_icon(Constants.AttackType.SPELL)), "Spell", Constants.AttackType.SPELL)
	_reg_option(_class_data.atk_type, 24)
	_class_data.atk_type.item_selected.connect(func(_idx: int): _apply_class_ability(); _refresh_all_previews())
	section.add_child(_make_labeled_row("Type:", _class_data.atk_type))

	# Modifier row — a FlowContainer so the DMG / SHD / SPD spinners wrap instead of overflowing the
	# narrow half-width stance panel and clipping off its right edge.
	var mod_row := FlowContainer.new()
	mod_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mod_row.add_theme_constant_override("h_separation", 12)
	mod_row.add_theme_constant_override("v_separation", 6)
	_class_data.dmg_mod = _make_small_spin("DMG", Constants.STAT_COLORS.dmg, -5, 10, 0)
	_class_data.shd_mod = _make_small_spin("SHD", Constants.STAT_COLORS.shd, -5, 10, 0)
	_class_data.spd_mod = _make_small_spin("SPD", Constants.STAT_COLORS.spd, -3, 3, 0)
	mod_row.add_child(_class_data.dmg_mod.container)
	mod_row.add_child(_class_data.shd_mod.container)
	mod_row.add_child(_class_data.spd_mod.container)
	section.add_child(mod_row)
	for spin_data: Dictionary in [_class_data.dmg_mod, _class_data.shd_mod, _class_data.spd_mod]:
		spin_data.spin.value_changed.connect(func(_v: float): _apply_class_ability(); _refresh_all_previews())

	# Keyword
	_class_data.keyword = ThemedDropdown.new()
	_class_data.keyword.add_item("(none)", 0)
	for i: int in range(Constants.ALL_KEYWORDS.size()):
		_class_data.keyword.add_item(str(Constants.ALL_KEYWORDS[i]), i + 1)
	_reg_option(_class_data.keyword, 24)
	_class_data.keyword.item_selected.connect(func(_idx: int): _update_keyword_param_row(_class_data); _apply_class_ability(); _refresh_all_previews())
	section.add_child(_make_labeled_row("Keyword:", _class_data.keyword))

	# Keyword parameter — the percentage a parametric keyword takes (DODGE / STUN / RESIST*). Hidden
	# until such a keyword is selected (see _update_keyword_param_row); written to ability.keyword_value.
	_class_data.kw_value = SpinBox.new()
	_class_data.kw_value.min_value = 0
	_class_data.kw_value.max_value = 100
	_class_data.kw_value.suffix = "%"
	_class_data.kw_value.custom_minimum_size.x = 78
	_reg_font(_class_data.kw_value, 24)
	_class_data.kw_value.value_changed.connect(func(_v: float): _apply_class_ability(); _refresh_all_previews())
	_class_data.kw_value_row = _make_labeled_row("Dodge %:", _class_data.kw_value)
	_class_data.kw_value_label = _class_data.kw_value_row.get_child(0) as Label
	_class_data.kw_value_row.visible = false
	section.add_child(_class_data.kw_value_row)

	# Elemental resistances — each CheckBox labelled in its element's color.
	var resist_label := Label.new()
	resist_label.text = "Resistances:"
	resist_label.add_theme_color_override("font_color", Color(0.7, 0.7, 0.7))
	resist_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_reg_font(resist_label, 22)
	section.add_child(resist_label)

	var resist_flow := FlowContainer.new()
	resist_flow.add_theme_constant_override("h_separation", 4)
	resist_flow.add_theme_constant_override("v_separation", 2)
	_class_data.resist_checks = []
	for elem: int in Constants.ElementType.values():
		var cb := CheckBox.new()
		cb.text = Constants.ElementType.keys()[elem].capitalize()
		# Element-coloured label with a white outline so dark element colours (POISON = black, …) read.
		_apply_element_text_style(cb, elem)
		_reg_font(cb, 22)
		cb.toggled.connect(func(_on: bool): _apply_class_ability(); _refresh_all_previews())
		resist_flow.add_child(cb)
		_class_data.resist_checks.append(cb)
	section.add_child(resist_flow)

	return section

func _apply_class_ability() -> void:
	var ability: CardAbility = _preview_definition.class_ability
	if ability == null:
		ability = CardAbility.new()
		_preview_definition.class_ability = ability
	ability.ability_name = _class_data.ability_name_input.text.strip_edges()
	ability.description = _class_data.description_input.text.strip_edges()
	ability.element = _class_data.element.get_selected_id()
	ability.attack_type = _class_data.atk_type.get_selected_id()
	ability.damage_modifier = int(_class_data.dmg_mod.spin.value)
	ability.shield_modifier = int(_class_data.shd_mod.spin.value)
	ability.speed_modifier = int(_class_data.spd_mod.spin.value)
	ability.elemental_chance = int(_class_data.ele_chance.value)
	var kw_idx: int = _class_data.keyword.selected
	ability.keyword = Constants.ALL_KEYWORDS[kw_idx - 1] if kw_idx > 0 else &""
	ability.keyword_value = int(_class_data.kw_value.value) if (_keyword_is_parametric(ability.keyword) and _class_data.has("kw_value")) else -1
	ability.elemental_resistances.clear()
	for i: int in range(_class_data.resist_checks.size()):
		if _class_data.resist_checks[i].button_pressed:
			ability.elemental_resistances.append(Constants.ElementType.values()[i])
	_rebuild_keywords_from_abilities()

# ---------------------------------------------------------------------------
# Flavor Text section
# ---------------------------------------------------------------------------

func _build_flavor_section() -> VBoxContainer:
	var section := VBoxContainer.new()
	section.add_child(_make_section_header("Flavor Text"))

	_flavor_input = TextEdit.new()
	_flavor_input.placeholder_text = "Enter flavor text..."
	_flavor_input.custom_minimum_size.y = 70
	# Wrap at the field's edge so long flavor text stays inside the form column.
	_flavor_input.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	_reg_font(_flavor_input, 22)
	_flavor_input.text_changed.connect(func():
		_preview_definition.flavor_text = _flavor_input.text
		_refresh_all_previews()
	)
	section.add_child(_flavor_input)
	return section

# ---------------------------------------------------------------------------
# Keywords helper
# ---------------------------------------------------------------------------

func _rebuild_keywords_from_abilities() -> void:
	_preview_definition.keywords.clear()
	for ability: CardAbility in [_preview_definition.attack_ability, _preview_definition.defense_ability, _preview_definition.class_ability]:
		if ability and ability.keyword != &"":
			if ability.keyword not in _preview_definition.keywords:
				_preview_definition.keywords.append(ability.keyword)
	_update_keywords_display()

func _update_keywords_display() -> void:
	if _keywords_display == null:
		return
	var kws: Array = _preview_definition.keywords
	_keywords_display.text = " · ".join(kws.map(func(k: StringName) -> String: return str(k))) if not kws.is_empty() else "(none)"

# ---------------------------------------------------------------------------
# Keyword parameter (the percentage a parametric keyword takes — keyword_value)
# ---------------------------------------------------------------------------

## Keywords whose single numeric argument is authored via CardAbility.keyword_value (a 0-100 percentage)
## — the parametric set the engine reads through the get_*_pct accessors. BURROW and the rest are
## flag-only; the CODE_ONLY REFLECT_MELEE_<N> family isn't offered in the dropdown.
const PARAMETRIC_KEYWORDS: Array[StringName] = [&"DODGE", &"STUN", &"RESIST", &"RESIST_ALL", &"RESIST_MELEE"]

func _keyword_is_parametric(kw: StringName) -> bool:
	return kw in PARAMETRIC_KEYWORDS

## Names what the parameter controls, for the row's label.
func _keyword_param_label(kw: StringName) -> String:
	match kw:
		&"DODGE": return "Dodge %:"
		&"STUN": return "Stun %:"
		_: return "Resist %:"

## Shows / hides an ability section's keyword-parameter row based on whether the selected keyword takes
## a percentage, and (re)labels it. `data` is an _atk_data / _def_data / _class_data dict.
func _update_keyword_param_row(data: Dictionary) -> void:
	if not data.has("kw_value_row") or data["kw_value_row"] == null:
		return
	var kw_idx: int = data.keyword.selected
	var kw: StringName = Constants.ALL_KEYWORDS[kw_idx - 1] if kw_idx > 0 else &""
	var parametric: bool = _keyword_is_parametric(kw)
	data.kw_value_row.visible = parametric
	if parametric and data.has("kw_value_label") and data["kw_value_label"] != null:
		(data["kw_value_label"] as Label).text = _keyword_param_label(kw)

## The 0-100 value to seed the keyword-parameter spin when loading an ability: the standardized
## keyword_value if set, else derived from the matching legacy float via the CardAbility accessors.
func _display_keyword_value(ability: CardAbility) -> int:
	if ability == null:
		return 0
	match ability.keyword:
		&"DODGE": return ability.get_dodge_pct()
		&"STUN": return ability.get_stun_pct()
		&"RESIST", &"RESIST_ALL", &"RESIST_MELEE": return ability.get_resist_pct()
	return maxi(0, ability.keyword_value)

# ===========================================================================
# Art selector
# ===========================================================================


func _select_art(art_id: StringName, texture: Texture2D) -> void:
	_selected_art_id = art_id
	_selected_art_texture = texture
	CardDatabase._texture_cache[_preview_definition.id] = texture
	_refresh_all_previews()
	_refresh_focus_editor()

# ===========================================================================
# Shared UI builder helpers
# ===========================================================================

## Background colour of a dropdown badge thumbnail — the same light grey the card detail view paints
## behind its name-line / attack-type glyphs (Color(0.82, 0.82, 0.82)).
const BADGE_THUMB_BG: Color = Color(0.82, 0.82, 0.82, 1.0)

## Composites a badge `glyph` onto the same light-grey rounded panel the card detail view draws behind it,
## so the glyph reads as a dropdown thumbnail. The raw glyphs are black ink on transparency (built to sit
## on a light badge) — dropped straight into a dropdown item they'd be invisible on the dark fill, so the
## dropdown badges must reproduce the card's light-grey backing. Returns a square badge texture, or null.
func _make_badge_thumbnail(glyph: Texture2D) -> Texture2D:
	if glyph == null:
		return null
	var box: int = 64
	var img: Image = Image.create(box, box, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	# Rounded-rect light-grey background (matches the card detail badge; small radius reads as soft corners).
	var radius: float = float(box) * 0.18
	for y: int in box:
		for x: int in box:
			if _in_rounded_rect(x, y, box, box, radius):
				img.set_pixel(x, y, BADGE_THUMB_BG)
	# Centre the glyph with padding and blend it on (its alpha keeps the dark ink, light-grey shows through).
	var g: Image = glyph.get_image()
	if g != null:
		if g.is_compressed():
			g.decompress()
		if g.get_format() != Image.FORMAT_RGBA8:
			g.convert(Image.FORMAT_RGBA8)
		var inset: int = int(round(float(box) * 0.14))
		var target: int = box - inset * 2
		g.resize(target, target, Image.INTERPOLATE_LANCZOS)
		img.blend_rect(g, Rect2i(0, 0, target, target), Vector2i(inset, inset))
	return ImageTexture.create_from_image(img)

## A procedural "expand to fullscreen" glyph (four corner brackets) so the fullscreen button needs no
## font dingbat (the UI font may not carry one) and no shipped asset. Light strokes on transparency.
func _make_fullscreen_icon() -> Texture2D:
	var s: int = 64
	var img: Image = Image.create(s, s, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var col: Color = Color(0.92, 0.92, 0.96, 1.0)
	var m: int = 12   # inset from the edge
	var arm: int = 18 # bracket arm length
	var th: int = 6   # stroke thickness
	var rects: Array[Rect2i] = [
		Rect2i(m, m, arm, th), Rect2i(m, m, th, arm),                                   # top-left
		Rect2i(s - m - arm, m, arm, th), Rect2i(s - m - th, m, th, arm),                # top-right
		Rect2i(m, s - m - th, arm, th), Rect2i(m, s - m - arm, th, arm),                # bottom-left
		Rect2i(s - m - arm, s - m - th, arm, th), Rect2i(s - m - th, s - m - arm, th, arm),  # bottom-right
	]
	for r: Rect2i in rects:
		for y: int in range(r.position.y, r.position.y + r.size.y):
			for x: int in range(r.position.x, r.position.x + r.size.x):
				if x >= 0 and y >= 0 and x < s and y < s:
					img.set_pixel(x, y, col)
	return ImageTexture.create_from_image(img)

## Perceptual luminance (0..1) — picks a contrasting swatch border so dark colours read on the dark popup.
func _luminance(c: Color) -> float:
	return c.r * 0.299 + c.g * 0.587 + c.b * 0.114

## Lifts a dark colour toward white so coloured dropdown TEXT (a dark guild/rarity colour) stays legible
## on the dark dropdown face / popup, while leaving already-bright colours as their true hue.
func _readable_on_dark(c: Color) -> Color:
	return c.lightened(0.45) if _luminance(c) < 0.45 else c

## A rounded-square colour swatch thumbnail for a dropdown item (guild fill / rarity colour), with a
## contrasting ring so even dark colours read on the dark popup. PopupMenu can't tint per-item text, so
## the swatch is how each line carries its guild/rarity colour — on the button face AND in the list.
func _make_color_swatch(color: Color) -> Texture2D:
	var box: int = 64
	var img: Image = Image.create(box, box, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var radius: float = float(box) * 0.22
	var b: int = 5  # ring thickness
	var border: Color = Color(0.95, 0.95, 0.95, 0.95) if _luminance(color) < 0.5 else Color(0.08, 0.08, 0.08, 0.95)
	for y: int in box:
		for x: int in box:
			if not _in_rounded_rect(x, y, box, box, radius):
				continue
			# Inner pixels (the same shape inset by b) get the colour; the b-px ring gets the border.
			if x >= b and y >= b and x < box - b and y < box - b \
					and _in_rounded_rect(x - b, y - b, box - 2 * b, box - 2 * b, maxf(1.0, radius - float(b))):
				img.set_pixel(x, y, color)
			else:
				img.set_pixel(x, y, border)
	return ImageTexture.create_from_image(img)

## True when pixel (x, y) lies inside a w×h rounded rectangle with corner radius `r` — used to mask the
## badge thumbnail's corners.
func _in_rounded_rect(x: int, y: int, w: int, h: int, r: float) -> bool:
	var fx: float = float(x) + 0.5
	var fy: float = float(y) + 0.5
	var cx: float = clampf(fx, r, float(w) - r)
	var cy: float = clampf(fy, r, float(h) - r)
	return Vector2(fx - cx, fy - cy).length() <= r

## A section title: UPPERCASE, centered, no decorative em-dashes. An optional color tints it (the
## ATK/DEF stance titles pass their red/blue border color so the title matches the box).
func _make_section_header(text: String, color: Color = Color(0.78, 0.80, 0.92)) -> Label:
	var label := Label.new()
	label.text = text.to_upper()
	label.add_theme_color_override("font_color", color)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	# Wrap (never clip) so a header always reads in full inside the narrow form column.
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_reg_font(label, 28)
	return label

# ---------------------------------------------------------------------------
# Responsive fonts + dynamic color coding
# ---------------------------------------------------------------------------

## Registers a form control so its font scales with the form column's width, and applies the base
## size right away. Returns the node so calls can be chained. base_size is the size at
## REFERENCE_FORM_WIDTH (the form's width at 1920×1080).
func _reg_font(node: Control, base_size: int) -> Control:
	_font_registry.append({"node": node, "base": base_size})
	node.add_theme_font_size_override("font_size", base_size)
	return node

## Registers a form OptionButton for responsive sizing AND makes it shrink to its column instead of
## reserving the width of its longest item. By default an OptionButton sizes itself to fit_to_longest_item,
## so a dropdown of long guild / element / keyword names forces the whole form wider than the 40% column;
## with horizontal scrolling disabled that overflow is simply clipped off the panel's right edge. Turning
## that off and clipping the button text lets the dropdown fill the width it is given and shrink with the
## column, so the selected value stays inside the panel rather than pushing content past its edge.
func _reg_option(ob: OptionButton, base_size: int) -> OptionButton:
	ob.fit_to_longest_item = false
	ob.clip_text = true
	ob.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ob.custom_minimum_size.x = 0
	# The form dropdowns are ThemedDropdowns: bind them to the Icons TCG menu theme, but let the card
	# editor's own responsive font system (_reg_font / _apply_responsive_fonts) own the FACE font size.
	# list_scale = 2 makes the popup LINES twice as tall with twice-as-large text + thumbnails.
	if ob is ThemedDropdown:
		(ob as ThemedDropdown).manage_font_size = false
		(ob as ThemedDropdown).theme_context = &"tcg_menu"
		(ob as ThemedDropdown).list_scale = 2.0
		# Park the golden region highlight while this dropdown's popup is open, so the popup (which can
		# otherwise sit under the top_level highlight) always draws on top. has_signal guards keep this
		# from hard-failing if a signal name ever changes.
		var pop: PopupMenu = ob.get_popup()
		if pop != null:
			if pop.has_signal("about_to_popup") and not pop.about_to_popup.is_connected(_push_highlight_suppress):
				pop.about_to_popup.connect(_push_highlight_suppress)
			if pop.has_signal("popup_hide") and not pop.popup_hide.is_connected(_pop_highlight_suppress):
				pop.popup_hide.connect(_pop_highlight_suppress)
	_reg_font(ob, base_size)
	return ob

## Re-scales every registered control's font to the live edit container's current width, so all form
## text stays proportional as the window resizes. Guarded on the scale so the relayout it triggers
## (taller text → resized) settles instead of looping.
func _apply_responsive_fonts() -> void:
	if _edit_host == null:
		return
	var w: float = _edit_host.size.x
	if w <= 0.0:
		return
	var scale: float = clampf(w / REFERENCE_FORM_WIDTH, 0.6, 2.0) * FORM_FONT_SCALE
	if is_equal_approx(scale, _last_font_scale):
		return
	_last_font_scale = scale
	for entry: Dictionary in _font_registry:
		var node: Control = entry["node"]
		if is_instance_valid(node):
			node.add_theme_font_size_override("font_size", maxi(8, int(round(float(entry["base"]) * scale))))

## Pixel thickness of the white legibility border drawn around element-coloured text. Several element
## colours are very dark (POISON is pure black, plus HEX / SANGUINE / SHRED), so without an outline they
## are unreadable against the dark form background.
const ELEMENT_TEXT_OUTLINE: int = 3

## Paints `node`'s text in an element's signature colour AND wraps it in a white outline so even the
## darkest element colours stay legible on the dark form background. Works on any text Control (an
## OptionButton face or a CheckBox label).
func _apply_element_text_style(node: Control, element: int) -> void:
	node.add_theme_color_override("font_color", Constants.ELEMENT_COLORS.get(element, Color("#947A66")))
	node.add_theme_constant_override("outline_size", ELEMENT_TEXT_OUTLINE)
	node.add_theme_color_override("font_outline_color", Color.WHITE)

## Re-paints the color-coded dropdowns to their value's signature color: guild → primary faction
## fill, rarity → rarity color, each stance/class element → its element color (with a white outline so
## dark element colours stay legible). Called from _refresh_all_previews so it tracks both live edits
## and programmatic loads.
func _refresh_dynamic_colors() -> void:
	# Guild / rarity faces use the same legibility-lifted colour as their custom-popup rows, so the face
	# matches the selected row even after a programmatic selection (load / clear).
	if _guild_dropdown != null:
		_guild_dropdown.add_theme_color_override("font_color",
			_readable_on_dark(Constants.GUILD_FILL_COLORS.get(_guild_dropdown.get_selected_id(), Color.WHITE)))
	if _rarity_dropdown != null:
		_rarity_dropdown.add_theme_color_override("font_color",
			_readable_on_dark(Constants.RARITY_COLORS.get(_rarity_dropdown.get_selected_id(), Color.WHITE)))
	for d: Dictionary in [_atk_data, _def_data, _class_data]:
		if d.has("element") and d["element"] != null:
			var ob: OptionButton = d["element"]
			_apply_element_text_style(ob, ob.get_selected_id())

func _make_labeled_row(label_text: String, control: Control) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	var label := Label.new()
	label.text = label_text
	label.add_theme_color_override("font_color", Color(0.7, 0.7, 0.7))
	label.custom_minimum_size.x = 88
	# Wrap within the label's column (never clip) so a long field name reads in full; the row grows
	# taller rather than cutting the text off on the right.
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_reg_font(label, 26)
	row.add_child(label)
	control.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(control)
	return row

func _make_small_spin(label_text: String, color: Color, min_val: int, max_val: int, default_val: int) -> Dictionary:
	var container := HBoxContainer.new()
	container.add_theme_constant_override("separation", 2)
	var label := Label.new()
	label.text = label_text
	label.add_theme_color_override("font_color", color)
	_reg_font(label, 22)
	container.add_child(label)
	var spin := SpinBox.new()
	spin.min_value = min_val
	spin.max_value = max_val
	spin.value = default_val
	spin.custom_minimum_size.x = 64
	# The value text reads in the stat's color too (not just the label).
	spin.add_theme_color_override("font_color", color)
	_reg_font(spin, 22)
	container.add_child(spin)
	return {container = container, spin = spin}

# ===========================================================================
# Apply all form fields to the preview definition
# ===========================================================================

func _apply_all_fields() -> void:
	_apply_identity_fields()
	_apply_stats()
	_apply_ability(true, _atk_data)
	_apply_ability(false, _def_data)
	_apply_class_ability()

## Pulls the identity dropdowns / text fields into the preview definition. The per-field signal
## handlers do this for live user edits, but those signals don't fire when a field is set
## programmatically (loading a card), so this is called from _apply_all_fields after a load to
## sync the whole identity block in one shot.
func _apply_identity_fields() -> void:
	_preview_definition.card_name = _name_input.text
	_preview_definition.faction = _guild_dropdown.get_selected_id()
	_preview_definition.card_class = _type_dropdown.get_selected_id()
	_preview_definition.rarity = _rarity_dropdown.get_selected_id()
	_preview_definition.living_type = _living_dropdown.get_selected_id()
	_preview_definition.season = _season_dropdown.get_selected_id()
	_preview_definition.subclass = _subclass_input.text
	_preview_definition.creature_tag = StringName(_creature_tag_input.text)
	_preview_definition.flavor_text = _flavor_input.text

# ===========================================================================
# Save pipeline
# ===========================================================================

func _on_save_pressed() -> void:
	if _name_input.text.strip_edges() == "":
		_set_save_status("Enter a card name before saving.", false)
		return

	DirAccess.make_dir_recursive_absolute(_custom_mod_path())
	DirAccess.make_dir_recursive_absolute(_custom_mod_path() + "art/")

	# Generate card ID from name
	var raw_id: String = _name_input.text.strip_edges().to_lower().replace(" ", "_")
	var clean_id := ""
	for c: String in raw_id:
		if c.is_valid_identifier() or c == "_":
			clean_id += c
	var card_id: String = clean_id if clean_id != "" else "custom_%d" % Time.get_ticks_msec()

	# Save art if selected
	if _selected_art_texture:
		var image: Image = _selected_art_texture.get_image()
		if image:
			image.save_png(_custom_mod_path() + "art/" + card_id + ".png")

	# Build card JSON and upsert into cards.json
	_normalize_art_focus()
	var card_json := _definition_to_json(card_id)
	var all_cards: Array = _load_existing_custom_cards()
	all_cards = all_cards.filter(func(c: Dictionary) -> bool: return c.get("id", "") != card_id)
	all_cards.append(card_json)
	_save_json_file(_custom_mod_path() + "cards.json", all_cards)

	# Update mod.json manifest
	var manifest := {
		"mod_id": CUSTOM_MOD_ID,
		"name": "My Custom Cards",
		"author": "Player",
		"version": "1.0.0",
		"description": "Custom cards created in the Card Editor",
		"card_count": all_cards.size(),
		"season": "MOD",
	}
	_save_json_file(_custom_mod_path() + "mod.json", manifest)

	# Reload the custom mod so it's live in CardDatabase
	var mod_loader: Node = get_node_or_null("/root/ModLoader")
	if mod_loader:
		mod_loader.unregister_mod(CUSTOM_MOD_ID)
		mod_loader._load_mod(_custom_mod_path(), CUSTOM_MOD_ID)

	_editing_card_id = card_id
	# Refresh the picker grid so it reflects the new/updated custom card.
	_refresh_card_picker()

	_set_save_status("Saved mod card '%s'." % _name_input.text, true)
	push_warning("Card Editor: Saved card '%s' (id: %s)" % [_name_input.text, card_id])


func _definition_to_json(card_id: String) -> Dictionary:
	var json: Dictionary = {
		"id": card_id,
		"name": _preview_definition.card_name,
		"guild": Constants.GuildFaction.keys()[_preview_definition.faction],
		"card_class": Constants.CardClass.keys()[_preview_definition.card_class],
		"rarity": Constants.Rarity.keys()[_preview_definition.rarity],
		"season": Constants.Season.keys()[_preview_definition.season],
		"base_health": _preview_definition.hp,
		"base_damage": _preview_definition.attack,
		"base_shield": _preview_definition.defense,
		"base_speed": _preview_definition.speed,
		"default_life_state": Constants.LivingType.keys()[_preview_definition.living_type],
		"flavor_text": _preview_definition.flavor_text,
		"subclass": _preview_definition.subclass,
		"creature_tag": str(_preview_definition.creature_tag),
		"keywords": [],
	}

	if _preview_definition.attack_ability:
		json["attack_ability"] = _ability_to_json(_preview_definition.attack_ability)
	if _preview_definition.defense_ability:
		json["defense_ability"] = _ability_to_json(_preview_definition.defense_ability)
	if _preview_definition.class_ability:
		json["class_ability"] = _ability_to_json(_preview_definition.class_ability)
	# GEAR / SPECIAL cards' driving ability (edited inline on the card). ModLoader re-reads these keys.
	if _preview_definition.gear_ability:
		json["gear_ability"] = _ability_to_json(_preview_definition.gear_ability)
	if _preview_definition.special_ability:
		json["special_ability"] = _ability_to_json(_preview_definition.special_ability)

	# Authored crop framing — write the block only when one exists, keeping
	# unframed cards' JSON clean (omitted == centered identity crop).
	if _preview_definition.art_focus != null:
		var focus: ArtFocus = _preview_definition.art_focus
		json["art_focus"] = {
			"focal_point": [focus.focal_point.x, focus.focal_point.y],
			"zoom": focus.zoom,
		}

	# 3D object mapping (Card3D editor) — the primitive shape plus, when a GLB is mapped, its res://
	# path, or when a saved character is mapped, its id (ModLoader re-loads either on the way back in).
	# Omit both when on the default primitive.
	json["model_shape"] = _preview_definition.model_shape
	if _preview_definition.model_character_id != &"":
		json["model_character_id"] = String(_preview_definition.model_character_id)
	elif _preview_definition.model_scene != null and _preview_definition.model_scene.resource_path != "":
		json["model_scene"] = _preview_definition.model_scene.resource_path

	# Collect keywords from all abilities
	for ability: CardAbility in [_preview_definition.attack_ability, _preview_definition.defense_ability, _preview_definition.class_ability]:
		if ability and ability.keyword != &"":
			var kw_str := str(ability.keyword)
			if kw_str not in json["keywords"]:
				json["keywords"].append(kw_str)

	return json


func _ability_to_json(ability: CardAbility) -> Dictionary:
	return {
		"name": ability.ability_name,
		"description": ability.description,
		"keyword": str(ability.keyword) if ability.keyword != &"" else "",
		"keyword_value": ability.keyword_value,
		"damage_modifier": ability.damage_modifier,
		"shield_modifier": ability.shield_modifier,
		"speed_modifier": ability.speed_modifier,
		"health_modifier": ability.health_modifier,
		"attack_type": Constants.AttackType.keys()[ability.attack_type],
		"element": Constants.ElementType.keys()[ability.element],
		"elemental_chance": ability.elemental_chance,
		"elemental_resistances": ability.elemental_resistances.map(func(e: int) -> String: return Constants.ElementType.keys()[e]),
	}

## Rebuilds a CardAbility from a cards.json ability block (the reverse of _ability_to_json) — used for
## the GEAR / SPECIAL abilities, which have no form widgets. Returns null for an empty/missing block.
func _ability_from_json(d: Dictionary) -> CardAbility:
	if d == null or d.is_empty():
		return null
	var a := CardAbility.new()
	a.ability_name = d.get("name", "")
	a.description = d.get("description", "")
	var kw: String = d.get("keyword", "")
	a.keyword = StringName(kw) if kw != "" else &""
	a.keyword_value = int(d.get("keyword_value", -1))
	a.damage_modifier = int(d.get("damage_modifier", 0))
	a.shield_modifier = int(d.get("shield_modifier", 0))
	a.speed_modifier = int(d.get("speed_modifier", 0))
	a.health_modifier = int(d.get("health_modifier", 0))
	var at: String = d.get("attack_type", "MELEE")
	if ModLoader.ATTACK_TYPE_MAP.has(at):
		a.attack_type = ModLoader.ATTACK_TYPE_MAP[at]
	var el: String = d.get("element", "PHYSICAL")
	if ModLoader.ELEMENT_MAP.has(el):
		a.element = ModLoader.ELEMENT_MAP[el]
	a.elemental_chance = int(d.get("elemental_chance", 0))
	a.elemental_resistances.clear()
	for r: Variant in d.get("elemental_resistances", []):
		if ModLoader.ELEMENT_MAP.has(str(r)):
			a.elemental_resistances.append(ModLoader.ELEMENT_MAP[str(r)])
	return a

# ===========================================================================
# File I/O helpers
# ===========================================================================

func _load_existing_custom_cards() -> Array:
	var path := _custom_mod_path() + "cards.json"
	if not FileAccess.file_exists(path):
		return []
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return []
	var text := file.get_as_text()
	file.close()
	var json := JSON.new()
	if json.parse(text) != OK:
		return []
	if json.data is Array:
		return json.data
	return []


func _save_json_file(path: String, data: Variant) -> void:
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		push_warning("Card Editor: Cannot write to '%s'" % path)
		return
	file.store_string(JSON.stringify(data, "  "))
	file.close()

# ===========================================================================
# Loading a custom (mod) card into the editor
# ===========================================================================

func _load_card_for_editing(card_data: Dictionary) -> void:
	# Loading a custom (mod) card clears any loaded-core state, so a subsequent "Save to Core"
	# treats it as a new core card (deriving a fresh id + path) rather than overwriting whatever
	# core card was open before.
	_clear_core_loaded()
	_editing_card_id = card_data.get("id", "")

	_name_input.text = card_data.get("name", "")

	# Guild
	var guild_str: String = card_data.get("guild", "IMPERIAL_LEGION")
	for i: int in range(_guild_dropdown.get_item_count()):
		if Constants.GuildFaction.keys()[_guild_dropdown.get_item_id(i)] == guild_str:
			_guild_dropdown.selected = i
			break

	# Card type
	var class_str: String = card_data.get("card_class", "MINION")
	for i: int in range(_type_dropdown.get_item_count()):
		if Constants.CardClass.keys()[_type_dropdown.get_item_id(i)] == class_str:
			_type_dropdown.selected = i
			break

	# Rarity
	var rarity_str: String = card_data.get("rarity", "COMMON")
	for i: int in range(_rarity_dropdown.get_item_count()):
		if Constants.Rarity.keys()[_rarity_dropdown.get_item_id(i)] == rarity_str:
			_rarity_dropdown.selected = i
			break

	# Living type
	var life_str: String = card_data.get("default_life_state", "LIVING")
	_select_living_by_key(life_str)

	# Season
	var season_str: String = card_data.get("season", "MOD")
	for i: int in range(_season_dropdown.get_item_count()):
		if Constants.Season.keys()[_season_dropdown.get_item_id(i)] == season_str:
			_season_dropdown.selected = i
			break

	# Subclass + creature tag
	_subclass_input.text = card_data.get("subclass", "")
	_creature_tag_input.text = card_data.get("creature_tag", "")

	# Stats
	_hp_spin.spin.value = card_data.get("base_health", 1)
	_dmg_spin.spin.value = card_data.get("base_damage", 1)
	_shd_spin.spin.value = card_data.get("base_shield", 1)
	_spd_spin.spin.value = card_data.get("base_speed", 1)

	# Abilities
	_load_ability_data(card_data.get("attack_ability", {}), _atk_data)
	_load_ability_data(card_data.get("defense_ability", {}), _def_data)

	# Class ability — always present
	_load_ability_data(card_data.get("class_ability", {}), _class_data)

	# GEAR / SPECIAL abilities (no form widgets) — carry them on the preview definition.
	_preview_definition.gear_ability = _ability_from_json(card_data.get("gear_ability", {}))
	_preview_definition.special_ability = _ability_from_json(card_data.get("special_ability", {}))

	# Flavor text
	_flavor_input.text = card_data.get("flavor_text", "")

	# Authored crop framing (omitted/null -> centered identity crop).
	if card_data.has("art_focus") and card_data["art_focus"] is Dictionary:
		_preview_definition.art_focus = _art_focus_from_json(card_data["art_focus"])
	else:
		_preview_definition.art_focus = null

	# 3D object mapping (Card3D editor) — model_shape primitive + an optional model_scene GLB path or a
	# saved-character id (a character takes precedence; the two never coexist from the editor).
	_preview_definition.model_shape = int(card_data.get("model_shape", 0))
	_preview_definition.model_character_id = StringName(str(card_data.get("model_character_id", "")))
	var model_path: String = card_data.get("model_scene", "")
	if model_path != "" and ResourceLoader.exists(model_path):
		_preview_definition.model_scene = load(model_path) as PackedScene
	else:
		_preview_definition.model_scene = null

	# Load saved art
	var art_path := _custom_mod_path() + "art/" + _editing_card_id + ".png"
	if FileAccess.file_exists(art_path):
		var image := Image.new()
		if image.load(art_path) == OK:
			var texture := ImageTexture.create_from_image(image)
			_select_art(StringName(_editing_card_id), texture)
	else:
		_selected_art_id = &""
		_selected_art_texture = null

	_apply_all_fields()
	_refresh_all_previews()
	_refresh_focus_editor()


func _load_ability_data(ability_data: Dictionary, ui_data: Dictionary) -> void:
	if ability_data.is_empty():
		ui_data.ability_name_input.text = ""
		ui_data.description_input.text = ""
		ui_data.element.selected = 0
		ui_data.atk_type.selected = 0
		ui_data.dmg_mod.spin.value = 0
		ui_data.shd_mod.spin.value = 0
		ui_data.spd_mod.spin.value = 0
		ui_data.ele_chance.value = 0
		_select_keyword_in_dropdown(ui_data.keyword, "")
		ui_data.kw_value.value = 0
		_update_keyword_param_row(ui_data)
		for cb: CheckBox in ui_data.resist_checks:
			cb.button_pressed = false
		return

	ui_data.ability_name_input.text = ability_data.get("name", "")
	ui_data.description_input.text = ability_data.get("description", "")

	# Element
	var elem_str: String = ability_data.get("element", "PHYSICAL")
	if ModLoader.ELEMENT_MAP.has(elem_str):
		var elem_val: int = ModLoader.ELEMENT_MAP[elem_str]
		for i: int in range(ui_data.element.get_item_count()):
			if ui_data.element.get_item_id(i) == elem_val:
				ui_data.element.selected = i
				break

	# Attack type
	var type_str: String = ability_data.get("attack_type", "MELEE")
	if ModLoader.ATTACK_TYPE_MAP.has(type_str):
		var type_val: int = ModLoader.ATTACK_TYPE_MAP[type_str]
		for i: int in range(ui_data.atk_type.get_item_count()):
			if ui_data.atk_type.get_item_id(i) == type_val:
				ui_data.atk_type.selected = i
				break

	ui_data.dmg_mod.spin.value = ability_data.get("damage_modifier", 0)
	ui_data.shd_mod.spin.value = ability_data.get("shield_modifier", 0)
	ui_data.spd_mod.spin.value = ability_data.get("speed_modifier", 0)
	ui_data.ele_chance.value = ability_data.get("elemental_chance", 0)
	_select_keyword_in_dropdown(ui_data.keyword, ability_data.get("keyword", ""))

	# Keyword parameter: prefer the standardized keyword_value, else fall back to the legacy floats an
	# external mod might carry (0.0-1.0 → 0-100).
	var kwv: int = int(ability_data.get("keyword_value", -1))
	if kwv < 0:
		for legacy_key: String in ["dodge_chance", "stun_chance", "resist_percent"]:
			if ability_data.has(legacy_key):
				kwv = int(round(float(ability_data[legacy_key]) * 100.0))
				break
	ui_data.kw_value.value = maxi(0, kwv)
	_update_keyword_param_row(ui_data)

	# Elemental resistances
	var resist_keys: Array = ability_data.get("elemental_resistances", [])
	for i: int in range(ui_data.resist_checks.size()):
		ui_data.resist_checks[i].button_pressed = (Constants.ElementType.keys()[i] in resist_keys)


func _select_keyword_in_dropdown(dropdown: OptionButton, keyword_str: String) -> void:
	if keyword_str == "":
		dropdown.selected = 0
		return
	for i: int in range(1, dropdown.get_item_count()):
		if dropdown.get_item_text(i) == keyword_str:
			dropdown.selected = i
			return
	dropdown.selected = 0

# ===========================================================================
# Reload / Clear All  (the Deck Editor's buttons, mapped to cards)
# ===========================================================================

## Reloads the currently-loaded card from disk, discarding unsaved edits. Works for a loaded core
## card (re-read past the resource cache) or a loaded custom card (re-read from cards.json).
func _on_reload_pressed() -> void:
	if _loaded_core_path != "":
		var card: CardDefinition = ResourceLoader.load(
			_loaded_core_path, "", ResourceLoader.CACHE_MODE_REPLACE) as CardDefinition
		if card == null:
			_set_save_status("Could not reload '%s'." % _loaded_core_path.get_file(), false)
			return
		# Keep CardDatabase in sync with the freshly-read resource, then reload the form from it.
		CardDatabase._cards[card.id] = card
		_load_core_card_for_editing(card)
		_set_save_status("Reloaded core card '%s' from disk." % card.card_name, true)
		return
	if _editing_card_id != "":
		for c: Dictionary in _load_existing_custom_cards():
			if c.get("id", "") == _editing_card_id:
				_load_card_for_editing(c)
				_set_save_status("Reloaded mod card '%s' from disk." % c.get("name", _editing_card_id), true)
				return
		_set_save_status("That card is no longer on disk.", false)
		return
	_set_save_status("Load a card before reloading.", false)

## Blanks every field — empty name, zero stats, empty abilities, no art — without saving, so the
## editor becomes a clean slate. Unlike New (which seeds a Basic Attack/Defense template), Clear All
## wipes the ability blocks entirely.
func _on_clear_pressed() -> void:
	_card_preview.cancel_inline_edit()
	_clear_core_loaded()
	_editing_card_id = ""

	_name_input.text = ""
	_guild_dropdown.selected = 0
	_type_dropdown.selected = 0
	_rarity_dropdown.selected = 0
	_living_dropdown.selected = 0
	_select_dropdown_by_id(_season_dropdown, Constants.Season.MOD)
	_subclass_input.text = ""
	_creature_tag_input.text = ""

	_hp_spin.spin.value = 0
	_dmg_spin.spin.value = 0
	_shd_spin.spin.value = 0
	_spd_spin.spin.value = 0

	# Empty out all three ability blocks (null clears each UI block to blank).
	_load_ability_from_resource(null, _atk_data)
	_load_ability_from_resource(null, _def_data)
	_load_ability_from_resource(null, _class_data)

	_flavor_input.text = ""
	_selected_art_id = &""
	_selected_art_texture = null
	# Reset the 3D-object mapping back to the default primitive.
	_preview_definition.model_scene = null
	_preview_definition.model_shape = 0
	_preview_definition.model_character_id = &""
	# Clear the GEAR / SPECIAL driving abilities (no form widgets back them).
	_preview_definition.gear_ability = null
	_preview_definition.special_ability = null

	_apply_all_fields()
	_refresh_all_previews()
	_set_save_status("Cleared the form.", true)

# ===========================================================================
# New card / Delete card
# ===========================================================================

func _on_new_pressed() -> void:
	_card_preview.cancel_inline_edit()
	_clear_core_loaded()
	_editing_card_id = ""
	_name_input.text = ""
	_guild_dropdown.selected = 0
	_type_dropdown.selected = 0
	_rarity_dropdown.selected = 0
	_living_dropdown.selected = 0

	_hp_spin.spin.value = 3
	_dmg_spin.spin.value = 2
	_shd_spin.spin.value = 1
	_spd_spin.spin.value = 1

	# Attack stance — Physical Melee, DMG+1
	_atk_data.ability_name_input.text = "Basic Attack"
	_atk_data.description_input.text = "A standard attack."
	_atk_data.element.selected = Constants.ElementType.PHYSICAL
	_atk_data.atk_type.selected = 0
	_atk_data.dmg_mod.spin.value = 1
	_atk_data.shd_mod.spin.value = 0
	_atk_data.spd_mod.spin.value = 0
	_atk_data.ele_chance.value = 0
	_atk_data.keyword.selected = 0
	_atk_data.kw_value.value = 0
	_update_keyword_param_row(_atk_data)
	for cb: CheckBox in _atk_data.resist_checks:
		cb.button_pressed = false

	# Defense stance — Physical Melee, SHD+1
	_def_data.ability_name_input.text = "Basic Defense"
	_def_data.description_input.text = "A standard defense."
	_def_data.element.selected = Constants.ElementType.PHYSICAL
	_def_data.atk_type.selected = 0
	_def_data.dmg_mod.spin.value = 0
	_def_data.shd_mod.spin.value = 1
	_def_data.spd_mod.spin.value = 0
	_def_data.ele_chance.value = 0
	_def_data.keyword.selected = 0
	_def_data.kw_value.value = 0
	_update_keyword_param_row(_def_data)
	for cb: CheckBox in _def_data.resist_checks:
		cb.button_pressed = false

	# Class ability — always required, pre-populate with placeholder data
	_class_data.ability_name_input.text = "Class Ability"
	_class_data.description_input.text = "A passive ability unique to this creature."
	_class_data.element.selected = Constants.ElementType.PHYSICAL
	_class_data.atk_type.selected = 0
	_class_data.dmg_mod.spin.value = 0
	_class_data.shd_mod.spin.value = 0
	_class_data.spd_mod.spin.value = 0
	_class_data.ele_chance.value = 0
	_class_data.keyword.selected = 0
	_class_data.kw_value.value = 0
	_update_keyword_param_row(_class_data)
	for cb: CheckBox in _class_data.resist_checks:
		cb.button_pressed = false

	# Identity extras
	for i: int in range(_season_dropdown.get_item_count()):
		if _season_dropdown.get_item_id(i) == Constants.Season.MOD:
			_season_dropdown.selected = i
			break
	_subclass_input.text = ""
	_creature_tag_input.text = ""

	_flavor_input.text = ""
	_selected_art_id = &""
	_selected_art_texture = null
	# Fresh card → default primitive 3D object.
	_preview_definition.model_scene = null
	_preview_definition.model_shape = 0
	_preview_definition.model_character_id = &""
	# Fresh card → no GEAR / SPECIAL driving ability yet.
	_preview_definition.gear_ability = null
	_preview_definition.special_ability = null

	_apply_all_fields()
	_refresh_all_previews()


func _on_delete_pressed() -> void:
	if _editing_card_id == "":
		return

	var all_cards := _load_existing_custom_cards()
	all_cards = all_cards.filter(func(c: Dictionary) -> bool: return c.get("id", "") != _editing_card_id)
	_save_json_file(_custom_mod_path() + "cards.json", all_cards)

	# Delete art file
	var art_path := _custom_mod_path() + "art/" + _editing_card_id + ".png"
	if FileAccess.file_exists(art_path):
		DirAccess.remove_absolute(art_path)

	# Update manifest
	var manifest := {
		"mod_id": CUSTOM_MOD_ID,
		"name": "My Custom Cards",
		"author": "Player",
		"version": "1.0.0",
		"description": "Custom cards created in the Card Editor",
		"card_count": all_cards.size(),
		"season": "MOD",
	}
	_save_json_file(_custom_mod_path() + "mod.json", manifest)

	# Reload mod
	var mod_loader: Node = get_node_or_null("/root/ModLoader")
	if mod_loader:
		mod_loader.unregister_mod(CUSTOM_MOD_ID)
		if all_cards.size() > 0:
			mod_loader._load_mod(_custom_mod_path(), CUSTOM_MOD_ID)

	_on_new_pressed()
	# The custom-card set changed — rebuild the picker grid.
	_refresh_card_picker()

# ===========================================================================
# Card picker — a filtered card grid (like the shop / deck builder) that loads
# any shipped or custom card into the editor.
# ===========================================================================

## Opens the Load-card picker: a large centered popup hosting a CardBrowserController (the same
## filterable card grid the shop and deck builder use, complete with the filter buttons) over a dimmed
## backdrop. Built lazily on first use. Cancels any open inline stat edit first so it can't write onto
## the card we're about to replace.
func _on_load_card_pressed() -> void:
	_card_preview.cancel_inline_edit()
	_picker_mode = "load"
	_show_card_picker()

## Shows the card picker (built lazily) and parks the golden highlight beneath it.
func _show_card_picker() -> void:
	_ensure_card_picker()
	var vp: Vector2 = get_viewport_rect().size
	_card_picker_panel.custom_minimum_size = Vector2(vp.x * 0.82, vp.y * 0.86)
	_card_picker_overlay.visible = true
	_push_highlight_suppress()

## Builds the picker overlay + card browser the first time it's needed (the grid of ~400 cards is
## expensive, so it isn't instantiated until the user asks to load a card). The browser shows the full
## catalogue — core cards plus every loaded mod, including the player's custom cards — and its filter
## bar is lifted into a narrow left column via SideFilterLayout, matching the sandbox card pickers.
func _ensure_card_picker() -> void:
	if _card_picker_overlay != null:
		return

	_card_picker_overlay = Control.new()
	_card_picker_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	_card_picker_overlay.mouse_filter = Control.MOUSE_FILTER_STOP

	# Dim backdrop — clicking it (outside the panel) closes the picker.
	var dim := ColorRect.new()
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.color = Color(0.0, 0.0, 0.0, 0.6)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	dim.gui_input.connect(func(event: InputEvent) -> void:
		if event is InputEventMouseButton and (event as InputEventMouseButton).pressed \
				and (event as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
			_close_card_picker())
	_card_picker_overlay.add_child(dim)

	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_card_picker_overlay.add_child(center)

	_card_picker_panel = PanelContainer.new()
	MenuStyle.apply_popup_panel(_card_picker_panel)
	_card_picker_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	center.add_child(_card_picker_panel)

	var vbox := VBoxContainer.new()
	vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vbox.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vbox.add_theme_constant_override("separation", 6)
	_card_picker_panel.add_child(vbox)

	var title := Label.new()
	title.text = "Load Card"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 20)
	title.add_theme_color_override("font_color", Color("#3FBF3F"))
	vbox.add_child(title)

	var close_btn := Button.new()
	close_btn.text = "Close"
	close_btn.size_flags_horizontal = Control.SIZE_SHRINK_END
	MenuStyle.style_menu_button(close_btn, 15, 0, 36)
	close_btn.pressed.connect(_close_card_picker)
	vbox.add_child(close_btn)

	# Add the overlay into the tree BEFORE installing the browser. SideFilterLayout.install() lifts the
	# browser's filter bar into the narrow left column, but that bar only exists once the browser has run
	# its _ready() / _build_ui() — which only fires when the browser is INSIDE the tree. If we installed
	# while the overlay was still detached, _build_ui() wouldn't have run, get_filter_bar_container()
	# would return null, the lift would silently no-op, and the filter bar would later build full-width
	# across the TOP of the grid (vertical, since the pending flag is set) — i.e. the "filters fill the
	# whole panel / sidebar shown as a top bar" bug. (This is why the sandbox pickers, whose menu is
	# already in the tree before install runs, work and this one didn't.)
	_card_picker_overlay.visible = false
	add_child(_card_picker_overlay)

	# The card browser (full catalogue) + its lifted left filter column. A single click loads + closes
	# (the sandbox spawn-menu pattern). SideFilterLayout inserts the grid + filter column above Close.
	_card_picker_browser = _CARD_BROWSER_SCENE.instantiate()
	_card_picker_browser.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_card_picker_browser.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_card_picker_browser.card_selected.connect(_on_picker_card_selected)
	SideFilterLayout.install(vbox, _card_picker_browser, close_btn)
	_card_picker_browser.set_compact_mode(true)

func _close_card_picker() -> void:
	if _card_picker_overlay == null or not _card_picker_overlay.visible:
		return
	_card_picker_overlay.visible = false
	_pop_highlight_suppress()
	# A cancelled compare brings the tucked-away summary back (card A only). The successful compare path
	# flips _picker_mode to "load" before closing, so this branch won't fire there.
	if _picker_mode == "compare" and _summary_panel != null:
		_picker_mode = "load"
		_summary_panel.visible = true

## Refreshes the picker's grid after a save / delete so new or removed cards show on the next open.
## No-op until the picker has been built. (Save Mod / Delete also reload the mod, but Save to Core
## doesn't, so we always rebuild to be safe.)
func _refresh_card_picker() -> void:
	if _card_picker_browser != null:
		_card_picker_browser.rebuild_pool()

## ESC closes the open transient overlay (handled here since these overlays are plain Controls). The
## summary panel handles its own ESC; here we cover the asset fullscreen and the card picker.
func _unhandled_key_input(event: InputEvent) -> void:
	var key: InputEventKey = event as InputEventKey
	if key == null or not key.pressed or key.echo or key.keycode != KEY_ESCAPE:
		return
	if _fullscreen_box != null:
		_close_asset_fullscreen()
		get_viewport().set_input_as_handled()
	elif _card_picker_overlay != null and _card_picker_overlay.visible:
		_close_card_picker()
		get_viewport().set_input_as_handled()

## A card was clicked in the picker grid. In "load" mode it loads into the editor; in "compare" mode
## it becomes the summary panel's second card (leaving the edited card untouched).
func _on_picker_card_selected(card_def: CardDefinition) -> void:
	if card_def == null:
		return
	if _picker_mode == "compare":
		_picker_mode = "load"  # set before closing so _close_card_picker doesn't re-show the single card
		_close_card_picker()
		_ensure_summary_panel()
		_summary_panel.show_profiles(
			CardSummaryProfile.from_definition(_preview_definition),
			CardSummaryProfile.from_definition(card_def))
		return
	_load_card_from_browser(card_def)
	_close_card_picker()

## Routes a card picked from the grid to the right loader. Custom (mod) cards load from their cards.json
## entry so Delete / Reload / Save Mod keep targeting them; everything else loads from the CardDatabase
## resource (shipped cards — and any other mod's card, where editing it forks your own custom copy).
func _load_card_from_browser(card_def: CardDefinition) -> void:
	var custom_prefix: String = "mod_%s_" % CUSTOM_MOD_ID
	if String(card_def.id).begins_with(custom_prefix):
		var raw_id: String = String(card_def.id).substr(custom_prefix.length())
		for c: Dictionary in _load_existing_custom_cards():
			if str(c.get("id", "")) == raw_id:
				_load_card_for_editing(c)
				return
	_load_core_card_for_editing(card_def)

## Programmatically focus the editor on a shipped (core) card by id — loads it for editing. Used by the
## Empire Icon Faction Editor hand-off (see preselect_card_id) and the EditorTabHost's Card Editor tab.
func select_core_card(id: StringName) -> void:
	if id == &"":
		return
	var card: CardDefinition = CardDatabase.get_card(id)
	if card != null:
		_load_core_card_for_editing(card)

## Populates every editor field from a CardDefinition resource and remembers it as the loaded core
## card so "Save to Core" writes back to its .tres in place.
func _load_core_card_for_editing(card_def: CardDefinition) -> void:
	# This is a core card, not a custom mod card — clear the custom-card cursor so Delete (which
	# targets custom cards) doesn't act on it.
	_editing_card_id = ""

	_name_input.text = card_def.card_name
	_select_dropdown_by_id(_guild_dropdown, card_def.faction)
	_select_dropdown_by_id(_type_dropdown, card_def.card_class)
	_select_dropdown_by_id(_rarity_dropdown, card_def.rarity)
	_select_dropdown_by_id(_living_dropdown, card_def.living_type)
	_select_dropdown_by_id(_season_dropdown, card_def.season)
	_subclass_input.text = card_def.subclass
	_creature_tag_input.text = str(card_def.creature_tag)

	_hp_spin.spin.value = card_def.hp
	_dmg_spin.spin.value = card_def.attack
	_shd_spin.spin.value = card_def.defense
	_spd_spin.spin.value = card_def.speed

	_load_ability_from_resource(card_def.attack_ability, _atk_data)
	_load_ability_from_resource(card_def.defense_ability, _def_data)
	_load_ability_from_resource(card_def.class_ability, _class_data)
	# GEAR / SPECIAL abilities have no form widgets — carry them on the preview definition so the GEAR /
	# SPECIAL cell renders the real ability and inline edits + saves round-trip them.
	_preview_definition.gear_ability = card_def.gear_ability
	_preview_definition.special_ability = card_def.special_ability

	_flavor_input.text = card_def.flavor_text

	# Authored crop framing carried from the .tres (null -> centered identity crop).
	_preview_definition.art_focus = card_def.art_focus

	# 3D object mapping (Card3D editor). Carried so the 3D preview / Save round-trips the .tres.
	_preview_definition.model_scene = card_def.model_scene
	_preview_definition.model_shape = card_def.model_shape
	_preview_definition.model_character_id = card_def.model_character_id

	# Art: pull the card's existing texture into the preview, or clear the selection when art-less.
	var tex: Texture2D = CardDatabase.get_card_texture(card_def.id)
	if tex != null:
		_select_art(card_def.id, tex)
	else:
		_selected_art_id = &""
		_selected_art_texture = null

	_loaded_core_path = card_def.resource_path
	_loaded_core_id = card_def.id

	_apply_all_fields()
	_refresh_all_previews()
	_refresh_focus_editor()
	_set_save_status("Editing core card '%s'." % card_def.card_name, true)

## Populates a stance/class ability UI block from a CardAbility resource (or clears it when null).
func _load_ability_from_resource(ability: CardAbility, ui_data: Dictionary) -> void:
	if ability == null:
		ui_data.ability_name_input.text = ""
		ui_data.description_input.text = ""
		ui_data.element.selected = 0
		ui_data.atk_type.selected = 0
		ui_data.dmg_mod.spin.value = 0
		ui_data.shd_mod.spin.value = 0
		ui_data.spd_mod.spin.value = 0
		ui_data.ele_chance.value = 0
		_select_keyword_in_dropdown(ui_data.keyword, "")
		ui_data.kw_value.value = 0
		_update_keyword_param_row(ui_data)
		for cb: CheckBox in ui_data.resist_checks:
			cb.button_pressed = false
		return

	ui_data.ability_name_input.text = ability.ability_name
	ui_data.description_input.text = ability.description
	_select_dropdown_by_id(ui_data.element, ability.element)
	_select_dropdown_by_id(ui_data.atk_type, ability.attack_type)
	ui_data.dmg_mod.spin.value = ability.damage_modifier
	ui_data.shd_mod.spin.value = ability.shield_modifier
	ui_data.spd_mod.spin.value = ability.speed_modifier
	ui_data.ele_chance.value = ability.elemental_chance
	_select_keyword_in_dropdown(ui_data.keyword, str(ability.keyword) if ability.keyword != &"" else "")
	ui_data.kw_value.value = _display_keyword_value(ability)
	_update_keyword_param_row(ui_data)
	for i: int in range(ui_data.resist_checks.size()):
		ui_data.resist_checks[i].button_pressed = (Constants.ElementType.values()[i] in ability.elemental_resistances)

# ===========================================================================
# Save to Core — writes the card back to the shipped .tres files
# ===========================================================================

func _on_save_to_core_pressed() -> void:
	if _name_input.text.strip_edges() == "":
		_set_save_status("Enter a card name before saving.", false)
		return
	# Sync the preview definition with the form before reading scalar fields from it.
	_apply_all_fields()
	_normalize_art_focus()

	var season_id: int = _preview_definition.season
	if season_id == Constants.Season.MOD:
		_set_save_status("Pick a core season (S25/S26/S27) — MOD cards save with Save Mod.", false)
		return

	var editing_existing: bool = _loaded_core_path != ""
	var card_id: String = str(_loaded_core_id) if editing_existing else _generate_card_id_from_name()
	var path: String = _loaded_core_path if editing_existing \
		else _core_card_path_for(card_id, season_id, _preview_definition.faction)

	# When editing an existing core card, start from its on-disk resource so fields the editor
	# doesn't expose (gear/special abilities, companion ids, doubloon cost, targeting, splash) are
	# preserved. A brand-new core card starts blank.
	var card: CardDefinition = null
	if editing_existing and ResourceLoader.exists(path):
		card = load(path) as CardDefinition
	if card == null:
		card = CardDefinition.new()
	card.id = StringName(card_id)

	# Scalar identity / stats (read from the synced preview definition).
	card.card_name = _preview_definition.card_name
	card.season = _preview_definition.season
	card.rarity = _preview_definition.rarity
	card.card_class = _preview_definition.card_class
	card.subclass = _preview_definition.subclass
	card.faction = _preview_definition.faction
	card.living_type = _preview_definition.living_type
	card.hp = _preview_definition.hp
	card.attack = _preview_definition.attack
	card.defense = _preview_definition.defense
	card.speed = _preview_definition.speed
	card.flavor_text = _preview_definition.flavor_text
	card.creature_tag = _preview_definition.creature_tag
	# Authored crop framing (null == centered identity; ResourceSaver inlines the sub-resource).
	card.art_focus = _preview_definition.art_focus
	# 3D object mapping (Card3D editor): the primitive shape + an optional GLB scene OR a saved-
	# character id. ResourceSaver writes model_scene as an ExtResource pointing at the GLB, and the
	# character id as a plain StringName, so Empire Icon / the editor pick them up on reload.
	card.model_shape = _preview_definition.model_shape
	card.model_scene = _preview_definition.model_scene
	card.model_character_id = _preview_definition.model_character_id

	# Abilities: merge the editor-managed fields onto the existing ability resources (keeping
	# editor-omitted fields), or null them out when the editor left the section blank.
	card.attack_ability = _merge_ability_from_ui(card.attack_ability, _atk_data)
	card.defense_ability = _merge_ability_from_ui(card.defense_ability, _def_data)
	card.class_ability = _merge_ability_from_ui(card.class_ability, _class_data)
	# GEAR / SPECIAL driving abilities are edited inline on the card (no widgets), so write them straight
	# from the preview definition (carries the loaded ability + any inline edits).
	card.gear_ability = _preview_definition.gear_ability
	card.special_ability = _preview_definition.special_ability

	# Recompute keywords from whatever abilities survived the merge.
	var kws: Array[StringName] = []
	for a: CardAbility in [card.attack_ability, card.defense_ability, card.class_ability]:
		if a != null and a.keyword != &"" and a.keyword not in kws:
			kws.append(a.keyword)
	card.keywords = kws

	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var err: int = ResourceSaver.save(card, path)
	if err != OK:
		_set_save_status("Save to core failed (error %d). Project files may be read-only." % err, false)
		push_warning("Card Editor: save to core failed (error %d) for %s" % [err, path])
		return

	# Make the edit live this session: upsert into CardDatabase (the game reads cards from here) and
	# point the texture cache at any selected art so previews/battles use it without a reload.
	CardDatabase._cards[card.id] = card
	if _selected_art_texture != null:
		CardDatabase._texture_cache[card.id] = _selected_art_texture

	_loaded_core_path = path
	_loaded_core_id = card.id
	_editing_card_id = ""
	_refresh_card_picker()
	_set_save_status("Saved core card '%s' → %s" % [card.card_name, path.get_file()], true)
	push_warning("Card Editor: saved core card '%s' → %s" % [card.card_name, path])

## Derives a filesystem-safe card id from the current name (mirrors the mod-save id generator).
func _generate_card_id_from_name() -> String:
	var raw_id: String = _name_input.text.strip_edges().to_lower().replace(" ", "_")
	var clean_id: String = ""
	for c: String in raw_id:
		if c.is_valid_identifier() or c == "_":
			clean_id += c
	return clean_id if clean_id != "" else "custom_%d" % Time.get_ticks_msec()

## Builds the canonical core-card .tres path for a new card from its season and guild — the
## GuildFaction / Season enum keys lowercase exactly to the shipped folder names.
func _core_card_path_for(card_id: String, season_id: int, faction_id: int) -> String:
	var season_folder: String = Constants.Season.keys()[season_id].to_lower()
	var guild_folder: String = Constants.GuildFaction.keys()[faction_id].to_lower()
	return "res://shared/data/cards/%s/%s/%s.tres" % [season_folder, guild_folder, card_id]

## Merges the editor-managed fields of an ability UI block onto an existing CardAbility resource
## (preserving fields the editor doesn't expose), or returns null when the block is left blank.
func _merge_ability_from_ui(existing: CardAbility, ui_data: Dictionary) -> CardAbility:
	if _ui_ability_is_empty(ui_data):
		return null
	var a: CardAbility = existing if existing != null else CardAbility.new()
	a.ability_name = ui_data.ability_name_input.text.strip_edges()
	a.description = ui_data.description_input.text.strip_edges()
	a.element = ui_data.element.get_selected_id()
	a.attack_type = ui_data.atk_type.get_selected_id()
	a.damage_modifier = int(ui_data.dmg_mod.spin.value)
	a.shield_modifier = int(ui_data.shd_mod.spin.value)
	a.speed_modifier = int(ui_data.spd_mod.spin.value)
	a.elemental_chance = int(ui_data.ele_chance.value)
	var kw_idx: int = ui_data.keyword.selected
	a.keyword = Constants.ALL_KEYWORDS[kw_idx - 1] if kw_idx > 0 else &""
	a.keyword_value = int(ui_data.kw_value.value) if (_keyword_is_parametric(a.keyword) and ui_data.has("kw_value")) else -1
	a.elemental_resistances.clear()
	for i: int in range(ui_data.resist_checks.size()):
		if ui_data.resist_checks[i].button_pressed:
			a.elemental_resistances.append(Constants.ElementType.values()[i])
	return a

## True when an ability UI block carries no authored content (blank name + description, all
## modifiers zero, no keyword, no resistances) — treated as "no ability" on save.
func _ui_ability_is_empty(ui_data: Dictionary) -> bool:
	if ui_data.ability_name_input.text.strip_edges() != "":
		return false
	if ui_data.description_input.text.strip_edges() != "":
		return false
	if int(ui_data.dmg_mod.spin.value) != 0 or int(ui_data.shd_mod.spin.value) != 0:
		return false
	if int(ui_data.spd_mod.spin.value) != 0 or int(ui_data.ele_chance.value) != 0:
		return false
	if ui_data.keyword.selected != 0:
		return false
	for cb: CheckBox in ui_data.resist_checks:
		if cb.button_pressed:
			return false
	return true

# ===========================================================================
# Small shared helpers for loading values into the form
# ===========================================================================

## Selects the dropdown item whose item id equals `id` (no-op when absent).
func _select_dropdown_by_id(dropdown: OptionButton, id: int) -> void:
	for i: int in range(dropdown.get_item_count()):
		if dropdown.get_item_id(i) == id:
			dropdown.selected = i
			return

## Selects the living-type dropdown entry matching a LivingType enum key string (e.g. "MECH").
func _select_living_by_key(life_str: String) -> void:
	for i: int in range(_living_dropdown.get_item_count()):
		if Constants.LivingType.keys()[_living_dropdown.get_item_id(i)] == life_str:
			_living_dropdown.selected = i
			return
	_living_dropdown.selected = 0

## Clears the loaded-core-card state so a subsequent Save to Core treats the current card as new.
## Does not touch the picker selection — callers that need the picker reset (New / Clear All) do so
## explicitly, while loading a custom card leaves the picker on its freshly-chosen entry.
func _clear_core_loaded() -> void:
	_loaded_core_path = ""
	_loaded_core_id = &""

## Shows a transient save-status message in the top bar. ok=true renders green, ok=false amber.
func _set_save_status(message: String, ok: bool) -> void:
	if _save_status_label == null:
		return
	_save_status_label.text = message
	_save_status_label.add_theme_color_override(
		"font_color", Color("#66CC66") if ok else Color("#CCAA33"))
