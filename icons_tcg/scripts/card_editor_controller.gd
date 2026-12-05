## CardEditorController — card creation/editing tool launched from the Icons TCG menu.
## Attached to icons_tcg/scenes/card_editor.tscn.
##
## Built on the Deck Editor's scaffold so the two developer tools share a chrome: the ProfileBar
## overlay on top, then three columns —
##   - Left (fixed ~190 px): the CONTROLS column. Every button on the screen, one per line at one
##     size and one font size: the DECK EDITOR / CARD EDITOR nav chips, Load card, Summary, and the
##     six card actions (Save to Core / Save Mod / Reload / + New / Clear All / Delete), with the
##     save-status line beneath. See _setup_controls_panel.
##   - Center: the big card-detail preview at a 5:7 aspect, as wide as its full height implies.
##   - Right (the remainder): the editor form — every stat / identity / ability input.
## All form changes update the live preview in real time.
class_name CardEditorController
extends PanelContainer

const CardSaveWorkflow = preload("res://icons_tcg/scripts/editor/card_save_workflow.gd")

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

# -- Controls column: the card picker / summary switches --
var _load_card_btn: Button            # green "Load card" — opens the card-grid picker popup

# -- Load-card picker popup: the reusable CardPickerPopup (a filtered card grid like the shop / deck
#    builder). The controller owns what a pick MEANS (load vs compare) + the highlight suppression. --
var _card_picker: CardPickerPopup = null
## What a picked card does: "load" (default) loads it into the editor; "compare" feeds it to the
## summary panel as the second card without disturbing the card being edited.
var _picker_mode: String = "load"

# -- Summary panel (the card stat-overview + 1-vs-1 comparison) --
## The Summary button (controls column) swaps the dynamic panel to the SUMMARY edit mode; the panel itself is a
## CardSummaryPanel in embedded mode, built into _edit_host alongside the other mode panels (not a popup).
var _summary_btn: Button                          # controls column — shows the summary
var _summary_panel: CardSummaryPanel = null

## Transient overlay (the asset fullscreen box) lives on this CanvasLayer so it draws ABOVE the card
## preview's top_level golden highlight and inline editor, and any popup composes over it.
var _overlay_layer: CanvasLayer = null

# -- Asset fullscreen overlay: a box (2D crop editor / 3D turntable) reparented to a near-full-screen
#    panel, then reparented back on exit (so all its wiring is preserved). The reparent bookkeeping
#    lives in the reusable FullscreenReparentOverlay; the controller keeps the highlight suppression
#    + box-chrome reassert around open/close. --
var _fullscreen_overlay: FullscreenReparentOverlay = null

## Golden region-highlight suppression. The highlight is a top_level overlay that can otherwise sit
## over a dropdown popup / overlay; while any of those are open it is parked. `_active_region` is the
## region the editor wants highlighted when nothing is suppressing it.
var _active_region: StringName = &""
var _highlight_suppress: int = 0

# -- Controls column: the card actions (save / reload / clear / new / delete) --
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
var _editor_panel: VBoxContainer        # right — the live edit container (buttons live in the controls column)
var _edit_host: Control                 # right — the swappable "live edit container"
# -- ASSETS panel (the 2D/3D static selector) --
var _asset_frame_scroll: ScrollContainer
var _asset_browser_scroll: ScrollContainer
var _asset_frame_requested := false
var _asset_boxes: HBoxContainer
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
##   PASSIVE  — the passive-ability editor + flavor text.              ← the PASSIVE cell
##   SUMMARY  — the stat overview / comparison (opened by the top-bar Summary button, not a card region).
## Base stats are ALSO edited inline on the card's top bar (compact stat-coloured textboxes + −/+).
var _workspace
var _editor_saved_snapshot := ""
var _extra_fields: Dictionary = {}
const EditorRow = preload("res://shared/ui/editor_field_row.gd")
const EditorSection = preload("res://shared/ui/editor_section.gd")
const EditorHierarchy = preload("res://shared/ui/design/editor_hierarchy.gd")
const EDITOR_ACCENT := Color("#F3C970")
const ATTACK_ACCENT := Color("#CC2222")
const DEFENSE_ACCENT := Color("#4488FF")
const PASSIVE_ACCENT := Color("#BD9AFF")

enum EditMode { STATS, ASSETS, IDENTITY, ABILITY_ATK, ABILITY_DEF, PASSIVE, SUMMARY }
var _edit_mode: int = EditMode.ASSETS
var _mode_stats: ScrollContainer
var _mode_identity: ScrollContainer
var _mode_atk: ScrollContainer
var _mode_def: ScrollContainer
var _mode_passive: ScrollContainer

## The shared four-view navigation bar (SHOP / DECK BUILDER / DECK EDITOR / CARD EDITOR + BACK),
## pinned at the bottom so it matches the other card-tooling screens.
var _nav_bar: EditorNavBar

# -- Card3D (3D-object editor) state --
## The orbit/turntable 3D preview that renders the card's model (UnitModelFactory output — the same
## Empire Icon units use), chosen by clicking a thumbnail in the shared asset grid. The viewport,
## camera, orbit input and turntable now live in the reusable ModelTurntableViewer; this controller
## just feeds it a model (_refresh_card3d_preview) and toggles it active with the 3D asset box.
##
## Typed as Node, not ModelTurntableViewer, and null in a build with no 3D: naming the class resolves
## it — and Node3D with it — at parse time, which the Icons TCG standalone's disable_3d engine
## template cannot do. See _build_card3d_viewer() and BuildProfile.has_3d().
var _turntable_viewer: Node = null

## The 3D helpers the Card3D tab reaches, by path rather than by class name.
const TURNTABLE_VIEWER_PATH: String = "res://shared/ui/model_turntable_viewer.gd"
const UNIT_MODEL_FACTORY_PATH: String = "res://shared/util/unit_model_factory.gd"

# -- Art selector state --
var _selected_art_id: StringName = &""
var _selected_art_texture: Texture2D = null

## Custom cards are per-profile: they live under the active profile directory
## (ProfileMgr.get_custom_cards_dir()) so each account keeps its own custom cards.
## These were formerly fixed user://mods/_custom_cards/ paths; they are now resolved
## per-call from ProfileMgr via _custom_mod_path() / _custom_art_dir().
const CUSTOM_MOD_ID := "_custom_cards"

## Which modpack this session's Save Mod / Delete act on. Defaults to the profile's own custom pack
## — what every save used to target unconditionally — and is repointed by the ModpackPicker the
## Save Mod button now opens, so a follow-up save or delete stays with the pack the card went into.
var _mod_target_id: String = CUSTOM_MOD_ID
var _mod_target_dir: String = ""

## Active profile's custom-card mod directory (e.g. user://profiles/<id>/_custom_cards/).
func _custom_mod_path() -> String:
	return _profile().get_custom_cards_dir()


## The directory Save Mod / Delete currently write to.
func _mod_dir() -> String:
	return _mod_target_dir if _mod_target_dir != "" else _custom_mod_path()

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

## Programmatic form population changes SpinBox/CheckBox values, which emit the same signals as
## user edits. Those callbacks must not write each intermediate field into the preview while a new
## card is only half loaded (or into an ability Resource still associated with the previous card).
var _populating_form: bool = false

## Optional: a shipped card id to open focused on (set by a host before add_child; consumed in _ready).
## Used by the Empire Icon Faction Editor's "Edit in Card Editor" hand-off.
var preselect_card_id: StringName = &""

## When true the editor is mounted inside another screen (the EditorTabHost's "Card Editor" tab) rather
## than standalone: it drops its own ProfileBar top bar and the EditorNavBar bottom bar (the host owns
## the chrome) and clears the top margin those needed. Set before add_child() so _ready() sees it.
var embedded: bool = false

## When true the editor renders ONLY its dynamic edit panel (_edit_host) — the Shop's in-place CARD
## EDITOR mode, where the Shop keeps its own card-detail view and turns its BUY / SELL buttons into
## LOAD CARD / SAVE TO MOD. Implies `embedded`. Set before add_child() so _ready() sees it.
##
## The controls column and the centre preview are BUILT AND HIDDEN rather than skipped, which is the
## whole reason this mode is cheap: _ready() connects eight controls-column buttons unconditionally
## (_save_btn, _load_card_btn, …), and every edit-mode section builder must run so _apply_all_fields()
## can find its widgets. Skipping either would null-dereference or silently break the load/apply/save
## pipeline; hiding costs one un-laid-out subtree and keeps every existing path working untouched.
var panel_only: bool = false

## Emitted after every live preview rebuild, carrying the definition being edited. Lets a host that
## suppressed the centre preview (panel_only) mirror the card into its own detail view.
signal preview_card_changed(definition: CardDefinition)

## The far-left controls column, kept so panel_only can hide it. See panel_only.
var _controls_panel: PanelContainer = null

## panel_only's replacement for the hidden controls column. The host (the Shop) surfaces only two of
## the column's nine controls as its own big buttons — Load card and Save Mod, the repointed BUY /
## SELL — which left the other seven unreachable, Save to Core most of all: it has no second route.
## This bar carries those seven. Load card and Save Mod are deliberately NOT repeated in it; the
## asymmetry is the host's design, not an oversight.
##
## It lives inside the editor's own column, so it cannot disturb the host's column split.
var _panel_only_actions: GridContainer = null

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

## A host-donated card preview that stands in for _card_preview as the LIVE EDIT SURFACE. A
## panel_only host (the Shop) suppresses the centre preview and shows the card in its own detail view;
## without this that view would be a display panel, so clicking a card region would open nothing.
## While bound, region clicks and inline stat edits arrive from this panel instead, and the golden
## region highlight is drawn on it. Null in standalone, where _card_preview plays the role itself.
## See bind_host_preview / unbind_host_preview.
var _host_preview: CardDetailCreaturePanel = null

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
## The ATK section's header label and border style, kept so the section can be retitled ATK / GEAR /
## SPECIAL as the card class changes — the one form drives whichever single ability the class carries.
var _atk_header: Label = null
var _atk_panel_style: StyleBoxFlat = null

# Passive ability — full data dict matching _atk_data/_def_data structure
var _passive_data: Dictionary = {}

# Keywords read-only display — updated by _rebuild_keywords_from_abilities()
var _keywords_display: Label = null

# Additional identity fields
var _season_dropdown: OptionButton = null
var _subclass_input: LineEdit = null
var _creature_tag_input: LineEdit = null

var _flavor_input: TextEdit

# -- Responsive fonts --
## Semantic form roles stay readable as columns narrow; containers reflow the fields.
## _reg_font maps authored role constants to the shared field/heading/hint hierarchy.
var _fonts := preload("res://shared/ui/design/semantic_font_group.gd").new()

## Every ThemedDropdown in the form, collected by _field. A dropdown derives its face padding and icon
## cap from the size its face draws at, but this screen OWNS that size (manage_font_size = false, so
## _fonts rewrites it as the column resizes). Without telling the dropdown afterwards, the face keeps
## padding computed for the previous size — which is what left the faces at mismatched heights while
## their popup lists, sized independently, looked correct.
var _form_dropdowns: Array[ThemedDropdown] = []

## The multi-line text boxes and the line count each should show, so their height can be re-derived
## from the live font size whenever the form re-scales. See _multiline_field.
var _form_text_boxes: Array[Dictionary] = []   # {node: TextEdit, lines: int}

# -- Dynamic edit panel: the ONE set of field metrics ------------------------------------------------
## Input and label metrics use _field() and the common EditorRow; the hierarchy roles provide
## contrast without shrinking the values themselves. They previously diverged — the registered base
## sizes ran 18 / 22 / 24 / 26 across fields that sit in the same column, and the spinners drew smaller
## still because a SpinBox's font override never reaches its inner LineEdit (see _field_text_node). The
## constants identify authored roles; _reg_font resolves them to semantic sizes in both hosts.
const FIELD_FONT_SIZE: int = 24
## Minimum control height, floored to the touch target on touch devices by UITouch.min_target.
const FIELD_MIN_HEIGHT: float = 48.0
## Marks a control already normalised by _field, so the call is idempotent.
const FIELD_STYLED_META: StringName = &"card_editor_field_styled"
## Section captions ("Card Identity", "Base Stats", "ATK"). Deliberately above the field size — they
## separate the form into blocks rather than sitting in it.
const SECTION_HEADER_FONT_SIZE: int = 30
## Muted explanatory text in the 3D asset pane. Not a form field; it labels nothing and takes no input.
const HINT_FONT_SIZE: int = 18
## Lines a multi-line text box (description / flavour) shows before it scrolls.
const DESCRIPTION_LINES: int = 3
## Line-height factor and vertical inset used to turn a line count into a pixel height. Derived from
## the live field font rather than authored in pixels, so a text box keeps showing the same number of
## LINES when the font or the responsive scale changes, instead of silently becoming two or four.
const FIELD_LINE_HEIGHT_FACTOR: float = 1.35
const FIELD_TEXT_BOX_PADDING: float = 10.0

## Opens the card-grid picker, exactly as the controls column's green "Load card" button does. Public
## so a panel_only host can drive it from its own button without duplicating the picker wiring.
func request_load_card() -> void:
	_on_load_card_pressed()


## Opens the modpack picker and writes the card, exactly as the controls column's orange "Save Mod"
## button does. Public for the same reason as request_load_card.
func request_save_to_mod() -> void:
	_on_save_pressed()


## Loads `card_def` for editing, exactly as picking it out of the Load Card grid would. Public so a
## panel_only host can open straight onto the card the player already had selected (the Shop's gear
## hands over its selected card) instead of dropping them on a blank form.
##
## Routes through the same loader the picker uses, so the custom-vs-shipped distinction is preserved:
## a custom (mod) card loads from its cards.json entry and stays the Delete / Reload / Save Mod target,
## while a shipped card loads its values as a starting point and saving forks your own copy. A null
## def is a no-op, leaving whatever the editor already held.
func request_edit_card(card_def: CardDefinition) -> void:
	if card_def == null:
		return
	_load_card_from_browser(card_def)


## The definition currently being edited — what a panel_only host mirrors into its own preview.
func get_preview_definition() -> CardDefinition:
	return _preview_definition


## Adopts `panel` as the live edit surface, so a panel_only host's own card-detail view behaves
## exactly like the standalone editor's centre preview: clicking a card region swaps the dynamic edit
## panel and highlights that region, and the four base stats are inline-editable on the card face.
##
## The host donates its panel rather than the editor reaching into it, which keeps the panel_only
## surface a handful of public calls (request_load_card / request_save_to_mod / get_preview_definition
## / preview_card_changed / this pair) instead of the host touching private members.
##
## Idempotent: re-binding the same panel is a no-op, and binding a different one releases the old
## first, so entering and leaving the host's editor mode repeatedly cannot stack connections.
func bind_host_preview(panel: CardDetailCreaturePanel) -> void:
	if panel == null or panel == _host_preview:
		return
	if _host_preview != null:
		unbind_host_preview()
	_host_preview = panel
	# Both are idempotent inside the panel (it guards its own gui_input wiring), and neither is
	# disturbed by update_card — the region controls are built once, not rebuilt per card.
	panel.set_interactive(true)
	panel.set_editable(true)
	if not panel.region_clicked.is_connected(_on_preview_region_clicked):
		panel.region_clicked.connect(_on_preview_region_clicked)
	if not panel.edit_committed.is_connected(_on_inline_edit_committed):
		panel.edit_committed.connect(_on_inline_edit_committed)
	# The highlight is positioned from the region's on-screen rect, which is only valid once the host
	# has laid the panel out — deferred for the same reason _ready() defers its first application.
	_apply_region_highlight.call_deferred()


## Releases a previously bound host preview, leaving it inert: no region clicks, no inline editing and
## no highlight, so the host can go back to using it as an ordinary read-only card view.
func unbind_host_preview() -> void:
	if _host_preview == null:
		return
	var panel: CardDetailCreaturePanel = _host_preview
	# Cleared through the panel directly: _host_preview is about to be null, so _apply_region_highlight
	# would retarget to _card_preview and leave this one still wearing the border.
	panel.set_highlighted_region(&"")
	panel.set_interactive(false)
	panel.set_editable(false)
	if panel.region_clicked.is_connected(_on_preview_region_clicked):
		panel.region_clicked.disconnect(_on_preview_region_clicked)
	if panel.edit_committed.is_connected(_on_inline_edit_committed):
		panel.edit_committed.disconnect(_on_inline_edit_committed)
	_host_preview = null


func _ready() -> void:
	if panel_only:
		embedded = true
	_build_layout()
	_save_btn.pressed.connect(_on_save_pressed)
	_save_core_btn.pressed.connect(_on_save_to_core_pressed)
	_reload_button.pressed.connect(func() -> void: _confirm_editor_replace(_on_reload_pressed))
	_clear_button.pressed.connect(func() -> void: _confirm_editor_replace(_on_clear_pressed))
	_load_card_btn.pressed.connect(_on_load_card_pressed)
	_summary_btn.pressed.connect(_on_summary_pressed)
	_delete_btn.pressed.connect(_on_delete_pressed)
	_new_btn.pressed.connect(func() -> void: _confirm_editor_replace(_on_new_pressed))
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
	# Apply stable form roles after the edit container is laid out.
	_apply_responsive_fonts.call_deferred()
	# Hand-off from another tool (e.g. the Empire Icon Faction Editor): open already focused on a card.
	if preselect_card_id != &"":
		select_core_card(preselect_card_id)
		preselect_card_id = &""
	_install_workspace()
	_remember_editor_snapshot.call_deferred()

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
	# panel_only sits inside the Shop's own column, which already carries the screen's margins, so it
	# takes none of its own — anything here would inset the form twice.
	if panel_only:
		for side: String in ["margin_left", "margin_right", "margin_top", "margin_bottom"]:
			frame.add_theme_constant_override(side, 0)
	else:
		frame.add_theme_constant_override("margin_top", 12 if embedded else int(TOP_BAR_CLEARANCE))
		frame.add_theme_constant_override("margin_bottom", 12)
	add_child(frame)

	var root_vbox := VBoxContainer.new()
	root_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	root_vbox.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root_vbox.add_theme_constant_override("separation", 8)
	frame.add_child(root_vbox)

	# Two panels (left preview | right editor) fill the body; the action buttons + card picker that
	# used to sit in a top strip now live in the far-left controls column (_setup_controls_panel).
	_setup_main_content(root_vbox)

	# panel_only: leave ONLY the dynamic edit panel showing. Both suppressed subtrees stay in the tree
	# (see panel_only) — a hidden Control is not laid out, so the form gets the full column width, and
	# the host drives the two hidden columns' jobs through request_load_card / request_save_to_mod and
	# the preview_card_changed signal.
	if panel_only:
		if _controls_panel != null:
			_controls_panel.visible = false
		if _preview_host != null:
			_preview_host.visible = false

	# Identical top bar (profile left, Shop button right) overlaid on top of everything. SHOP and
	# DECK route through nav_requested — the same path the bottom nav bar's SHOP / DECK BUILDER
	# buttons used before they were removed as redundant, so this screen keeps its way back to them.
	# Skipped when embedded: the EditorTabHost owns the top chrome (the tab bar), so a second top bar
	# would only collide with it. panel_only implies embedded — the Shop owns the chrome there.
	if not embedded and not panel_only:
		var profile_bar := ProfileBar.new()
		profile_bar.shop_navigation_enabled = false
		profile_bar.shop_button_action = func() -> void: _confirm_editor_replace(func() -> void: nav_requested.emit(EditorNavBar.View.SHOP))
		profile_bar.deck_button_action = func() -> void: _confirm_editor_replace(func() -> void: nav_requested.emit(EditorNavBar.View.DECK_BUILDER))
		# The bar's red ✕ leaves the editor — what the bottom bar's BACK used to do.
		profile_bar.exit_action = _request_editor_close
		add_child(profile_bar)

