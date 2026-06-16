## EIMatchController — the Empire Icon match: builds a nested SubViewport (own_world_3d) holding
## the 3D field + RTSCameraRig, draws the HUD over it, and routes all RTS input (box-select,
## right-click commands, building placement, god abilities on 1–8). Reports match_finished.
##
## The scene tree is built in code (the editor isn't available to author a complex .tscn safely),
## so ei_match.tscn is just a bare Control with this script attached.
class_name EIMatchController
extends Control

signal match_finished(map_id: StringName, won: bool)

## Height of the shared combat-log top bar; the resource-readout strip sits just below it.
const COMBAT_LOG_BAR_HEIGHT: float = 34.0

## Thick bottom command bar geometry. The bar is split into three EQUAL-WIDTH sections (build grid /
## center cluster / god abilities), each filling the bar's full height; their buttons stretch to fill.
const BOTTOM_BAR_HEIGHT: float = 168.0
## Inner padding inside each of the three bottom-bar sections.
const SECTION_PAD: float = 8.0
## Build-button layout: the building image hugs the LEFT (anchor_right fraction of the button width),
## leaving the right side for the top-right hotkey badge and — beneath it — the per-resource cost.
const BUILD_IMG_RIGHT_ANCHOR: float = 0.60
## Where the cost block starts horizontally (left anchor) and how far down it begins (clears the badge).
const BUILD_COST_LEFT_ANCHOR: float = 0.55
const BUILD_COST_TOP_OFFSET: float = 20.0
## Ability-button layout: the FULL widescreen card art hugs the RIGHT (this is its left anchor), leaving
## the top-left for the enlarged hotkey number.
const ABILITY_ART_LEFT_ANCHOR: float = 0.30
## Font size of the god-ability hotkey number (top-left) — larger than the build buttons' ⇧ badges.
const ABILITY_NUM_FONT: int = 19
## Player profile picture (center): fills the bar height; this is its (square-ish) width, plus the
## height of the translucent name strip along its bottom.
const PROFILE_WIDTH: float = 150.0
const PROFILE_NAME_H: float = 26.0
## Equal minimum width for the two columns flanking the profile picture (resource table on the left,
## research / level-up buttons on the right). Forcing them equal — and wider than either's content —
## keeps the fixed-width profile picture at the EXACT center of the section (== the screen center).
## Both flanking panels EXPAND to fill their column, so they reach out to the build / ability clusters
## with no awkward gap on either side of the center cluster.
const CENTER_SIDE_W: float = 170.0
## Rarity-tinted borders, recolored to the civilization tier's rarity color as the command center
## levels up (common = copper, odd = silver, rare = gold, exotic = purple). The profile picture, the
## resource table, and the research / level-up panel all carry the SAME thick border.
const PROFILE_BORDER_W: int = 4
const RARITY_PANEL_BORDER_W: int = 4
## Resource-readout font size (the 5-row table flanking the profile picture). Slightly larger than the
## default body text so the stockpile reads at a glance.
const RES_FONT_SIZE: int = 18
## Height of the translucent name strip along the BOTTOM of a build / ability button (the button name
## spans the full width there, with the picture filling the space above it).
const BTN_NAME_STRIP_H: float = 18.0

## Bottom-bar building grid in row-major order (2 rows × 4). The 8th cell is the IDLE finder folded
## into the grid (id &"_idle"), not a placeable building. `badge` is the corner hotkey label; the
## matching keycode (pressed with SHIFT held, so it never collides with the camera's WASD/Q/E or the
## 1–8 ability keys) is resolved by _grid_hotkey().
##   Row 1: Command Center (⇧Q), House (⇧W), Camp (⇧E), Farm (⇧R)
##   Row 2: Barracks (⇧A), Dock (⇧S), Outpost (⇧D), IDLE (⇧F)
const BUILDING_GRID: Array[Dictionary] = [
	{"id": &"command_center", "badge": "⇧Q"},
	{"id": &"tent",           "badge": "⇧W"},
	{"id": &"camp",           "badge": "⇧E"},
	{"id": &"farm",           "badge": "⇧R"},
	{"id": &"barracks",       "badge": "⇧A"},
	{"id": &"dock",           "badge": "⇧S"},
	{"id": &"outpost",        "badge": "⇧D"},
	{"id": &"_idle",          "badge": "⇧F"},
]

var config: Dictionary = {}
var map: Dictionary = {}

var _hud: Control = null
var _vp_container: SubViewportContainer = null
var _vp: SubViewport = null
## A plain full-rect STOP Control layered above the viewport but below the HUD; it catches all
## world (map) mouse input via _gui_input. See _build_viewport for why _unhandled_input failed.
var _input_catcher: Control = null
var _world: EIWorld = null
var _rig: RTSCameraRig = null
var _marquee: EIMarqueeOverlay = null

var _selection := EISelection.new()
var _placement := EIPlacement.new()
var _targeter := EIAbilityTargeter.new()
var _left_dragging: bool = false

# HUD refs
var _res_labels: Dictionary = {}   # EILibrary.ResourceKind → Label (the right-aligned VALUE cell)
var _pop_label: Label = null
## Always-on bottom-bar Research + Level Up buttons (copies of the command-center popup's), to the
## RIGHT of the profile picture. They act on the faction's DEFAULT command center (player_state().hq)
## so the player can research / advance the civ at any time without opening a popup. Refreshed live in
## _refresh_hud via the shared _update_research_button / _update_levelup_button.
var _bar_research_btn: Button = null
var _bar_research_cost: RichTextLabel = null
var _bar_levelup_btn: Button = null
var _bar_levelup_cost: RichTextLabel = null
## Player profile picture (center of the bottom bar) — a square-cropped (focus-framed) card art that
## fills the bar's full height, with a thick rarity-colored border and a translucent name strip along
## its bottom (inspired by the Icons & Minions IdentitySquare). Set once from ProfileMgr.
var _profile_pic: TextureRect = null
var _profile_panel_style: StyleBoxFlat = null
var _profile_name_label: Label = null
var _profile_applied: bool = false
## Rarity-tinted border styleboxes recolored to the civ tier as the command center levels up: the thick
## profile border, and the thin borders around the resource table + the research/level-up buttons.
## `_border_tier` caches the last applied tier so the recolor only runs on a change.
var _profile_border_style: StyleBoxFlat = null
var _res_panel_style: StyleBoxFlat = null
var _info_panel_style: StyleBoxFlat = null
var _border_tier: int = -1
## Idle Villager button (far bottom-left of the bottom bar): a big square button reading "IDLE: N";
## click jumps the camera+selection to the nearest idle villager (Spawn Villager is in the CC popup).
var _idle_btn: Button = null
var _idle_cycle: int = 0
## Command-center popup's Level Up + Research controls (refreshed live while the popup is open so the
## CC's Spawn/Research/Level Up stay mutually exclusive — one CC task / progress bar at a time).
var _cc_levelup_btn: Button = null
var _cc_levelup_cost: RichTextLabel = null
var _cc_research_btn: Button = null
var _cc_research_cost: RichTextLabel = null
## Ability-bar entries {button, name_label, slot} so each special's card art + name refresh after setup.
var _ability_entries: Array[Dictionary] = []
var _status_label: Label = null
var _end_overlay: Control = null
## Shared in-match top bar + combat log (elapsed-time stamps, Exit button, chat + DevCheats console).
var _combat_log: CombatLogController = null
## Persistent cost labels (bottom-bar build buttons), each {label: RichTextLabel, cost: Callable() ->
## Dictionary}. Refreshed by _refresh_costs: each resource component is tinted green (affordable) or
## red (not). The label lives INSIDE its button, anchored to the bottom (see _make_building_cell).
var _cost_rows: Array[Dictionary] = []
## Transient cost labels inside the open building/ship popup (spawn / summon / level-up / ship costs),
## each {label: RichTextLabel, cost: Dictionary}. Rebuilt with the popup; refreshed per-resource each
## tick so affordability colors track the stockpile live. Cleared on rebuild / close.
var _panel_cost_labels: Array[Dictionary] = []
## Build-bar entries {def: EIBuildingDef, button: Button} so faction-themed names refresh after setup.
var _build_entries: Array[Dictionary] = []
## Hidden holder for the build buttons' 3D model thumbnails (off-screen SubViewports whose
## ViewportTexture is each button's icon — see _refresh_build_names). Parked here, not under the
## buttons, so the SubViewports render reliably (mirrors build_mode_controller's _thumb_root).
var _thumb_root: Node = null
## Resolved building display images, cached per building id, so the bottom-bar build button and the
## hover details popup share ONE texture (incl. a live isometric 3D ViewportTexture) — see
## _building_button_texture.
var _building_img_cache: Dictionary = {}
## Hover / selection preview panel (unit / resource / building info under the cursor). Doubles as the
## left-click popup: clicking a unit or resource PINS it to that entity (_pinned_entity) until the
## unit is deselected / the resource is clicked away. Carries the asset's portrait in its top-left.
var _hover_panel: PanelContainer = null
var _hover_portrait: TextureRect = null
## The entity the portrait texture was last built for, so the per-frame text refresh doesn't rebuild
## the (atlas-cropped) portrait every tick — only when the previewed entity actually changes.
var _hover_portrait_for = null
var _hover_title: Label = null
var _hover_body: Label = null
var _hover_entity = null
## When set, the preview panel is PINNED to this entity (a single-selected unit or a clicked resource)
## and stays shown — locked beside the entity, not following the cursor — until it is deselected /
## cleared. null = ordinary transient hover. (Buildings/ships use their own action popups instead.)
var _pinned_entity = null
## Cursor-following details popup for a HOVERED bottom-bar build button (full building stats). Lazily
## created; shown on the button's mouse_entered, hidden on mouse_exited.
var _btn_detail_panel: PanelContainer = null
var _btn_detail_box: VBoxContainer = null
## Cached solid-color portrait swatches for resource nodes / guild fallbacks (keyed by a small int).
var _swatch_cache: Dictionary = {}
## The building currently showing its faction-colored perimeter border because the cursor is over it
## (null when none). Cleared/reassigned by _set_hover_perimeter; bypassed while placing (all show then).
var _perimeter_hover = null  # EIBuilding
## Building command popup (garrison roster / barracks summon+upgrade / CC spawn), opened by
## left-clicking a friendly building. _panel_sig caches its state so it only rebuilds on change.
var _building_panel: PanelContainer = null
var _panel_building = null  # EIBuilding
## When the popup is a selected ship (EIUnit, is_ship) instead of a building.
var _panel_ship = null      # EIUnit
## Live "Fish: n/cap" label inside the ship popup (refreshed without a full rebuild).
var _ship_fish_label: Label = null
## The Fish toggle button in the ship popup, refreshed live (greyed until the spot is free, then green).
var _ship_fish_btn: Button = null
var _panel_sig: String = ""
## Cost-bearing buttons in the open panel, refreshed for affordability each tick: {button, cost}.
var _panel_actions: Array = []
## Red placement-ghost error text ("Cannot build on water", "Insufficient resources", …).
var _place_error: Label = null
## Last known world-mouse position (HUD space) for live hover/placement refresh between motion events.
var _last_mouse_local: Vector2 = Vector2.ZERO
## True once the match is decided (set when the end overlay is shown) so ESC at the end screen
## returns to the menu with the correct result rather than reporting a fresh forfeit.
var _ended_won: bool = false
## The in-match pause menu (Resume / Exit Skirmish), shown on ESC. Non-null while paused.
var _pause_overlay: Control = null
var _hud_dirty_t: float = 0.0
## The loading veil shown while the world streams in; exit is blocked while _building is true.
var _loading_veil: EILoadingVeil = null
var _building: bool = false


# ---------------------------------------------------------------------------
# Build
# ---------------------------------------------------------------------------

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)
	_build_viewport()
	_build_hud()


func _build_viewport() -> void:
	_vp_container = SubViewportContainer.new()
	_vp_container.stretch = true
	_vp_container.mouse_filter = Control.MOUSE_FILTER_IGNORE  # rendering only; input is caught below
	_vp_container.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(_vp_container)

	_vp = SubViewport.new()
	_vp.own_world_3d = true
	_vp.handle_input_locally = false
	_vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_vp_container.add_child(_vp)

	# A plain Control on top of the viewport (and BELOW the HUD, which is added after this) catches
	# every world click via _gui_input — the exact pattern TDField uses. The original code routed
	# world input through _unhandled_input, but this match runs under EIMainController, a
	# PanelContainer whose default STOP mouse_filter swallowed the click as GUI input before it could
	# ever become "unhandled" — so map clicks never reached the controller (HUD buttons worked only
	# because they are STOP Controls that handle their own clicks). A STOP catcher grabs the click
	# deterministically, regardless of the nested-SubViewport input quirks; the HUD (IGNORE) and its
	# buttons (STOP) sit above it, so buttons still win their own clicks and only true map clicks fall
	# through to here.
	_input_catcher = Control.new()
	_input_catcher.mouse_filter = Control.MOUSE_FILTER_STOP
	_input_catcher.set_anchors_preset(Control.PRESET_FULL_RECT)
	_input_catcher.gui_input.connect(_on_world_gui_input)
	add_child(_input_catcher)


## Called by EIMainController after instantiation (mirrors TD's battle setup contract).
func setup(cfg: Dictionary) -> void:
	config = cfg
	map = EILibrary.get_map(StringName(cfg.get("map_id", &"ei_m1_twin_harbors")))
	if map.is_empty():
		map = EILibrary.maps()[0]

	_world = EIWorld.new()
	_vp.add_child(_world)
	_rig = RTSCameraRig.new()
	_rig.self_drive = true
	# Hold SHIFT to free WASD/Q/E for the bottom-bar building hotkeys (Shift+key) without the camera
	# also panning/rotating on those keys.
	_rig.suspend_keys_on_shift = true
	_vp.add_child(_rig)

	_world.match_over.connect(_on_match_over)

	# Build the world behind a loading veil. The world's resource scatter is planned on a background
	# thread and instantiated across frames, so the veil's spinner animates instead of freezing.
	# Exit is blocked (handle_back is a no-op) while _building, so the world can't be torn down
	# out from under the still-running build.
	_building = true
	_loading_veil = EILoadingVeil.new()
	add_child(_loading_veil)
	await _loading_veil.fade_in()
	await _world.build_match(
		map,
		int(cfg.get("player_faction", Constants.GuildFaction.IMPERIAL_LEGION)),
		int(cfg.get("enemy_faction", Constants.GuildFaction.SHADOW_LEGION)),
		cfg.get("hero_deck", []),
		int(cfg.get("ai_personality", Constants.AIPersonalityMode.ATTRITION)))

	_rig.bounds_half = _world.half_size
	# hq is the untyped EIBuilding cross-reference on EIFactionState (see `var hq = null`
	# there); use `=` rather than `:=` so the type isn't inferred from an untyped value.
	var hq = _world.player_state().hq
	if hq != null:
		_rig.set_focus(hq.global_position)
	_refresh_hud()

	# Keep _building true through the reveal so the match can't be exited (and freed) mid fade-out,
	# which would resume this coroutine on a freed node. Cleared once the veil is gone.
	await _loading_veil.fade_out()
	_loading_veil.queue_free()
	_loading_veil = null
	_building = false


# ---------------------------------------------------------------------------
# HUD
# ---------------------------------------------------------------------------