## Width of the standalone CONTROLS column. Wide enough for "Save to Core" at the shared font size
## and no wider — every pixel here comes off the editor form to its right.
const CONTROLS_PANEL_WIDTH: int = 190
## One control button's height. Every button in the column is this tall, so the panel reads as one
## stack of equals rather than a pile of differently-weighted actions.
const CONTROL_BUTTON_HEIGHT: int = 48

## The far-LEFT controls column: every button this screen has, in one vertical stack — the two
## developer nav chips (DECK EDITOR / CARD EDITOR), the two panel switches (Load card / Summary),
## and the six card actions (Save to Core, Save Mod, Reload, Clear All, + New, Delete), with the
## transient save-status line beneath them.
##
## They used to be split across two bars inside the editor panel: the nav chips shared the top row
## with Load card and Summary (three unrelated jobs in one strip), and the actions sat in a
## wrapping FlowContainer along the bottom, re-flowing into one, two or three ragged lines as the
## window changed. Collecting them here gives the screen a single place to look for "what can I
## press", and gives the form its full height back.
##
## Every button is the same width (the column's) and the same height, and one shared font size is
## fitted across the whole set (normalize_button_fonts picks the size the tightest label allows), so
## the only thing distinguishing them is their COLOUR — which each keeps: green dev badges, green
## Load card, gold Summary, green Save to Core, ORANGE Save Mod (it writes mod content — see
## MenuStyle.style_mod_button), red Clear All / Delete.
func _setup_controls_panel(parent: HBoxContainer) -> void:
	var panel := PanelContainer.new()
	_controls_panel = panel
	panel.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	panel.custom_minimum_size = Vector2(CONTROLS_PANEL_WIDTH, 0)
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.1, 0.1, 0.14, 0.6)
	style.border_color = Color(0.3, 0.3, 0.4, 0.6)
	style.set_border_width_all(1)
	style.set_corner_radius_all(6)
	style.set_content_margin_all(6)
	panel.add_theme_stylebox_override("panel", style)
	parent.add_child(panel)

	# Scrolls vertically (never horizontally) so a short window shows fewer buttons rather than
	# shrinking them or spilling them off the panel.
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	panel.add_child(scroll)

	var col := VBoxContainer.new()
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.add_theme_constant_override("separation", 6)
	scroll.add_child(col)

	col.add_child(_make_section_header("Controls"))

	# The developer DECK EDITOR / CARD EDITOR chips lead the column. The nav bar is an HBox by
	# nature; here it is one chip per line, so it is laid out vertically instead.
	# Embedded in the EditorTabHost the nav chips are not built at all (that shell owns navigation),
	# so the group — and the rule under it — is skipped rather than leaving a stray leading divider.
	_build_nav_bar()
	if _nav_bar != null:
		_nav_bar.set_vertical_layout(CONTROL_BUTTON_HEIGHT)
		col.add_child(_nav_bar)
		col.add_child(_make_separator())
	var particle_editor_btn := Button.new()
	particle_editor_btn.text = "Particle Editor"
	_style_control_button(particle_editor_btn)
	MenuStyle.style_dev_tool_button(particle_editor_btn)
	particle_editor_btn.pressed.connect(_open_particle_editor)
	col.add_child(particle_editor_btn)
	col.add_child(_make_separator())

	_load_card_btn = Button.new()
	_load_card_btn.text = "Load card"
	_style_control_button(_load_card_btn)
	for state: String in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
		_load_card_btn.add_theme_color_override(state, Color("#3FBF3F"))
	col.add_child(_load_card_btn)

	_summary_btn = Button.new()
	_summary_btn.text = "Summary"
	_summary_btn.tooltip_text = "Stat overview — damage / defense potential, stance profile, and card comparison."
	_style_control_button(_summary_btn)
	for state: String in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
		_summary_btn.add_theme_color_override(state, Color("#FFC23B"))
	col.add_child(_summary_btn)

	col.add_child(_make_separator())

	# Save to Core writes the card back to the shipped .tres — green = commits to disk. Save Mod saves
	# a per-profile custom card. The button is built either way (its handler and the loaded-core-card
	# bookkeeping reference it unconditionally) but stays hidden in builds that cannot commit to
	# res:// — the portable Icons TCG standalone, where Save Mod is the only save path.
	_save_core_btn = Button.new()
	_save_core_btn.text = "Save to Core"
	_style_control_button(_save_core_btn)
	MenuStyle.apply_button_palette(_save_core_btn, Color("#2E8B2E"), Color("#36A336"), Color("#236B23"), Color("#2A4A2A"))
	if not BuildProfile.allow_save_to_core():
		_save_core_btn.visible = false
		_save_core_btn.disabled = true
	col.add_child(_save_core_btn)

	_save_btn = Button.new()
	_save_btn.text = "Save Mod"
	_style_control_button(_save_btn)
	# Save Mod WRITES mod content, so it wears the shared mod badge — the same orange as the MODS
	# button on every title screen and the catalogue's Mods filter.
	MenuStyle.style_mod_button(_save_btn)
	col.add_child(_save_btn)

	_reload_button = Button.new()
	_reload_button.text = "Reload"
	_reload_button.tooltip_text = "Reload the loaded card from disk, discarding unsaved edits."
	_style_control_button(_reload_button)
	col.add_child(_reload_button)

	_new_btn = Button.new()
	_new_btn.text = "+ New"
	_style_control_button(_new_btn)
	col.add_child(_new_btn)

	col.add_child(_make_separator())

	_clear_button = Button.new()
	_clear_button.text = "Clear All"
	_style_control_button(_clear_button)
	# Clear All blanks every field — color it red so it reads as destructive.
	MenuStyle.apply_button_palette(_clear_button, Color("#A02323"), Color("#C62F2F"), Color("#7A1A1A"), Color("#5A2A2A"))
	col.add_child(_clear_button)

	_delete_btn = Button.new()
	_delete_btn.text = "Delete"
	_style_control_button(_delete_btn)
	# Delete removes the custom card — color it red so it reads as destructive.
	MenuStyle.apply_button_palette(_delete_btn, Color("#A02323"), Color("#C62F2F"), Color("#7A1A1A"), Color("#5A2A2A"))
	col.add_child(_delete_btn)

	# Transient save feedback under the actions it reports on.
	_save_status_label = Label.new()
	_save_status_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_save_status_label.add_theme_font_size_override("font_size", 12)
	_save_status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_save_status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	col.add_child(_save_status_label)

	# ONE font size across the whole column, fitted to the tightest label ("Save to Core"), so the
	# stack reads as a set of equals. The nav chips join the same fit — they are the same size of
	# button doing the same size of job.
	var fitted: Array = [particle_editor_btn, _load_card_btn, _summary_btn, _save_core_btn, _save_btn,
		_reload_button, _new_btn, _clear_button, _delete_btn]
	if _nav_bar != null:
		fitted.append_array(_nav_bar.get_buttons())
	MenuStyle.normalize_button_fonts(fitted, 16, 10)

func _open_particle_editor() -> void:
	var editor: GDScript = load("res://shared/ui/particle_editor/particle_editor.gd") as GDScript
	if editor != null:
		editor.open_for(self, &"core", CardDatabase.get_all_cards())

## One control button's shared geometry: full column width, the shared height, clipped text. Colour
## is applied by the caller afterwards (a palette or font overrides), so this never fights it.
func _style_control_button(button: Button) -> void:
	MenuStyle.style_menu_button(button, 15, 0, CONTROL_BUTTON_HEIGHT)
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.clip_text = true

## A thin rule between control groups (navigation / panel switches / actions).
func _make_separator() -> HSeparator:
	var sep := HSeparator.new()
	sep.add_theme_constant_override("separation", 8)
	return sep

## The body: a left preview panel and a right editor panel. The LEFT panel is the full card-detail
## preview — it fills the body's full height and is only as wide as a 5:7 card needs at that height
## (the row's remaining width goes to the editor). The RIGHT panel is the swappable live edit
## container alone — every button on the screen lives in the far-left controls column.
func _setup_main_content(parent: VBoxContainer) -> void:
	_main_content = HBoxContainer.new()
	_main_content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_main_content.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_main_content.add_theme_constant_override("separation", 12)
	parent.add_child(_main_content)

	# FAR LEFT — the controls column (every button on the screen). Fixed width, so the space it takes
	# comes off the editor form on the right rather than off the card preview beside it.
	_setup_controls_panel(_main_content)

	# MIDDLE — the card-detail preview at the standard 5:7 portrait aspect. SHRINK horizontally so it
	# takes only the width its full height implies (set in _resize_preview_host); the editor panel
	# claims the remainder. The CardDetailCreaturePanel is added into it by _setup_previews().
	_preview_host = AspectRatioContainer.new()
	_preview_host.ratio = 5.0 / 7.0
	_preview_host.stretch_mode = AspectRatioContainer.STRETCH_FIT
	_preview_host.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_preview_host.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_preview_host.resized.connect(_resize_preview_host)
	_main_content.add_child(_preview_host)

	# RIGHT — the editor panel (the swappable live edit container).
	_setup_editor_panel(_main_content)

## Keeps the left preview panel exactly as wide as a 5:7 card at the current body height, so it grabs
## no more of the row than the card needs (the editor takes the rest). Driven by the host's resized
## signal; guarded so the custom_minimum_size write it triggers settles instead of looping.
func _resize_preview_host() -> void:
	if _workspace != null: return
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

	# The live edit container: a plain Control the mode panels each anchor full-rect inside (one
	# visible at a time). It is the panel's ONLY child now — the top bar (nav chips + Load card +
	# Summary) and the bottom action bar both moved into the left controls column, so the form has
	# the panel's full height. clip_contents keeps a tall panel from spilling out of it.
	_edit_host = Control.new()
	_edit_host.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_edit_host.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_edit_host.clip_contents = true
	# Re-fit every registered form font whenever the container's width changes (responsive text).
	_edit_host.resized.connect(_apply_responsive_fonts)
	get_window().size_changed.connect(_apply_responsive_fonts)
	_editor_panel.add_child(_edit_host)

	# panel_only: the controls column is hidden, so its actions need a home here or they are gone.
	# Added AFTER _edit_host, which expands — so the bar sits at the bottom and the form keeps the
	# rest of the height.
	if panel_only:
		_build_panel_only_action_bar(_editor_panel)

## Builds panel_only's compact action bar — see _panel_only_actions.
##
## A 3x2 grid rather than one row: six full-width buttons do not fit a line in the host's editor
## column, and wrapping them keeps every target at the shared control height (touch-floored via
## _style_control_button → MenuStyle.style_menu_button → UITouch.button_height) instead of shrinking
## them to fit. clip_text keeps a long label from driving the column's width, and each button carries
## its full label as a tooltip so a clipped one is still identifiable.
##
## These are SEPARATE Button instances driving the same handlers, not the column's buttons
## reparented. MenuStyle.normalize_button_fonts connects `resized` on every button it fits and
## re-fits the whole set from the tightest one, so moving these into the bar would tie their font to
## the hidden column's zero-width siblings and collapse it to the minimum. The bar runs its own fit
## over its own six. The save-status Label IS moved rather than duplicated, because the save handlers
## write to that node by reference.
func _build_panel_only_action_bar(parent: VBoxContainer) -> void:
	_panel_only_actions = GridContainer.new()
	_panel_only_actions.columns = 3
	_panel_only_actions.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_panel_only_actions.add_theme_constant_override("h_separation", 6)
	_panel_only_actions.add_theme_constant_override("v_separation", 6)
	parent.add_child(_panel_only_actions)

	var summary_btn: Button = _make_panel_only_action("Summary", _on_summary_pressed,
		"Stat overview — damage / defense potential, stance profile, and card comparison.")
	for state: String in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
		summary_btn.add_theme_color_override(state, Color("#FFC23B"))

	# Mirrors the column's build-time gate: builds that cannot commit to res:// hide this entirely,
	# and Save Mod is the only save path there.
	var core_btn: Button = _make_panel_only_action("Save to Core", _on_save_to_core_pressed,
		"Write this card back to the shipped core .tres.")
	MenuStyle.apply_button_palette(core_btn, Color("#2E8B2E"), Color("#36A336"), Color("#236B23"), Color("#2A4A2A"))
	if not BuildProfile.allow_save_to_core():
		core_btn.visible = false
		core_btn.disabled = true

	_make_panel_only_action("Reload", _on_reload_pressed,
		"Reload the loaded card from disk, discarding unsaved edits.")
	_make_panel_only_action("+ New", _on_new_pressed, "Start a new blank card.")

	# Clear All and Delete keep the column's red palette — the destructive signal is the safeguard
	# these two carry (neither handler prompts; Delete additionally no-ops with no card loaded).
	var clear_btn: Button = _make_panel_only_action("Clear All", _on_clear_pressed,
		"Blank every field on the card being edited.")
	MenuStyle.apply_button_palette(clear_btn, Color("#A02323"), Color("#C62F2F"), Color("#7A1A1A"), Color("#5A2A2A"))
	var delete_btn: Button = _make_panel_only_action("Delete", _on_delete_pressed,
		"Delete the loaded custom card from its modpack.")
	MenuStyle.apply_button_palette(delete_btn, Color("#A02323"), Color("#C62F2F"), Color("#7A1A1A"), Color("#5A2A2A"))

	# Move the save-status line under the actions it reports on. Reparented, not rebuilt: the save /
	# delete handlers write to this exact node.
	if _save_status_label != null:
		var old_parent: Node = _save_status_label.get_parent()
		if old_parent != null:
			old_parent.remove_child(_save_status_label)
		parent.add_child(_save_status_label)

	# One fitted size across the bar's own six, independent of the hidden column's fit.
	var bar_buttons: Array = []
	for child: Node in _panel_only_actions.get_children():
		var btn: Button = child as Button
		if btn != null:
			bar_buttons.append(btn)
	MenuStyle.normalize_button_fonts(bar_buttons, 14, 12)

## One compact action-bar button: shared control geometry, clipped text, full label as tooltip.
## Colour is applied by the caller afterwards so this never fights it.
func _make_panel_only_action(label: String, handler: Callable, tip: String) -> Button:
	var button := Button.new()
	button.text = label
	button.tooltip_text = tip
	_style_control_button(button)
	button.pressed.connect(handler)
	_panel_only_actions.add_child(button)
	return button

## ASSETS panel — the static 2D/3D selector that replaced the old card-click mode switching. Row 1 is
## two side-by-side selectable boxes: the Crop Framing editor (labelled "2D") on the left and the 3D
## object turntable (labelled "3D") on the right. Row 2 is the shared AssetPickerGrid, which loads card
## art when the 2D box is active and Save-to-Core character thumbnails when the 3D box is active. Clicking
## a box (or its header) selects which the grid shows; clicking a grid cell assigns it to the card.
func _build_assets_panel(parent: Control) -> void:
	_mode_assets = VBoxContainer.new()
	_mode_assets.set_anchors_preset(Control.PRESET_FULL_RECT)
	_mode_assets.add_theme_constant_override("separation", 8)
	parent.add_child(_mode_assets)

	var tabs := HBoxContainer.new(); _mode_assets.add_child(tabs)
	for mode in [0, 1]:
		var button := Button.new(); button.text = "Images" if mode == 0 else "Models"
		_style_control_button(button); button.pressed.connect(func() -> void: _asset_frame_requested = false; _set_asset_mode(mode)); tabs.add_child(button)
	var frame := Button.new(); frame.text = "Frame"; _style_control_button(frame)
	frame.pressed.connect(func() -> void: _asset_frame_requested = not _asset_frame_requested; _layout_asset_panes()); tabs.add_child(frame)
	_asset_frame_scroll = ScrollContainer.new(); _asset_frame_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_asset_frame_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL; _mode_assets.add_child(_asset_frame_scroll)
	_mode_assets.resized.connect(_layout_asset_panes)
	# Row 1 — the two selectable preview boxes.
	var boxes := HBoxContainer.new()
	boxes.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	boxes.size_flags_vertical = Control.SIZE_EXPAND_FILL
	boxes.size_flags_stretch_ratio = 1.0
	boxes.add_theme_constant_override("separation", 8)
	_asset_boxes = boxes; boxes.custom_minimum_size.y = 320
	_asset_frame_scroll.add_child(boxes)

	# 2D box — header + the crop-framing editor.
	_box_2d = _make_asset_box("2D — Card Art", boxes, 0)
	_setup_focus_editor(_box_2d_body)

	# 3D box — header + the turntable viewer. Lists the developer's Save-to-Core characters.
	_box_3d = _make_asset_box("3D — Character", boxes, 1)
	_build_card3d_viewer(_box_3d_body)

	# Row 2 — the shared asset grid, wrapped in a vertical ScrollContainer so the mouse wheel scrolls
	# through the (often hundreds of) thumbnails instead of being clipped at the top. The grid is itself a
	# VBox (filter bar + a wrapping thumbnail FlowContainer); horizontal scroll is DISABLED so the flow
	# wraps to the column width and only grows downward. The scroll claims row 2's height (stretch 1.1);
	# the grid inside it takes its natural content height and overflows into the scroll.
	var grid_scroll := ScrollContainer.new()
	_asset_browser_scroll = grid_scroll
	grid_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	grid_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	grid_scroll.size_flags_stretch_ratio = 1.1
	_mode_assets.add_child(grid_scroll)

	_asset_grid = AssetPickerGrid.new()
	_asset_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_asset_grid.entry_selected.connect(_on_asset_entry_selected)
	# Configure BEFORE entering the tree so the grid's _ready builds the 2D card-art view directly,
	# instead of the default all-asset-types scan. Default the view to Images from All Sources.
	_asset_grid.configure_catalog(
		[AssetCatalog.AssetType.CARD, AssetCatalog.AssetType.IMAGE], [], true,
		_custom_art_dir(), "card_art", AssetCatalog.AssetType.IMAGE)
	grid_scroll.add_child(_asset_grid)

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
	header.custom_minimum_size.y = 48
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
	fullscreen_btn.icon = DropdownBadgeFactory.fullscreen_icon()  # procedural glyph (no font dependency)
	fullscreen_btn.expand_icon = true
	fullscreen_btn.tooltip_text = "Fullscreen this panel"
	fullscreen_btn.focus_mode = Control.FOCUS_NONE
	fullscreen_btn.custom_minimum_size = Vector2(48, 48)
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
	_layout_asset_panes()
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
			# 3D objects: ONLY the developer's Save-to-Core characters (CharacterDef .tres under
			# res://shared/data/characters/), each rendered to a thumbnail by building it through the
			# avatar pipeline. NOT raw GLBs (witch.glb, suit.glb, hairstyles, …) — a card maps to a
			# saved character via model_character_id, not an arbitrary mesh.
			_asset_grid.configure_catalog([AssetCatalog.AssetType.CHARACTER], [], false)
	# Both the 2D and 3D boxes are visible together in the ASSETS panel, so the 3D box stays LIVE
	# (rendering the current card's model) whenever ASSETS is shown — not only when it is the active
	# selection. That is what lets a card load refresh the 3D object even though the 2D box is the
	# default selection. It only auto-SPINS while the 3D box itself is active (mode == 1), so the
	# turntable doesn't distract while the 2D crop box is being edited.
	var show_3d: bool = _edit_mode == EditMode.ASSETS and _asset_frame_scroll.visible and _box_3d.visible
	if show_3d:
		_refresh_card3d_preview()
	if _turntable_viewer != null:
		_turntable_viewer.set_active(show_3d, mode == 1)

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