func _build_hud() -> void:
	var hud := Control.new()
	hud.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(hud)
	_hud = hud

	# Shared top bar + combat log across the very top: elapsed-time-stamped event log, chat + the
	# Empire-Icon-filtered DevCheats console, and the always-present Exit (X) that opens the same
	# pause / quit prompt as Esc (routed through handle_back). Created first; the resource readout
	# sits on its own strip just below it.
	_combat_log = CombatLogController.new()
	_combat_log.time_mode = CombatLogController.TimeMode.ELAPSED
	_combat_log.game_context = DevCheats.Game.EMPIRE_ICON
	_combat_log.anchor_left = 0.0
	_combat_log.anchor_right = 1.0
	_combat_log.anchor_top = 0.0
	_combat_log.anchor_bottom = 0.0
	_combat_log.offset_left = 0.0
	_combat_log.offset_right = 0.0
	_combat_log.offset_top = 0.0
	_combat_log.offset_bottom = COMBAT_LOG_BAR_HEIGHT
	_combat_log.exit_requested.connect(func() -> void: handle_back())
	_combat_log.command_submitted.connect(_on_combat_log_command)
	hud.add_child(_combat_log)

	# Thick bottom command bar spanning the full width. Left → right it carries: the building buttons
	# (two rows of four, the IDLE finder folded into the 8th slot) on the FAR LEFT; the player's
	# profile picture in the CENTER, flanked by the resource readout (left) and Pop / Tier / Research /
	# Level Up (right); and the god-ability buttons on the FAR RIGHT. Added before those clusters so it
	# sits behind them.
	var bottom_bar := ColorRect.new()
	bottom_bar.color = Color(0.0, 0.0, 0.0, 0.42)
	bottom_bar.anchor_left = 0.0
	bottom_bar.anchor_right = 1.0
	bottom_bar.anchor_top = 1.0
	bottom_bar.anchor_bottom = 1.0
	bottom_bar.offset_top = -BOTTOM_BAR_HEIGHT
	bottom_bar.offset_bottom = 0.0
	bottom_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud.add_child(bottom_bar)

	# Hidden holder for the build buttons' 3D model thumbnails (off-screen SubViewports). Their
	# ViewportTextures become the button icons; parking the viewports here (not under the buttons)
	# keeps them rendering reliably (mirrors build_mode_controller's _thumb_root).
	_thumb_root = Node.new()
	_thumb_root.name = "BuildThumbnails"
	hud.add_child(_thumb_root)

	# The bar is divided into THREE EQUAL-WIDTH sections (each a third of the screen) that fill the bar's
	# full height: build grid (left), center cluster (middle), god abilities (right). An HBox pinned over
	# the bottom bar gives the equal thirds; each section is a padded container its content stretches into.
	var sections := HBoxContainer.new()
	sections.anchor_left = 0.0
	sections.anchor_right = 1.0
	sections.anchor_top = 1.0
	sections.anchor_bottom = 1.0
	sections.offset_top = -BOTTOM_BAR_HEIGHT
	sections.offset_bottom = 0.0
	sections.offset_left = 0.0
	sections.offset_right = 0.0
	sections.add_theme_constant_override("separation", 0)
	sections.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hud.add_child(sections)
	var left_section := _make_bottom_section()
	var center_section := _make_bottom_section()
	var right_section := _make_bottom_section()
	sections.add_child(left_section)
	sections.add_child(center_section)
	sections.add_child(right_section)

	_build_building_grid(left_section)
	_build_center_cluster(center_section)
	_build_ability_bar(right_section)

	_status_label = _make_label("")
	_status_label.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_status_label.position = Vector2(-100, COMBAT_LOG_BAR_HEIGHT + 44.0)
	hud.add_child(_status_label)

	_build_hover_panel(hud)

	# Placement-ghost error text that follows the cursor (only while an invalid build is armed).
	_place_error = _make_label("")
	_place_error.add_theme_color_override("font_color", Color(1.0, 0.4, 0.35))
	_place_error.add_theme_font_size_override("font_size", 15)
	_place_error.visible = false
	hud.add_child(_place_error)

	# (The match title and the top-right Exit button now live on the shared combat-log top bar created
	# above; its X routes through handle_back() to the same Resume / Exit Skirmish pause prompt.)

	_marquee = EIMarqueeOverlay.new()
	add_child(_marquee)

	# Attach the combat log's expandable panel over the match and open it with a start line.
	_combat_log.attach_overlay(self, COMBAT_LOG_BAR_HEIGHT)
	_combat_log.add_event("Skirmish started.", "normal", "match")


# ---------------------------------------------------------------------------
# Bottom-bar clusters: building grid (far left) · center cluster · ability bar (far right)
# Each lives in one of three EQUAL-WIDTH sections that fill the bar's full height.
# ---------------------------------------------------------------------------

## One of the three equal-width bottom-bar sections: a padded container that fills exactly a third of
## the bar width and its full height, so its content (build grid / center cluster / ability grid)
## stretches into the same footprint on the left, center, and right.
func _make_bottom_section() -> MarginContainer:
	var m := MarginContainer.new()
	m.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	m.size_flags_vertical = Control.SIZE_EXPAND_FILL
	m.size_flags_stretch_ratio = 1.0
	m.add_theme_constant_override("margin_left", int(SECTION_PAD))
	m.add_theme_constant_override("margin_right", int(SECTION_PAD))
	m.add_theme_constant_override("margin_top", int(SECTION_PAD))
	m.add_theme_constant_override("margin_bottom", int(SECTION_PAD))
	m.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return m


## Shared bottom name strip for a build / ability button: a full-width translucent dark strip along the
## button's bottom edge with a centered, clipped name label (returned for the caller to fill).
func _add_btn_name_strip(content: Control) -> Label:
	var strip := PanelContainer.new()
	strip.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	strip.offset_top = -BTN_NAME_STRIP_H
	strip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var strip_style := StyleBoxFlat.new()
	strip_style.bg_color = Color(0.0, 0.0, 0.0, 0.5)
	strip_style.set_content_margin_all(1)
	strip.add_theme_stylebox_override("panel", strip_style)
	content.add_child(strip)
	var name_label := Label.new()
	name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	name_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	name_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	name_label.clip_text = true
	name_label.add_theme_font_size_override("font_size", 12)
	name_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	strip.add_child(name_label)
	return name_label


## A building button's contents: the building image anchored to the LEFT of the button, the faction-
## resolved name along the bottom strip, and the per-resource cost floating at the TOP-RIGHT BENEATH the
## hotkey badge (one resource per line, right-aligned, filled by _refresh_costs). The hotkey badge itself
## is added separately at the top-right by _add_hotkey_badge. Returns icon + name label + cost label.
func _make_building_btn_content(b: Button) -> Dictionary:
	var content := Control.new()
	content.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	content.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(content)

	# Building image: hugs the LEFT of the button (left region), above the bottom name strip.
	var icon := TextureRect.new()
	icon.anchor_left = 0.0
	icon.anchor_top = 0.0
	icon.anchor_right = BUILD_IMG_RIGHT_ANCHOR
	icon.anchor_bottom = 1.0
	icon.offset_left = 3.0
	icon.offset_top = 3.0
	icon.offset_right = -1.0
	icon.offset_bottom = -BTN_NAME_STRIP_H
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	content.add_child(icon)

	var name_label := _add_btn_name_strip(content)

	# Per-resource cost floating at the TOP-RIGHT, one resource per line, right-aligned (filled by
	# _refresh_costs) — pushed down so it sits BENEATH the top-right hotkey badge. A dark outline keeps
	# the colored numbers legible over the image behind them.
	var cost_label := RichTextLabel.new()
	cost_label.bbcode_enabled = true
	cost_label.fit_content = false
	cost_label.scroll_active = false
	cost_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	cost_label.add_theme_font_size_override("normal_font_size", 10)
	cost_label.add_theme_constant_override("outline_size", 3)
	cost_label.add_theme_color_override("font_outline_color", Color(0.0, 0.0, 0.0, 0.9))
	cost_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	cost_label.anchor_left = BUILD_COST_LEFT_ANCHOR
	cost_label.anchor_right = 1.0
	cost_label.anchor_top = 0.0
	cost_label.anchor_bottom = 1.0
	cost_label.offset_left = 0.0
	cost_label.offset_top = BUILD_COST_TOP_OFFSET
	cost_label.offset_right = -3.0
	cost_label.offset_bottom = -BTN_NAME_STRIP_H
	content.add_child(cost_label)

	return {"icon": icon, "name_label": name_label, "cost_label": cost_label}


## A god-ability button's contents: the FULL widescreen card art anchored to the RIGHT of the button
## (the whole landscape image — NOT a square crop), with the special name along the bottom strip. The
## enlarged hotkey number (top-left) and the cooldown overlay are added separately. Returns the icon, the
## name label, and the content wrapper (whose modulate is dimmed for locked slots).
func _make_ability_btn_content(b: Button) -> Dictionary:
	var content := Control.new()
	content.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	content.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(content)

	# Full widescreen card art: hugs the RIGHT of the button (right region), above the bottom name strip.
	var icon := TextureRect.new()
	icon.anchor_left = ABILITY_ART_LEFT_ANCHOR
	icon.anchor_top = 0.0
	icon.anchor_right = 1.0
	icon.anchor_bottom = 1.0
	icon.offset_left = 0.0
	icon.offset_top = 3.0
	icon.offset_right = -3.0
	icon.offset_bottom = -BTN_NAME_STRIP_H
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	content.add_child(icon)

	var name_label := _add_btn_name_strip(content)
	return {"icon": icon, "name_label": name_label, "content": content}


## The building buttons: two rows of four buttons filling the LEFT section. Each has its building image
## anchored LEFT, the faction-resolved name along the bottom, a ⇧-hotkey badge top-right, and the
## per-resource cost beneath that badge; the buttons stretch to fill the section. The 8th slot is the IDLE
## finder.
func _build_building_grid(parent: Control) -> void:
	var grid := GridContainer.new()
	grid.columns = 4
	grid.add_theme_constant_override("h_separation", 6)
	grid.add_theme_constant_override("v_separation", 6)
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.size_flags_vertical = Control.SIZE_EXPAND_FILL
	grid.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(grid)
	for spec: Dictionary in BUILDING_GRID:
		if spec["id"] == &"_idle":
			grid.add_child(_make_idle_cell(spec["badge"]))
		else:
			grid.add_child(_make_building_cell(spec))


## The keycode for a building-grid slot's SHIFT-hotkey (KEY_NONE if unmapped).
func _grid_hotkey(id: StringName) -> int:
	match id:
		&"command_center": return KEY_Q
		&"tent": return KEY_W
		&"camp": return KEY_E
		&"farm": return KEY_R
		&"barracks": return KEY_A
		&"dock": return KEY_S
		&"outpost": return KEY_D
		&"_idle": return KEY_F
		_: return KEY_NONE


## One building cell: a stretching button with the building image (the 2D profile picture if the Faction
## Editor set one, else the 3D model thumbnail filled in by _refresh_build_names, else the procedural
## pictograph) anchored to its LEFT, the faction-resolved name along the bottom edge, a SHIFT-hotkey
## badge at the TOP-RIGHT, and the per-resource cost floating just BENEATH that badge (one line per
## resource). Hovering pops the details.
func _make_building_cell(spec: Dictionary) -> Control:
	var def: EIBuildingDef = EILibrary.building_def(spec["id"])
	var b := Button.new()
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.size_flags_vertical = Control.SIZE_EXPAND_FILL
	b.mouse_filter = Control.MOUSE_FILTER_STOP
	b.clip_contents = true
	b.pressed.connect(_arm_building.bind(def))
	# Image hugs the left; the faction-resolved name spans the bottom strip (set initially to the generic
	# name, re-resolved by _refresh_build_names); the per-resource cost floats top-right beneath the hotkey
	# badge, one line per resource, each component green/red by affordability (filled by _refresh_costs).
	var parts := _make_building_btn_content(b)
	var icon: TextureRect = parts["icon"]
	var name_lbl: Label = parts["name_label"]
	name_lbl.text = def.display_name
	var cost: RichTextLabel = parts["cost_label"]
	_cost_rows.append({"label": cost, "cost": (func() -> Dictionary: return def.cost), "multiline": true})
	_add_hotkey_badge(b, spec["badge"], true)
	# Hovering the button opens a popup with the building's full details + stats.
	b.mouse_entered.connect(_show_build_detail.bind(def, b))
	b.mouse_exited.connect(_hide_build_detail)
	_build_entries.append({"def": def, "button": b, "icon": icon, "name_label": name_lbl})
	return b


## The IDLE villager finder, folded into the building grid's 8th slot: a stretching button reading
## "IDLE: N" (jumps the camera + selection to the nearest idle villager), with a ⇧F hotkey badge.
func _make_idle_cell(badge: String) -> Control:
	_idle_btn = Button.new()
	_idle_btn.text = "IDLE: 0"
	_idle_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_idle_btn.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_idle_btn.mouse_filter = Control.MOUSE_FILTER_STOP
	_idle_btn.add_theme_font_size_override("font_size", 14)
	_idle_btn.clip_text = true
	_idle_btn.pressed.connect(_on_idle_villager_pressed)
	_add_hotkey_badge(_idle_btn, badge, true)
	return _idle_btn


## Pin a hotkey badge ("⇧Q" / "1") to a button corner. `top_right` puts it at the top-right (the build
## buttons, so it clears the left-anchored image and sits above the cost); otherwise top-left (the god
## abilities, with an enlarged number). Mouse-transparent and added on top so it stays legible.
func _add_hotkey_badge(btn: Button, text: String, top_right: bool = false, font_size: int = 11) -> void:
	var badge := Label.new()
	badge.text = text
	badge.add_theme_font_size_override("font_size", font_size)
	badge.add_theme_color_override("font_color", Color(1.0, 0.96, 0.7))
	badge.add_theme_color_override("font_outline_color", Color(0.0, 0.0, 0.0, 0.95))
	badge.add_theme_constant_override("outline_size", 4)
	badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if top_right:
		badge.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		badge.set_anchors_preset(Control.PRESET_TOP_RIGHT)
		badge.offset_left = -46.0
		badge.offset_right = -3.0
		badge.offset_top = 1.0
		badge.offset_bottom = 20.0
	else:
		badge.set_anchors_preset(Control.PRESET_TOP_LEFT)
		badge.position = Vector2(3.0, 1.0)
	btn.add_child(badge)


## The center cluster, filling the CENTER section: a resource TABLE (left of the picture) · the player
## profile picture · the Research / Level Up buttons (right of the picture). The flanking columns are
## EQUAL-WIDTH expanders and the picture is a fixed width, so the picture sits at the EXACT screen
## center; the two flanking panels FILL those columns so they reach the build / ability clusters with no
## awkward gap on either side.
func _build_center_cluster(parent: Control) -> void:
	var box := HBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(box)

	# Resource table — FILLS its (equal-width, expanding) wrapper so it reaches out to the build cluster.
	var left_wrap := HBoxContainer.new()
	left_wrap.alignment = BoxContainer.ALIGNMENT_END
	left_wrap.custom_minimum_size = Vector2(CENTER_SIDE_W, 0)
	left_wrap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left_wrap.size_flags_vertical = Control.SIZE_EXPAND_FILL
	left_wrap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(left_wrap)
	left_wrap.add_child(_build_resource_table())

	# Profile picture (fixed width) — dead center of the section, i.e. the exact center of the screen.
	box.add_child(_build_profile_pic())

	# Research / Level Up panel — FILLS its (equal-width, expanding) wrapper so it reaches out to the
	# ability cluster. The two wraps share CENTER_SIDE_W as their minimum, so they stay equal width and the
	# picture stays centered.
	var right_wrap := HBoxContainer.new()
	right_wrap.alignment = BoxContainer.ALIGNMENT_BEGIN
	right_wrap.custom_minimum_size = Vector2(CENTER_SIDE_W, 0)
	right_wrap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right_wrap.size_flags_vertical = Control.SIZE_EXPAND_FILL
	right_wrap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(right_wrap)
	right_wrap.add_child(_build_info_buttons())


## A thin rarity-tinted stylebox over a translucent dark fill, recolored to the civ tier by
## _update_rarity_borders. Used for the resource-table and info-button borders (the profile picture
## builds its own thicker variant in _build_profile_pic).
func _make_rarity_panel_style(width: int) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.0, 0.0, 0.0, 0.30)
	sb.set_corner_radius_all(4)
	sb.set_border_width_all(width)
	sb.border_color = Constants.RARITY_COLORS.get(Constants.Rarity.COMMON, Color.WHITE)
	sb.set_content_margin_all(6)
	return sb


## The resource readout, formatted as a TABLE (name | value) so the numbers line up in a right-aligned
## column; Pop sits in the last row under Metal. The panel EXPANDS to fill the section width (carrying a
## thick rarity-colored border), and the 5 rows EXPAND to fill the bar's full height at an enlarged font.
func _build_resource_table() -> Control:
	var panel := PanelContainer.new()
	panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_res_panel_style = _make_rarity_panel_style(RARITY_PANEL_BORDER_W)
	panel.add_theme_stylebox_override("panel", _res_panel_style)
	# Center the compact name|value grid horizontally while it stretches to fill the bar's full height.
	var center := HBoxContainer.new()
	center.alignment = BoxContainer.ALIGNMENT_CENTER
	center.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	center.size_flags_vertical = Control.SIZE_EXPAND_FILL
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(center)
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 14)
	grid.add_theme_constant_override("v_separation", 0)
	grid.size_flags_vertical = Control.SIZE_EXPAND_FILL
	grid.mouse_filter = Control.MOUSE_FILTER_IGNORE
	center.add_child(grid)
	for res: int in EILibrary.ALL_RESOURCES:
		grid.add_child(_make_res_cell(EILibrary.RESOURCE_NAMES[res], EILibrary.RESOURCE_COLORS[res], false))
		var val_lbl := _make_res_cell("0", EILibrary.RESOURCE_COLORS[res], true)
		grid.add_child(val_lbl)
		_res_labels[res] = val_lbl
	# Pop row (under Metal), in the same two columns so its number lines up with the resource values.
	grid.add_child(_make_res_cell("Pop", Color(0.88, 0.9, 0.95), false))
	_pop_label = _make_res_cell("0/0", Color(0.88, 0.9, 0.95), true)
	grid.add_child(_pop_label)
	return panel


## One resource-table cell: a left-aligned name or a right-aligned value, in the resource's color at the
## enlarged table font. Every cell EXPANDS vertically so the grid's 5 rows spread to fill the bar height.
func _make_res_cell(text: String, color: Color, value: bool) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", RES_FONT_SIZE)
	l.add_theme_color_override("font_color", color)
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.size_flags_vertical = Control.SIZE_EXPAND_FILL
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if value:
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return l


## The Research / Level Up buttons (right of the picture), wrapped in a thick rarity-colored border that
## EXPANDS to fill the section width. They are copies of the command-center popup's buttons (same
## EIProgressButton overlays + queue / affordability logic), acting on the faction's DEFAULT command
## center so they work without a popup. Each button stretches to fill its half of the height and
## ENCOMPASSES its own per-resource cost caption, pinned along the button's bottom edge.
func _build_info_buttons() -> Control:
	var panel := PanelContainer.new()
	panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	_info_panel_style = _make_rarity_panel_style(RARITY_PANEL_BORDER_W)
	panel.add_theme_stylebox_override("panel", _info_panel_style)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 4)
	col.size_flags_vertical = Control.SIZE_EXPAND_FILL
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.mouse_filter = Control.MOUSE_FILTER_STOP
	panel.add_child(col)

	# Empty button text: the title is an overlay label filling the area ABOVE the bottom cost strip (so it
	# sits centered there and never overlaps the cost the button encompasses). The shared updater writes
	# the title via the button's "title_label" meta, falling back to btn.text for the popup-copy buttons.
	_bar_research_btn = _make_progress_button("", Callable(self, "_research_progress"))
	_bar_research_btn.custom_minimum_size = Vector2(120, 44)
	_bar_research_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_bar_research_btn.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_bar_research_btn.pressed.connect(func() -> void:
		_cc_research_or_queue()
		_refresh_hud())
	col.add_child(_bar_research_btn)
	_bar_research_btn.set_meta("title_label", _make_button_overlay_title(_bar_research_btn))
	_bar_research_cost = _make_button_bottom_cost(_bar_research_btn)

	_bar_levelup_btn = _make_progress_button("", Callable(self, "_levelup_progress"))
	_bar_levelup_btn.custom_minimum_size = Vector2(120, 44)
	_bar_levelup_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_bar_levelup_btn.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_bar_levelup_btn.pressed.connect(func() -> void:
		_cc_levelup_or_queue()
		_refresh_hud())
	col.add_child(_bar_levelup_btn)
	_bar_levelup_btn.set_meta("title_label", _make_button_overlay_title(_bar_levelup_btn))
	_bar_levelup_cost = _make_button_bottom_cost(_bar_levelup_btn)
	return panel


## A cost caption pinned along the BOTTOM edge of a Research / Level Up button so the button visually
## ENCOMPASSES its resource cost instead of the cost floating loose beneath it. A real (non-collapsing)
## full-width strip — a corner-anchored fit_content label can collapse outside a Container, so the rect
## is sized explicitly — at a fixed height that fits one or a wrapped two-resource line, centered.
## Returns the label for _refresh_hud to fill.
func _make_button_bottom_cost(btn: Button) -> RichTextLabel:
	var cost := _make_cost_label()
	cost.fit_content = false
	cost.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	cost.anchor_left = 0.0
	cost.anchor_right = 1.0
	cost.anchor_top = 1.0
	cost.anchor_bottom = 1.0
	cost.offset_left = 4.0
	cost.offset_right = -4.0
	cost.offset_top = -30.0
	cost.offset_bottom = -3.0
	btn.add_child(cost)
	return cost


## The title overlay for a bar Research / Level Up button: a centered label filling the button ABOVE its
## bottom cost strip, so the button text and the cost it encompasses never collide. Driven by the shared
## updater through the button's "title_label" meta. Returns the label.
func _make_button_overlay_title(btn: Button) -> Label:
	var t := Label.new()
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	t.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	t.clip_text = true
	t.add_theme_font_size_override("font_size", 15)
	t.mouse_filter = Control.MOUSE_FILTER_IGNORE
	t.anchor_left = 0.0
	t.anchor_right = 1.0
	t.anchor_top = 0.0
	t.anchor_bottom = 1.0
	t.offset_left = 4.0
	t.offset_right = -4.0
	t.offset_top = 2.0
	t.offset_bottom = -28.0
	btn.add_child(t)
	return t


## The profile-picture panel (inspired by the Icons & Minions IdentitySquare): a fixed-width column that
## FILLS the bar's full height, with a THICK rarity-colored border (recolored to the civ tier by
## _update_rarity_borders), the player's focus-cropped avatar covering the area, and a translucent black
## name strip with the player's name along its bottom. The guild color shows through as the fallback.
func _build_profile_pic() -> Control:
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(PROFILE_WIDTH, 0)
	# Fill the bar height; fixed width keeps it square-ish and (with equal-width flanks) dead center.
	panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	panel.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.clip_contents = true
	_profile_border_style = StyleBoxFlat.new()
	_profile_border_style.bg_color = Color(0.2, 0.2, 0.25)
	_profile_border_style.set_corner_radius_all(5)
	_profile_border_style.set_border_width_all(PROFILE_BORDER_W)
	_profile_border_style.border_color = Constants.RARITY_COLORS.get(Constants.Rarity.COMMON, Color.WHITE)
	panel.add_theme_stylebox_override("panel", _profile_border_style)
	# Alias kept for _apply_profile_picture's guild-fallback recolor (it recolors this panel's bg).
	_profile_panel_style = _profile_border_style

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 0)
	vbox.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(vbox)

	# Avatar fills the area above the name strip (cover-cropped so it fills without letterbox bars). Kept
	# visible with a null texture so the panel's guild-colored bg shows through as the fallback.
	_profile_pic = TextureRect.new()
	_profile_pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_profile_pic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	_profile_pic.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_profile_pic.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_profile_pic.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vbox.add_child(_profile_pic)

	# Translucent black name strip along the bottom, with the player's name centered (the IdentitySquare).
	var strip := PanelContainer.new()
	strip.custom_minimum_size = Vector2(0, PROFILE_NAME_H)
	strip.size_flags_vertical = Control.SIZE_SHRINK_END
	strip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var strip_style := StyleBoxFlat.new()
	strip_style.bg_color = Color(0.0, 0.0, 0.0, 0.55)
	strip_style.set_content_margin_all(2)
	strip.add_theme_stylebox_override("panel", strip_style)
	vbox.add_child(strip)
	_profile_name_label = Label.new()
	_profile_name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_profile_name_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_profile_name_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	_profile_name_label.clip_text = true
	_profile_name_label.add_theme_font_size_override("font_size", 14)
	_profile_name_label.add_theme_color_override("font_color", Color.WHITE)
	_profile_name_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	strip.add_child(_profile_name_label)
	return panel


## Set the profile picture + player name from ProfileMgr. The avatar is square-cropped with the card's
## authored focus — the SAME consumer as the TCG profile pics (ArtFocus.make_atlas). Recolors the
## fallback panel bg to the guild (shown through a null avatar). Called once, after the world exists.
func _apply_profile_picture() -> void:
	if _profile_panel_style != null and _world != null:
		var guild: Color = EILibrary.faction_fill_color(_world.player_faction)
		_profile_panel_style.bg_color = guild
	var pm := get_node_or_null("/root/ProfileMgr")
	if _profile_name_label != null:
		var uname: String = pm.get_username() if pm != null else ""
		_profile_name_label.text = uname if uname.strip_edges() != "" else "Player"
	if _profile_pic == null:
		return
	var tex: Texture2D = null
	if pm != null:
		var pic_id: StringName = pm.get_profile_picture()
		if pic_id != &"":
			var src: Texture2D = pm.get_picture_source_texture(pic_id)
			if src != null:
				tex = ArtFocus.make_atlas(src, pm.get_picture_focus(pic_id), 1.0)
	# Kept visible either way: with art it shows the avatar, with null the guild bg shows through.
	_profile_pic.texture = tex


## God-ability bar (1–8), filling the RIGHT section: a 2×4 grid of buttons showing each special's FULL
## widescreen CARD ART anchored to the RIGHT + name (filled in by _refresh_ability_bar), each with an
## enlarged top-left hotkey number and a cooldown overlay (grey-out + circular countdown). Buttons stretch.
func _build_ability_bar(parent: Control) -> void:
	var grid := GridContainer.new()
	grid.columns = 4
	grid.add_theme_constant_override("h_separation", 6)
	grid.add_theme_constant_override("v_separation", 6)
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.size_flags_vertical = Control.SIZE_EXPAND_FILL
	grid.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(grid)
	for i in range(EIGodAbilities.SLOT_COUNT):
		grid.add_child(_make_ability_cell(i))


## One god-ability cell: a stretching button — the special's FULL widescreen card art (filled in by
## _refresh_ability_bar) anchored to the RIGHT with its name spanning the bottom edge — plus an enlarged
## hotkey number at the TOP-LEFT and an EIAbilityCooldown overlay that greys it out + draws a circular
## countdown while the ability is on cooldown.
func _make_ability_cell(i: int) -> Control:
	var b := Button.new()
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.size_flags_vertical = Control.SIZE_EXPAND_FILL
	b.mouse_filter = Control.MOUSE_FILTER_STOP
	b.clip_contents = true
	b.pressed.connect(_arm_ability.bind(i))
	# Full widescreen card art hugs the right; the special name spans the bottom strip (filled by
	# _refresh_ability_bar).
	var parts := _make_ability_btn_content(b)
	var icon: TextureRect = parts["icon"]
	var nl: Label = parts["name_label"]
	var content: Control = parts["content"]
	# Cooldown overlay: greys the button out + a circular seconds countdown while on cooldown. Polls the
	# live faction state for this slot, so it tracks casts without per-frame wiring from _refresh_hud.
	var cd := EIAbilityCooldown.new()
	cd.remaining_source = func() -> float:
		if _world == null:
			return 0.0
		var s := _world.player_state()
		if s == null or s.god == null:
			return 0.0
		return s.god.cooldown_remaining(i)
	b.add_child(cd)
	# Enlarged hotkey number (top-left), added LAST so it stays crisp on top of the cooldown grey-out.
	_add_hotkey_badge(b, str(i + 1), false, ABILITY_NUM_FONT)
	_ability_entries.append({"button": b, "name_label": nl, "icon": icon, "content": content, "cooldown": cd, "slot": i})
	return b


## The cursor-following info panel, also used (pinned) as the left-click popup for units/resources. A
## portrait of the asset sits in the TOP-LEFT, with the title + body (HP / activity / amount) beside it.
func _build_hover_panel(hud: Control) -> void:
	_hover_panel = PanelContainer.new()
	MenuStyle.apply_popup_panel(_hover_panel)
	_hover_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hover_panel.visible = false
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hover_panel.add_child(row)
	# Asset portrait (top-left): card art for units, a pictograph for buildings, a color swatch for
	# resources — set per entity in _refresh_hover_text.
	_hover_portrait = TextureRect.new()
	_hover_portrait.custom_minimum_size = Vector2(48, 48)
	_hover_portrait.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_hover_portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_hover_portrait.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	_hover_portrait.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(_hover_portrait)
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 1)
	vb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(vb)
	_hover_title = Label.new()
	_hover_title.add_theme_font_size_override("font_size", 16)
	_hover_title.add_theme_color_override("font_color", Color(1.0, 0.95, 0.7))
	_hover_title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vb.add_child(_hover_title)
	_hover_body = Label.new()
	_hover_body.add_theme_font_size_override("font_size", 13)
	_hover_body.add_theme_color_override("font_color", Color(0.85, 0.88, 0.92))
	_hover_body.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vb.add_child(_hover_body)
	hud.add_child(_hover_panel)


func _make_label(text: String) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", 16)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


func _make_button(text: String) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(150, 30)
	b.mouse_filter = Control.MOUSE_FILTER_STOP
	return b


## A regular-sized button that paints a translucent progress bar over itself while a timed task runs
## (research / level-up / production). progress_getter returns 0..1 and should self-guard any captured
## node with is_instance_valid; source (optional) is an extra validity guard polled by the button.
func _make_progress_button(text: String, progress_getter: Callable, source: Object = null) -> EIProgressButton:
	var b := EIProgressButton.new()
	b.text = text
	b.custom_minimum_size = Vector2(150, 30)
	b.mouse_filter = Control.MOUSE_FILTER_STOP
	b.progress_source = progress_getter
	b.source_node = source
	return b


## A big square button (icon only) used for the build bar, ship-summon menu, and ability bar. When a
## progress getter is supplied it is an EIProgressButton (a translucent task bar fills across it). The
## getter is the last parameter so an inline lambda closes cleanly (it must self-guard captured nodes).
func _make_square_button(progress_getter: Callable = Callable()) -> Button:
	var b: Button = EIProgressButton.new() if progress_getter.is_valid() else Button.new()
	b.custom_minimum_size = Vector2(76, 76)
	b.mouse_filter = Control.MOUSE_FILTER_STOP
	b.expand_icon = true
	if progress_getter.is_valid():
		(b as EIProgressButton).progress_source = progress_getter
	return b


## A small centered caption (building/ship name) under a square button.
func _make_small_center_label(text: String) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", 11)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.custom_minimum_size = Vector2(78, 0)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


## Small cost caption shown under a button ("60 Food, 20 Metal"). A RichTextLabel so each resource
## component can be tinted independently — green when affordable, red when not (see _set_cost_label).
func _make_cost_label() -> RichTextLabel:
	var l := RichTextLabel.new()
	l.bbcode_enabled = true
	l.fit_content = true
	l.scroll_active = false
	l.autowrap_mode = TextServer.AUTOWRAP_OFF
	l.add_theme_font_size_override("normal_font_size", 12)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


## Per-resource cost markup: each "N Name" component is green when the economy can afford that resource,
## red when not (item 9). Empty cost → "Free". Stable FOOD→WOOD→STONE→METAL order.
func _cost_markup(cost: Dictionary, eco: EIEconomy) -> String:
	if cost == null or cost.is_empty():
		return "Free"
	var parts: PackedStringArray = PackedStringArray()
	for res: int in EILibrary.ALL_RESOURCES:
		if cost.has(res):
			var have: int = eco.get_amount(res) if eco != null else 0
			var col: String = "6BE06B" if have >= int(cost[res]) else "FF6257"  # green / red
			parts.append("[color=#%s]%d %s[/color]" % [col, int(cost[res]), EILibrary.RESOURCE_NAMES.get(res, "?")])
	return ", ".join(parts)