## A grid cell was chosen: in 2D it becomes the card's art; in 3D (a Save-to-Core character) it becomes
## the card's model_character_id.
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
		# 3D mode lists Save-to-Core characters; a pick maps the card to that character.
		_set_card_character(entry.character_id, entry.name)

## Maps a chosen Save-to-Core character onto the card by its CharacterDef id, clearing any GLB scene
## override (the two are mutually exclusive, and a character wins in UnitModelFactory). An empty id
## clears the mapping back to the procedural primitive. Refreshes the 3D turntable preview.
func _set_card_character(character_id: StringName, display_name: String) -> void:
	if character_id != &"":
		_preview_definition.model_character_id = character_id
		_preview_definition.model_scene = null
		_set_save_status("Mapped character '%s' — Save to persist." % display_name, true)
	else:
		_preview_definition.model_character_id = &""
		_set_save_status("Could not map character.", false)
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
	_focus_overlay.zoom_changed.connect(func(value: float) -> void: _focus_zoom_slider.value = value)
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
	MenuStyle.apply_button_palette(_focus_apply_btn,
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

## The shared EditorNavBar, marking CARD EDITOR as the active view. Navigation to another view
## bubbles up via nav_requested; leaving is the ProfileBar's red ✕. Built here and handed to the
## controls column, one chip per line — it used to be a 60 px bottom strip.
## Skipped when embedded in the EditorTabHost — that shell owns navigation (its tab bar + Close), and
## the SHOP / DECK BUILDER views the nav bar offers aren't reachable from a layer's editor screen.
func _build_nav_bar() -> void:
	if embedded:
		return
	_nav_bar = EditorNavBar.new()
	_nav_bar.set_current_view(EditorNavBar.View.CARD_EDITOR)
	_nav_bar.nav_requested.connect(func(view: int) -> void: _confirm_editor_replace(func() -> void: nav_requested.emit(view)))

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
## lockstep. Everything else (name, identity, abilities, passive) is edited in the right "dynamic" panel.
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
		# "gear" / "special" are the same physical cell as "atk" — a GEAR/SPECIAL card's single driving
		# ability — and open the same form, which _sync_ability_form_to_class has already retitled.
		"atk", "gear", "special":
			_show_edit_mode(EditMode.ABILITY_ATK)
		"def":
			_show_edit_mode(EditMode.ABILITY_DEF)
		"passive":
			_show_edit_mode(EditMode.PASSIVE)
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
## A bound host preview IS the live edit surface (see bind_host_preview), so it wears the highlight;
## the suppressed centre preview is hidden and would only park the border out of sight.
func _apply_region_highlight() -> void:
	var target: CardDetailCreaturePanel = _host_preview if _host_preview != null else _card_preview
	if target == null:
		return
	target.set_highlighted_region(&"" if _highlight_suppress > 0 else _active_region)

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
		# A CanvasLayer is not a CanvasItem, so hiding THIS control does not hide it: a panel_only host
		# that hides the editor (the Shop leaving CARD EDITOR mode) would otherwise leave an open picker
		# or asset overlay stranded on screen over the restored page. Mirror our visibility onto it.
		if not visibility_changed.is_connected(_sync_overlay_layer_visibility):
			visibility_changed.connect(_sync_overlay_layer_visibility)
		_sync_overlay_layer_visibility()
	return _overlay_layer

## Keeps the transient-overlay layer in step with this control, and dismisses the picker outright when
## the editor is hidden — reopening should start from a closed picker, not a stale one.
func _sync_overlay_layer_visibility() -> void:
	if _overlay_layer == null or not is_instance_valid(_overlay_layer):
		return
	var shown: bool = is_visible_in_tree()
	_overlay_layer.visible = shown
	if not shown:
		_close_card_picker()
		_close_asset_fullscreen()

# ===========================================================================
# Summary panel (stat overview + card comparison)
# ===========================================================================

## Shows the summary INLINE in the dynamic settings panel (the SUMMARY edit mode) for the card being
## edited, rather than a popup overlay. Syncs the form into the preview definition first so the overview
## reflects unsaved edits, then clears the golden region highlight (the summary maps to no card region).
func _on_summary_pressed() -> void:
	_card_preview.cancel_inline_edit()
	_apply_all_fields()
	_summary_panel.show_profiles(CardSummaryProfile.from_definition(_preview_definition))
	_show_edit_mode(EditMode.SUMMARY)
	_active_region = &""
	_apply_region_highlight()

## The summary asked for a second card to compare: open the card picker in compare mode. The inline
## summary stays put in the dynamic panel behind the picker; the pick feeds back a second profile.
func _on_summary_compare_requested() -> void:
	_picker_mode = "compare"
	_show_card_picker()

# ===========================================================================
# Asset fullscreen overlay (enlarge the 2D crop editor / 3D turntable)
# ===========================================================================

## Enlarges the chosen asset box (0 = 2D crop framing, 1 = 3D object) to a near-full-screen overlay by
## reparenting the box itself, so all its wiring (crop overlay, turntable viewport) is preserved. The
## box is made the active asset mode first so its editor / turntable is live while enlarged.
func _open_asset_fullscreen(mode: int) -> void:
	if _fullscreen_overlay != null and _fullscreen_overlay.is_enlarged():
		return
	if _asset_mode != mode:
		_set_asset_mode(mode)
	var box: PanelContainer = _box_2d if mode == 0 else _box_3d
	if box == null:
		return
	_ensure_fullscreen_overlay()
	_fullscreen_overlay.enlarge(box)
	_push_highlight_suppress()

## Returns the enlarged box to its home slot and hides the overlay.
func _close_asset_fullscreen() -> void:
	if _fullscreen_overlay == null or not _fullscreen_overlay.is_enlarged():
		return
	_fullscreen_overlay.restore()
	_pop_highlight_suppress()
	# Re-assert the box chrome / interactivity now that it is home again.
	_highlight_asset_box()
	_apply_asset_box_interactivity()

## Builds the reusable fullscreen overlay once and wires its Exit button to close.
func _ensure_fullscreen_overlay() -> void:
	if _fullscreen_overlay != null and is_instance_valid(_fullscreen_overlay):
		return
	_fullscreen_overlay = FullscreenReparentOverlay.new()
	_fullscreen_overlay.close_requested.connect(_close_asset_fullscreen)
	_ensure_overlay_layer().add_child(_fullscreen_overlay)
	preload("res://shared/ui/overlay_host.gd").own(_fullscreen_overlay, true, self)

# ===========================================================================
# Preview refresh
# ===========================================================================

func _rebuild_preview_instance() -> void:
	_preview_instance = TCGCardInstance.create_from_definition(_preview_definition, true)
	# Force AWAKE state so editor previews always show a face-up, un-overlaid card:
	# a freshly created instance carries its summoning sickness (SLEEPING, or PORTAL for any
	# card class configured with 2+ turns of sickness) and would render the "can't act" overlay.
	_preview_instance.creature_state = Constants.CreatureState.AWAKE
	_preview_instance.turns_until_active = 0

func _refresh_all_previews() -> void:
	_rebuild_preview_instance()
	for data: Dictionary in [_atk_data, _def_data, _passive_data]:
		if not data.has("use_proc_standard"):
			continue
		var governed: bool = not _is_single_ability_class() and Constants.element_proc_is_standardized(data.element.get_selected_id(), _selected_ability_keyword(data))
		data.use_proc_standard.visible = governed
		data.ele_chance.editable = not (governed and data.use_proc_standard.button_pressed)
		if governed:
			var standard: int = Constants.element_proc_chance_pct(_preview_definition.card_class, _preview_definition.rarity)
			data.use_proc_standard.text = "Use class standard (%d%%)" % standard
			if data.use_proc_standard.button_pressed:
				data.ele_chance.set_value_no_signal(standard)
		data.elemental_chance_bonus_row.visible = _preview_definition.card_class in [Constants.CardClass.GEAR, Constants.CardClass.SPECIAL]

	CardDatabase.set_card_texture_override(_preview_definition.id, _selected_art_texture)

	# The big left card-detail preview.
	_update_detail_preview()

	# Keep the color-coded dropdowns (guild / rarity / element) in sync with the current values —
	# covers both live edits and programmatic loads.
	_refresh_dynamic_colors()

	# Keep the 3D preview in step whenever the ASSETS panel is showing — both the 2D and 3D boxes are
	# visible there, so the 3D box must reflect the current card too (a load, or a faction / rarity /
	# shape edit, changes the rendered model). Guarded to ASSETS so text edits in other modes stay cheap.
	if _edit_mode == EditMode.ASSETS and _turntable_viewer != null:
		_refresh_card3d_preview()

	# A host that suppressed the centre preview (panel_only) renders the card itself.
	preview_card_changed.emit(_preview_definition)

func _selected_ability_keyword(data: Dictionary) -> StringName:
	var idx: int = data.keyword.get_selected_id()
	return Constants.ALL_KEYWORDS[idx - 1] if idx > 0 else &""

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
## reference) is unchanged; only WHERE the sections live moved. STATS/IDENTITY/ATK/DEF/PASSIVE are
## vertical scrolls (their forms can be tall); ASSETS fills the bounded container so its grid / 3D
## viewport size correctly. Every section builder must run so _apply_all_fields() finds its widgets.
func _build_edit_modes() -> void:
	# STATS — the base stats (HP / DMG / SHD / SPD). Reached by clicking the card's top bar.
	var stats_form := _make_scroll_mode()
	_mode_stats = stats_form.get_parent() as ScrollContainer
	_build_stats_section(stats_form)

	# IDENTITY — card name + identity dropdowns + the derived keywords readout. Reached by clicking the
	# name row beneath the art, or the type/guild footer bar.
	var id_form := _make_scroll_mode()
	_mode_identity = id_form.get_parent() as ScrollContainer
	_build_identity_section(id_form)
	_build_keywords_display_section(id_form)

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

	# PASSIVE — the passive-ability editor + the card's flavor text. Reached by clicking the PASSIVE cell.
	var passive_form := _make_scroll_mode()
	_mode_passive = passive_form.get_parent() as ScrollContainer
	_build_passive_ability_section(passive_form)
	_build_flavor_section(passive_form)

	# ASSETS — the static 2D/3D selector (crop framing + 3D object on top, the shared asset grid below).
	_build_assets_panel(_edit_host)

	# SUMMARY — the stat overview / comparison shown INLINE (not a popup). A CardSummaryPanel in embedded
	# mode: the same charts, minus the overlay chrome (dim / centring / Close). Opened by the top-bar
	# Summary button; Compare opens the card picker in compare mode and feeds back a second profile.
	_summary_panel = CardSummaryPanel.new()
	_summary_panel.embedded = true
	_summary_panel.set_anchors_preset(Control.PRESET_FULL_RECT)
	_summary_panel.compare_requested.connect(_on_summary_compare_requested)
	_edit_host.add_child(_summary_panel)

	for panel: Control in [_mode_stats, _mode_identity, _mode_atk, _mode_def, _mode_passive, _mode_assets, _summary_panel]:
		panel.visible = false

## A live-edit mode panel: a vertical ScrollContainer (h-scroll disabled so responsive fonts shrink the
## text to width instead of overflowing) anchored full-rect in the container, holding one form VBox
## child. Returns the form VBox to fill; its parent is the ScrollContainer (the mode panel itself).
func _make_scroll_mode() -> VBoxContainer:
	var scroll := ScrollContainer.new()
	scroll.set_anchors_preset(Control.PRESET_FULL_RECT)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	_edit_host.add_child(scroll)
	var form := VBoxContainer.new()
	form.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	form.add_theme_constant_override("separation", 16)
	scroll.add_child(form)
	return form

## The card-name row for the IDENTITY panel (the name field used to live in the old top strip). Edits
## flow straight into the live preview, like every other identity field.
func _build_name_row() -> BoxContainer:
	_name_input = LineEdit.new()
	_name_input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_name_input.placeholder_text = "Card name"
	_name_input.text = "New Card"
	_name_input.select_all_on_focus = true
	_field(_name_input)
	_name_input.text_changed.connect(func(text: String) -> void:
		_preview_definition.card_name = text
		_refresh_all_previews())
	return _make_labeled_row("Name:", _name_input)

## Reveals exactly one live-edit mode panel and hides the rest. Entering ASSETS refreshes the crop
## editor and re-applies the active 2D/3D sub-mode (which drives the turntable on/off); leaving ASSETS
## parks the viewport so it stops rendering. The turntable only processes while ASSETS is showing.
func _show_edit_mode(mode: int) -> void:
	_edit_mode = mode
	if _workspace != null:
		_workspace.sections.select(mode)
		_style_category_selector()
	if _mode_stats != null:
		_mode_stats.visible = mode == EditMode.STATS
	if _mode_identity != null:
		_mode_identity.visible = mode == EditMode.IDENTITY
	if _mode_atk != null:
		_mode_atk.visible = mode == EditMode.ABILITY_ATK
	if _mode_def != null:
		_mode_def.visible = mode == EditMode.ABILITY_DEF
	if _mode_passive != null:
		_mode_passive.visible = mode == EditMode.PASSIVE
	if _mode_assets != null:
		_mode_assets.visible = mode == EditMode.ASSETS
	if _summary_panel != null:
		_summary_panel.visible = mode == EditMode.SUMMARY
	if mode == EditMode.ASSETS:
		_refresh_focus_editor()
		# Re-apply the active 2D/3D sub-mode (configures the grid + drives the turntable on/off).
		_set_asset_mode(_asset_mode)
	else:
		# Leaving the assets panel — park the turntable so it isn't rendering off-screen.
		if _turntable_viewer != null:
			_turntable_viewer.set_active(false)

# ===========================================================================
# Card3D — the 3D-object turntable (inside the ASSETS panel's 3D box)
# ===========================================================================

## Builds the turntable SubViewport that renders the card's 3D model (UnitModelFactory output — exactly
## what Empire Icon spawns) into the 3D box. The object is chosen from the shared asset grid, so there
## is no Select Object menu. Mirrors the EI Faction Editor viewer.
func _build_card3d_viewer(parent: Control) -> void:
	# ModelTurntableViewer is loaded by PATH, not named: it is a Node3D scene, and the Icons TCG
	# standalone runs on a disable_3d engine template where resolving that class at parse time takes
	# the whole Card Editor down (see BuildProfile.has_3d). Nothing is lost in that build — the
	# standalone excludes every rig and the export clears CardDefinition.model_scene outright
	# (see addons/tcg_only_strip), so the turntable would have nothing to render.
	var viewer_script: GDScript = load(TURNTABLE_VIEWER_PATH) as GDScript if BuildProfile.has_3d() else null
	if viewer_script == null:
		var unavailable := Label.new()
		unavailable.text = "3D object preview is not part of this build."
		unavailable.add_theme_color_override("font_color", UITextStandard.COLOR_MUTED)
		_reg_font(unavailable, HINT_FONT_SIZE)
		parent.add_child(unavailable)
		return

	# The live 3D preview (the object is chosen from the asset grid, so there is no Select Object menu).
	# A plain left-click on the pane selects the 3D asset box (the pane sits over the box's own catcher,
	# so the box's click-to-select never sees it — the viewer forwards the click instead).
	_turntable_viewer = viewer_script.new()
	_turntable_viewer.clicked.connect(func() -> void:
		if _asset_mode != 1:
			_set_asset_mode(1))
	parent.add_child(_turntable_viewer)

	var hint := Label.new()
	hint.text = "Drag to orbit · wheel to zoom · double-click to reset"
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.add_theme_color_override("font_color", UITextStandard.COLOR_MUTED)
	_reg_font(hint, HINT_FONT_SIZE)
	parent.add_child(hint)

## (Re)builds the previewed model from the current card definition and hands it to the turntable
## viewer, which frames the camera. Built via UnitModelFactory.build_fresh so faction / rarity / shape
## changes aren't masked by its cache.
func _refresh_card3d_preview() -> void:
	if _turntable_viewer == null:
		return
	var factory: GDScript = load(UNIT_MODEL_FACTORY_PATH) as GDScript
	if factory == null:
		return
	_turntable_viewer.set_model(factory.build_fresh(_preview_definition))

# ---------------------------------------------------------------------------
# Card Identity section
# ---------------------------------------------------------------------------

func _build_identity_section(parent: VBoxContainer) -> void:
	_add_form_group(parent, "Card identity").add_child(_build_name_row())
	var left_col := _add_form_group(parent, "Classification")
	var right_col := _add_form_group(parent, "Catalog details")

	# --- Classification ---
	# Guild — custom popup so each row's TEXT reads in that guild's primary (fill) colour (lifted for
	# legibility on the dark popup), with a matching colour swatch; the selected face is tinted to match.
	_guild_dropdown = ThemedDropdown.new()
	for guild: int in Constants.GuildFaction.values():
		_guild_dropdown.add_icon_item(
			preload("res://icons_tcg/scripts/faction_theme.gd").texture(guild),
			Constants.GUILD_DISPLAY_NAMES.get(guild, "Unknown"), guild)
	_field(_guild_dropdown)
	_guild_dropdown.use_custom_popup = true
	for i: int in range(_guild_dropdown.get_item_count()):
		_guild_dropdown.set_item_text_color(i,
			ColorUtil.readable_on_dark(Constants.GUILD_FILL_COLORS.get(_guild_dropdown.get_item_id(i), Color.GRAY)))
	_guild_dropdown.item_selected.connect(func(idx: int):
		_preview_definition.faction = _guild_dropdown.get_item_id(idx) as Constants.GuildFaction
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
	_field(_type_dropdown)
	_type_dropdown.item_selected.connect(func(idx: int):
		_preview_definition.card_class = _type_dropdown.get_item_id(idx)
		# The primary ability form now drives a different field — retitle it and reload it from the
		# slot the new class actually uses, so switching Minion → Gear shows the gear ability rather
		# than leaving the attack ability's text sitting in a form that no longer writes to it.
		_load_ability_from_resource(_preview_definition.get(_primary_ability_field()), _atk_data)
		_sync_ability_form_to_class()
		_refresh_all_previews()
	)
	left_col.add_child(_make_labeled_row("Card type:", _type_dropdown))

	# Rarity — custom popup so each row's TEXT reads in its rarity colour (lifted for legibility), with a
	# matching swatch; the selected face is tinted to match.
	_rarity_dropdown = ThemedDropdown.new()
	for rarity: int in [Constants.Rarity.COMMON, Constants.Rarity.ODD, Constants.Rarity.RARE, Constants.Rarity.EXOTIC]:
		_rarity_dropdown.add_icon_item(
			DropdownBadgeFactory.color_swatch(Constants.RARITY_COLORS.get(rarity, Color.GRAY)),
			Constants.Rarity.keys()[rarity].capitalize(), rarity)
	_field(_rarity_dropdown)
	_rarity_dropdown.use_custom_popup = true
	for i: int in range(_rarity_dropdown.get_item_count()):
		_rarity_dropdown.set_item_text_color(i,
			ColorUtil.readable_on_dark(Constants.RARITY_COLORS.get(_rarity_dropdown.get_item_id(i), Color.GRAY)))
	_rarity_dropdown.item_selected.connect(func(idx: int):
		_preview_definition.rarity = _rarity_dropdown.get_item_id(idx)
		_refresh_all_previews()
	)
	left_col.add_child(_make_labeled_row("Rarity:", _rarity_dropdown))

	# Living type — each item carries the same name-line badge the card detail view shows (heart = Living,
	# skull = Undead, cog = Mech), composited onto its light-grey backing so it reads as a thumbnail.
	_living_dropdown = ThemedDropdown.new()
	_living_dropdown.add_icon_item(DropdownBadgeFactory.badge_thumbnail(Constants.get_living_type_icon(Constants.LivingType.LIVING)), "Living", Constants.LivingType.LIVING)
	_living_dropdown.add_icon_item(DropdownBadgeFactory.badge_thumbnail(Constants.get_living_type_icon(Constants.LivingType.UNDEAD)), "Undead", Constants.LivingType.UNDEAD)
	# Mech is S27-exclusive but core S27 cards use it, so the editor must be able to represent it.
	_living_dropdown.add_icon_item(DropdownBadgeFactory.badge_thumbnail(Constants.get_living_type_icon(Constants.LivingType.MECH)), "Mech", Constants.LivingType.MECH)
	_field(_living_dropdown)
	_living_dropdown.item_selected.connect(func(idx: int):
		_preview_definition.living_type = _living_dropdown.get_item_id(idx)
		_refresh_all_previews()
	)
	left_col.add_child(_make_labeled_row("Life type:", _living_dropdown))

	# --- Catalog details ---
	# Season — custom cards are MOD; other values usable for specialized mods
	_season_dropdown = ThemedDropdown.new()
	for s: int in Constants.Season.values():
		_season_dropdown.add_item(Constants.Season.keys()[s], s)
	_field(_season_dropdown)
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

	# Subclass — display label tied to passive ability (e.g. "Mage", "Pit Fighter")
	_subclass_input = LineEdit.new()
	_subclass_input.placeholder_text = "e.g. Mage"
	_field(_subclass_input)
	_subclass_input.text_changed.connect(func(t: String):
		_preview_definition.subclass = t
		_refresh_all_previews()
	)
	right_col.add_child(_make_labeled_row("Subclass:", _subclass_input))

	# Creature tag — StringName used for loot table matching
	_creature_tag_input = LineEdit.new()
	_creature_tag_input.placeholder_text = "e.g. scraphopper"
	_field(_creature_tag_input)
	_creature_tag_input.text_changed.connect(func(t: String):
		_preview_definition.creature_tag = StringName(t)
		_refresh_all_previews()
	)
	right_col.add_child(_make_labeled_row("Tag:", _creature_tag_input))

# ---------------------------------------------------------------------------
# Base Stats section
# ---------------------------------------------------------------------------

func _build_stats_section(parent: VBoxContainer) -> void:
	var section := _add_form_group(parent, "Base stats")

	# A FlowContainer (not an HBox) so the four stat spinners wrap onto a second line when the form
	# column is too narrow to hold them all, rather than overflowing and clipping off the right edge.
	var stats_row := preload("res://shared/ui/editor_stat.gd").grid()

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

func _make_stat_spin(label_text: String, color: Color, min_val: int, max_val: int, default_val: int) -> Dictionary:
	var data := preload("res://shared/ui/editor_stat.gd").create(label_text,color,min_val,max_val,default_val)
	data.spin.value_changed.connect(func(_v):_apply_stats();_refresh_all_previews())
	return data

func _apply_stats() -> void:
	_preview_definition.hp = int(_hp_spin.spin.value)
	_preview_definition.attack = int(_dmg_spin.spin.value)
	_preview_definition.defense = int(_shd_spin.spin.value)
	_preview_definition.speed = int(_spd_spin.spin.value)

# ---------------------------------------------------------------------------
# Keywords read-only display
# ---------------------------------------------------------------------------

func _build_keywords_display_section(parent: VBoxContainer) -> void:
	var section := _add_form_group(parent, "Keywords")
	_keywords_display = Label.new()
	_keywords_display.text = "No keywords"
	_keywords_display.add_theme_color_override("font_color", EditorHierarchy.VALUE)
	_keywords_display.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_reg_font(_keywords_display, FIELD_FONT_SIZE)
	section.add_child(_keywords_display)

# ---------------------------------------------------------------------------
# Stance Ability sections
# (ATK and DEF each live in their own dynamic-panel mode — see _build_edit_modes)
# ---------------------------------------------------------------------------

func _build_ability_section(is_attack: bool) -> Control:
	var accent := ATTACK_ACCENT if is_attack else DEFENSE_ACCENT
	var outer := VBoxContainer.new()
	outer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	outer.add_theme_constant_override("separation", 12)
	var section := _add_form_group(outer, "Attack ability" if is_attack else "Defense ability", accent)
	var data := {}
	if is_attack:
		_atk_header = section.get_node("GroupHeading") as Label
		_atk_panel_style = (section.get_parent() as PanelContainer).get_theme_stylebox("panel") as StyleBoxFlat

	# Ability name
	data.ability_name_input = LineEdit.new()
	data.ability_name_input.placeholder_text = "Basic Attack" if is_attack else "Basic Defense"
	data.ability_name_input.text = "Basic Attack" if is_attack else "Basic Defense"
	_field(data.ability_name_input)
	data.ability_name_input.text_changed.connect(func(_t: String): _apply_ability(is_attack, data); _refresh_all_previews())
	section.add_child(_make_labeled_row("Name:", data.ability_name_input))

	# Description
	data.description_input = TextEdit.new()
	data.description_input.placeholder_text = "Ability description..."
	data.description_input.text = "A standard attack." if is_attack else "A standard defense."
	_multiline_field(data.description_input)
	data.description_input.text_changed.connect(func(): _apply_ability(is_attack, data); _refresh_all_previews())
	section.add_child(data.description_input)

	# Element — value text reads in the element's color (see _refresh_dynamic_colors).
	section = _add_form_group(outer, "Element & type", accent)
	data.element = ThemedDropdown.new()
	for element: int in Constants.ElementType.values():
		data.element.add_item(Constants.ElementType.keys()[element], element)
		data.element.set_item_text_color(data.element.item_count - 1,
			ColorUtil.readable_on_dark(Constants.ELEMENT_COLORS.get(element, Color.WHITE)))
	_field(data.element)
	data.element.item_selected.connect(func(_idx: int): _apply_ability(is_attack, data); _refresh_all_previews())
	data.element_row = _make_labeled_row("Element:", data.element)
	data.element_label = data.element_row.get_child(0) as Label
	section.add_child(data.element_row)

	# Elemental chance — sits directly below the element line.
	data.ele_chance = SpinBox.new()
	data.ele_chance.min_value = 0
	data.ele_chance.max_value = 1000
	data.ele_chance.suffix = "%"
	data.ele_chance.custom_minimum_size.x = 78
	_field(data.ele_chance)
	data.ele_chance.value_changed.connect(func(_val: float): _apply_ability(is_attack, data); _refresh_all_previews())
	section.add_child(_make_labeled_row("Element chance:", data.ele_chance))

	# Attack type — each item carries the same badge the ability cell shows (sword / bow / pentagram),
	# composited onto its light-grey backing so it reads as a thumbnail on the dark dropdown.
	data.atk_type = ThemedDropdown.new()
	data.atk_type.add_icon_item(DropdownBadgeFactory.badge_thumbnail(Constants.get_attack_type_icon(Constants.AttackType.MELEE)), "Melee", Constants.AttackType.MELEE)
	data.atk_type.add_icon_item(DropdownBadgeFactory.badge_thumbnail(Constants.get_attack_type_icon(Constants.AttackType.RANGED)), "Ranged", Constants.AttackType.RANGED)
	data.atk_type.add_icon_item(DropdownBadgeFactory.badge_thumbnail(Constants.get_attack_type_icon(Constants.AttackType.SPELL)), "Spell", Constants.AttackType.SPELL)
	_field(data.atk_type)
	data.atk_type.item_selected.connect(func(_idx: int): _apply_ability(is_attack, data); _refresh_all_previews())
	section.add_child(_make_labeled_row("Attack type:", data.atk_type))

	# Projectile VFX — the unified (element palette × shape) look this stance fires. The element above
	# supplies the colour/particles; this authors the silhouette + size. Cosmetic only.

	# Modifier row — a FlowContainer so the DMG / SHD / SPD spinners wrap instead of overflowing the
	# narrow half-width stance panel and clipping off its right edge.
	section = _add_form_group(outer, "Stat modifiers", accent)
	var mod_row := preload("res://shared/ui/editor_stat.gd").grid()
	mod_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mod_row.add_theme_constant_override("h_separation", 12)
	mod_row.add_theme_constant_override("v_separation", 6)

	data.dmg_mod = _make_small_spin("DMG", Constants.STAT_COLORS.dmg, -5, 10, 2 if is_attack else 0)
	data.shd_mod = _make_small_spin("SHD", Constants.STAT_COLORS.shd, -5, 10, 0 if is_attack else 1)
	data.spd_mod = _make_small_spin("SPD", Constants.STAT_COLORS.spd, -3, 3, 0)
	data.hp_mod = _make_small_spin("HP", Constants.STAT_COLORS.hp, -20, 20, 0)

	mod_row.add_child(data.dmg_mod.container)
	mod_row.add_child(data.shd_mod.container)
	mod_row.add_child(data.spd_mod.container)
	mod_row.add_child(data.hp_mod.container)
	section.add_child(mod_row)

	for spin_data: Dictionary in [data.dmg_mod, data.shd_mod, data.spd_mod, data.hp_mod]:
		spin_data.spin.value_changed.connect(func(_val: float): _apply_ability(is_attack, data); _refresh_all_previews())

	# Keyword
	section = _add_form_group(outer, "Keyword & application", accent)
	data.keyword = ThemedDropdown.new()
	_populate_keyword_dropdown(data.keyword)
	_field(data.keyword)
	data.keyword.item_selected.connect(func(_idx: int): _reset_keyword_param_to_default(data); _update_keyword_param_row(data); _apply_ability(is_attack, data); _refresh_all_previews())
	section.add_child(_make_labeled_row("Keyword:", data.keyword))

	# Keyword parameter — a percentage or count, as declared by the keyword registry. Hidden
	# until such a keyword is selected (see _update_keyword_param_row); written to ability.keyword_value.
	data.kw_value = SpinBox.new()
	data.kw_value.min_value = 0
	data.kw_value.max_value = 100
	data.kw_value.suffix = "%"
	data.kw_value.custom_minimum_size.x = 78
	_field(data.kw_value)
	data.kw_value.value_changed.connect(func(_v: float): _apply_ability(is_attack, data); _refresh_all_previews())
	data.kw_value_row = _make_labeled_row("Dodge %:", data.kw_value)
	data.kw_value_label = data.kw_value_row.get_child(0) as Label
	data.kw_value_row.visible = false
	section.add_child(data.kw_value_row)
	_add_element_proc_controls(section, data, func(): _apply_ability(is_attack, data); _refresh_all_previews())

	# Elemental resistances — one CheckBox per ElementType, each labelled in its element's color.
	# A field name like any other, so it matches the labelled rows above it. Full width rather than the
	# name column, because the checkboxes it labels wrap on the line beneath instead of beside it.
	section = _add_form_group(outer, "Resistances", accent)

	var resist_flow := preload("res://shared/ui/editor_stat.gd").grid(220)
	resist_flow.add_theme_constant_override("h_separation", 4)
	resist_flow.add_theme_constant_override("v_separation", 2)
	data.resist_checks = []
	for elem: int in Constants.ElementType.values():
		if elem == Constants.ElementType.NONE:
			continue
		var cb := CheckBox.new()
		cb.text = Constants.ElementType.keys()[elem].capitalize()
		# Element-coloured label with a white outline so dark element colours (POISON = black, …) read.
		_apply_element_text_style(cb, elem)
		_field(cb, false)
		preload("res://shared/ui/editor_field_row.gd").style_checkbox(cb,Constants.ELEMENT_COLORS.get(elem,Color.GRAY))
		cb.toggled.connect(func(_on: bool): _apply_ability(is_attack, data); _refresh_all_previews())
		resist_flow.add_child(cb)
		data.resist_checks.append(cb)
	section.add_child(resist_flow)

	_add_projectile_controls(outer, data, func(): _apply_ability(is_attack, data); _refresh_all_previews(), accent)
	if is_attack:
		_atk_data = data
	else:
		_def_data = data

	return outer

## Adds the unified-projectile VFX/audio controls to an ability form block, registering them in
## `data`. Shape ids match ProjectileShape.Kind, so
## the dropdown selection maps straight onto CardAbility.projectile_shape. `on_change` is the block's
## apply+refresh closure (differs for ATK/DEF vs PASSIVE). The chosen element supplies the palette, so
## only the silhouette + size are authored here — cosmetic, never affecting damage or economy.
func _add_projectile_controls(outer: VBoxContainer, data: Dictionary, on_change: Callable, accent: Color) -> void:
	var section := _add_foldout_group(outer, "Beam parameters", accent)
	data.beam_controls=preload("res://shared/ui/beam_parameter_editor.gd").new()
	section.add_child(data.beam_controls)
	data.beam_controls.parameters_changed.connect(func(_values):on_change.call())
	section = _add_foldout_group(outer, "Damage geometry", accent)
	data.overheals = CheckBox.new(); data.overheals.text = "Allow overhealing"; _field(data.overheals)
	data.overheals.toggled.connect(func(_on: bool) -> void: on_change.call()); section.add_child(data.overheals)
	data.footprint_rows = {}
	data.damage_pattern = ThemedDropdown.new()
	for label in ["Auto", "Splash", "Sweep", "Fan"]: data.damage_pattern.add_item(label)
	data.damage_pattern.item_selected.connect(func(_i: int) -> void: _refresh_footprint(data); on_change.call())
	section.add_child(_make_labeled_row("Damage footprint:", data.damage_pattern))
	for spec in [["area_radius", "Splash radius:", 1, 8], ["sweep_distance", "Sweep hops:", 0, 8], ["sweep_decay", "Damage lost / hop:", 0, 99], ["fan_width", "Fan total width (odd):", 1, 9]]:
		var value := SpinBox.new(); value.min_value = spec[2]; value.max_value = spec[3]
		value.step = 2 if spec[0] == "fan_width" else 1
		value.value_changed.connect(func(_v: float) -> void: on_change.call())
		data[spec[0]] = value
		var row := _make_labeled_row(spec[1], value); data.footprint_rows[spec[0]] = row; section.add_child(row)

	var help := Label.new(); help.text = "Sweep starts at the target and uses additional cells; direction is chosen at runtime. Momentum carries lethal remainder behind the target."
	help.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	help.add_theme_color_override("font_color", EditorHierarchy.HELP)
	_reg_font(help, HINT_FONT_SIZE)
	section.add_child(help)
	_refresh_footprint(data)
	section = _add_foldout_group(outer, "Projectiles, particles & audio", accent)
	data.projectile = preload("res://shared/ui/editor_asset_choice.gd").new()
	data.projectile.add_item("Auto", ProjectileShape.Kind.AUTO)
	data.projectile.add_item("Ball", ProjectileShape.Kind.BALL)
	data.projectile.add_item("Bolt", ProjectileShape.Kind.BOLT)
	data.projectile.add_item("Cone", ProjectileShape.Kind.CONE)
	data.projectile.add_item("Beam", ProjectileShape.Kind.BEAM)
	data.projectile.add_item("Burst", ProjectileShape.Kind.BURST)
	data.projectile.add_item("None", ProjectileShape.Kind.NONE)
	_field(data.projectile)
	data.projectile.item_selected.connect(func(_idx: int): on_change.call())
	section.add_child(_make_labeled_row("Projectile:", data.projectile))

	data.tracer_particle = preload("res://shared/ui/editor_asset_choice.gd").new()
	_add_named_choice(data.tracer_particle, "Classic tracer (default)", "")
	_add_named_choice(data.tracer_particle, "None", "__none__")
	_populate_particle_choices(data.tracer_particle)
	_field(data.tracer_particle)
	data.tracer_particle.item_selected.connect(func(_idx: int): on_change.call())
	section.add_child(_make_labeled_row("Tracer particles:", _particle_preview_choice(data.tracer_particle,data,false)))

	data.impact_particle = preload("res://shared/ui/editor_asset_choice.gd").new()
	_add_named_choice(data.impact_particle, "Automatic element impact", "")
	_add_named_choice(data.impact_particle, "None", "__none__")
	_populate_particle_choices(data.impact_particle)
	_field(data.impact_particle)
	data.impact_particle.item_selected.connect(func(_idx: int): on_change.call())
	section.add_child(_make_labeled_row("Impact particles:", _particle_preview_choice(data.impact_particle,data,true)))

	data.sound_effect = preload("res://shared/ui/editor_asset_choice.gd").new()
	_add_named_choice(data.sound_effect, "Automatic element sound", "")
	_add_named_choice(data.sound_effect, "None", "__none__")
	for sound_id: StringName in AudioMgr.sound_ids():
		_add_named_choice(data.sound_effect, String(sound_id).capitalize(), String(sound_id))
	_field(data.sound_effect)
	data.sound_effect.item_selected.connect(func(_index: int): on_change.call())
	section.add_child(_make_labeled_row("Impact sound:", preload("res://shared/ui/audio_clip_preview.gd").wrap(data.sound_effect)))
	for spec in [["cast_sound_id", "Cast / ability launch sound:"], ["spawn_sound_id", "Creature spawn sound:"]]:
		var choice := preload("res://shared/ui/editor_asset_choice.gd").new()
		_add_named_choice(choice, "No additional cue", "")
		for id: StringName in AudioMgr.sound_ids(): _add_named_choice(choice, String(id).capitalize(), str(id))
		data[spec[0]] = choice
		choice.item_selected.connect(func(_index: int):
			on_change.call())
		section.add_child(_make_labeled_row(spec[1], preload("res://shared/ui/audio_clip_preview.gd").wrap(choice)))


	data.vfx_scale = SpinBox.new()
	data.vfx_scale.min_value = 0.25
	data.vfx_scale.max_value = 4.0
	data.vfx_scale.step = 0.25
	data.vfx_scale.value = 1.0
	data.vfx_scale.custom_minimum_size.x = 78
	_field(data.vfx_scale)
	data.vfx_scale.value_changed.connect(func(_v: float): on_change.call())
	section.add_child(_make_labeled_row("VFX Size:", preload("res://shared/ui/editor_range.gd").wrap(data.vfx_scale)))

func _add_named_choice(dropdown: OptionButton, label: String, value: String) -> void:
	dropdown.add_item(label)
	dropdown.set_item_metadata(dropdown.item_count - 1, value)

func _populate_particle_choices(dropdown: OptionButton) -> void:
	var seen: Dictionary = {}
	for entry: Dictionary in ParticlePresetLibrary.entries(&"core"):
		var preset: Resource = entry.preset
		var id: String = str(preset.preset_id)
		if id.is_empty() or seen.has(id):
			continue
		seen[id] = true
		_add_named_choice(dropdown, str(preset.display_name), id)

func _selected_named_choice(dropdown: OptionButton) -> StringName:
	if dropdown == null or dropdown.selected < 0:
		return &""
	return StringName(str(dropdown.get_item_metadata(dropdown.selected)))

func _select_named_choice(dropdown: OptionButton, value: StringName) -> void:
	for index: int in range(dropdown.item_count):
		if StringName(str(dropdown.get_item_metadata(index))) == value:
			dropdown.select(index)
			return
	if value != &"":
		_add_named_choice(dropdown, "Missing · " + str(value), str(value))
		dropdown.select(dropdown.item_count - 1)
	else:
		dropdown.select(0)

## Reads the projectile controls from a form block into an ability (no-op when the block predates the
## controls). Kept beside the builder so the widget keys live in one place.
func _apply_projectile_controls(ability: CardAbility, data: Dictionary) -> void:
	for key in ["cast_sound_id", "spawn_sound_id"]:
		if data.has(key): ability.set(key, _selected_named_choice(data[key]))
	if data.has("beam_controls"):preload("res://shared/vfx/beam_parameters.gd").apply(ability,data.beam_controls.values())
	_refresh_footprint(data)
	if data.has("overheals"): ability.overheals = data.overheals.button_pressed
	if data.has("damage_pattern"):
		ability.damage_pattern = data.damage_pattern.selected
		for key in ["area_radius", "sweep_distance", "sweep_decay", "fan_width"]: ability.set(key, int(data[key].value))
	if data.has("projectile"):
		ability.projectile_shape = data.projectile.get_selected_id()
	if data.has("vfx_scale"):
		ability.vfx_scale = float(data.vfx_scale.value)
	if data.has("tracer_particle"):
		ability.tracer_particle_id = _selected_named_choice(data.tracer_particle)
	if data.has("impact_particle"):
		ability.impact_particle_id = _selected_named_choice(data.impact_particle)
	if data.has("sound_effect"):
		ability.sound_effect_id = _selected_named_choice(data.sound_effect)

## Loads an ability's projectile shape + vfx scale back into a form block (defaults to Auto / 1.0).
func _load_projectile_controls(ability: CardAbility, data: Dictionary) -> void:
	for key in ["cast_sound_id", "spawn_sound_id"]:
		if data.has(key): _select_named_choice(data[key], ability.get(key) if ability != null else &"")
	if data.has("beam_controls"):data.beam_controls.load_values(ability)
	if data.has("overheals"): data.overheals.set_pressed_no_signal(ability.overheals if ability != null else false)
	_refresh_footprint.call_deferred(data)
	if data.has("damage_pattern"):
		data.damage_pattern.select(ability.damage_pattern if ability != null else 0)
		data.area_radius.value = ability.area_radius if ability != null else 1
		data.sweep_distance.value = ability.sweep_distance if ability != null else 2
		data.sweep_decay.value = ability.sweep_decay if ability != null else 0
		data.fan_width.value = ability.fan_width if ability != null else 3

	if data.has("projectile"):
		_select_dropdown_by_id(data.projectile, ability.projectile_shape if ability != null else ProjectileShape.Kind.AUTO)
	if data.has("vfx_scale"):
		data.vfx_scale.value = ability.vfx_scale if ability != null else 1.0
	if data.has("tracer_particle"):
		_select_named_choice(data.tracer_particle, ability.tracer_particle_id if ability != null else &"")
	if data.has("impact_particle"):
		_select_named_choice(data.impact_particle, ability.impact_particle_id if ability != null else &"")
	if data.has("sound_effect"):
		_select_named_choice(data.sound_effect, ability.sound_effect_id if ability != null else &"")

## Which CardAbility field the PRIMARY (ATK) ability form drives, for the class currently selected in
## the Type dropdown. A GEAR or SPECIAL card has no attack ability — it carries one driving ability in
## its own field — and the card face renders that ability into the very same cell the ATK form backs
## (see CardDetailCreaturePanel's card_class match). So the one form serves all three, and this is the
## single place that decides which field it reads and writes.
func _primary_ability_field() -> StringName:
	match _preview_definition.card_class:
		Constants.CardClass.GEAR:
			return &"gear_ability"
		Constants.CardClass.SPECIAL:
			return &"special_ability"
	return &"attack_ability"

## True when the card being authored carries a single driving ability instead of the creature
## ATK/DEF/PASSIVE triplet — the DEF and PASSIVE forms are meaningless for it and are not applied.
func _is_single_ability_class() -> bool:
	return _preview_definition.card_class in [Constants.CardClass.GEAR, Constants.CardClass.SPECIAL]

func _apply_ability(is_attack: bool, data: Dictionary) -> void:
	if _populating_form:
		return
	# The DEF form never writes to a GEAR / SPECIAL card: it would stamp a junk defense ability onto a
	# card class that has no defense stance, and _rebuild_keywords_from_abilities would then publish
	# that ability's keyword on the card.
	if not is_attack and _is_single_ability_class():
		return
	var field: StringName = _primary_ability_field() if is_attack else &"defense_ability"
	var existing: CardAbility = _preview_definition.get(field)
	var ability: CardAbility = existing if existing != null else CardAbility.new()
	ability.ability_name = data.ability_name_input.text.strip_edges()
	ability.description = data.description_input.text.strip_edges()
	ability.element = data.element.get_selected_id()
	ability.attack_type = data.atk_type.get_selected_id()
	ability.damage_modifier = int(data.dmg_mod.spin.value)
	ability.shield_modifier = int(data.shd_mod.spin.value)
	ability.speed_modifier = int(data.spd_mod.spin.value)
	ability.health_modifier = int(data.hp_mod.spin.value)
	ability.elemental_chance = int(data.ele_chance.value)
	ability.use_proc_standard = data.use_proc_standard.button_pressed
	ability.elemental_chance_bonus = int(data.elemental_chance_bonus.value)
	ability.elemental_stack_immunity = data.elemental_stack_immunity.button_pressed
	ability.stack_count = maxi(1, int(data.stack_count.value)) if data.has("stack_count") else 1
	var kw_idx: int = data.keyword.get_selected_id()
	ability.keyword = Constants.ALL_KEYWORDS[kw_idx - 1] if kw_idx > 0 else &""
	# Standardized keyword parameter (0-100), only for parametric keywords; -1 (unset) otherwise so a
	# non-parametric keyword never carries a stray value.
	ability.keyword_value = int(data.kw_value.value) if (_keyword_is_parametric(ability.keyword) and data.has("kw_value")) else -1
	ability.elemental_resistances.clear()
	for i: int in range(data.resist_checks.size()):
		if data.resist_checks[i].button_pressed:
			ability.elemental_resistances.append(Constants.ElementType.values()[i])
	_apply_projectile_controls(ability, data)
	_preview_definition.set(field, ability)
	_rebuild_keywords_from_abilities()

# ---------------------------------------------------------------------------
# Passive Ability section
# ---------------------------------------------------------------------------

func _build_passive_ability_section(parent: VBoxContainer) -> void:
	var section := _add_form_group(parent, "Passive ability", PASSIVE_ACCENT)

	# All same fields as attack/defense, stored in _passive_data
	_passive_data = {}

	# Ability name
	_passive_data.ability_name_input = LineEdit.new()
	_passive_data.ability_name_input.placeholder_text = "Passive Ability"
	_passive_data.ability_name_input.text = "Passive Ability"
	_field(_passive_data.ability_name_input)
	_passive_data.ability_name_input.text_changed.connect(func(_t: String): _apply_passive_ability(); _refresh_all_previews())
	section.add_child(_make_labeled_row("Name:", _passive_data.ability_name_input))

	# Description
	_passive_data.description_input = TextEdit.new()
	_passive_data.description_input.placeholder_text = "Ability description..."
	_passive_data.description_input.text = "A passive ability unique to this creature."
	_multiline_field(_passive_data.description_input)
	_passive_data.description_input.text_changed.connect(func(): _apply_passive_ability(); _refresh_all_previews())
	section.add_child(_passive_data.description_input)

	# Element — value text reads in the element's color (see _refresh_dynamic_colors).
	section = _add_form_group(parent, "Element & type", PASSIVE_ACCENT)
	_passive_data.element = ThemedDropdown.new()
	for element: int in Constants.ElementType.values():
		_passive_data.element.add_item(Constants.ElementType.keys()[element], element)
		_passive_data.element.set_item_text_color(_passive_data.element.item_count - 1,
			ColorUtil.readable_on_dark(Constants.ELEMENT_COLORS.get(element, Color.WHITE)))
	_field(_passive_data.element)
	_passive_data.element.item_selected.connect(func(_idx: int): _apply_passive_ability(); _refresh_all_previews())
	_passive_data.element_row = _make_labeled_row("Element:", _passive_data.element)
	_passive_data.element_label = _passive_data.element_row.get_child(0) as Label
	section.add_child(_passive_data.element_row)

	# Elemental chance — sits directly below the element line.
	_passive_data.ele_chance = SpinBox.new()
	_passive_data.ele_chance.min_value = 0
	_passive_data.ele_chance.max_value = 1000
	_passive_data.ele_chance.suffix = "%"
	_passive_data.ele_chance.custom_minimum_size.x = 78
	_field(_passive_data.ele_chance)
	_passive_data.ele_chance.value_changed.connect(func(_v: float): _apply_passive_ability(); _refresh_all_previews())
	section.add_child(_make_labeled_row("Element chance:", _passive_data.ele_chance))

	# Attack type — each item carries the same badge the ability cell shows (sword / bow / pentagram),
	# composited onto its light-grey backing so it reads as a thumbnail on the dark dropdown.
	_passive_data.atk_type = ThemedDropdown.new()
	_passive_data.atk_type.add_icon_item(DropdownBadgeFactory.badge_thumbnail(Constants.get_attack_type_icon(Constants.AttackType.MELEE)), "Melee", Constants.AttackType.MELEE)
	_passive_data.atk_type.add_icon_item(DropdownBadgeFactory.badge_thumbnail(Constants.get_attack_type_icon(Constants.AttackType.RANGED)), "Ranged", Constants.AttackType.RANGED)
	_passive_data.atk_type.add_icon_item(DropdownBadgeFactory.badge_thumbnail(Constants.get_attack_type_icon(Constants.AttackType.SPELL)), "Spell", Constants.AttackType.SPELL)
	_field(_passive_data.atk_type)
	_passive_data.atk_type.item_selected.connect(func(_idx: int): _apply_passive_ability(); _refresh_all_previews())
	section.add_child(_make_labeled_row("Attack type:", _passive_data.atk_type))

	# Projectile VFX — same unified (palette × shape) controls as the ATK/DEF stances.

	# Modifier row — a FlowContainer so the DMG / SHD / SPD spinners wrap instead of overflowing the
	# narrow half-width stance panel and clipping off its right edge.
	section = _add_form_group(parent, "Stat modifiers", PASSIVE_ACCENT)
	var mod_row := preload("res://shared/ui/editor_stat.gd").grid()
	mod_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	mod_row.add_theme_constant_override("h_separation", 12)
	mod_row.add_theme_constant_override("v_separation", 6)
	_passive_data.dmg_mod = _make_small_spin("DMG", Constants.STAT_COLORS.dmg, -5, 10, 0)
	_passive_data.shd_mod = _make_small_spin("SHD", Constants.STAT_COLORS.shd, -5, 10, 0)
	_passive_data.spd_mod = _make_small_spin("SPD", Constants.STAT_COLORS.spd, -3, 3, 0)
	_passive_data.hp_mod = _make_small_spin("HP", Constants.STAT_COLORS.hp, -20, 20, 0)
	mod_row.add_child(_passive_data.dmg_mod.container)
	mod_row.add_child(_passive_data.shd_mod.container)
	mod_row.add_child(_passive_data.spd_mod.container)
	mod_row.add_child(_passive_data.hp_mod.container)
	section.add_child(mod_row)
	for spin_data: Dictionary in [_passive_data.dmg_mod, _passive_data.shd_mod, _passive_data.spd_mod, _passive_data.hp_mod]:
		spin_data.spin.value_changed.connect(func(_v: float): _apply_passive_ability(); _refresh_all_previews())

	# Keyword
	section = _add_form_group(parent, "Keyword & application", PASSIVE_ACCENT)
	_passive_data.keyword = ThemedDropdown.new()
	_populate_keyword_dropdown(_passive_data.keyword)
	_field(_passive_data.keyword)
	_passive_data.keyword.item_selected.connect(func(_idx: int): _reset_keyword_param_to_default(_passive_data); _update_keyword_param_row(_passive_data); _apply_passive_ability(); _refresh_all_previews())
	section.add_child(_make_labeled_row("Keyword:", _passive_data.keyword))

	# Keyword parameter — a percentage or count, as declared by the keyword registry. Hidden
	# until such a keyword is selected (see _update_keyword_param_row); written to ability.keyword_value.
	_passive_data.kw_value = SpinBox.new()
	_passive_data.kw_value.min_value = 0
	_passive_data.kw_value.max_value = 100
	_passive_data.kw_value.suffix = "%"
	_passive_data.kw_value.custom_minimum_size.x = 78
	_field(_passive_data.kw_value)
	_passive_data.kw_value.value_changed.connect(func(_v: float): _apply_passive_ability(); _refresh_all_previews())
	_passive_data.kw_value_row = _make_labeled_row("Dodge %:", _passive_data.kw_value)
	_passive_data.kw_value_label = _passive_data.kw_value_row.get_child(0) as Label
	_passive_data.kw_value_row.visible = false
	section.add_child(_passive_data.kw_value_row)
	_add_element_proc_controls(section, _passive_data, func(): _apply_passive_ability(); _refresh_all_previews())

	# Elemental resistances — each CheckBox labelled in its element's color.
	# A field name like any other, so it matches the labelled rows above it. Full width rather than the
	# name column, because the checkboxes it labels wrap on the line beneath instead of beside it.
	section = _add_form_group(parent, "Resistances", PASSIVE_ACCENT)

	var resist_flow := preload("res://shared/ui/editor_stat.gd").grid(220)
	resist_flow.add_theme_constant_override("h_separation", 4)
	resist_flow.add_theme_constant_override("v_separation", 2)
	_passive_data.resist_checks = []
	for elem: int in Constants.ElementType.values():
		if elem == Constants.ElementType.NONE:
			continue
		var cb := CheckBox.new()
		cb.text = Constants.ElementType.keys()[elem].capitalize()
		# Element-coloured label with a white outline so dark element colours (POISON = black, …) read.
		_apply_element_text_style(cb, elem)
		_field(cb, false)
		preload("res://shared/ui/editor_field_row.gd").style_checkbox(cb,Constants.ELEMENT_COLORS.get(elem,Color.GRAY))
		cb.toggled.connect(func(_on: bool): _apply_passive_ability(); _refresh_all_previews())
		resist_flow.add_child(cb)
		_passive_data.resist_checks.append(cb)
	section.add_child(resist_flow)

	_add_projectile_controls(parent, _passive_data, func(): _apply_passive_ability(); _refresh_all_previews(), PASSIVE_ACCENT)

func _apply_passive_ability() -> void:
	if _populating_form:
		return
	# Same rule as the DEF form — a GEAR / SPECIAL card has no passive slot to write into.
	if _is_single_ability_class():
		return
	var ability: CardAbility = _preview_definition.passive_ability
	if ability == null:
		ability = CardAbility.new()
		_preview_definition.passive_ability = ability
	ability.ability_name = _passive_data.ability_name_input.text.strip_edges()
	ability.description = _passive_data.description_input.text.strip_edges()
	ability.element = _passive_data.element.get_selected_id()
	ability.attack_type = _passive_data.atk_type.get_selected_id()
	ability.damage_modifier = int(_passive_data.dmg_mod.spin.value)
	ability.shield_modifier = int(_passive_data.shd_mod.spin.value)
	ability.speed_modifier = int(_passive_data.spd_mod.spin.value)
	ability.health_modifier = int(_passive_data.hp_mod.spin.value)
	ability.elemental_chance = int(_passive_data.ele_chance.value)
	ability.use_proc_standard = _passive_data.use_proc_standard.button_pressed
	ability.elemental_chance_bonus = int(_passive_data.elemental_chance_bonus.value)
	ability.elemental_stack_immunity = _passive_data.elemental_stack_immunity.button_pressed
	ability.stack_count = maxi(1, int(_passive_data.stack_count.value)) if _passive_data.has("stack_count") else 1
	var kw_idx: int = _passive_data.keyword.get_selected_id()
	ability.keyword = Constants.ALL_KEYWORDS[kw_idx - 1] if kw_idx > 0 else &""
	ability.keyword_value = int(_passive_data.kw_value.value) if (_keyword_is_parametric(ability.keyword) and _passive_data.has("kw_value")) else -1
	ability.elemental_resistances.clear()
	for i: int in range(_passive_data.resist_checks.size()):
		if _passive_data.resist_checks[i].button_pressed:
			ability.elemental_resistances.append(Constants.ElementType.values()[i])
	_apply_projectile_controls(ability, _passive_data)
	_rebuild_keywords_from_abilities()

# ---------------------------------------------------------------------------
# Flavor Text section
# ---------------------------------------------------------------------------

func _build_flavor_section(parent: VBoxContainer) -> void:
	var section := _add_form_group(parent, "Flavor text", PASSIVE_ACCENT)

	_flavor_input = TextEdit.new()
	_flavor_input.placeholder_text = "Enter flavor text..."
	_multiline_field(_flavor_input)
	_flavor_input.text_changed.connect(func():
		_preview_definition.flavor_text = _flavor_input.text
		_refresh_all_previews()
	)
	section.add_child(_flavor_input)

# ---------------------------------------------------------------------------
# Keywords helper
# ---------------------------------------------------------------------------

func _rebuild_keywords_from_abilities() -> void:
	_preview_definition.keywords.assign(_preview_definition.get_meta("editor_innate_keywords", []))
	for ability: CardAbility in [_preview_definition.attack_ability, _preview_definition.defense_ability, _preview_definition.passive_ability]:
		if ability and ability.keyword != &"":
			if ability.keyword not in _preview_definition.keywords:
				_preview_definition.keywords.append(ability.keyword)
	_update_keywords_display()

func _update_keywords_display() -> void:
	if _keywords_display == null:
		return
	var kws: Array = _preview_definition.keywords
	_keywords_display.text = " · ".join(kws.map(func(k: StringName) -> String: return str(k))) if not kws.is_empty() else "No keywords"
	_keywords_display.add_theme_color_override("font_color", EditorHierarchy.HELP if kws.is_empty() else EditorHierarchy.VALUE)

# ---------------------------------------------------------------------------
# Keyword parameter (percentage or count stored in keyword_value)
# ---------------------------------------------------------------------------

## Keywords whose single numeric argument is authored via CardAbility.keyword_value — derived from
## the registry's `param` field, so the row appears for every keyword that reads one (percentages
## for DODGE / STUN / PARRY / the RESIST family / the on-hit pips, counts for CLEANSE / REGENERATE /
## HEAL_ON_KILL / STUN_MELEE / OVERHEAL_PER_UNSPENT_TURN) and never for a flag-only keyword.
static var PARAMETRIC_KEYWORDS: Array[StringName] = Constants.parametric_keywords()

func _keyword_is_parametric(kw: StringName) -> bool:
	return Constants.keyword_is_parametric(kw)

## Names what the parameter controls, for the row's label.
func _keyword_param_label(kw: StringName) -> String:
	var label: String = Constants.keyword_param_label(kw)
	if label != "":
		return label + ":"
	return "%s %s:" % [str(kw).capitalize(), "%" if Constants.keyword_param(kw) == &"pct" else "count"]

## A newly selected keyword starts at its own runtime default instead of inheriting the number from
## the keyword that previously occupied this ability slot.
func _reset_keyword_param_to_default(data: Dictionary) -> void:
	if not data.has("kw_value") or data["kw_value"] == null:
		return
	var kw_idx: int = data.keyword.get_selected_id()
	var kw: StringName = Constants.ALL_KEYWORDS[kw_idx - 1] if kw_idx > 0 else &""
	(data["kw_value"] as SpinBox).value = Constants.keyword_default(kw)

## Elemental proc authoring applies to every ability, independently of its keyword.
func _add_element_proc_controls(section: VBoxContainer, data: Dictionary, on_change: Callable) -> void:
	data.stack_count = SpinBox.new()
	data.stack_count.min_value = 1
	data.stack_count.max_value = 10
	data.stack_count.value = 1
	data.stack_count.custom_minimum_size.x = 78
	_field(data.stack_count)
	data.stack_count.value_changed.connect(func(_v: float): on_change.call())
	data.stack_count_row = _make_labeled_row("Pip count:", data.stack_count)
	section.add_child(data.stack_count_row)
	data.use_proc_standard = CheckBox.new()
	data.use_proc_standard.text = "Use class standard"
	data.use_proc_standard.button_pressed = true
	data.use_proc_standard.toggled.connect(func(_enabled: bool): on_change.call())
	_field(data.use_proc_standard)
	section.add_child(data.use_proc_standard)
	data.ele_chance.tooltip_text = "Each 100% guarantees one application; the remainder rolls one extra. Disable the class standard to override a creature's chance. Gear always uses its authored chance."
	data.elemental_chance_bonus = SpinBox.new()
	data.elemental_chance_bonus.min_value = 0
	data.elemental_chance_bonus.max_value = 1000
	data.elemental_chance_bonus.suffix = "%"
	_field(data.elemental_chance_bonus)
	data.elemental_chance_bonus.value_changed.connect(func(_v: float): on_change.call())
	data.elemental_chance_bonus_row = _make_labeled_row("Element bonus:", data.elemental_chance_bonus)
	section.add_child(data.elemental_chance_bonus_row)
	data.elemental_stack_immunity = CheckBox.new()
	data.elemental_stack_immunity.text = "Stack immunity"
	data.elemental_stack_immunity.tooltip_text = "Immune to elemental stacks"
	data.elemental_stack_immunity.tooltip_text = "Blocks new stacks from all elements and sources. Does not prevent direct damage or clear existing stacks."
	data.elemental_stack_immunity.toggled.connect(func(_enabled: bool): on_change.call())
	_field(data.elemental_stack_immunity)
	section.add_child(data.elemental_stack_immunity)

## Shows / hides an ability section's keyword-parameter row based on whether the selected keyword takes
## a value, and updates both its label and unit. `data` is an ability-section dictionary.
func _update_keyword_param_row(data: Dictionary) -> void:
	if not data.has("kw_value_row") or data["kw_value_row"] == null:
		return
	var kw_idx: int = data.keyword.get_selected_id()
	var kw: StringName = Constants.ALL_KEYWORDS[kw_idx - 1] if kw_idx > 0 else &""
	var parametric: bool = _keyword_is_parametric(kw)
	data.kw_value_row.visible = parametric
	if parametric and data.has("kw_value_label") and data["kw_value_label"] != null:
		(data["kw_value_label"] as Label).text = _keyword_param_label(kw)
	if parametric and data.has("kw_value") and data["kw_value"] != null:
		(data["kw_value"] as SpinBox).suffix = "%" if Constants.keyword_param(kw) == &"pct" else ""
	var pip_melee: bool = kw == &"PIP_MELEE"
	if data.has("stack_count_row") and data["stack_count_row"] != null:
		(data["stack_count_row"] as Control).visible = true
	if data.has("element_label") and data["element_label"] != null:
		(data["element_label"] as Label).text = "Pip Element:" if pip_melee else "Element:"

## The value to seed the keyword-parameter spin when loading an ability. Unset values show the same
## registry default the runtime uses, so opening and saving an old card cannot silently retune it.
func _display_keyword_value(ability: CardAbility) -> int:
	if ability == null:
		return 0
	return ability.keyword_value if ability.keyword_value >= 0 else Constants.keyword_default(ability.keyword)

# ===========================================================================
# Art selector
# ===========================================================================


func _select_art(art_id: StringName, texture: Texture2D) -> void:
	_selected_art_id = art_id
	_selected_art_texture = texture
	CardDatabase.set_card_texture_override(_preview_definition.id, texture)
	_refresh_all_previews()
	_refresh_focus_editor()

# ===========================================================================
# Shared UI builder helpers
# ===========================================================================

## Retitles the primary ability form for the class being authored, and hides the DEF / PASSIVE forms
## when that class has no such slots. Called after every class change and after a load, so the form
## always advertises which ability it is editing rather than always claiming to be the attack stance.
##
## Colours match the card face: GEAR and SPECIAL each get their own accent so the section is not a red
## "ATK" block sitting over a card that has no attack.
func _sync_ability_form_to_class() -> void:
	var title: String = "ATTACK ABILITY"
	var accent: Color = ATTACK_ACCENT
	match _preview_definition.card_class:
		Constants.CardClass.GEAR:
			title = "GEAR ABILITY"
			accent = Color("#C9A227")
		Constants.CardClass.SPECIAL:
			title = "SPECIAL ABILITY"
			accent = Color("#9B5DE5")
	if _atk_header != null:
		_atk_header.text = title
		_atk_header.add_theme_color_override("font_color", EditorHierarchy.heading_color(accent))
	if _atk_panel_style != null:
		_atk_panel_style.border_color = EditorHierarchy.heading_color(accent)
	if _edit_mode == EditMode.ABILITY_ATK:
		_style_category_selector()
	var single: bool = _is_single_ability_class()
	if _mode_def != null and single:
		_mode_def.visible = false
	if _mode_passive != null and single:
		_mode_passive.visible = false
	# A class switch while the DEF / PASSIVE form was open would otherwise leave the panel blank.
	if single and _edit_mode in [EditMode.ABILITY_DEF, EditMode.PASSIVE]:
		_show_edit_mode(EditMode.ABILITY_ATK)

func _make_section_header(text: String, accent: Color = EDITOR_ACCENT) -> Label:
	var label := Label.new()
	label.name = "GroupHeading"
	label.text = text.to_upper()
	label.add_theme_color_override("font_color", EditorHierarchy.heading_color(accent))
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	UITextStandard.attach(label, UITextStandard.Role.SUBTITLE, {
		"base_size": SECTION_HEADER_FONT_SIZE, "keep_color": true, "outlined": false})
	return label


func _make_group_surface(parent: VBoxContainer, title: String, accent: Color) -> VBoxContainer:
	var panel := PanelContainer.new()
	panel.name = title.to_pascal_case() + "Group"
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.add_theme_stylebox_override("panel", EditorHierarchy.group_style(accent))
	parent.add_child(panel)
	var rows := VBoxContainer.new()
	rows.add_theme_constant_override("separation", 7)
	panel.add_child(rows)
	return rows


## Adopt the shared inspector surface without replacing fields or their live bindings.
func _add_form_group(parent: VBoxContainer, title: String, accent: Color = EDITOR_ACCENT) -> VBoxContainer:
	var rows := _make_group_surface(parent, title, accent)
	rows.add_child(_make_section_header(title, accent))
	return rows


## Keep the shared collapsible behavior. A plus/minus and an active fill communicate state
## without requiring the user to tell the accent rail apart from the separate focus ring.
func _add_foldout_group(parent: VBoxContainer, title: String, accent: Color = EDITOR_ACCENT) -> VBoxContainer:
	var content := _make_group_surface(parent, title, accent)
	var rows := EditorSection.add(content, title)
	var head := rows.get_parent().get_child(0) as Button
	head.name = "GroupToggle"
	head.alignment = HORIZONTAL_ALIGNMENT_LEFT
	var expanded := EditorHierarchy.group_style(accent)
	expanded.bg_color = expanded.bg_color.lightened(0.055)
	expanded.border_width_left = 0  # only the outside group owns the rail
	head.add_theme_stylebox_override("pressed", expanded)
	head.add_theme_stylebox_override("focus", _focus_outline())
	_color_button_text(head, EditorHierarchy.heading_color(accent))
	UITextStandard.attach(head, UITextStandard.Role.HEADER, {
		"base_size": 22, "keep_color": true, "outlined": false})
	var update_text := func(open: bool) -> void:
		head.text = "%s  %s" % ["−" if open else "+", title]
	head.toggled.connect(update_text)
	update_text.call(head.button_pressed)
	return rows


func _focus_outline() -> StyleBoxFlat:
	var focus := StyleBoxFlat.new()
	focus.bg_color = Color.TRANSPARENT
	focus.border_color = EditorHierarchy.VALUE
	focus.set_border_width_all(2)
	focus.set_corner_radius_all(6)
	return focus


func _color_button_text(button: BaseButton, ink: Color) -> void:
	for state in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color", "font_hover_pressed_color"]:
		button.add_theme_color_override(state, ink)


func _style_category_selector() -> void:
	if _workspace == null:
		return
	var selector: OptionButton = _workspace.sections
	var accent: Color = {
		EditMode.ABILITY_ATK: ATTACK_ACCENT, EditMode.ABILITY_DEF: DEFENSE_ACCENT,
		EditMode.PASSIVE: PASSIVE_ACCENT}.get(_edit_mode, EDITOR_ACCENT)
	if _edit_mode == EditMode.ABILITY_ATK and _atk_panel_style != null:
		accent = _atk_panel_style.border_color
	var selected := EditorHierarchy.group_style(accent)
	selected.border_width_left = 0
	selected.border_width_bottom = 3
	selector.add_theme_stylebox_override("normal", selected)
	var hover := selected.duplicate() as StyleBoxFlat
	hover.bg_color = hover.bg_color.lightened(0.065)
	selector.add_theme_stylebox_override("hover", hover)
	selector.add_theme_stylebox_override("focus", _focus_outline())
	_color_button_text(selector, EditorHierarchy.heading_color(accent))

# ---------------------------------------------------------------------------
# Responsive fonts + dynamic color coding
# ---------------------------------------------------------------------------

## Registers one semantic font owner; width changes reflow rather than shrink text.
func _reg_font(node: Control, base_size: int) -> Control:
	return _fonts.register(node, 16 if base_size == HINT_FONT_SIZE else 18)

## The text node a form control actually DRAWS its value in.
##
## A SpinBox is the reason this exists. It renders its number in an internal LineEdit, and a Control's
## theme overrides are strictly per-node — the inner LineEdit does its own lookups and never sees an
## override set on the SpinBox. So `add_theme_font_size_override` on a SpinBox silently does nothing to
## the number the user reads, which is exactly why Ele % / VFX Size / the stat and modifier spinners
## drifted small while the dropdowns beside them scaled: same registered size, different node drawing it.
## Every other control draws its own text and is returned unchanged.
func _field_text_node(control: Control) -> Control:
	if control is SpinBox:
		return (control as SpinBox).get_line_edit()
	return control

## THE single path every input in the dynamic edit panel is built through. Nothing in the form sets its
## own font size, control height or expand behaviour — they all come from here, so the fields cannot
## drift apart again. Adding a field means calling this; there is deliberately no second way.
##
## `expand` is the one variant: a field sitting in a labelled row fills the width it is given, while the
## stat / modifier spinners and the resistance checkboxes live in FlowContainers that wrap them, where
## filling would stretch each one across its own line. They keep their authored widths instead.
## `color` tints the value text (the stat spinners read in their stat's colour) and is applied to the
## drawing node, so it reaches a SpinBox's number rather than stopping at the wrapper.
## Idempotent: a field is normally passed here at its construction site, and _make_labeled_row calls it
## again on whatever it is handed. The second call is a no-op rather than a second registration, which
## would otherwise put the same node in the responsive group twice.
func _field(control: Control, expand: bool = true, color: Color = Color(0, 0, 0, 0)) -> Control:
	if control.has_meta(FIELD_STYLED_META):
		return control
	control.set_meta(FIELD_STYLED_META, true)
	if expand:
		control.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	# maxf so a taller authored field (the multi-line description / flavor boxes) keeps its own height.
	control.custom_minimum_size.y = maxf(control.custom_minimum_size.y, maxf(56, UITouch.min_target(FIELD_MIN_HEIGHT)))
	var text_node: Control = _field_text_node(control)
	_reg_font(text_node, FIELD_FONT_SIZE)
	if color.a > 0.0:
		text_node.add_theme_color_override("font_color", color)
	elif text_node is LineEdit or text_node is TextEdit:
		text_node.add_theme_color_override("font_color", EditorHierarchy.VALUE)
		text_node.add_theme_color_override("font_placeholder_color", EditorHierarchy.HELP)
	if control is OptionButton:
		_configure_option_field(control as OptionButton)
	if control is CheckBox: preload("res://shared/ui/editor_field_row.gd").style_field(control)
	return control

## Fills a keyword dropdown: "(none)" pinned first, then every registered keyword A→Z.
##
## The ITEM ID is the keyword's index in Constants.ALL_KEYWORDS + 1, deliberately independent of the
## row order. Readers must therefore use get_selected_id(), never `selected` — the form used to read
## the item INDEX and look it up positionally, which worked only while the rows happened to be in
## registry order. Sorting them under that scheme would have silently rewritten every card's keyword
## to whichever one now sits at that row.
func _populate_keyword_dropdown(dropdown: OptionButton) -> void:
	dropdown.clear()
	dropdown.add_item("(none)", 0)
	var entries: Array[Dictionary] = []
	for i: int in range(Constants.ALL_KEYWORDS.size()):
		entries.append({"text": str(Constants.ALL_KEYWORDS[i]), "id": i + 1})
	entries.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return String(a["text"]).naturalnocasecmp_to(String(b["text"])) < 0)
	for entry: Dictionary in entries:
		dropdown.add_item(String(entry["text"]), int(entry["id"]))

## A multi-line text box, normalised like any other field and then given a height of `lines` lines of
## the shared field font. Goes through _field first so it inherits the one path's font, colour and
## expand behaviour; only the height is special, and it is derived rather than authored so the box
## keeps showing the same number of lines when FIELD_FONT_SIZE or the responsive scale moves.
func _multiline_field(box: TextEdit, lines: int = DESCRIPTION_LINES) -> TextEdit:
	# Wrap at the field's edge so long text stays inside the form column instead of scrolling sideways.
	box.wrap_mode = TextEdit.LINE_WRAPPING_BOUNDARY
	_field(box)
	box.set_meta("editor_semantic_size",true)
	box.add_theme_font_size_override("font_size",24)
	_form_text_boxes.append({"node": box, "lines": lines})
	_apply_text_box_height(box, lines)
	return box

## Sets a text box's height from the size its font is CURRENTLY drawing at, so the line count survives
## the responsive re-scale rather than being fixed at build time.
func _apply_text_box_height(box: TextEdit, lines: int) -> void:
	var fs: int = box.get_theme_font_size(&"font_size")
	if fs <= 0:
		fs = FIELD_FONT_SIZE
	box.custom_minimum_size.y = float(lines) * float(fs) * FIELD_LINE_HEIGHT_FACTOR + FIELD_TEXT_BOX_PADDING

## Dropdown-specific setup, folded under _field so a dropdown is still built by the one call.
## An OptionButton defaults to fit_to_longest_item, so a list of long guild / element / keyword names
## forces the whole form wider than its column and the overflow is clipped off the panel's right edge.
## Turning that off and clipping the face lets the dropdown shrink with the column instead.
func _configure_option_field(ob: OptionButton) -> void:
	ob.fit_to_longest_item = false
	ob.clip_text = true
	ob.custom_minimum_size.x = 0
	# The form dropdowns are ThemedDropdowns: bind them to the Icons TCG menu theme, but let the card
	# editor's own responsive font system (_reg_font / _apply_responsive_fonts) own the FACE font size.
	# Face and popup rows share the same font metrics.
	if ob is ThemedDropdown:
		var td := ob as ThemedDropdown
		td.manage_font_size = false
		td.theme_context = &"tcg_menu"
		td.list_scale = 1.0
		if not _form_dropdowns.has(td):
			_form_dropdowns.append(td)
		# Custom popup lifecycle also suppresses the editor's selection highlight.
		if not td.popup_opened.is_connected(_push_highlight_suppress):
			td.popup_opened.connect(_push_highlight_suppress)
		if not td.popup_closed.is_connected(_pop_highlight_suppress):
			td.popup_closed.connect(_pop_highlight_suppress)

## Reapply role fonts and their dependent dropdown/text-box metrics after layout changes.
func _apply_responsive_fonts() -> void:
	if _edit_host == null:
		return
	_fonts.apply(_edit_host.size.x)
	# The group only writes font sizes. A dropdown's face padding and icon cap are derived from that
	# size, so they have to be re-derived here or the faces keep the previous size's metrics and end up
	# at different heights from each other. Both re-derivations below are deterministic from the font,
	# so once the size settles they produce identical metrics, no further resize, and the chain stops —
	# repeated applications therefore settle on the same geometry.
	for dropdown: ThemedDropdown in _form_dropdowns:
		if is_instance_valid(dropdown) and dropdown.is_inside_tree():
			dropdown.refresh_face_metrics()
	# Same reason for the text boxes: their height is a line COUNT, so it has to be re-derived from the
	# font the group just rewrote or a three-line box becomes four lines tall in a wide column.
	for entry: Dictionary in _form_text_boxes:
		var box: TextEdit = entry["node"] as TextEdit
		if is_instance_valid(box):
			_apply_text_box_height(box, int(entry["lines"]))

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
## fill, rarity → rarity color, each stance/passive element → its legibility-lifted element color. Called from _refresh_all_previews so it tracks both live edits
## and programmatic loads.
func _refresh_dynamic_colors() -> void:
	# Guild / rarity faces use the same legibility-lifted colour as their custom-popup rows, so the face
	# matches the selected row even after a programmatic selection (load / clear).
	if _guild_dropdown != null:
		_guild_dropdown.add_theme_color_override("font_color",
			ColorUtil.readable_on_dark(Constants.GUILD_FILL_COLORS.get(_guild_dropdown.get_selected_id(), Color.WHITE)))
	if _rarity_dropdown != null:
		_rarity_dropdown.add_theme_color_override("font_color",
			ColorUtil.readable_on_dark(Constants.RARITY_COLORS.get(_rarity_dropdown.get_selected_id(), Color.WHITE)))
	for d: Dictionary in [_atk_data, _def_data, _passive_data]:
		if d.has("element") and d["element"] != null:
			var ob: OptionButton = d["element"]
			(ob as ThemedDropdown).refresh_face_metrics()

## A labelled field row — the shape most of the form is built from. Both halves go through the shared
## path, so the label and the control it names are always the same size as every other row.
func _make_labeled_row(label_text: String, control: Control) -> BoxContainer:
	var row: BoxContainer = EditorRow.create(label_text, _field(control))
	var label := row.get_child(0) as Label
	label.add_theme_color_override("font_color", EditorHierarchy.FIELD_LABEL)
	return row


func _make_small_spin(label_text: String, color: Color, min_val: int, max_val: int, default_val: int) -> Dictionary:
	return preload("res://shared/ui/editor_stat.gd").create(label_text,color,min_val,max_val,default_val)

# ===========================================================================
# Apply all form fields to the preview definition
# ===========================================================================

func _apply_all_fields() -> void:
	_apply_identity_fields()
	_apply_stats()
	_apply_ability(true, _atk_data)
	_apply_ability(false, _def_data)
	_apply_passive_ability()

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

## Save Mod — asks which modpack to file the card under, then writes it there. Every editor that can
## save a mod goes through this same ModpackPicker, so "where did that go?" has one answer and one
## look. Picking is the only step that changed; the write itself is _save_mod_card_to().
func _on_save_pressed() -> void:
	if _name_input.text.strip_edges() == "":
		_set_save_status("Enter a card name before saving.", false)
		return
	var picker := ModpackPicker.new()
	picker.setup("Save Card to Modpack", "cards.json")
	picker.chosen.connect(func(mod_id: String, dir: String) -> void:
		picker.queue_free()
		_mod_target_id = mod_id
		_mod_target_dir = dir
		_save_mod_card_to(mod_id, dir))
	picker.canceled.connect(func() -> void: picker.queue_free())
	add_child(picker)
	picker.popup()


## Writes the working card into `dir` (a modpack directory) and hot-reloads that pack.
func _save_mod_card_to(mod_id: String, dir: String) -> void:
	_apply_all_fields()
	_normalize_art_focus()
	var saved: Dictionary = CardSaveWorkflow.save_mod(_preview_definition, _selected_art_texture, mod_id, dir)
	if saved.error != OK:
		_set_save_status("%s (error %d)" % [saved.get("message", "Save failed."), saved.error], false)
		return
	var card_id: String = saved.card_id

	# Reload the pack so the card is live in CardDatabase
	var mod_loader: Node = get_node_or_null("/root/ModLoader")
	if mod_loader:
		# reload_mod (not unregister + _load_mod) so the shop / deck builder hear about it and pick
		# the new card up live — see ModLoader.reload_mod.
		mod_loader.reload_mod(mod_id, dir)

	_editing_card_id = card_id
	# Refresh the picker grid so it reflects the new/updated custom card.
	_refresh_card_picker()

	_set_save_status("Saved mod card '%s'." % _name_input.text, true)
	_remember_editor_snapshot()
	push_warning("Card Editor: Saved card '%s' (id: %s)" % [_name_input.text, card_id])


# ===========================================================================
# File I/O helpers
# ===========================================================================

func _load_existing_custom_cards(dir: String = "") -> Array:
	var loaded: Dictionary = CardSaveWorkflow.load_mod_cards(dir if dir != "" else _mod_dir())
	return loaded.get("cards", [])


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
	var invalid := CustomCardCodec.validate_authored_json(card_data)
	if not invalid.is_empty(): _set_save_status("; ".join(invalid), false); return
	# Loading a custom (mod) card clears any loaded-core state, so a subsequent "Save to Core"
	# treats it as a new core card (deriving a fresh id + path) rather than overwriting whatever
	# core card was open before.
	_clear_core_loaded()
	_editing_card_id = card_data.get("id", "")
	CustomCardCodec.apply_card_metadata(_preview_definition, card_data)
	_preview_definition.keywords.assign(card_data.get("keywords", []))
	_populating_form = true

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

	# The class drives which ability the primary form edits, so it must be committed to the preview
	# definition before that form is loaded (the dropdown selection above fires no signal).
	_preview_definition.card_class = _type_dropdown.get_selected_id()
	_preview_definition.attack_ability = CustomCardCodec.ability_from_json(card_data.get("attack_ability", {}))
	_preview_definition.defense_ability = CustomCardCodec.ability_from_json(card_data.get("defense_ability", {}))
	_preview_definition.passive_ability = CustomCardCodec.ability_from_json(card_data.get("passive_ability", {}))
	_preview_definition.gear_ability = CustomCardCodec.ability_from_json(card_data.get("gear_ability", {}))
	_preview_definition.special_ability = CustomCardCodec.ability_from_json(card_data.get("special_ability", {}))
	CustomCardCodec.remember_innate_keywords(_preview_definition)
	_load_extra_fields()

	# Abilities — the primary form takes the slot this class actually uses (attack / gear / special).
	var primary_key: String = {
		&"gear_ability": "gear_ability",
		&"special_ability": "special_ability",
	}.get(_primary_ability_field(), "attack_ability")
	_load_ability_data(card_data.get(primary_key, {}), _atk_data)
	_load_ability_data(card_data.get("defense_ability", {}), _def_data)

	# Passive ability — always present
	_load_ability_data(card_data.get("passive_ability", {}), _passive_data)
	_sync_ability_form_to_class()

	# Flavor text
	_flavor_input.text = card_data.get("flavor_text", "")

	# Authored crop framing (omitted/null -> centered identity crop).
	if card_data.has("art_focus") and card_data["art_focus"] is Dictionary:
		_preview_definition.art_focus = CustomCardCodec.art_focus_from_json(card_data["art_focus"])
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
	var art_path := _mod_dir() + "art/" + _editing_card_id + ".png"
	if FileAccess.file_exists(art_path):
		var image := Image.new()
		if image.load(art_path) == OK:
			var texture := ImageTexture.create_from_image(image)
			_select_art(StringName(_editing_card_id), texture)
	else:
		_selected_art_id = &""
		_selected_art_texture = null

	_populating_form = false
	_apply_all_fields()
	_refresh_all_previews()
	_refresh_focus_editor()


func _load_ability_data(ability_data: Dictionary, ui_data: Dictionary) -> void:
	if ui_data.has("overheals"): ui_data.overheals.set_pressed_no_signal(bool(ability_data.get("overheals", false)))
	_refresh_footprint.call_deferred(ui_data)
	if ability_data.is_empty():
		ui_data.ability_name_input.text = ""
		ui_data.description_input.text = ""
		ui_data.element.selected = 0
		ui_data.atk_type.selected = 0
		ui_data.dmg_mod.spin.value = 0
		ui_data.shd_mod.spin.value = 0
		ui_data.spd_mod.spin.value = 0
		ui_data.hp_mod.spin.value = 0
		ui_data.use_proc_standard.button_pressed = true
		ui_data.elemental_chance_bonus.value = 0
		ui_data.elemental_stack_immunity.button_pressed = false
		ui_data.ele_chance.value = 0
		if ui_data.has("stack_count"):
			ui_data.stack_count.value = 1
		_select_keyword_in_dropdown(ui_data.keyword, "")
		ui_data.kw_value.value = 0
		_update_keyword_param_row(ui_data)
		for cb: CheckBox in ui_data.resist_checks:
			cb.button_pressed = false
		if ui_data.has("projectile"):
			_select_dropdown_by_id(ui_data.projectile, ProjectileShape.Kind.AUTO)
		if ui_data.has("vfx_scale"):
			ui_data.vfx_scale.value = 1.0
		if ui_data.has("tracer_particle"):
			_select_named_choice(ui_data.tracer_particle, &"")
		if ui_data.has("impact_particle"):
			_select_named_choice(ui_data.impact_particle, &"")
		if ui_data.has("sound_effect"):
			_select_named_choice(ui_data.sound_effect, &"")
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
	ui_data.hp_mod.spin.value = ability_data.get("health_modifier", 0)
	ui_data.use_proc_standard.button_pressed = ability_data.get("use_proc_standard", true)
	ui_data.elemental_chance_bonus.value = ability_data.get("elemental_chance_bonus", 0)
	ui_data.elemental_stack_immunity.button_pressed = ability_data.get("elemental_stack_immunity", false)
	ui_data.ele_chance.value = ability_data.get("elemental_chance", 0)
	if ui_data.has("stack_count"):
		ui_data.stack_count.value = maxi(1, int(ability_data.get("stack_count", 1)))
	_select_keyword_in_dropdown(ui_data.keyword, ability_data.get("keyword", ""))

	# Keyword parameter: prefer the standardized keyword_value, else fall back to the legacy floats an
	# external mod might carry (0.0-1.0 → 0-100).
	var kwv: int = int(ability_data.get("keyword_value", -1))
	if kwv < 0:
		for legacy_key: String in ["dodge_chance", "stun_chance", "resist_percent"]:
			if ability_data.has(legacy_key):
				kwv = int(round(float(ability_data[legacy_key]) * 100.0))
				break
	var loaded_kw: StringName = StringName(str(ability_data.get("keyword", "")))
	ui_data.kw_value.value = kwv if kwv >= 0 else Constants.keyword_default(loaded_kw)
	_update_keyword_param_row(ui_data)

	# Elemental resistances
	var resist_keys: Array = ability_data.get("elemental_resistances", [])
	for i: int in range(ui_data.resist_checks.size()):
		ui_data.resist_checks[i].button_pressed = (Constants.ElementType.keys()[i] in resist_keys)

	if ui_data.has("damage_pattern"):
		ui_data.damage_pattern.select(clampi(int(ability_data.get("damage_pattern", 0)), 0, 3))
		ui_data.area_radius.value = int(ability_data.get("area_radius", 1))
		ui_data.sweep_distance.value = int(ability_data.get("sweep_distance", 2))
		ui_data.sweep_decay.value = int(ability_data.get("sweep_decay", 0))
		ui_data.fan_width.value = int(ability_data.get("fan_width", 3))

	if ui_data.has("beam_controls"):ui_data.beam_controls.load_values(ability_data)
	# Projectile VFX — the editor writes projectile_shape as an int; a non-numeric legacy value falls
	# back to Auto (0). vfx_scale defaults to 1.0.
	if ui_data.has("projectile"):
		_select_dropdown_by_id(ui_data.projectile, int(ability_data.get("projectile_shape", 0)))
	if ui_data.has("vfx_scale"):
		ui_data.vfx_scale.value = float(ability_data.get("vfx_scale", 1.0))
	if ui_data.has("tracer_particle"):
		_select_named_choice(ui_data.tracer_particle, StringName(str(ability_data.get("tracer_particle_id", ""))))
	if ui_data.has("impact_particle"):
		_select_named_choice(ui_data.impact_particle, StringName(str(ability_data.get("impact_particle_id", ""))))
	for key in ["cast_sound_id", "spawn_sound_id"]:
		if ui_data.has(key): _select_named_choice(ui_data[key], StringName(str(ability_data.get(key, ""))))
	if ui_data.has("sound_effect"):
		_select_named_choice(ui_data.sound_effect, StringName(str(ability_data.get("sound_effect_id", ""))))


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
	CustomCardCodec.apply_card_metadata(_preview_definition, {})
	_preview_definition.set_meta("editor_innate_keywords", [])
	_load_extra_fields()
	_card_preview.cancel_inline_edit()
	_clear_core_loaded()
	_editing_card_id = ""
	_populating_form = true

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
	_load_ability_from_resource(null, _passive_data)

	_flavor_input.text = ""
	_selected_art_id = &""
	_selected_art_texture = null
	# Reset the 3D-object mapping back to the default primitive.
	_preview_definition.model_scene = null
	_preview_definition.model_shape = 0
	_preview_definition.model_character_id = &""
	# Clear the GEAR / SPECIAL driving abilities (no form widgets back them).
	_preview_definition.attack_ability = null
	_preview_definition.defense_ability = null
	_preview_definition.passive_ability = null
	_preview_definition.gear_ability = null
	_preview_definition.special_ability = null

	_populating_form = false
	_apply_all_fields()
	_refresh_all_previews()
	_set_save_status("Cleared the form.", true)

# ===========================================================================
# New card / Delete card
# ===========================================================================

func _on_new_pressed() -> void:
	CustomCardCodec.apply_card_metadata(_preview_definition, {})
	_preview_definition.set_meta("editor_innate_keywords", [])
	_load_extra_fields()
	_card_preview.cancel_inline_edit()
	_clear_core_loaded()
	_editing_card_id = ""
	_populating_form = true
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
	_atk_data.hp_mod.spin.value = 0
	_atk_data.use_proc_standard.button_pressed = true
	_atk_data.elemental_chance_bonus.value = 0
	_atk_data.elemental_stack_immunity.button_pressed = false
	_atk_data.stack_count.value = 1
	_atk_data.ele_chance.value = 0
	_atk_data.keyword.selected = 0
	_atk_data.kw_value.value = 0
	_update_keyword_param_row(_atk_data)
	for cb: CheckBox in _atk_data.resist_checks:
		cb.button_pressed = false
	_load_projectile_controls(null, _atk_data)

	# Defense stance — Physical Melee, SHD+1
	_def_data.ability_name_input.text = "Basic Defense"
	_def_data.description_input.text = "A standard defense."
	_def_data.element.selected = Constants.ElementType.PHYSICAL
	_def_data.atk_type.selected = 0
	_def_data.dmg_mod.spin.value = 0
	_def_data.shd_mod.spin.value = 1
	_def_data.spd_mod.spin.value = 0
	_def_data.hp_mod.spin.value = 0
	_def_data.use_proc_standard.button_pressed = true
	_def_data.elemental_chance_bonus.value = 0
	_def_data.elemental_stack_immunity.button_pressed = false
	_def_data.stack_count.value = 1
	_def_data.ele_chance.value = 0
	_def_data.keyword.selected = 0
	_def_data.kw_value.value = 0
	_update_keyword_param_row(_def_data)
	for cb: CheckBox in _def_data.resist_checks:
		cb.button_pressed = false
	_load_projectile_controls(null, _def_data)

	# Passive ability — always required, pre-populate with placeholder data
	_passive_data.ability_name_input.text = "Passive Ability"
	_passive_data.description_input.text = "A passive ability unique to this creature."
	_passive_data.element.selected = Constants.ElementType.PHYSICAL
	_passive_data.atk_type.selected = 0
	_passive_data.dmg_mod.spin.value = 0
	_passive_data.shd_mod.spin.value = 0
	_passive_data.spd_mod.spin.value = 0
	_passive_data.hp_mod.spin.value = 0
	_passive_data.use_proc_standard.button_pressed = true
	_passive_data.elemental_chance_bonus.value = 0
	_passive_data.elemental_stack_immunity.button_pressed = false
	_passive_data.stack_count.value = 1
	_passive_data.ele_chance.value = 0
	_passive_data.keyword.selected = 0
	_passive_data.kw_value.value = 0
	_update_keyword_param_row(_passive_data)
	for cb: CheckBox in _passive_data.resist_checks:
		cb.button_pressed = false
	_load_projectile_controls(null, _passive_data)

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
	_preview_definition.attack_ability = null
	_preview_definition.defense_ability = null
	_preview_definition.passive_ability = null
	_preview_definition.gear_ability = null
	_preview_definition.special_ability = null

	_populating_form = false
	_apply_all_fields()
	_refresh_all_previews()


func _on_delete_pressed() -> void:
	if _editing_card_id == "":
		return

	# Targets whichever pack this session last saved into (_mod_dir), so deleting a card that was
	# filed under a chosen pack removes it from THAT pack rather than looking for it in the profile's.
	var dir: String = _mod_dir()
	var all_cards := _load_existing_custom_cards(dir)
	all_cards = all_cards.filter(func(c: Dictionary) -> bool: return c.get("id", "") != _editing_card_id)
	_save_json_file(dir + "cards.json", all_cards)

	# Delete art file
	var art_path := dir + "art/" + _editing_card_id + ".png"
	if FileAccess.file_exists(art_path):
		DirAccess.remove_absolute(art_path)

	# Reload mod
	var mod_loader: Node = get_node_or_null("/root/ModLoader")
	if mod_loader:
		if all_cards.size() > 0:
			mod_loader.reload_mod(_mod_target_id, dir)
		else:
			mod_loader.unregister_mod(_mod_target_id)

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
	_card_picker.open()
	_push_highlight_suppress()

## Builds the picker popup the first time it's needed (the grid of ~400 cards is expensive, so it isn't
## instantiated until the user asks to load a card). card_picked routes the choice to the editor;
## dismissed (Close / click-away) closes it.
func _ensure_card_picker() -> void:
	if _card_picker != null:
		return
	_card_picker = CardPickerPopup.new()
	_card_picker.card_picked.connect(_on_picker_card_selected)
	_card_picker.dismissed.connect(_close_card_picker)
	# Mounted on the transient-overlay CanvasLayer, NOT on this node. This controller is a
	# PanelContainer, and a Container lays out even a PRESET_FULL_RECT child into its own content
	# rect — so as a direct child the picker was confined to the editor's own box. Standalone that
	# box is the whole screen and it looked right; hosted in the Shop's column (panel_only) it was
	# clipped to that column and drawn inside the page instead of over it. The CanvasLayer is not a
	# Container, so the picker's full-rect preset resolves against the viewport and its high layer
	# puts it above the card preview. It is still added to the tree here, so the picker's _ready()
	# still runs SideFilterLayout.install() with the browser in-tree (the lifted filter column).
	_ensure_overlay_layer().add_child(_card_picker)
	# The editor authors the shipped content, so its picker ignores the campaign season unlocks that
	# hide S26/S27 from the player-facing grids — every card must be loadable here.
	_card_picker.set_show_locked_seasons(true)

func _close_card_picker() -> void:
	if _card_picker == null or not _card_picker.is_open():
		return
	_card_picker.close()
	_pop_highlight_suppress()
	# A cancelled compare leaves the inline summary as it was (card A only) — just reset the picker mode.
	# The successful compare path flips _picker_mode to "load" before closing, so it skips this too.
	if _picker_mode == "compare":
		_picker_mode = "load"

## Refreshes the picker's grid after a save / delete so new or removed cards show on the next open.
## No-op until the picker has been built. (Save Mod / Delete also reload the mod, but Save to Core
## doesn't, so we always rebuild to be safe.)
func _refresh_card_picker() -> void:
	if _card_picker != null:
		_card_picker.refresh()

## ESC closes the open transient overlay (handled here since these overlays are plain Controls). The
## summary panel handles its own ESC; here we cover the asset fullscreen and the card picker.
func _unhandled_key_input(event: InputEvent) -> void:
	var modal: Control = preload("res://shared/ui/overlay_host.gd").for_viewport(get_viewport()).top_modal()
	if modal != null and modal != _card_picker and modal != _fullscreen_overlay and not modal.is_ancestor_of(self): return
	var key: InputEventKey = event as InputEventKey
	if key == null or not key.pressed or key.echo or key.keycode != KEY_ESCAPE:
		return
	if _fullscreen_overlay != null and _fullscreen_overlay.is_enlarged():
		_close_asset_fullscreen()
		get_viewport().set_input_as_handled()
	elif _card_picker != null and _card_picker.is_open():
		_close_card_picker()
		get_viewport().set_input_as_handled()

## A card was clicked in the picker grid. In "load" mode it loads into the editor; in "compare" mode
## it becomes the summary panel's second card (leaving the edited card untouched).
func _on_picker_card_selected(card_def: CardDefinition) -> void:
	if _picker_mode == "compare": _commit_picker_card_selected(card_def)
	else: _confirm_editor_replace(_commit_picker_card_selected.bind(card_def))

func _commit_picker_card_selected(card_def: CardDefinition) -> void:
	if card_def == null:
		return
	if _picker_mode == "compare":
		_picker_mode = "load"  # reset before closing so _close_card_picker's compare branch is a no-op
		_close_card_picker()
		_summary_panel.show_profiles(
			CardSummaryProfile.from_definition(_preview_definition),
			CardSummaryProfile.from_definition(card_def))
		_show_edit_mode(EditMode.SUMMARY)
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
	_populating_form = true

	# The editor owns detached working copies. ResourceLoader/CardDatabase cache the source Resource,
	# so assigning any of its CardAbility children directly would let a later form callback mutate a
	# previously loaded (or already saved) card in memory.
	_preview_definition.card_class = card_def.card_class
	_preview_definition.attack_ability = _duplicate_ability(card_def.attack_ability)
	_preview_definition.defense_ability = _duplicate_ability(card_def.defense_ability)
	_preview_definition.passive_ability = _duplicate_ability(card_def.passive_ability)
	_preview_definition.gear_ability = _duplicate_ability(card_def.gear_ability)
	_preview_definition.special_ability = _duplicate_ability(card_def.special_ability)
	for field in ["special_target_type", "splash_radius", "splash_decay", "doubloon_cost", "spawn_point_cost", "companion_partner_ids", "unlock_source", "original_csv_id", "keywords"]:
		_preview_definition.set(field, card_def.get(field))
	CustomCardCodec.remember_innate_keywords(_preview_definition)
	_load_extra_fields()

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

	# The unedited slots ride along on the preview definition so a save round-trips them untouched;
	# the one the ATK form drives for this class is loaded into the form below.
	_load_ability_from_resource(card_def.get(_primary_ability_field()), _atk_data)
	_load_ability_from_resource(card_def.defense_ability, _def_data)
	_load_ability_from_resource(card_def.passive_ability, _passive_data)
	_sync_ability_form_to_class()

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

	_populating_form = false
	_apply_all_fields()
	_refresh_all_previews()
	_refresh_focus_editor()
	_set_save_status("Editing core card '%s'." % card_def.card_name, true)
	_remember_editor_snapshot.call_deferred()

## Populates a stance/passive ability UI block from a CardAbility resource (or clears it when null).
func _load_ability_from_resource(ability: CardAbility, ui_data: Dictionary) -> void:
	if ability == null:
		ui_data.ability_name_input.text = ""
		ui_data.description_input.text = ""
		ui_data.element.selected = 0
		ui_data.atk_type.selected = 0
		ui_data.dmg_mod.spin.value = 0
		ui_data.shd_mod.spin.value = 0
		ui_data.spd_mod.spin.value = 0
		ui_data.hp_mod.spin.value = 0
		ui_data.use_proc_standard.button_pressed = true
		ui_data.elemental_chance_bonus.value = 0
		ui_data.elemental_stack_immunity.button_pressed = false
		ui_data.ele_chance.value = 0
		if ui_data.has("stack_count"):
			ui_data.stack_count.value = 1
		_select_keyword_in_dropdown(ui_data.keyword, "")
		ui_data.kw_value.value = 0
		_update_keyword_param_row(ui_data)
		for cb: CheckBox in ui_data.resist_checks:
			cb.button_pressed = false
		_load_projectile_controls(null, ui_data)
		return

	ui_data.ability_name_input.text = ability.ability_name
	ui_data.description_input.text = ability.description
	_select_dropdown_by_id(ui_data.element, ability.element)
	_select_dropdown_by_id(ui_data.atk_type, ability.attack_type)
	ui_data.dmg_mod.spin.value = ability.damage_modifier
	ui_data.shd_mod.spin.value = ability.shield_modifier
	ui_data.spd_mod.spin.value = ability.speed_modifier
	ui_data.hp_mod.spin.value = ability.health_modifier
	ui_data.use_proc_standard.button_pressed = ability.use_proc_standard
	ui_data.elemental_chance_bonus.value = ability.elemental_chance_bonus
	ui_data.elemental_stack_immunity.button_pressed = ability.elemental_stack_immunity
	ui_data.ele_chance.value = ability.elemental_chance
	if ui_data.has("stack_count"):
		ui_data.stack_count.value = maxi(1, ability.stack_count)
	_select_keyword_in_dropdown(ui_data.keyword, str(ability.keyword) if ability.keyword != &"" else "")
	ui_data.kw_value.value = _display_keyword_value(ability)
	_update_keyword_param_row(ui_data)
	for i: int in range(ui_data.resist_checks.size()):
		ui_data.resist_checks[i].button_pressed = (Constants.ElementType.values()[i] in ability.elemental_resistances)
	_load_projectile_controls(ability, ui_data)

## Deep-copy one ability into editor-owned working state. Null stays null so an empty slot remains
## distinguishable from an authored but zero-valued ability.
func _duplicate_ability(ability: CardAbility) -> CardAbility:
	return ability.duplicate(true) as CardAbility if ability != null else null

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

	var existing: CardDefinition = load(path) as CardDefinition if editing_existing and ResourceLoader.exists(path) else null
	var empty_slots: Array[StringName] = []
	for pair: Array in [[_primary_ability_field(), _atk_data], [&"defense_ability", _def_data], [&"passive_ability", _passive_data]]:
		if _ui_ability_is_empty(pair[1]):
			empty_slots.append(pair[0])
	var card: CardDefinition = CardSaveWorkflow.prepare_core_card(_preview_definition, existing, card_id, empty_slots)
	var err: Error = CardSaveWorkflow.save_core(card, path)
	if err != OK:
		_set_save_status("Save to core failed (error %d). Project files may be read-only." % err, false)
		push_warning("Card Editor: save to core failed (error %d) for %s" % [err, path])
		return

	# Make the edit live this session: upsert into CardDatabase (the game reads cards from here) and
	# point the texture cache at any selected art so previews/battles use it without a reload.
	CardDatabase._cards[card.id] = card
	if _selected_art_texture != null:
		CardDatabase.set_card_texture_override(card.id, _selected_art_texture)

	_loaded_core_path = path
	_loaded_core_id = card.id
	_editing_card_id = ""
	_refresh_card_picker()
	_set_save_status("Saved core card '%s' → %s" % [card.card_name, path.get_file()], true)
	_remember_editor_snapshot()
	push_warning("Card Editor: saved core card '%s' → %s" % [card.card_name, path])

## Derives a filesystem-safe card id from the current name (mirrors the mod-save id generator).
func _generate_card_id_from_name() -> String:
	return CardSaveWorkflow.card_id_from_name(_name_input.text)

func _core_card_path_for(card_id: String, season_id: int, faction_id: int) -> String:
	return CardSaveWorkflow.core_path(card_id, season_id, faction_id)

## True when an ability UI block carries no authored content (blank name + description, all
## modifiers zero, no keyword, no resistances) — treated as "no ability" on save.
func _ui_ability_is_empty(ui_data: Dictionary) -> bool:
	if ui_data.ability_name_input.text.strip_edges() != "":
		return false
	if ui_data.description_input.text.strip_edges() != "":
		return false
	if int(ui_data.dmg_mod.spin.value) != 0 or int(ui_data.shd_mod.spin.value) != 0:
		return false
	if int(ui_data.hp_mod.spin.value) != 0 or int(ui_data.spd_mod.spin.value) != 0 or int(ui_data.ele_chance.value) != 0:
		return false
	if ui_data.elemental_stack_immunity.button_pressed or int(ui_data.stack_count.value) != 1 or int(ui_data.elemental_chance_bonus.value) != 0 or not ui_data.use_proc_standard.button_pressed:
		return false
	if ui_data.keyword.get_selected_id() != 0:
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

func _refresh_footprint(data: Dictionary) -> void:
	if not data.has("footprint_rows"): return
	var shape: int = data.damage_pattern.selected
	if shape == 0 and data.has("keyword"):
		shape = {&"SPLASH": 1, &"SWEEP": 2, &"FAN": 3}.get(_selected_ability_keyword(data), 0)
	for key: String in data.footprint_rows:
		data.footprint_rows[key].visible = (shape == 1 and key == "area_radius") or (shape == 2 and key in ["sweep_distance", "sweep_decay"]) or (shape == 3 and key == "fan_width")

func _install_workspace() -> void:
	if panel_only: return
	_workspace = preload("res://shared/ui/editor_workspace.gd").new()
	_main_content.get_parent().add_child(_workspace)
	_controls_panel.reparent(_workspace.actions)
	# The workspace's generic 190 px rail clips our longer editor labels
	# once the physical text floor applies on small landscape displays.
	_controls_panel.custom_minimum_size.x = 220
	_controls_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_editor_panel.reparent(_workspace.form)
	_preview_host.reparent(_workspace.preview); _preview_host.custom_minimum_size.x = 0
	_preview_host.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_main_content.hide()
	_workspace.set_sections(["Stats & Economy", "Art & Models", "Identity & Keywords", "Attack / Primary Ability", "Defense Ability", "Passive Ability", "Review & Compare"])
	_workspace.sections.use_custom_popup = true
	_workspace.sections.prefer_selected_match = true
	_workspace.sections.arrows_open_popup = false
	_workspace.sections.popup_opened.connect(_push_highlight_suppress)
	_workspace.sections.popup_closed.connect(_pop_highlight_suppress)
	_workspace.section_selected.connect(_select_workspace_section)
	UIThemeMgr.theme_changed.connect(func(context_id: StringName) -> void:
		if context_id == &"tcg_menu": _style_category_selector.call_deferred())
	_workspace.save_requested.connect(_on_save_pressed)
	_workspace.back_requested.connect(_request_editor_close)
	_select_workspace_section(EditMode.IDENTITY)
	var extra := _add_foldout_group(_mode_stats.get_child(0), "Targeting & card parameters")
	for spec in [["spawn_point_cost", "Spawn points (0 = legacy)", 0, 5], ["doubloon_cost", "Purchase cost", 0, 99999], ["splash_radius", "Card Splash radius", 0, 8], ["splash_decay", "Card Splash decay", 0, 99]]:
		var field := SpinBox.new(); field.min_value = spec[2]; field.max_value = spec[3]
		_extra_fields[spec[0]] = field
		field.value_changed.connect(func(value: float) -> void: if not _populating_form: _preview_definition.set(spec[0], int(value)))
		extra.add_child(_make_labeled_row(spec[1], field))
	var target := preload("res://shared/ui/editor_asset_choice.gd").new()
	for key in Constants.SpecialTarget.keys(): target.add_item(key.capitalize())
	_extra_fields.special_target_type = target
	target.item_selected.connect(func(index: int) -> void: if not _populating_form: _preview_definition.special_target_type = index)
	extra.add_child(_make_labeled_row("Special targeting", target))
	for spec in [["companion_partner_ids", "Companion card IDs (comma separated)"], ["unlock_source", "Unlock source ID"], ["original_csv_id", "Source reference"]]:
		var field := LineEdit.new(); _extra_fields[spec[0]] = field
		field.text_changed.connect(func(value: String) -> void:
			if _populating_form: return
			if spec[0] == "companion_partner_ids":
				var ids: Array[StringName] = []
				for entry in value.split(",", false):
					if not entry.strip_edges().is_empty(): ids.append(StringName(entry.strip_edges()))
				_preview_definition.companion_partner_ids = ids
			else: _preview_definition.set(spec[0], value))
		extra.add_child(_make_labeled_row(spec[1], field))
	_load_extra_fields()

func _select_workspace_section(mode: int) -> void:
	_show_edit_mode(mode)
	_active_region = [&"stats", &"art", &"name", &"atk", &"def", &"passive", &""][mode]
	_apply_region_highlight.call_deferred()


func _load_extra_fields() -> void:
	for key in _extra_fields:
		var field: Control = _extra_fields[key]
		if field is SpinBox: field.set_value_no_signal(_preview_definition.get(key))
		elif field is OptionButton: field.select(int(_preview_definition.get(key)))
		elif field is LineEdit: field.text = ", ".join(_preview_definition.companion_partner_ids) if key == "companion_partner_ids" else str(_preview_definition.get(key))

func _editor_snapshot() -> String:
	return JSON.stringify(CustomCardCodec.definition_to_json(_preview_definition, "draft")) + str(_selected_art_id)
func _remember_editor_snapshot() -> void:
	_editor_saved_snapshot = _editor_snapshot()
func _request_editor_close() -> void:
	if _editor_saved_snapshot == _editor_snapshot(): back_requested.emit(); return
	var dialog := StyledConfirmDialog.new()
	dialog.setup("UNSAVED CARD", "Discard unsaved card changes?", "DISCARD", "KEEP EDITING")
	dialog.confirmed.connect(func() -> void: dialog.queue_free(); back_requested.emit())
	dialog.canceled.connect(dialog.queue_free); add_child(dialog); dialog.popup()

func _confirm_editor_replace(action: Callable) -> void:
	if _editor_saved_snapshot == _editor_snapshot(): action.call(); _remember_editor_snapshot.call_deferred(); return
	var dialog := StyledConfirmDialog.new()
	dialog.setup("UNSAVED CARD", "Discard unsaved card changes?", "DISCARD", "KEEP EDITING")
	dialog.confirmed.connect(func() -> void: dialog.queue_free(); action.call(); _remember_editor_snapshot.call_deferred())
	dialog.canceled.connect(dialog.queue_free); add_child(dialog); dialog.popup()

func _layout_asset_panes() -> void:
	if _asset_browser_scroll == null or _box_2d == null or _box_3d == null: return
	var compact := _edit_host.size.x < 760 or _edit_host.size.y < 500
	_asset_frame_scroll.visible = not compact or _asset_frame_requested
	_asset_browser_scroll.visible = not compact or not _asset_frame_requested
	_box_2d.visible = not compact or _asset_mode == 0
	_box_3d.visible = not compact or _asset_mode == 1
	if _turntable_viewer != null:
		_turntable_viewer.set_active(_edit_mode == EditMode.ASSETS and _asset_frame_scroll.visible and _box_3d.visible, _asset_mode == 1)

func _particle_preview_choice(choice: OptionButton, data: Dictionary, impact: bool) -> Control:
	return preload("res://shared/ui/editor_particle_preview.gd").wrap(choice,func() -> Dictionary:
		var id:=_selected_named_choice(choice)
		if id==&"":
			id=ElementParticleDefaults.impact_for(data.element.get_selected_id()) if impact else ElementParticleDefaults.tracer_for(data.element.get_selected_id())
		var preset=ParticlePresetLibrary.load_by_id(str(id),&"core") if id not in [&"",&"__none__"] else null
		if preset!=null:
			preset=preset.duplicate(true)
			if preset.inherit_element_color:
				preset.base_color=Constants.ELEMENT_COLORS.get(data.element.get_selected_id(),Color.WHITE)
				preset.palette_colors=PackedColorArray([preset.base_color])
			if not impact and data.has("beam_controls"):preload("res://shared/vfx/beam_parameters.gd").apply(preset,data.beam_controls.values())
		return {"id":id,"label":choice.get_item_text(choice.selected),"preset":preset})