## Fill a cost RichTextLabel with centered, per-resource-colored markup for `cost` against `eco`.
func _set_cost_label(label: RichTextLabel, cost: Dictionary, eco: EIEconomy) -> void:
	if label == null or not is_instance_valid(label):
		return
	label.text = "[center]%s[/center]" % _cost_markup(cost, eco)


## Per-resource cost markup with each resource on its OWN line, right-aligned — for the cost that floats
## at the TOP-RIGHT of a build button. Same green/red affordability coloring as _cost_markup.
func _cost_markup_lines(cost: Dictionary, eco: EIEconomy) -> String:
	if cost == null or cost.is_empty():
		return "[right]Free[/right]"
	var parts: PackedStringArray = PackedStringArray()
	for res: int in EILibrary.ALL_RESOURCES:
		if cost.has(res):
			var have: int = eco.get_amount(res) if eco != null else 0
			var col: String = "6BE06B" if have >= int(cost[res]) else "FF6257"  # green / red
			parts.append("[right][color=#%s]%d %s[/color][/right]" % [col, int(cost[res]), EILibrary.RESOURCE_NAMES.get(res, "?")])
	return "\n".join(parts)


## Fill a top-right build-button cost label with per-line, right-aligned, per-resource-colored markup.
func _set_cost_label_lines(label: RichTextLabel, cost: Dictionary, eco: EIEconomy) -> void:
	if label == null or not is_instance_valid(label):
		return
	label.text = _cost_markup_lines(cost, eco)


# ---------------------------------------------------------------------------
# Build-button hover details popup (item 6)
# ---------------------------------------------------------------------------

## Show the full details + stats for a bottom-bar build button when it is hovered. Lazily builds one
## reusable popup; its content is rebuilt for `def` each hover and positioned just above the button.
func _show_build_detail(def: EIBuildingDef, button: Control) -> void:
	if def == null or _world == null or _hud == null:
		return
	if _btn_detail_panel == null:
		_btn_detail_panel = PanelContainer.new()
		MenuStyle.apply_popup_panel(_btn_detail_panel)
		_btn_detail_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_btn_detail_box = VBoxContainer.new()
		_btn_detail_box.add_theme_constant_override("separation", 3)
		_btn_detail_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_btn_detail_panel.add_child(_btn_detail_box)
		_hud.add_child(_btn_detail_panel)
	for child in _btn_detail_box.get_children():
		child.queue_free()

	# Header: portrait + name + role line.
	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 8)
	_btn_detail_box.add_child(header)
	# Same image the bottom-bar build button shows: 2D profile art if set, else the isometric 3D render,
	# else the procedural pictograph (shared via _building_button_texture).
	header.add_child(_make_portrait_rect(_building_button_texture(def), 44))
	var titlecol := VBoxContainer.new()
	titlecol.add_theme_constant_override("separation", 0)
	titlecol.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	header.add_child(titlecol)
	var nm := Label.new()
	nm.text = EILibrary.display_name_for(def, _world.player_faction)
	nm.add_theme_font_size_override("font_size", 16)
	nm.add_theme_color_override("font_color", Color(1.0, 0.95, 0.7))
	titlecol.add_child(nm)
	var role := Label.new()
	role.text = _building_role_text(def)
	role.add_theme_font_size_override("font_size", 11)
	role.add_theme_color_override("font_color", Color(0.8, 0.85, 0.95))
	role.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	role.custom_minimum_size = Vector2(230, 0)
	titlecol.add_child(role)

	# Cost (per-resource green/red, prefixed).
	var cost := _make_cost_label()
	cost.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	cost.custom_minimum_size = Vector2(280, 0)
	cost.text = "Cost: %s" % _cost_markup(def.cost, _world.player_economy())
	_btn_detail_box.add_child(cost)

	# Stat lines.
	for line: String in _building_detail_lines(def):
		var l := Label.new()
		l.text = line
		l.add_theme_font_size_override("font_size", 12)
		l.add_theme_color_override("font_color", Color(0.85, 0.88, 0.92))
		_btn_detail_box.add_child(l)

	# Position just above the hovered button, clamped on-screen.
	_btn_detail_panel.reset_size()
	var sz: Vector2 = _btn_detail_panel.size
	var vp: Vector2 = get_viewport_rect().size
	var br: Rect2 = (button as Control).get_global_rect()
	var p := Vector2(br.position.x, br.position.y - sz.y - 6.0)
	p.x = clampf(p.x, 8.0, maxf(8.0, vp.x - sz.x - 8.0))
	p.y = clampf(p.y, 8.0, maxf(8.0, vp.y - sz.y - 8.0))
	_btn_detail_panel.position = p
	_btn_detail_panel.visible = true


func _hide_build_detail() -> void:
	if _btn_detail_panel != null and is_instance_valid(_btn_detail_panel):
		_btn_detail_panel.visible = false


## One-line role summary for a building's details popup.
func _building_role_text(def: EIBuildingDef) -> String:
	match def.id:
		&"command_center": return "Summons villagers, researches the tech tree, and advances the civilization."
		&"barracks": return "Trains fighters — the guild's three Odd minions, unlocked by level."
		&"camp": return "Resource drop-off — accepts all four resources."
		&"outpost": return "Garrison fighters; fires one homing bolt per second per garrisoned fighter."
		&"farm": return "Garrison villagers; harvests food on a slow cycle."
		&"tent": return "Raises the population cap."
		&"dock": return "Shoreline ship yard — builds boats; accepts Food from fishing."
		_: return ""


## Stat lines for a building's details popup (HP / labour / footprint / garrison / attack / harvest / …).
func _building_detail_lines(def: EIBuildingDef) -> PackedStringArray:
	var lines := PackedStringArray()
	lines.append("HP: %d" % def.hp)
	lines.append("Build labour: %d (1/sec per builder)" % int(round(def.build_cost)))
	lines.append("Footprint: %.1f" % def.footprint)
	if def.max_level > 1:
		lines.append("Max level: %d (capped at civ level)" % def.max_level)
	if def.pop_provided > 0:
		lines.append("Population: +%d (+%d more per level-up)" % [def.pop_provided, def.pop_provided])
	if def.garrison_kind == EIBuildingDef.Garrison.FIGHTER:
		lines.append("Garrison: up to %d fighters" % def.garrison_capacity)
		lines.append("Fire: %d dmg · range %.0f · %.1fs/shot per fighter" % [def.projectile_damage, def.attack_range, def.fire_interval])
	elif def.garrison_kind == EIBuildingDef.Garrison.VILLAGER:
		lines.append("Garrison: up to %d villagers" % def.garrison_capacity)
		lines.append("Harvest: +%d food per villager every %.0fs" % [def.food_per_harvest, def.harvest_interval])
	if def.is_dock:
		lines.append("Must be built on a shoreline (land + water)")
	return lines


## Cost to research the next un-researched gear node of the current tier ({} when the tier is done).
func _current_research_cost() -> Dictionary:
	if _world == null:
		return {}
	var st := _world.player_state()
	if st == null:
		return {}
	for c in st.civ.gear_for_tier(st.civ.current_tier):
		if not st.civ.is_researched(c.id):
			return EILibrary.gear_research_cost(c.rarity)
	return {}


## 0..1 progress of the current gear-node research (0 when idle) — drives the Research button bar.
func _research_progress() -> float:
	if _world == null:
		return 0.0
	var st := _world.player_state()
	return st.civ.research_fraction() if st != null and st.civ.is_researching() else 0.0


## 0..1 progress of the in-flight civilization level-up (0 when idle) — drives the Level Up button bar.
func _levelup_progress() -> float:
	if _world == null:
		return 0.0
	var st := _world.player_state()
	return st.civ.level_up_fraction() if st != null and st.civ.leveling else 0.0


## Cost to purchase the advance into the next civ tier ({} at max tier).
func _current_levelup_cost() -> Dictionary:
	if _world == null:
		return {}
	var st := _world.player_state()
	if st == null:
		return {}
	var target: int = EILibrary.next_tier(st.civ.current_tier)
	if target < 0:
		return {}
	return EILibrary.LEVEL_UP_COST.get(target, {})


func _refresh_hud() -> void:
	if _world == null:
		return
	var eco := _world.player_economy()
	var st := _world.player_state()
	if eco != null:
		# Resource TABLE: each value cell is just the number (right-aligned), so they line up in a column.
		for res: int in _res_labels.keys():
			_res_labels[res].text = "%d" % eco.get_amount(res)
		_pop_label.text = "%d/%d" % [eco.pop_used, eco.pop_cap]
	if st != null:
		# Recolor the profile / resource-table / info-button borders to the civ tier's rarity color (only
		# when the tier actually changes — common = copper, odd = silver, rare = gold, exotic = purple).
		_update_rarity_borders(st.civ.current_tier)
		# Always-on bottom-bar Research + Level Up (copies of the command-center buttons, acting on the
		# default HQ) refreshed live: text/enabled/queue state + cost caption.
		_update_research_button(_bar_research_btn, _bar_research_cost)
		_update_levelup_button(_bar_levelup_btn, _bar_levelup_cost)
		# Idle Villager finder: live count + enabled only when there's an idle villager to jump to.
		if _idle_btn != null:
			var idle_count: int = _world.get_idle_villagers(_world.player_faction).size()
			_idle_btn.text = "IDLE: %d" % idle_count
			_idle_btn.disabled = idle_count <= 0
		# Ability bar: each special's card art + name + cooldown / lock state.
		_refresh_ability_bar(st)

	# Set the player's profile picture once the world (and faction) exist.
	if not _profile_applied:
		_profile_applied = true
		_apply_profile_picture()

	_refresh_costs(eco)
	_refresh_build_names()


## Update every bottom-bar build button's in-button cost caption — each resource component green when
## affordable, red when not (item 9).
func _refresh_costs(eco: EIEconomy) -> void:
	for row: Dictionary in _cost_rows:
		var label: RichTextLabel = row["label"]
		if not is_instance_valid(label):
			continue
		var getter: Callable = row["cost"]
		# Build buttons float their cost top-right, one resource per line; the rest are single-line centered.
		if row.get("multiline", false):
			_set_cost_label_lines(label, getter.call(), eco)
		else:
			_set_cost_label(label, getter.call(), eco)


## Fill in each building button's image + faction-resolved name once the world (and faction) exist. The
## image is resolved by _building_button_texture (2D profile art → live isometric 3D render → pictograph)
## and cached, so the hover details popup can show the SAME picture. The name (camp/outpost/barracks are
## themed per guild) spans the bottom strip. Done once per button.
func _refresh_build_names() -> void:
	if _world == null:
		return
	for entry: Dictionary in _build_entries:
		if entry.get("art_done", false):
			continue
		entry["art_done"] = true
		var def: EIBuildingDef = entry["def"]
		var icon: TextureRect = entry["icon"]
		var name_label: Label = entry["name_label"]
		name_label.text = EILibrary.display_name_for(def, _world.player_faction)
		icon.texture = _building_button_texture(def)


## Resolve a building's display image (cached per id, so the bottom-bar build button and the hover
## details popup share ONE texture): an editor-assigned 2D profile image wins outright (the Faction
## Editor's "profile pic"); else a LIVE isometric render of the real 3D model (parked under _thumb_root
## so it renders reliably); else the procedural pictograph (e.g. when empire_icon/assets is stripped).
func _building_button_texture(def: EIBuildingDef) -> Texture2D:
	if def == null:
		return null
	if _building_img_cache.has(def.id):
		return _building_img_cache[def.id]
	var faction: int = _world.player_faction
	# An editor-assigned 2D profile image wins outright.
	var thumb_img: Texture2D = EILibrary.load_image_texture(EILibrary.building_thumb_path(def.id, faction))
	if thumb_img != null:
		_building_img_cache[def.id] = thumb_img
		return thumb_img
	# Else a live isometric render of the real 3D model.
	if _thumb_root != null:
		var thumb := EIModelThumbnail.new()
		_thumb_root.add_child(thumb)
		if thumb.setup_building(def.id, faction, 1):
			var tex: Texture2D = thumb.get_texture()
			_building_img_cache[def.id] = tex
			return tex
		thumb.queue_free()  # no 3D asset — fall back to the procedural pictograph
	# Else the procedural pictograph.
	var picto: Texture2D = EIBuildingIcon.building_texture(def, faction)
	_building_img_cache[def.id] = picto
	return picto


## Fill each ability button with its special's CARD ART (baked once, the left-hand picture) + name (the
## right-hand text), and reflect lock state. The cooldown is handled by the per-button EIAbilityCooldown
## overlay. Slots with no special card (a guild with < 8 specials) read dimmed with a dash.
func _refresh_ability_bar(st: EIFactionState) -> void:
	if st == null:
		return
	for entry: Dictionary in _ability_entries:
		var slot: int = entry["slot"]
		var btn: Button = entry["button"]
		var nl: Label = entry["name_label"]
		var icon: TextureRect = entry["icon"]
		var content: Control = entry["content"]
		var cd_overlay: EIAbilityCooldown = entry["cooldown"]
		var def: EIGodAbilityDef = st.god.get_def(slot)
		if def == null:
			btn.disabled = true
			content.modulate = Color(1.0, 1.0, 1.0, 0.4)
			nl.text = "—"
			continue
		# Bake the FULL widescreen card art onto the icon once (the whole landscape image, NOT a square
		# crop) — the ability-button layout anchors it to the right of the button.
		if icon.texture == null:
			var src: Texture2D = CardDatabase.get_card_texture(def.card_id)
			if src != null:
				icon.texture = src
			btn.tooltip_text = def.display_name
		cd_overlay.total = def.cooldown
		# Locked slots read dimmed + "(Locked)"; unlocked slots show the plain name. The cooldown overlay
		# greys the button out + counts the cooldown down on its own, so no "(Ns)" text is needed here, and
		# the button stays enabled on cooldown (a cast while cooling down is a no-op via god.can_cast).
		if not st.god.is_unlocked(slot):
			btn.disabled = true
			content.modulate = Color(1.0, 1.0, 1.0, 0.4)
			nl.text = "%s (Locked)" % def.display_name
		else:
			btn.disabled = false
			content.modulate = Color(1.0, 1.0, 1.0, 1.0)
			nl.text = def.display_name


## Recolor the rarity-tinted borders (profile picture, resource table, info buttons) to the current civ
## tier's rarity color as the command center levels up. Only runs when the tier actually changes.
func _update_rarity_borders(tier: int) -> void:
	if tier == _border_tier:
		return
	_border_tier = tier
	var col: Color = Constants.RARITY_COLORS.get(tier, Color.WHITE)
	if _profile_border_style != null:
		_profile_border_style.border_color = col
	if _res_panel_style != null:
		_res_panel_style.border_color = col
	if _info_panel_style != null:
		_info_panel_style.border_color = col


func _on_research_pressed() -> void:
	var st := _world.player_state()
	for c in st.civ.gear_for_tier(st.civ.current_tier):
		if not st.civ.is_researched(c.id):
			if st.try_research(c):
				break
	_refresh_hud()


# Popup-action handlers, bound as Callables (kept as named methods so the trailing progress-getter
# lambda in _add_panel_action parses cleanly — a multi-line lambda there would swallow it).

## Command-center popup: queue a villager and refresh the HUD.
func _cc_spawn_villager() -> void:
	_world.player_state().try_spawn_villager()
	_refresh_hud()


## Barracks popup: summon `card` at `barracks` and refresh the HUD.
func _summon_fighter(card, barracks) -> void:
	_world.player_state().try_summon_fighter(card, barracks)
	_refresh_hud()


## Any building popup: begin the timed level-up for `building`, then refresh the popup + HUD.
func _begin_building_upgrade(building) -> void:
	_world.player_state().try_upgrade_building(building)
	_panel_sig = ""
	_refresh_building_panel()
	_refresh_hud()


## Idle Villager button: jump the camera + selection to the idle villager nearest the current view,
## stepping to the next-nearest on a repeat press, so the player can quickly put idle workers to work.
func _on_idle_villager_pressed() -> void:
	if _world == null or _rig == null:
		return
	var idle: Array = _world.get_idle_villagers(_world.player_faction)
	if idle.is_empty():
		return
	var cam: Camera3D = _rig.get_camera()
	var focus: Vector3 = cam.global_position if cam != null else Vector3.ZERO
	idle.sort_custom(func(a, b) -> bool:
		return a.global_position.distance_squared_to(focus) < b.global_position.distance_squared_to(focus))
	# If the nearest is already the (only) selected unit, step to the next so repeats cycle through.
	var pick = idle[0]
	if idle.size() > 1 and _selection.selected.size() == 1 and _selection.selected[0] == idle[0]:
		pick = idle[1]
	if not is_instance_valid(pick):
		return
	_close_building_panel()
	_hide_hover()
	_selection.select_only(pick)
	_rig.set_focus(pick.global_position)
	# Single unit now selected → pin its preview (same as a single-click selection).
	_set_pinned(pick)


# ---------------------------------------------------------------------------
# Arming placement / abilities
# ---------------------------------------------------------------------------

func _arm_building(def: EIBuildingDef) -> void:
	_targeter.cancel()
	_selection.clear()
	_hide_hover()
	_hide_build_detail()
	_close_building_panel()
	_placement.arm(def, _world)
	# While placing, reveal every building's faction-colored keep-out border so the player can see spacing.
	_set_all_perimeters(true)
	_flash("Placing %s — left-click to build, right-click to cancel" % EILibrary.display_name_for(def, _world.player_faction))


func _arm_ability(slot: int) -> void:
	var st := _world.player_state()
	if st == null or not st.god.can_cast(slot):
		return
	_disarm_placement()
	_hide_hover()
	_close_building_panel()
	var def := st.god.get_def(slot)
	_targeter.arm(slot, def, _world)
	_flash("%s armed — left-click to cast" % def.display_name)


func _flash(text: String) -> void:
	if _status_label != null:
		_status_label.text = text
	# Mirror status flashes into the combat log so the skirmish keeps a timestamped event trail.
	if _combat_log != null and not text.strip_edges().is_empty():
		_combat_log.add_event(text, "combat", "status")

## The combat log already ran any shared DevCheats cheat and /clear itself; Empire Icon has no extra
## commands, so anything emitted here is an unknown command.
func _on_combat_log_command(command: String) -> void:
	if _combat_log != null:
		_combat_log.add_event("unknown command \"/%s\". Type /help for the list." % command, "warning", "dev")


# ---------------------------------------------------------------------------
# Input
# ---------------------------------------------------------------------------

## TAB toggles the combat-log dropdown and NEVER cycles UI focus in skirmish mode. Handled in _input
## (which runs BEFORE the viewport's focus navigation) and consumed, so Tab can't tab through the HUD
## buttons regardless of their focus mode. While typing in the chat box it is just swallowed (so Tab
## there does nothing odd) rather than toggling the log.
func _input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_TAB:
		if not (get_viewport().gui_get_focus_owner() is LineEdit) and _combat_log != null:
			_combat_log.toggle_expanded()
		get_viewport().set_input_as_handled()


## Keyboard shortcuts: god abilities 1–8, and the SHIFT+key building hotkeys (the camera ignores
## WASD/Q/E while SHIFT is held — see RTSCameraRig.suspend_keys_on_shift — so they don't collide).
## World mouse input is handled in _on_world_gui_input on the STOP SubViewportContainer; ESC/back
## flows through handle_back() from the CyberGIRL. The HUD buttons also arm everything, so they stay
## usable even where the hotkeys' unhandled-input path is unreliable.
func _unhandled_input(event: InputEvent) -> void:
	if _world == null or _end_overlay != null or _pause_overlay != null or _building:
		return
	for i in range(EIGodAbilities.SLOT_COUNT):
		if event.is_action_pressed("ei_ability_%d" % (i + 1)):
			_arm_ability(i)
			get_viewport().set_input_as_handled()
			return
	# Building hotkeys: SHIFT + Q/W/E/R/A/S/D/F (the 8th, F, is the IDLE finder).
	if event is InputEventKey:
		var ke := event as InputEventKey
		if ke.pressed and not ke.echo and ke.shift_pressed:
			for spec: Dictionary in BUILDING_GRID:
				if ke.keycode == _grid_hotkey(spec["id"]):
					if spec["id"] == &"_idle":
						_on_idle_villager_pressed()
					else:
						_arm_building(EILibrary.building_def(spec["id"]))
					get_viewport().set_input_as_handled()
					return


## World (map) mouse input, caught on the STOP SubViewportContainer (see _build_viewport) so the
## parent PanelContainer can't swallow the click. Left/right click + wheel + motion behave exactly
## as before — only the delivery path changed from _unhandled_input to this _gui_input handler.
func _on_world_gui_input(event: InputEvent) -> void:
	if _world == null or _rig == null or _end_overlay != null or _pause_overlay != null or _building:
		return
	var camera := _rig.get_camera()
	var mouse_local: Vector2 = _vp_container.get_local_mouse_position()
	if event is InputEventMouseButton:
		_handle_mouse_button(event, camera, mouse_local)
	elif event is InputEventMouseMotion:
		_handle_mouse_motion(camera, mouse_local)


func _handle_mouse_button(event: InputEventMouseButton, camera: Camera3D, mouse_local: Vector2) -> void:
	if event.button_index == MOUSE_BUTTON_WHEEL_UP and event.pressed:
		_rig.zoom(-1)
		return
	if event.button_index == MOUSE_BUTTON_WHEEL_DOWN and event.pressed:
		_rig.zoom(1)
		return

	if event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			if _targeter.is_armed():
				_cast_armed_ability(camera, mouse_local)
			elif _placement.is_armed():
				_confirm_placement(camera, mouse_local)
			else:
				_close_building_panel()
				_hide_hover()
				_selection.begin(mouse_local)
				_left_dragging = true
		else:
			if _left_dragging:
				_selection.drag(mouse_local)
				var was_click: bool = _selection.marquee_start.distance_to(_selection.marquee_end) <= EISelection.CLICK_THRESHOLD
				_selection.finish(camera, _world.get_units(_world.player_faction))
				_left_dragging = false
				_marquee.active = false
				_marquee.queue_redraw()
				var sel: Array = _selection.selected
				# A single selected ship opens its command popup (Fish / garrison roster).
				if sel.size() == 1 and sel[0] is EIUnit and sel[0].is_ship:
					_set_pinned(null)
					_open_ship_panel(sel[0])
				# A single selected LAND unit pins its preview popup (same panel as the hover preview) —
				# it stays on until the unit is deselected.
				elif sel.size() == 1 and sel[0] is EIUnit:
					_set_pinned(sel[0])
				# A click that grabbed no unit → a friendly building opens its popup; else a resource node
				# pins its preview; else clear any pin.
				elif was_click and sel.is_empty():
					var b = _pick_friendly_building(camera, mouse_local)
					if b != null:
						_set_pinned(null)
						_open_building_panel(b)
					else:
						_set_pinned(_pick_resource(camera, mouse_local))
				else:
					_set_pinned(null)
	elif event.button_index == MOUSE_BUTTON_RIGHT and event.pressed:
		if _targeter.is_armed():
			_targeter.cancel()
		elif _placement.is_armed():
			_disarm_placement()
		elif _panel_building != null and is_instance_valid(_panel_building) and _panel_building.produces_units():
			# A producer building's popup is open → right-click sets its rally point (popup stays open).
			_panel_building.set_rally_point(_ground_at(camera, mouse_local))
			_flash("Rally point set")
		else:
			_issue_command(camera, mouse_local)


func _handle_mouse_motion(camera: Camera3D, mouse_local: Vector2) -> void:
	_last_mouse_local = mouse_local
	var ground := _ground_at(camera, mouse_local)
	if _left_dragging:
		_selection.drag(mouse_local)
		_marquee.rect = _selection.get_marquee_rect()
		_marquee.active = true
		_marquee.queue_redraw()
		_hide_hover()
	elif _placement.is_armed():
		var afford: bool = _world.player_economy().can_afford(_placement.armed_def.cost)
		_placement.update(ground, afford)
		_update_place_error(mouse_local)
		_hide_hover()
	elif _targeter.is_armed():
		_targeter.update(ground)
		_hide_hover()
	else:
		_update_hover(camera, mouse_local)


# ---------------------------------------------------------------------------
# Hover tooltip + placement error
# ---------------------------------------------------------------------------

func _update_hover(camera: Camera3D, mouse_local: Vector2) -> void:
	# While a unit/resource preview is PINNED (left-clicked), it owns the panel until deselected — don't
	# let a passing hover steal it.
	if _pinned_entity != null and is_instance_valid(_pinned_entity):
		return
	var e = _hover_pick(camera, mouse_local)
	_hover_entity = e
	# Light up the hovered building's faction-colored perimeter border (cleared when off a building).
	_set_hover_perimeter(e if e is EIBuilding else null)
	if e == null:
		_hide_hover()
		return
	_refresh_hover_text()
	_hover_panel.visible = true
	_position_hover(mouse_local)


func _hide_hover() -> void:
	_hover_entity = null
	_pinned_entity = null
	_hover_portrait_for = null
	if _hover_panel != null:
		_hover_panel.visible = false
	_set_hover_perimeter(null)


## Pin the preview panel to `entity` (a single-selected land unit or a clicked resource) so it stays
## shown — locked beside the entity — until cleared. The pinned panel IS the hover preview (same panel,
## same content + portrait). Passing null clears the pin and hides the panel.
func _set_pinned(entity) -> void:
	if entity == null or not is_instance_valid(entity):
		_hide_hover()
		return
	_pinned_entity = entity
	_hover_entity = entity
	_refresh_hover_text()
	if _hover_panel != null:
		_hover_panel.visible = true
	_position_panel_for_pinned()


## Position the PINNED preview beside its entity (projected to screen), not at the cursor.
func _position_panel_for_pinned() -> void:
	if _hover_panel == null or _pinned_entity == null or not is_instance_valid(_pinned_entity) or _rig == null:
		return
	var cam: Camera3D = _rig.get_camera()
	if cam == null:
		return
	_hover_panel.reset_size()
	var sz: Vector2 = _hover_panel.size
	var vp: Vector2 = get_viewport_rect().size
	var wp: Vector3 = _pinned_entity.global_position + Vector3(0.0, 1.0, 0.0)
	var p := Vector2(vp.x - sz.x - 16.0, 80.0)
	if not cam.is_position_behind(wp):
		p = cam.unproject_position(wp) + Vector2(20.0, -sz.y * 0.5)
	p.x = clampf(p.x, 8.0, maxf(8.0, vp.x - sz.x - 8.0))
	p.y = clampf(p.y, 8.0, maxf(8.0, vp.y - sz.y - 8.0))
	_hover_panel.position = p


## The portrait texture for a previewed asset (item 10): a unit's focus-cropped card art (ship → its
## pictograph), a building's pictograph, or a resource's color swatch. null when none applies.
func _entity_portrait_texture(e) -> Texture2D:
	if e is EIUnit:
		if e.is_ship:
			return EIBuildingIcon.ship_texture(e.ship_def, e.faction) if e.ship_def != null else _guild_swatch_texture(e.faction)
		if e.definition != null:
			var src: Texture2D = CardDatabase.get_card_texture(e.definition.id)
			if src != null:
				return ArtFocus.make_atlas(src, e.definition.art_focus, 1.0)
		return _guild_swatch_texture(e.faction)
	if e is EIResourceNode:
		return _resource_swatch_texture(e.resource_type)
	if e is EIBuilding:
		return EIBuildingIcon.building_texture(e.def, e.faction)
	return null


## A cached solid-color square texture in a resource's readout color (the resource "profile pic").
func _resource_swatch_texture(res: int) -> Texture2D:
	if _swatch_cache.has(res):
		return _swatch_cache[res]
	var tex := _solid_swatch(EILibrary.RESOURCE_COLORS.get(res, Color(0.6, 0.6, 0.6)))
	_swatch_cache[res] = tex
	return tex


## A cached solid-color square texture in a faction's fill color (fallback unit/asset portrait).
func _guild_swatch_texture(faction: int) -> Texture2D:
	var key: int = 1000 + faction
	if _swatch_cache.has(key):
		return _swatch_cache[key]
	var tex := _solid_swatch(EILibrary.faction_fill_color(faction))
	_swatch_cache[key] = tex
	return tex


func _solid_swatch(col: Color) -> ImageTexture:
	var img := Image.create(16, 16, false, Image.FORMAT_RGBA8)
	img.fill(col)
	return ImageTexture.create_from_image(img)


## Show the faction-colored perimeter border on the hovered building only (and hide the previous one).
## A no-op during placement, where _set_all_perimeters already shows every building's border.
func _set_hover_perimeter(b) -> void:
	if _placement.is_armed():
		return
	if _perimeter_hover == b:
		return
	if _perimeter_hover != null and is_instance_valid(_perimeter_hover):
		_perimeter_hover.set_perimeter_visible(false)
	_perimeter_hover = b
	if b != null and is_instance_valid(b):
		b.set_perimeter_visible(true)


## Reveal / hide every building's perimeter border at once (used while placing a building so all
## keep-out borders are visible). Resets the single hover-perimeter tracker when hiding.
func _set_all_perimeters(v: bool) -> void:
	if _world != null:
		_world.set_all_building_perimeters(v)
	if not v:
		_perimeter_hover = null


## Cancel an armed placement ghost and hide the now-irrelevant perimeter borders + error text.
func _disarm_placement() -> void:
	_placement.cancel()
	_hide_place_error()
	_set_all_perimeters(false)


## Nearest visible unit / building / resource node to the cursor (within a px radius), for the tooltip.
func _hover_pick(camera: Camera3D, mouse_local: Vector2):
	var best = null
	var best_d: float = 36.0
	var candidates: Array = []
	candidates.append_array(_world.get_units(_world.player_faction))
	candidates.append_array(_world.get_units(_world.enemy_faction))
	candidates.append_array(_world.get_all_buildings())
	# Only resource nodes near the cursor's ground point (cheap with 12 000+ trees).
	candidates.append_array(_world.nodes_near(_ground_at(camera, mouse_local), 6.0))
	for c in candidates:
		if not is_instance_valid(c) or not c.visible:
			continue
		var wp: Vector3 = c.global_position + Vector3(0.0, 0.6, 0.0)
		if camera.is_position_behind(wp):
			continue
		var sp: Vector2 = camera.unproject_position(wp)
		var d: float = sp.distance_to(mouse_local)
		if d < best_d:
			best_d = d
			best = c
	return best


func _refresh_hover_text() -> void:
	var e = _hover_entity
	if e == null or not is_instance_valid(e):
		_hide_hover()
		return
	# Asset portrait in the panel's top-left (item 10): card art for units, a pictograph for buildings/
	# ships, a color swatch for resources. Rebuilt only when the previewed entity changes (the text
	# below refreshes every tick, but the portrait must not re-crop an atlas each frame).
	if _hover_portrait != null and e != _hover_portrait_for:
		_hover_portrait_for = e
		var ptex: Texture2D = _entity_portrait_texture(e)
		_hover_portrait.texture = ptex
		_hover_portrait.visible = ptex != null
	if e is EIUnit:
		_hover_title.text = e.display_name()
		var lines: PackedStringArray = PackedStringArray()
		lines.append("HP: %d/%d" % [maxi(e.current_hp, 0), e.max_hp])
		lines.append(e.activity_text())
		var carry: String = e.carry_text()
		if carry != "":
			lines.append(carry)
		_hover_body.text = "\n".join(lines)
	elif e is EIResourceNode:
		_hover_title.text = e.resource_name()
		_hover_body.text = "Remaining: %d" % e.amount_left()
	elif e is EIBuilding:
		_hover_title.text = EILibrary.display_name_for(e.def, e.faction)
		var blines: PackedStringArray = PackedStringArray()
		blines.append("HP: %d/%d" % [maxi(e.current_hp, 0), e.max_hp])
		if e.under_construction:
			blines.append("Under construction")
		elif e.garrison_kind() != EIBuildingDef.Garrison.NONE:
			blines.append("Garrison: %d/%d" % [e.garrison_count(), e.garrison_capacity()])
		_hover_body.text = "\n".join(blines)
	else:
		_hide_hover()


func _position_hover(mouse_local: Vector2) -> void:
	_hover_panel.reset_size()
	var sz: Vector2 = _hover_panel.size
	var vp: Vector2 = get_viewport_rect().size
	var p: Vector2 = mouse_local + Vector2(18.0, 18.0)
	p.x = clampf(p.x, 0.0, maxf(0.0, vp.x - sz.x))
	p.y = clampf(p.y, 0.0, maxf(0.0, vp.y - sz.y))
	_hover_panel.position = p


func _update_place_error(mouse_local: Vector2) -> void:
	if _place_error == null:
		return
	if not _placement.is_armed() or _placement.valid or _placement.reason == "":
		_place_error.visible = false
		return
	_place_error.text = _placement.reason
	_place_error.visible = true
	_place_error.position = mouse_local + Vector2(18.0, -30.0)


## Ray-march the cursor onto the actual terrain surface (terrain is no longer flat).
func _ground_at(camera: Camera3D, mouse_local: Vector2) -> Vector3:
	return WorldPicker.pick_terrain(camera, mouse_local, Callable(_world, "get_height_at"))


func _confirm_placement(camera: Camera3D, mouse_local: Vector2) -> void:
	var ground := _ground_at(camera, mouse_local)
	var afford: bool = _world.player_economy().can_afford(_placement.armed_def.cost)
	_placement.update(ground, afford)
	if not _placement.valid:
		_flash(_placement.reason if _placement.reason != "" else "Cannot build there")
		return
	if not _world.player_economy().spend(_placement.armed_def.cost):
		_flash("Insufficient resources")
		return
	var b = _world.place_building(_placement.armed_def, _world.player_faction, true, ground, false)
	# Send whatever workers you had selected to construct the ghost (it stays a ghost until built).
	_selection.prune()
	for u in _selection.selected:
		if is_instance_valid(u):
			u.command_build(b)
	_disarm_placement()
	_flash("Building placed — selected units will construct it")
	_refresh_hud()


func _hide_place_error() -> void:
	if _place_error != null:
		_place_error.visible = false


func _cast_armed_ability(camera: Camera3D, mouse_local: Vector2) -> void:
	var ground := _ground_at(camera, mouse_local)
	var st := _world.player_state()
	if st.god.cast(_targeter.armed_slot, _world, ground):
		_flash("")
	_targeter.cancel()
	_refresh_hud()


func _issue_command(camera: Camera3D, mouse_local: Vector2) -> void:
	_selection.prune()
	if _selection.selected.is_empty():
		return
	var ground := _ground_at(camera, mouse_local)
	var target = _pick_target(camera, mouse_local)

	# Feedback: highlight a harvest target + float its resource name.
	if target is EIResourceNode:
		target.flash_highlight()
		_world.spawn_floating_text(target.global_position + Vector3(0.0, 1.8, 0.0),
			target.resource_name(), EILibrary.RESOURCE_COLORS.get(target.resource_type, Color.WHITE))

	var idx: int = 0
	var garrison_any: bool = false
	var build_any: bool = false
	var repair_any: bool = false
	for u in _selection.selected:
		if not is_instance_valid(u):
			continue
		# Ships are water-locked: every command snaps to the nearest water (they auto-fire on enemies
		# in range, so a "move near the enemy" is also how they attack).
		if u.is_ship:
			var dest: Vector3 = ground
			if target != null and is_instance_valid(target):
				dest = target.global_position
			u.command_move(_world.nearest_water(dest))
			idx += 1
			continue
		if target is EIUnit and target.faction != u.faction:
			u.command_attack(target)
		elif target is EIUnit and target.faction == u.faction and target.is_ship and target.can_garrison(u):
			# Board a friendly ship: walk to it, garrison on arrival (boosts the ship's fire rate).
			u.command_garrison(target)
			garrison_any = true
		elif target is EIBuilding and target.faction != u.faction:
			u.command_attack(target)
		elif target is EIBuilding and target.faction == u.faction:
			if target.under_construction:
				# Any unit can help build it (1 progress/sec each, no cap).
				u.command_build(target)
				build_any = true
			elif target.garrison_kind() != EIBuildingDef.Garrison.NONE and target.can_garrison(u):
				# Walk into the outpost/farm, then garrison on arrival (no teleport from afar).
				u.command_garrison(target)
				garrison_any = true
			elif target.needs_repair():
				# Damaged friendly building → walk over and repair it (3 HP/sec per unit). Reuses the
				# BUILD state (see EIUnit._tick_build), so any role can repair.
				u.command_build(target)
				repair_any = true
			else:
				var boff := Vector3(float(idx % 4) * 1.2, 0.0, float(idx / 4) * 1.2)
				u.command_move(target.global_position + boff)
		elif target is EIResourceNode:
			u.command_gather(target)
		else:
			# Spread destinations a little so units don't stack on one point.
			var off := Vector3(float(idx % 4) * 1.2, 0.0, float(idx / 4) * 1.2)
			u.command_move(ground + off)
		idx += 1

	if target != null and is_instance_valid(target):
		if build_any:
			_world.spawn_floating_text(target.global_position + Vector3(0.0, 2.4, 0.0), "Building", Color(0.7, 0.85, 1.0))
		elif repair_any:
			_world.spawn_floating_text(target.global_position + Vector3(0.0, 2.4, 0.0), "Repairing", Color(0.6, 1.0, 0.85))
		elif garrison_any:
			_world.spawn_floating_text(target.global_position + Vector3(0.0, 2.4, 0.0), "Garrisoning", Color(0.6, 1.0, 0.7))


## Project visible enemies/buildings/resource nodes to screen and return the nearest within a px
## radius. Friendly buildings are included so a right-click can garrison them; fogged/garrisoned
## entities are skipped (you can't target what you can't see).
func _pick_target(camera: Camera3D, mouse_local: Vector2):
	var best = null
	var best_d: float = 32.0
	var candidates: Array = []
	candidates.append_array(_world.get_units(_world.enemy_faction))
	# Friendly ships are pickable so selected land units can right-click one to board it.
	candidates.append_array(_world.get_units_by_role(_world.player_faction, EIUnit.Role.SHIP))
	candidates.append_array(_world.get_all_buildings())
	# Only resource nodes near the cursor's ground point (cheap with 12 000+ trees).
	candidates.append_array(_world.nodes_near(_ground_at(camera, mouse_local), 6.0))
	for c in candidates:
		if not is_instance_valid(c) or not c.visible:
			continue
		if c is EIUnit and not c.is_targetable():
			continue
		var wp: Vector3 = c.global_position + Vector3(0.0, 0.6, 0.0)
		if camera.is_position_behind(wp):
			continue
		var sp: Vector2 = camera.unproject_position(wp)
		var d: float = sp.distance_to(mouse_local)
		if d < best_d:
			best_d = d
			best = c
	return best


# ---------------------------------------------------------------------------
# Building command popup (garrison roster / barracks summon+upgrade / CC spawn villager)
# ---------------------------------------------------------------------------

## Nearest visible FRIENDLY building to the cursor (within a generous px radius) — opens its popup.
func _pick_friendly_building(camera: Camera3D, mouse_local: Vector2):
	var best = null
	var best_d: float = 50.0
	for b in _world.get_all_buildings():
		if not is_instance_valid(b) or not b.visible or b.faction != _world.player_faction:
			continue
		var wp: Vector3 = b.global_position + Vector3(0.0, 0.8, 0.0)
		if camera.is_position_behind(wp):
			continue
		var d: float = camera.unproject_position(wp).distance_to(mouse_local)
		if d < best_d:
			best_d = d
			best = b
	return best


## Nearest visible resource node to the cursor (within a px radius), or null — for the click-pin preview.
func _pick_resource(camera: Camera3D, mouse_local: Vector2):
	var best = null
	var best_d: float = 36.0
	for c in _world.nodes_near(_ground_at(camera, mouse_local), 6.0):
		if not is_instance_valid(c) or not c.visible:
			continue
		var wp: Vector3 = c.global_position + Vector3(0.0, 0.6, 0.0)
		if camera.is_position_behind(wp):
			continue
		var d: float = camera.unproject_position(wp).distance_to(mouse_local)
		if d < best_d:
			best_d = d
			best = c
	return best


func _open_building_panel(building) -> void:
	_close_building_panel()
	if building == null or not is_instance_valid(building) or _hud == null:
		return
	_panel_building = building
	_building_panel = PanelContainer.new()
	MenuStyle.apply_popup_panel(_building_panel)
	_building_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	_hud.add_child(_building_panel)
	_panel_sig = ""  # force the first content build
	_refresh_building_panel()


func _close_building_panel() -> void:
	if _building_panel != null and is_instance_valid(_building_panel):
		_building_panel.queue_free()
	_building_panel = null
	_panel_building = null
	_panel_ship = null
	_ship_fish_label = null
	_ship_fish_btn = null
	_panel_sig = ""
	_panel_actions.clear()
	_panel_cost_labels.clear()
	_cc_levelup_btn = null
	_cc_levelup_cost = null
	_cc_research_btn = null
	_cc_research_cost = null


## Captures the panel building's dynamic state so the content only rebuilds when something changes.
func _panel_signature_for(b) -> String:
	if b == null or not is_instance_valid(b):
		return ""
	var ids := PackedStringArray()
	for u in b.garrisoned:
		ids.append(str(u.get_instance_id()) if is_instance_valid(u) else "x")
	# Include leveling state + the (civ-capped) ceiling so the Level Up section rebuilds when a level-up
	# starts/finishes or the civilization advances (raising the cap), plus the queued-task slot so the
	# Level Up button flips between "Queue"/"Queued ✓"/immediate as production starts and the queue toggles.
	# The default-HQ flag rebuilds the CC's "Set as Default HQ" control when the default changes.
	var is_default: bool = _world != null and _world.player_state() != null and _world.player_state().hq == b
	return "%s|%d|%d|%d|%d|%s|%s|%s" % [str(b.under_construction), b.level, int(b.leveling),
		b.effective_max_level(), b.queue_size(), str(b.queued_task), str(is_default), ",".join(ids)]


func _refresh_building_panel() -> void:
	if _panel_ship != null:
		_refresh_ship_panel()
		return
	var b = _panel_building
	if b == null or not is_instance_valid(b) or not b.is_alive() or not b.visible \
			or b.faction != _world.player_faction:
		_close_building_panel()
		return
	var sig: String = _panel_signature_for(b)
	if sig != _panel_sig:
		_panel_sig = sig
		_rebuild_building_panel_content()
	# Live affordability on cost-bearing buttons, ANDed with an optional per-action `enabled` predicate
	# (used to grey out production buttons while their building is busy with another timed task — see
	# _gate_last_action, so research/spawn/level-up never run two progress bars at once on one building).
	var eco := _world.player_economy()
	for a in _panel_actions:
		var btn: BaseButton = a["button"]
		if not is_instance_valid(btn):
			continue
		var ok: bool = eco != null and eco.can_afford(a["cost"])
		if ok and a.has("enabled"):
			ok = bool((a["enabled"] as Callable).call())
		btn.disabled = not ok
	_refresh_panel_costs(eco)
	# Keep the command-center Level Up button's text/enabled state live (researched gate, leveling %).
	_update_cc_levelup()
	_position_building_panel(b)


## Refresh every cost caption in the open popup so each resource's green/red affordability tracks the
## stockpile live (item 9). Shared by the building + ship popups.
func _refresh_panel_costs(eco: EIEconomy) -> void:
	for row: Dictionary in _panel_cost_labels:
		var label: RichTextLabel = row["label"]
		if is_instance_valid(label):
			_set_cost_label(label, row["cost"], eco)


func _rebuild_building_panel_content() -> void:
	if _building_panel == null:
		return
	_panel_actions.clear()
	_panel_cost_labels.clear()
	for child in _building_panel.get_children():
		child.queue_free()
	var b = _panel_building
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 6)
	vb.custom_minimum_size = Vector2(220, 0)
	_building_panel.add_child(vb)

	# Header: the building's portrait (top-left) beside its name (item 10).
	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 8)
	vb.add_child(header)
	header.add_child(_make_portrait_rect(EIBuildingIcon.building_texture(b.def, b.faction), 52))
	var title := Label.new()
	title.text = EILibrary.display_name_for(b.def, b.faction)
	title.add_theme_font_size_override("font_size", 18)
	title.add_theme_color_override("font_color", Color(1.0, 0.95, 0.7))
	title.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	header.add_child(title)

	var hp := Label.new()
	hp.text = "HP: %d/%d" % [maxi(b.current_hp, 0), b.max_hp]
	hp.add_theme_font_size_override("font_size", 13)
	hp.add_theme_color_override("font_color", Color(0.85, 0.88, 0.92))
	vb.add_child(hp)

	if b.under_construction:
		var c := Label.new()
		c.text = "Under construction — %d%%" % int(round(b.build_fraction() * 100.0))
		c.add_theme_font_size_override("font_size", 13)
		c.add_theme_color_override("font_color", Color(0.7, 0.85, 1.0))
		vb.add_child(c)
		return

	if b.is_command_center():
		_build_cc_default_button(vb, b)
		_add_panel_action(vb, "Spawn Villager", EILibrary.VILLAGER_COST, Callable(self, "_cc_spawn_villager"),
			func() -> float: return b.production_fraction() if is_instance_valid(b) and b.is_producing() else 0.0)
		# Grey Spawn Villager out while the CC is researching or advancing the civ (one task at a time;
		# queueing more villagers is still fine — that's still the one production progress bar).
		_gate_last_action(func() -> bool:
			var s := _world.player_state()
			return s != null and not (s.civ.is_researching() or s.civ.leveling))
		_build_cc_research(vb)
		_build_cc_levelup(vb)
	elif b.is_barracks():
		_build_barracks_panel(vb, b)
	elif b.is_dock():
		_build_dock_panel(vb, b)
	elif b.garrison_kind() != EIBuildingDef.Garrison.NONE:
		_build_garrison_panel(vb, b)

	# Every building EXCEPT the command center gains a Level Up button (the CC advances the whole
	# civilization instead, which is its own level-up). Building level is capped at the civ level.
	if not b.is_command_center():
		_build_building_levelup(vb, b)


## Dock: big square buttons (a picture per ship) to summon its water units, + a rally hint. The three
## ships are gated by dock level (light boat Lv1 → transport Lv2 → war ship Lv3), so a fresh level-1
## dock offers only the light boat; the others show as locked until the dock is levelled up.
func _build_dock_panel(vb: VBoxContainer, b) -> void:
	var hint := Label.new()
	hint.text = "Right-click the water to set rally"
	hint.add_theme_font_size_override("font_size", 12)
	hint.add_theme_color_override("font_color", Color(0.75, 0.85, 1.0))
	vb.add_child(hint)

	var grid := GridContainer.new()
	grid.columns = 3
	grid.add_theme_constant_override("h_separation", 6)
	grid.add_theme_constant_override("v_separation", 2)
	vb.add_child(grid)
	for sdef: EIShipDef in EILibrary.ship_defs():
		var unlocked: bool = b.level >= EILibrary.ship_unlock_level(sdef.id)
		grid.add_child(_make_ship_summon_entry(sdef, b, unlocked))


## A [square picture button → summon, name, cost] entry for one ship in the dock popup. The button
## shows a translucent progress bar while THIS ship is the one the dock is currently producing. When
## `unlocked` is false (dock level too low) the entry is disabled and captioned with its unlock level.
func _make_ship_summon_entry(sdef: EIShipDef, dock, unlocked: bool) -> Control:
	var entry := VBoxContainer.new()
	entry.add_theme_constant_override("separation", 0)
	if not unlocked:
		var locked_btn := _make_square_button()
		locked_btn.icon = EIBuildingIcon.ship_texture(sdef, _world.player_faction)
		locked_btn.disabled = true
		locked_btn.tooltip_text = "%s — unlocks at Dock Lv %d" % [sdef.display_name, EILibrary.ship_unlock_level(sdef.id)]
		entry.add_child(locked_btn)
		entry.add_child(_make_small_center_label(sdef.display_name))
		var ll := _make_cost_label()
		ll.text = "[center][color=#B3B3BF]Locked (Lv %d)[/color][/center]" % EILibrary.ship_unlock_level(sdef.id)
		entry.add_child(ll)
		return entry
	var btn := _make_square_button(
		func() -> float: return dock.production_fraction() if is_instance_valid(dock) and dock.producing_id() == sdef.id else 0.0)
	btn.icon = EIBuildingIcon.ship_texture(sdef, _world.player_faction)
	btn.tooltip_text = "%s — garrison %d, %s" % [sdef.display_name, sdef.garrison_capacity, EILibrary.format_cost(sdef.cost)]
	btn.pressed.connect(func():
		_world.player_state().try_spawn_ship(sdef, dock)
		_refresh_hud())
	entry.add_child(btn)
	entry.add_child(_make_small_center_label(sdef.display_name))
	var cl := _make_cost_label()
	_set_cost_label(cl, sdef.cost, _world.player_economy())
	entry.add_child(cl)
	_panel_actions.append({"button": btn, "cost": sdef.cost})
	# Track the cost label so each resource's green/red refreshes live as the stockpile changes (item 9).
	_panel_cost_labels.append({"label": cl, "cost": sdef.cost})
	# Can't summon while the dock is mid level-up (one progress bar at a time).
	_gate_last_action(func() -> bool: return is_instance_valid(dock) and dock.can_produce())
	return entry


# ---------------------------------------------------------------------------
# Ship command popup (Fish toggle + garrison roster), opened by selecting a single ship
# ---------------------------------------------------------------------------

func _open_ship_panel(ship) -> void:
	_close_building_panel()
	if ship == null or not is_instance_valid(ship) or _hud == null:
		return
	_panel_ship = ship
	_building_panel = PanelContainer.new()
	MenuStyle.apply_popup_panel(_building_panel)
	_building_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	_hud.add_child(_building_panel)
	_panel_sig = ""
	_refresh_ship_panel()


func _refresh_ship_panel() -> void:
	var s = _panel_ship
	if s == null or not is_instance_valid(s) or not s.is_alive() or not s.visible \
			or s.faction != _world.player_faction or not s.is_ship:
		_close_building_panel()
		return
	var sig: String = _ship_panel_signature(s)
	if sig != _panel_sig:
		_panel_sig = sig
		_rebuild_ship_panel_content()
	# Live fishing readout + Fish-button state (updated without a full rebuild — the spot can free up or
	# get crowded as boats move, which doesn't change the panel signature).
	if _ship_fish_label != null and is_instance_valid(_ship_fish_label):
		_ship_fish_label.text = ("Fish: %d/%d" % [int(s.carry_amount), s.fish_capacity]) if s.is_fishing() else ""
	_update_fish_button(s)
	_refresh_panel_costs(_world.player_economy())
	_position_building_panel(s)


## Refresh the ship popup's Fish toggle live: while fishing it reads "Stop Fishing"; otherwise it is
## greyed out until the spot is free (no other fishing boat's bubble overlaps), then enabled and GREEN
## ("good to fish"). Mirrors EIUnit.command_fish's own spot check so the button can't start a bad fish.
func _update_fish_button(s) -> void:
	if _ship_fish_btn == null or not is_instance_valid(_ship_fish_btn) or s == null or not is_instance_valid(s):
		return
	if s.is_fishing():
		_ship_fish_btn.text = "Stop Fishing"
		_ship_fish_btn.disabled = false
		_ship_fish_btn.remove_theme_color_override("font_color")
	else:
		var clear: bool = _world != null and _world.fishing_spot_clear(s, s.global_position, EIUnit.FISH_BUBBLE_RADIUS)
		_ship_fish_btn.text = "Fish"
		_ship_fish_btn.disabled = not clear
		if clear:
			_ship_fish_btn.add_theme_color_override("font_color", Color(0.4, 1.0, 0.45))  # green: good to fish
		else:
			_ship_fish_btn.remove_theme_color_override("font_color")


## Membership + fishing toggle drive the rebuild; the live fish count is shown by a separate label.
func _ship_panel_signature(s) -> String:
	var ids := PackedStringArray()
	for u in s.hosted:
		ids.append(str(u.get_instance_id()) if is_instance_valid(u) else "x")
	return "%d|%s" % [int(s.is_fishing()), ",".join(ids)]


func _rebuild_ship_panel_content() -> void:
	if _building_panel == null:
		return
	_panel_actions.clear()
	_panel_cost_labels.clear()
	_ship_fish_label = null
	for child in _building_panel.get_children():
		child.queue_free()
	var s = _panel_ship
	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 6)
	vb.custom_minimum_size = Vector2(220, 0)
	_building_panel.add_child(vb)

	# Header: the ship's portrait (top-left) beside its name (item 10).
	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 8)
	vb.add_child(header)
	var ship_tex: Texture2D = EIBuildingIcon.ship_texture(s.ship_def, s.faction) if s.ship_def != null else null
	header.add_child(_make_portrait_rect(ship_tex, 52))
	var title := Label.new()
	title.text = s.display_name()
	title.add_theme_font_size_override("font_size", 18)
	title.add_theme_color_override("font_color", Color(1.0, 0.95, 0.7))
	title.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	header.add_child(title)

	var hp := Label.new()
	hp.text = "HP: %d/%d" % [maxi(s.current_hp, 0), s.max_hp]
	hp.add_theme_font_size_override("font_size", 13)
	hp.add_theme_color_override("font_color", Color(0.85, 0.88, 0.92))
	vb.add_child(hp)

	var cap := Label.new()
	cap.text = "Garrison: %d/%d  (%d shots/2s)" % [s.garrison_count(), s.garrison_capacity(), 1 + s.garrison_count()]
	cap.add_theme_font_size_override("font_size", 13)
	cap.add_theme_color_override("font_color", Color(0.8, 0.9, 1.0))
	vb.add_child(cap)

	# Fishing (light boat only): a toggle button + a live count label. The button is refreshed live by
	# _update_fish_button (greyed until the spot is free, then green) rather than only on rebuild.
	if s.ship_def != null and s.ship_def.can_fish:
		_ship_fish_btn = _make_button("Fish")
		_ship_fish_btn.custom_minimum_size = Vector2(200, 30)
		_ship_fish_btn.pressed.connect(func():
			if s.is_fishing():
				s.stop_fishing()
			else:
				s.command_fish()
			_panel_sig = ""
			_refresh_ship_panel())
		vb.add_child(_ship_fish_btn)
		_update_fish_button(s)
		_ship_fish_label = Label.new()
		_ship_fish_label.add_theme_font_size_override("font_size", 12)
		_ship_fish_label.add_theme_color_override("font_color", Color(0.85, 0.85, 0.6))
		vb.add_child(_ship_fish_label)

	# Garrison roster: a portrait per boarded unit, click to release.
	if s.hosted.is_empty():
		var none := Label.new()
		none.text = "No units aboard — right-click this ship with units selected to board them"
		none.add_theme_font_size_override("font_size", 11)
		none.add_theme_color_override("font_color", Color(0.7, 0.7, 0.75))
		none.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		none.custom_minimum_size = Vector2(210, 0)
		vb.add_child(none)
	else:
		var grid := GridContainer.new()
		grid.columns = 4
		grid.add_theme_constant_override("h_separation", 4)
		grid.add_theme_constant_override("v_separation", 4)
		vb.add_child(grid)
		for u in s.hosted:
			if not is_instance_valid(u):
				continue
			var p := _make_garrison_portrait(u)
			p.pressed.connect(_on_ungarrison.bind(s, u))
			grid.add_child(p)
		var hint := Label.new()
		hint.text = "Click a portrait to release"
		hint.add_theme_font_size_override("font_size", 11)
		hint.add_theme_color_override("font_color", Color(0.65, 0.65, 0.7))
		vb.add_child(hint)


## Command-center Research button press: research now if the CC is free, else QUEUE it to start when
## the CC finishes spawning its villager(s) (one progress bar at a time). Tapping again toggles it off.
func _cc_research_or_queue() -> void:
	var st := _world.player_state()
	if st == null:
		return
	var hq = st.hq
	if hq != null and is_instance_valid(hq) and hq.is_producing():
		hq.queue_task(&"research")
	else:
		_on_research_pressed()


## Command-center Level Up (civ advance) press: advance now if the CC is free, else QUEUE it to start
## when the CC finishes spawning its villager(s). Tapping again toggles the queued level-up off.
func _cc_levelup_or_queue() -> void:
	var st := _world.player_state()
	if st == null:
		return
	var hq = st.hq
	if hq != null and is_instance_valid(hq) and hq.is_producing():
		hq.queue_task(&"level_up")
	else:
		st.try_start_level_up()


## "Set as Default HQ" control in a command center's popup. The default HQ is the one the bottom-bar
## Research / Level Up act on, so the player can pick which command center those buttons drive. Already
## the default → shown disabled as "Default HQ ✓". At match start the only CC is the default; if the
## default falls, the world auto-promotes the next-highest CC (EIWorld.report_building_died).
func _build_cc_default_button(vb: VBoxContainer, b) -> void:
	var st := _world.player_state()
	var is_default: bool = st != null and st.hq == b
	var btn := _make_button("Default HQ ✓" if is_default else "Set as Default HQ")
	btn.custom_minimum_size = Vector2(200, 28)
	btn.disabled = is_default
	btn.tooltip_text = "The bottom-bar Research / Level Up act on the default command center."
	btn.pressed.connect(func() -> void:
		var s := _world.player_state()
		if s != null and is_instance_valid(b):
			s.hq = b
		_panel_sig = ""
		_refresh_building_panel()
		_refresh_hud())
	vb.add_child(btn)


## Command-center civilization Level Up control (moved here off the main HUD). Built into the CC
## popup; its text/enabled state is refreshed live by _update_cc_levelup while the popup is open.
func _build_cc_levelup(vb: VBoxContainer) -> void:
	var sep := HSeparator.new()
	vb.add_child(sep)
	var heading := Label.new()
	heading.text = "Civilization"
	heading.add_theme_font_size_override("font_size", 14)
	heading.add_theme_color_override("font_color", Color(0.8, 0.9, 1.0))
	vb.add_child(heading)

	var entry := VBoxContainer.new()
	entry.add_theme_constant_override("separation", 0)
	vb.add_child(entry)
	_cc_levelup_btn = _make_progress_button("Level Up", Callable(self, "_levelup_progress"), null)
	_cc_levelup_btn.custom_minimum_size = Vector2(200, 30)
	_cc_levelup_btn.pressed.connect(func():
		_cc_levelup_or_queue()
		_refresh_hud()
		_update_cc_levelup())
	entry.add_child(_cc_levelup_btn)
	_cc_levelup_cost = _make_cost_label()
	entry.add_child(_cc_levelup_cost)
	_update_cc_levelup()


## The command center also hosts a Research button (mirrors the HUD's), so the player can research the
## current tier's gear right from the CC popup. Text/cost refresh live via _update_research_button.
func _build_cc_research(vb: VBoxContainer) -> void:
	var entry := VBoxContainer.new()
	entry.add_theme_constant_override("separation", 0)
	vb.add_child(entry)
	_cc_research_btn = _make_progress_button("Research", Callable(self, "_research_progress"), null)
	_cc_research_btn.custom_minimum_size = Vector2(200, 30)
	_cc_research_btn.pressed.connect(func():
		_cc_research_or_queue()
		_update_cc_levelup())
	entry.add_child(_cc_research_btn)
	_cc_research_cost = _make_cost_label()
	entry.add_child(_cc_research_cost)
	_update_research_button(_cc_research_btn, _cc_research_cost)


## Refresh the CC popup's Level Up + Research buttons from civ state. No-op when the popup isn't a
## command center (the refs are null then).
func _update_cc_levelup() -> void:
	_update_levelup_button(_cc_levelup_btn, _cc_levelup_cost)
	_update_research_button(_cc_research_btn, _cc_research_cost)


## Set a Research / Level Up button's title. The bottom-bar copies carry a "title_label" overlay (so the
## centered title sits above the cost the button encompasses); the command-center popup copies have no
## such meta and fall back to the Button's own text. Keeps the shared updaters layout-agnostic.
func _set_btn_title(btn: Button, text: String) -> void:
	var tl: Variant = btn.get_meta("title_label", null)
	if tl != null and is_instance_valid(tl):
		(tl as Label).text = text
	else:
		btn.text = text


## Refresh a civ Level Up button + cost caption from the civ state (researched-gate, in-progress %,
## max tier, and the "Queue while the default HQ is producing" toggle). Shared by the command-center
## popup and the always-on bottom-bar button so both read the same live state and act on the same HQ.
func _update_levelup_button(btn: Button, cost_label: RichTextLabel) -> void:
	if btn == null or not is_instance_valid(btn) or _world == null:
		return
	var st := _world.player_state()
	if st == null:
		return
	# The command center runs ONE timed task at a time. While the default HQ is spawning a villager the
	# Level Up button QUEUES the civ advance (it fires when the villager is done) instead of being blocked.
	var hq = st.hq
	var cc_producing: bool = hq != null and is_instance_valid(hq) and hq.is_producing()
	var queued: bool = hq != null and is_instance_valid(hq) and hq.queued_task == &"level_up"
	if st.civ.leveling:
		_set_btn_title(btn, "Leveling… %d%%" % int(st.civ.level_up_fraction() * 100.0))
		btn.disabled = true
	elif not st.civ.can_start_level_up() or st.civ.is_researching():
		# Tier not fully researched / at max tier / busy researching → can't level up or queue it.
		_set_btn_title(btn, "Level Up")
		btn.disabled = true
	elif cc_producing or queued:
		_set_btn_title(btn, "Queued ✓ Level Up (tap to cancel)" if queued else "Queue Level Up")
		btn.disabled = false
	else:
		_set_btn_title(btn, "Level Up")
		btn.disabled = false
	if cost_label != null and is_instance_valid(cost_label):
		var cost: Dictionary = _current_levelup_cost()
		if cost.is_empty():
			cost_label.text = "[center]Max tier[/center]"
		else:
			_set_cost_label(cost_label, cost, _world.player_economy())


## Refresh a Research button's text/enabled (and optional cost caption) from civ state. Shared by the
## HUD button and the command-center popup button so both read the same live progress.
func _update_research_button(btn: Button, cost_label: RichTextLabel) -> void:
	if btn == null or not is_instance_valid(btn) or _world == null:
		return
	var st := _world.player_state()
	if st == null:
		return
	var gear: Array = st.civ.gear_for_tier(st.civ.current_tier)
	var done: int = 0
	for c in gear:
		if st.civ.is_researched(c.id):
			done += 1
	# One timed task at a time: while the CC is spawning a villager the button QUEUES the research (it
	# fires when the villager is done); while it is advancing the civ, research is fully blocked.
	var hq = st.hq
	var producing: bool = hq != null and is_instance_valid(hq) and hq.is_producing()
	var queued: bool = hq != null and is_instance_valid(hq) and hq.queued_task == &"research"
	var nothing: bool = done >= gear.size()
	if st.civ.is_researching():
		_set_btn_title(btn, "Researching… %d%%" % int(st.civ.research_fraction() * 100.0))
		btn.disabled = true
	elif st.civ.leveling:
		_set_btn_title(btn, "Research (%d/%d)" % [done, gear.size()])
		btn.disabled = true
	elif producing or queued:
		if nothing:
			_set_btn_title(btn, "Research (%d/%d)" % [done, gear.size()])
			btn.disabled = true
		elif queued:
			_set_btn_title(btn, "Queued ✓ Research (tap to cancel)")
			btn.disabled = false
		else:
			_set_btn_title(btn, "Queue Research (%d/%d)" % [done, gear.size()])
			btn.disabled = false
	else:
		_set_btn_title(btn, "Research (%d/%d)" % [done, gear.size()])
		btn.disabled = nothing
	if cost_label != null and is_instance_valid(cost_label):
		var cost: Dictionary = _current_research_cost()
		if cost.is_empty():
			cost_label.text = "[center]—[/center]"
		else:
			_set_cost_label(cost_label, cost, _world.player_economy())


## Generic per-building Level Up control shown in every non-command-center popup. Capped at the civ
## level (you must level the command center first), costs resources, and takes time — the button
## carries a translucent progress bar that fills over the level-up.
func _build_building_levelup(vb: VBoxContainer, b) -> void:
	vb.add_child(HSeparator.new())

	var lvl := Label.new()
	lvl.text = "Level %d / %d" % [b.level, b.def.max_level]
	lvl.add_theme_font_size_override("font_size", 14)
	lvl.add_theme_color_override("font_color", Color(0.8, 0.9, 1.0))
	vb.add_child(lvl)

	if b.leveling:
		var pb := _make_progress_button("Leveling…",
			func() -> float: return b.level_up_fraction() if is_instance_valid(b) and b.leveling else 0.0)
		pb.custom_minimum_size = Vector2(200, 30)
		pb.disabled = true
		vb.add_child(pb)
		return

	if b.at_max_level():
		var maxed := Label.new()
		maxed.text = "Fully upgraded"
		maxed.add_theme_font_size_override("font_size", 12)
		maxed.add_theme_color_override("font_color", Color(0.7, 0.7, 0.75))
		vb.add_child(maxed)
		return

	if b.level >= b.effective_max_level():
		# Capped by the civilization level — advance the civ (command center) to raise the cap.
		var gated := Label.new()
		gated.text = "Level up the Command Center to raise the cap"
		gated.add_theme_font_size_override("font_size", 11)
		gated.add_theme_color_override("font_color", Color(0.85, 0.75, 0.55))
		gated.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		gated.custom_minimum_size = Vector2(210, 0)
		vb.add_child(gated)
		return

	# A level-up is available. While the building is busy producing units it can't run a second progress
	# bar, so the button QUEUES the level-up (it fires when production ends); tapping it again cancels.
	if b.is_producing() or b.queued_task == &"level_up":
		var queued: bool = b.queued_task == &"level_up"
		var qtext: String = "Queued ✓ Level Up (tap to cancel)" if queued else "Queue Level Up → Lv %d" % (b.level + 1)
		var qb := _make_button(qtext)
		qb.custom_minimum_size = Vector2(200, 30)
		qb.pressed.connect(func() -> void:
			if is_instance_valid(b):
				b.queue_task(&"level_up")
			_panel_sig = ""
			_refresh_building_panel())
		vb.add_child(qb)
		var qcost := _make_cost_label()
		_set_cost_label(qcost, b.upgrade_cost(), _world.player_economy())
		vb.add_child(qcost)
		_panel_cost_labels.append({"label": qcost, "cost": b.upgrade_cost()})
		return

	# Free → start the level-up immediately.
	_add_panel_action(vb, "Level Up → Lv %d" % (b.level + 1), b.upgrade_cost(), _begin_building_upgrade.bind(b),
		func() -> float: return b.level_up_fraction() if is_instance_valid(b) and b.leveling else 0.0)


## Barracks: the three Odd-minion entries (level-gated). The Level Up control is added generically
## (see _build_building_levelup), so the roster is all that's barracks-specific here.
func _build_barracks_panel(vb: VBoxContainer, b) -> void:
	var roster: Array = _world.player_state().barracks_units()
	for i in range(roster.size()):
		var card = roster[i]
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)
		vb.add_child(row)
		row.add_child(_make_art_rect(card, Vector2(60, 44)))
		var col := VBoxContainer.new()
		col.add_theme_constant_override("separation", 0)
		col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(col)
		var nm := Label.new()
		nm.text = card.card_name if card != null else "Fighter"
		nm.add_theme_font_size_override("font_size", 13)
		col.add_child(nm)
		if i < b.level:
			_add_panel_action(col, "Summon", EILibrary.FIGHTER_COST, _summon_fighter.bind(card, b),
				func() -> float: return b.production_fraction() if is_instance_valid(b) and b.producing_id() == card.id else 0.0)
			# Can't summon while the barracks is mid level-up (one progress bar at a time).
			_gate_last_action(func() -> bool: return is_instance_valid(b) and b.can_produce())
		else:
			var locked := _make_button("Locked (Lv %d)" % (i + 1))
			locked.custom_minimum_size = Vector2(160, 28)
			locked.disabled = true
			col.add_child(locked)


## Garrison roster: a portrait per garrisoned unit (card art), click to ungarrison.
func _build_garrison_panel(vb: VBoxContainer, b) -> void:
	var cap := Label.new()
	cap.text = "Garrison: %d/%d" % [b.garrison_count(), b.garrison_capacity()]
	cap.add_theme_font_size_override("font_size", 14)
	cap.add_theme_color_override("font_color", Color(0.8, 0.9, 1.0))
	vb.add_child(cap)

	if b.garrisoned.is_empty():
		var none := Label.new()
		none.text = "No units garrisoned"
		none.add_theme_font_size_override("font_size", 13)
		none.add_theme_color_override("font_color", Color(0.7, 0.7, 0.75))
		vb.add_child(none)
		return

	var grid := GridContainer.new()
	grid.columns = 4
	grid.add_theme_constant_override("h_separation", 4)
	grid.add_theme_constant_override("v_separation", 4)
	vb.add_child(grid)
	for u in b.garrisoned:
		if not is_instance_valid(u):
			continue
		var p := _make_garrison_portrait(u)
		p.pressed.connect(_on_ungarrison.bind(b, u))
		grid.add_child(p)

	var hint := Label.new()
	hint.text = "Click a portrait to release"
	hint.add_theme_font_size_override("font_size", 11)
	hint.add_theme_color_override("font_color", Color(0.65, 0.65, 0.7))
	vb.add_child(hint)


func _on_ungarrison(building, unit) -> void:
	if is_instance_valid(building):
		building.release_unit(unit)
	_panel_sig = ""  # membership changed → force a rebuild
	_refresh_building_panel()
	_refresh_hud()


## A [button + cost caption] action registered for live affordability tinting. A progress_getter
## (optional, LAST so an inline lambda closes cleanly) makes the button an EIProgressButton with a
## translucent task bar (spawn / summon / level-up). Pass on_press as a bound Callable (not a
## multi-line lambda) so the trailing progress_getter parses unambiguously.
func _add_panel_action(parent: Control, text: String, cost: Dictionary, on_press: Callable,
		progress_getter: Callable = Callable()) -> Button:
	var entry := VBoxContainer.new()
	entry.add_theme_constant_override("separation", 0)
	parent.add_child(entry)
	var b: Button = _make_progress_button(text, progress_getter) if progress_getter.is_valid() else _make_button(text)
	b.custom_minimum_size = Vector2(200, 30)
	b.pressed.connect(on_press)
	entry.add_child(b)
	if not cost.is_empty():
		var cl := _make_cost_label()
		_set_cost_label(cl, cost, _world.player_economy())
		entry.add_child(cl)
		_panel_actions.append({"button": b, "cost": cost})
		# Track the label so its per-resource green/red refreshes live as the stockpile changes (item 9).
		_panel_cost_labels.append({"label": cl, "cost": cost})
	return b


## Attach an extra `enabled` predicate to the most-recently-registered panel action (ANDed with
## affordability in _refresh_building_panel). Used to grey out a production button while its building
## is busy with another timed task, so a building never advances two progress bars at once. No-op if
## the last call registered no cost-bearing action.
func _gate_last_action(enabled: Callable) -> void:
	if not _panel_actions.is_empty():
		_panel_actions[-1]["enabled"] = enabled


## A fixed-size square portrait (used in the top-left of popups, item 10). Falls back to a guild-colored
## swatch when `tex` is null. Shrink-anchored so it stays a square in the popup's header row.
func _make_portrait_rect(tex: Texture2D, px: float) -> Control:
	if tex != null:
		var tr := TextureRect.new()
		tr.texture = tex
		tr.custom_minimum_size = Vector2(px, px)
		tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		tr.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
		tr.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
		tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
		return tr
	var cr := ColorRect.new()
	cr.color = EILibrary.faction_fill_color(_world.player_faction if _world != null else 0)
	cr.custom_minimum_size = Vector2(px, px)
	cr.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	cr.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	cr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return cr


## A non-interactive card-art thumbnail (guild-color fallback when the card has no art).
func _make_art_rect(card, size: Vector2) -> Control:
	var tex: Texture2D = null
	if card != null:
		tex = CardDatabase.get_card_texture(card.id)
	if tex != null:
		var tr := TextureRect.new()
		tr.texture = tex
		tr.custom_minimum_size = size
		tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
		return tr
	var cr := ColorRect.new()
	cr.color = EILibrary.faction_fill_color(_world.player_faction)
	cr.custom_minimum_size = size
	cr.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return cr


## A clickable portrait button (card art as icon) for a garrisoned unit; click → ungarrison.
func _make_garrison_portrait(unit) -> Button:
	var b := Button.new()
	b.custom_minimum_size = Vector2(72, 58)
	b.mouse_filter = Control.MOUSE_FILTER_STOP
	b.tooltip_text = "%s — click to release" % unit.display_name()
	var card = unit.definition
	var tex: Texture2D = CardDatabase.get_card_texture(card.id) if card != null else null
	if tex != null:
		b.icon = tex
		b.expand_icon = true
	else:
		b.text = unit.display_name()
		b.clip_text = true
		b.add_theme_font_size_override("font_size", 11)
	return b


func _position_building_panel(b) -> void:
	if _building_panel == null:
		return
	_building_panel.reset_size()
	var sz: Vector2 = _building_panel.size
	var vp: Vector2 = get_viewport_rect().size
	var p := Vector2(vp.x - sz.x - 16.0, 80.0)  # default: top-right
	var cam: Camera3D = _rig.get_camera() if _rig != null else null
	if cam != null:
		var wp: Vector3 = b.global_position + Vector3(0.0, 1.0, 0.0)
		if not cam.is_position_behind(wp):
			p = cam.unproject_position(wp) + Vector2(22.0, -sz.y * 0.5)
	p.x = clampf(p.x, 8.0, maxf(8.0, vp.x - sz.x - 8.0))
	p.y = clampf(p.y, 8.0, maxf(8.0, vp.y - sz.y - 8.0))
	_building_panel.position = p


# ---------------------------------------------------------------------------
# Tick / end
# ---------------------------------------------------------------------------

func _process(delta: float) -> void:
	if _world == null:
		return
	_hud_dirty_t -= delta
	if _hud_dirty_t <= 0.0:
		_hud_dirty_t = 0.2
		_refresh_hud()

	# A PINNED preview (left-clicked unit/resource) takes precedence: keep it on its entity, beside it,
	# and drop it when the entity dies / fogs out / (for a unit) is deselected.
	if _pinned_entity != null:
		if not is_instance_valid(_pinned_entity) or not _pinned_entity.visible \
				or (_pinned_entity is EIUnit and not _pinned_entity.selected):
			_set_pinned(null)
		else:
			_refresh_hover_text()
			_position_panel_for_pinned()
	# Live-refresh the hover tooltip (amounts/HP change while the cursor sits still); drop it if the
	# entity died or slipped into fog.
	elif _hover_entity != null:
		if not is_instance_valid(_hover_entity) or not _hover_entity.visible:
			_hide_hover()
		else:
			_refresh_hover_text()
			_position_hover(_last_mouse_local)

	# Keep the placement ghost + error text current as resources tick in while the cursor is still.
	if _placement.is_armed():
		var afford: bool = _world.player_economy().can_afford(_placement.armed_def.cost)
		_placement.update(_placement.ground_pos, afford)
		_update_place_error(_last_mouse_local)
		# Keep every building's keep-out border lit (covers buildings finishing / leaving the fog).
		_set_all_perimeters(true)

	# Keep the building popup in sync (garrison roster / barracks level / production) + on-screen.
	if _building_panel != null:
		_refresh_building_panel()


func _on_match_over(player_won: bool) -> void:
	if _end_overlay != null:
		return
	if _combat_log != null:
		_combat_log.add_event(
			"VICTORY — the map is yours!" if player_won else "DEFEAT — your empire has fallen.",
			"keywords" if player_won else "error", "result")
	_show_end_overlay(player_won)


func _show_end_overlay(player_won: bool) -> void:
	_ended_won = player_won
	_end_overlay = PanelContainer.new()
	_end_overlay.set_anchors_preset(Control.PRESET_CENTER)
	_end_overlay.position = Vector2(-160, -70)
	_end_overlay.custom_minimum_size = Vector2(320, 140)
	var vb := VBoxContainer.new()
	_end_overlay.add_child(vb)
	var title := _make_label("VICTORY" if player_won else "DEFEAT")
	title.add_theme_font_size_override("font_size", 32)
	title.add_theme_color_override("font_color", Color(0.3, 1.0, 0.4) if player_won else Color(1.0, 0.3, 0.3))
	vb.add_child(title)
	var ret := _make_button("Return to Menu")
	ret.pressed.connect(func(): match_finished.emit(StringName(map.get("id", &"")), player_won))
	vb.add_child(ret)
	add_child(_end_overlay)


## Esc/back hook from the CyberGIRL. A stray ESC must NOT drop the player out of the skirmish:
## it closes an armed tool first, then toggles an in-match pause menu (Resume / Exit Skirmish).
## Only the menu's Exit button (or ESC at the end-of-match screen) actually leaves the match.
func handle_back() -> bool:
	# Block exit while the world is still streaming in behind the veil (the build would be torn down
	# out from under itself). Consume the ESC so nothing else acts on it.
	if _building:
		return true
	if _end_overlay != null:
		# Match already decided — ESC returns to the Empire Icon menu, like the Return button.
		match_finished.emit(StringName(map.get("id", &"")), _ended_won)
		return true
	if _targeter.is_armed():
		_targeter.cancel()
		_flash("")
		return true
	if _placement.is_armed():
		_disarm_placement()
		_flash("")
		return true
	if _building_panel != null:
		_close_building_panel()
		return true
	if _pause_overlay != null:
		_resume_from_pause()
	else:
		_hide_hover()
		_show_pause_menu()
	return true


# ---------------------------------------------------------------------------
# Pause menu (ESC during a live match)
# ---------------------------------------------------------------------------

func _show_pause_menu() -> void:
	if _pause_overlay != null:
		return
	# Freeze the simulation while the menu is up (a true RTS pause). The camera rig and this
	# controller live outside _world, so the menu stays responsive and the view still pans.
	if _world != null:
		_world.process_mode = Node.PROCESS_MODE_DISABLED

	var overlay := Control.new()
	overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(overlay)
	_pause_overlay = overlay

	var dim := ColorRect.new()
	dim.color = Color(0.0, 0.0, 0.0, 0.55)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	overlay.add_child(dim)

	var panel := PanelContainer.new()
	panel.set_anchors_preset(Control.PRESET_CENTER)
	panel.position = Vector2(-170, -110)
	panel.custom_minimum_size = Vector2(340, 220)
	MenuStyle.apply_popup_panel(panel)
	overlay.add_child(panel)

	var vb := VBoxContainer.new()
	vb.add_theme_constant_override("separation", 16)
	panel.add_child(vb)

	var title := _make_label("PAUSED")
	title.add_theme_font_size_override("font_size", 34)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vb.add_child(title)

	var resume := _make_menu_button("Resume")
	resume.pressed.connect(_resume_from_pause)
	vb.add_child(resume)

	var theme := _make_menu_button("Theme")
	theme.pressed.connect(func() -> void: ThemeEditor.open_for(&"empire_play", self))
	vb.add_child(theme)

	var exit := _make_menu_button("Exit Skirmish")
	MenuStyle.style_exit_button(exit)
	exit.pressed.connect(func(): match_finished.emit(StringName(map.get("id", &"")), false))
	vb.add_child(exit)


func _resume_from_pause() -> void:
	if _pause_overlay == null:
		return
	_pause_overlay.queue_free()
	_pause_overlay = null
	if _world != null:
		_world.process_mode = Node.PROCESS_MODE_INHERIT


func _make_menu_button(text: String) -> Button:
	var b := Button.new()
	b.text = text
	MenuStyle.style_menu_button(b, 24, 260, 48)
	return b
