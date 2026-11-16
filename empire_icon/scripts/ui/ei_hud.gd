## EIHud — Empire Icon's bottom command bar and its data-binding. Extracted from EIMatchController
## (Phase 2 of the match-controller split): the controller creates one instance, builds it into the HUD
## root, refreshes it each tick, and lets it drive the build / research / level-up / ability buttons.
##
## The bar is three EQUAL-WIDTH sections that fill the bar's full height: building grid (left), center
## cluster (resource table · player profile · Research/Level-Up, middle), god-ability grid (right). It
## also owns the build-button hover details popup. Civ Research / Level Up defer to the shared
## EICivCommands (so the bar and the command-center popup drive the one default HQ); controls are built
## with the shared EIWidgets kit.
##
## Dependencies are injected via setup() so the HUD never reaches back into the controller: the HUD root
## Control to build into (also used for /root autoload lookups + viewport rect), the live EIWorld (set
## once it exists), and three Callables for the actions that touch controller-owned state — arm a
## building placement, arm a god ability, and jump to the next idle villager.
class_name EIHud
extends RefCounted

signal layout_changed

## Thick bottom command bar geometry (three equal sections, each filling the bar's full height).
const BOTTOM_BAR_HEIGHT: float = 168.0
const SECTION_PAD: float = 8.0
## Build-button layout: image hugs the LEFT (anchor fraction); right side carries the hotkey badge and,
## beneath it, the per-resource cost.
const BUILD_IMG_RIGHT_ANCHOR: float = 0.60
const BUILD_COST_LEFT_ANCHOR: float = 0.55
const BUILD_COST_TOP_OFFSET: float = 20.0
## Ability-button layout: FULL widescreen card art hugs the RIGHT (this is its left anchor).
const ABILITY_ART_LEFT_ANCHOR: float = 0.30
const ABILITY_NUM_FONT: int = 19
## Player profile picture (center): fixed width + name-strip height.
const PROFILE_WIDTH: float = 150.0
const PROFILE_NAME_H: float = 26.0
## Equal min width for the two columns flanking the (fixed-width) profile picture, keeping it dead center.
const CENTER_SIDE_W: float = 170.0
## Rarity-tinted borders, recolored to the civ tier (profile picture / resource table / info buttons).
const PROFILE_BORDER_W: int = 4
const RARITY_PANEL_BORDER_W: int = 4
## Gap between buttons in the building / god-ability grids. The grid panel's civ-colored fill shows
## through these gaps, so this is also the thickness of the civ-tier border BETWEEN buttons.
const BTN_GRID_SEP: int = 6
## Resource-readout font size (the 5-row table flanking the profile picture).
const RES_FONT_SIZE: int = 18
## Height of the translucent name strip along the BOTTOM of a build / ability button.
const BTN_NAME_STRIP_H: float = 18.0

## Bottom-bar building grid in row-major order (2 rows × 4). The 8th cell is the IDLE finder folded into
## the grid (id &"_idle"), not a placeable building. `badge` is the corner hotkey label; the matching
## keycode (SHIFT+key) is resolved by grid_hotkey() below — the controller's _unhandled_input iterates
## this same array to map the key to the matching building.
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


## The keycode for a building-grid slot's SHIFT-hotkey (KEY_NONE if unmapped). Static so the controller's
## _unhandled_input (which owns the keyboard) can map SHIFT+key → arm the matching building, iterating the
## same BUILDING_GRID this HUD lays the buttons out from.
static func grid_hotkey(id: StringName) -> int:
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

## Live world (set by the controller once build_match has created it); null until then. The bar BUILDS
## without it (the press handlers / getters read it at call time) and refresh() no-ops while it is null.
var world: EIWorld = null
var reserved_height: float = BOTTOM_BAR_HEIGHT
var _sections: HBoxContainer
var _tabs: TabContainer
var _section_nodes: Array[Control] = []
var _bottom_bar: ColorRect
## The HUD root the bar is built into; also the Node used for /root autoload lookups + the viewport rect.
var _root: Control = null
## Actions that touch controller-owned state, injected so the HUD never references the controller.
var _arm_building: Callable = Callable()  # (def: EIBuildingDef) -> void
var _arm_ability: Callable = Callable()   # (slot: int) -> void
var _idle_pressed: Callable = Callable()  # () -> void
var _open_research: Callable = Callable()  # () -> void  (opens the research tree popup)

# Resource table value cells (EILibrary.ResourceKind → Label) + the Pop row.
var _res_labels: Dictionary = {}
var _pop_label: Label = null
## Always-on bottom-bar Research + Level Up (copies of the command-center popup's), acting on the default
## command center via EICivCommands so the player can research / advance without opening a popup.
var _bar_research_btn: Button = null
var _bar_research_cost: RichTextLabel = null
var _bar_levelup_btn: Button = null
var _bar_levelup_cost: RichTextLabel = null
## Player profile picture (center): focus-cropped avatar + name strip; guild color shows as the fallback.
var _profile_pic: TextureRect = null
var _profile_panel_style: StyleBoxFlat = null
var _profile_name_label: Label = null
var _profile_applied: bool = false
## Rarity-tinted border styleboxes, recolored to the civ tier by _update_rarity_borders.
var _profile_border_style: StyleBoxFlat = null
var _res_panel_style: StyleBoxFlat = null
var _info_panel_style: StyleBoxFlat = null
## Same rarity-tier border on the LEFT building-button grid + the RIGHT god-ability grid, so all the
## bottom-bar sections share the civ-tier border (matching the resource table / info / profile).
var _build_panel_style: StyleBoxFlat = null
var _ability_panel_style: StyleBoxFlat = null
var _border_tier: int = -1
## Idle Villager finder (grid's 8th slot): "IDLE: N"; press jumps to the nearest idle villager (callback).
var _idle_btn: Button = null
## Ability-bar entries {button, name_label, icon, content, cooldown, slot}.
var _ability_entries: Array[Dictionary] = []
## Persistent build-button cost labels {label, cost: Callable, multiline}; refreshed for affordability.
var _cost_rows: Array[Dictionary] = []
## Build-bar entries {def, button, icon, name_label} so faction-themed names + art fill in after setup.
var _build_entries: Array[Dictionary] = []
## Hidden holder for the build buttons' 3D model thumbnails (off-screen SubViewports render reliably here).
var _thumb_root: Node = null
## Resolved building display images, cached per id, shared by the build button + the hover details popup.
var _building_img_cache: Dictionary = {}
## Cursor-following details popup for a HOVERED build button. Lazily created; shown on enter, hidden on exit.
var _btn_detail_panel: HoverInfoCard = null


func setup(root: Control, arm_building: Callable, arm_ability: Callable, idle_pressed: Callable) -> void:
	_root = root
	_arm_building = arm_building
	_arm_ability = arm_ability
	_idle_pressed = idle_pressed


## Inject the "open the research tree popup" action. Set after the world/popup exist (the bar button is
## built earlier in build(), so its press lambda reads this callable at click time).
func set_open_research(cb: Callable) -> void:
	_open_research = cb


# ---------------------------------------------------------------------------
# Text (the shared legibility standard)
# ---------------------------------------------------------------------------

## Routes one command-bar label through the shared text standard (docs/systems/ui/text.md),
## keeping the bar's authored size as the role's `base_size` so the HUD's hierarchy is unchanged.
## What it gains is the short-window compensation these raw overrides never had — a 12px cost line
## is 8.5 PHYSICAL px on a 1366x768 panel — and the `empire_play` theme hook.
##
## `outlined` mirrors what the site already did rather than what the role prefers: the bar's text
## sits on opaque strips and panels, and only the pieces that float over live terrain (the hotkey
## badges) were outlined by hand. Those move to the standard's size-proportional recipe.
## `keep_color` is for Buttons, whose per-state colours must not collapse into one font_color.
static func _std_hud(ctrl: Control, role: UITextStandard.Role, base_px: int,
		outlined: bool, keep_color: bool = false) -> void:
	UITextStandard.attach(ctrl, role, {
		"base_size": base_px, "outlined": outlined, "keep_color": keep_color,
		"context": EIWidgets.TEXT_CONTEXT,
	})


# ---------------------------------------------------------------------------
# Build (the bottom command bar) — built into the HUD root
# ---------------------------------------------------------------------------

func build() -> void:
	# Thick bottom command bar spanning the full width. Left → right: building buttons (FAR LEFT); the
	# player profile picture in the CENTER, flanked by the resource readout (left) and Research / Level Up
	# (right); the god-ability buttons on the FAR RIGHT. Added before the clusters so it sits behind them.
	var bottom_bar := ColorRect.new()
	_bottom_bar = bottom_bar
	bottom_bar.color = Color(0.0, 0.0, 0.0, 0.42)
	bottom_bar.anchor_left = 0.0
	bottom_bar.anchor_right = 1.0
	bottom_bar.anchor_top = 1.0
	bottom_bar.anchor_bottom = 1.0
	bottom_bar.offset_top = -BOTTOM_BAR_HEIGHT
	bottom_bar.offset_bottom = 0.0
	bottom_bar.mouse_filter = Control.MOUSE_FILTER_STOP
	bottom_bar.mouse_force_pass_scroll_events = false
	_root.add_child(bottom_bar)

	# Hidden holder for the build buttons' 3D model thumbnails (off-screen SubViewports). Their
	# ViewportTextures become the button icons; parking the viewports here keeps them rendering reliably.
	_thumb_root = Node.new()
	_thumb_root.name = "BuildThumbnails"
	_root.add_child(_thumb_root)

	# THREE EQUAL-WIDTH sections (each a third of the screen) filling the bar's full height.
	var sections := HBoxContainer.new()
	_sections = sections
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
	_root.add_child(sections)
	var left_section := _make_bottom_section()
	var center_section := _make_bottom_section()
	var right_section := _make_bottom_section()
	sections.add_child(left_section)
	sections.add_child(center_section)
	sections.add_child(right_section)

	left_section.name = "Build"
	center_section.name = "Civilization"
	right_section.name = "Abilities"
	_section_nodes.assign([left_section, center_section, right_section])
	for section: Control in _section_nodes:
		section.minimum_size_changed.connect(func() -> void: _layout_sections.call_deferred())
	_tabs = TabContainer.new()
	_tabs.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	_tabs.offset_top = -224.0
	_tabs.visible = false
	_root.add_child(_tabs)
	_root.resized.connect(_layout_sections)
	var window := _root.get_window()
	window.size_changed.connect(_layout_sections)
	_root.tree_exiting.connect(func() -> void:
		if window.size_changed.is_connected(_layout_sections): window.size_changed.disconnect(_layout_sections))

	_build_building_grid(left_section)
	_build_center_cluster(center_section)
	_build_ability_bar(right_section)
	_layout_sections()


## Compact windows show one full-width section at a time; never shrink touch targets or clip costs.
func _layout_sections() -> void:
	if not is_instance_valid(_root): return
	var previous_height: float = reserved_height
	var compact: bool = minf(_root.size.x, _root.get_window().size.x) < 1600.0
	# A wide logical canvas can still have enlarged type. Preserve complete real names.
	var wide_cell_width := (_root.size.x / 3.0 - SECTION_PAD * 2.0 - BTN_GRID_SEP * 3.0) / 4.0 - 8.0
	for entry: Dictionary in _build_entries:
		var label: Label = entry.name_label
		if label.get_theme_font("font").get_string_size(label.text, HORIZONTAL_ALIGNMENT_LEFT, -1, label.get_theme_font_size("font_size")).x > wide_cell_width:
			compact = true
	for section: Control in _section_nodes:
		var parent: Node = _tabs if compact else _sections
		if section.get_parent() != parent:
			section.reparent(parent)
		if not compact: section.visible = true
	var content_height: float = BOTTOM_BAR_HEIGHT
	for section: Control in _section_nodes:
		content_height = maxf(content_height, section.get_combined_minimum_size().y)
	reserved_height = content_height + _tabs.get_tab_bar().get_combined_minimum_size().y if compact else content_height
	_bottom_bar.offset_top = -reserved_height
	_tabs.offset_top = -reserved_height
	_sections.offset_top = -reserved_height
	_tabs.visible = compact
	_sections.visible = not compact
	if compact:
		for i in range(_tabs.get_tab_count()):
			_section_nodes[i].visible = i == _tabs.current_tab
	if previous_height != reserved_height: layout_changed.emit()


## One of the three equal-width bottom-bar sections: a padded container filling exactly a third of the
## bar width and its full height, so its content stretches into the same footprint left / center / right.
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
	strip.grow_vertical = Control.GROW_DIRECTION_BEGIN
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
	_std_hud(name_label, UITextStandard.Role.CAPTION, 13, false)
	name_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	strip.add_child(name_label)
	return name_label


## Responsive caption minima grow upward inside the clipped button, reserving the
## same measured space from art/costs. Both default rows stay visible.
func _fit_btn_name_strip(button: Button, name_label: Label, icon: Control, cost: RichTextLabel = null, cost_lines: int = 1) -> void:
	var fit := func() -> void:
		if not is_instance_valid(button) or not is_instance_valid(name_label): return
		var strip := name_label.get_parent() as PanelContainer
		var height := maxf(BTN_NAME_STRIP_H, strip.get_combined_minimum_size().y)
		strip.offset_top = -height
		icon.offset_bottom = -height
		if cost != null:
			cost.offset_bottom = -height
			var line_height: float = cost.get_theme_font("normal_font").get_height(cost.get_theme_font_size("normal_font_size"))
			button.custom_minimum_size.y = maxf(66.0, BUILD_COST_TOP_OFFSET + line_height * maxi(1, cost_lines) + height + 4.0)
	name_label.minimum_size_changed.connect(fit)
	if cost != null: cost.theme_changed.connect(fit)
	fit.call_deferred()


## A building button's contents: the building image anchored LEFT, the faction-resolved name along the
## bottom strip, and the per-resource cost floating at the TOP-RIGHT beneath the hotkey badge. Returns
## icon + name label + cost label.
func _make_building_btn_content(b: Button) -> Dictionary:
	var content := Control.new()
	content.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	content.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(content)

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
	# _refresh_costs), pushed down so it sits BENEATH the top-right hotkey badge.
	var cost_label := RichTextLabel.new()
	cost_label.bbcode_enabled = true
	cost_label.fit_content = false
	cost_label.scroll_active = false
	cost_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	UITextStandard.attach(cost_label, UITextStandard.Role.CAPTION, {
		"base_size": 12, "keep_color": true, "outlined": true, "context": EIWidgets.TEXT_CONTEXT,
	})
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


## A god-ability button's contents: the FULL widescreen card art anchored to the RIGHT, the special name
## along the bottom strip. Returns the icon, the name label, and the content wrapper (dimmed when locked).
func _make_ability_btn_content(b: Button) -> Dictionary:
	var content := Control.new()
	content.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	content.mouse_filter = Control.MOUSE_FILTER_IGNORE
	b.add_child(content)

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
	_fit_btn_name_strip(b, name_label, icon)
	return {"icon": icon, "name_label": name_label, "content": content}


## The building buttons: two rows of four filling the LEFT section; the 8th slot is the IDLE finder.
## Wrapped in a rarity-tier-bordered panel so it matches the resource table / info / profile borders.
func _build_building_grid(parent: Control) -> void:
	var panel := PanelContainer.new()
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_build_panel_style = _make_button_grid_panel_style()
	panel.add_theme_stylebox_override("panel", _build_panel_style)
	parent.add_child(panel)
	var specs: Array[Dictionary] = BUILDING_GRID.duplicate(true)
	for def: EIBuildingDef in EILibrary.building_defs():
		if EILibrary.mod_id_for_building(def.id) == "example_ei": continue
		if not specs.any(func(spec: Dictionary) -> bool: return spec["id"] == def.id):
			specs.append({"id": def.id, "badge": ""})
	# Eight real commands fit two rows. Additional authored/mod choices get explicit
	# pages rather than a wheel-only strip or silently missing controls.
	var pages: TabContainer = null
	if specs.size() > 8:
		pages = TabContainer.new()
		pages.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		pages.size_flags_vertical = Control.SIZE_EXPAND_FILL
		panel.add_child(pages)
	for start in range(0, specs.size(), 8):
		var grid := GridContainer.new()
		grid.name = "Build %d" % (start / 8 + 1)
		grid.columns = 4
		grid.add_theme_constant_override("h_separation", BTN_GRID_SEP)
		grid.add_theme_constant_override("v_separation", BTN_GRID_SEP)
		grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		grid.size_flags_vertical = Control.SIZE_EXPAND_FILL
		grid.mouse_filter = Control.MOUSE_FILTER_IGNORE
		(pages if pages != null else panel).add_child(grid)
		for spec: Dictionary in specs.slice(start, mini(start + 8, specs.size())):
			grid.add_child(_make_idle_cell(spec["badge"]) if spec["id"] == &"_idle" else _make_building_cell(spec))


## One building cell: a stretching button with the building image anchored LEFT, the faction-resolved
## name along the bottom, a SHIFT-hotkey badge at the TOP-RIGHT, and the per-resource cost beneath it.
## Pressing it arms the placement (controller callback); hovering pops the details.
func _make_building_cell(spec: Dictionary) -> Control:
	var def: EIBuildingDef = EILibrary.building_def(spec["id"])
	var b := Button.new()
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.size_flags_vertical = Control.SIZE_EXPAND_FILL
	b.mouse_filter = Control.MOUSE_FILTER_STOP
	b.clip_contents = true
	b.pressed.connect(_arm_building.bind(def))
	var parts := _make_building_btn_content(b)
	var icon: TextureRect = parts["icon"]
	var name_lbl: Label = parts["name_label"]
	name_lbl.text = def.display_name
	var cost: RichTextLabel = parts["cost_label"]
	_fit_btn_name_strip(b, name_lbl, icon, cost, def.cost.size())
	_cost_rows.append({"label": cost, "cost": (func() -> Dictionary: return def.cost), "multiline": true})
	_add_hotkey_badge(b, spec["badge"], true)
	b.mouse_entered.connect(_show_build_detail.bind(def, b))
	b.mouse_exited.connect(_hide_build_detail)
	# Touch has no hover, so the details above are unreachable by finger; TouchTooltip serves this on
	# press-and-hold. Desktop keeps the richer hover card and gets no native tooltip competing with it.
	if UITouch.is_touch_device():
		b.tooltip_text = _build_tooltip_text(def)
	_build_entries.append({"def": def, "button": b, "icon": icon, "name_label": name_lbl})
	return b


## The IDLE villager finder, folded into the grid's 8th slot: a stretching "IDLE: N" button whose press
## jumps the camera + selection to the nearest idle villager (controller callback), with a ⇧F badge.
func _make_idle_cell(badge: String) -> Control:
	_idle_btn = Button.new()
	_idle_btn.text = "IDLE: 0"
	_idle_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_idle_btn.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_idle_btn.mouse_filter = Control.MOUSE_FILTER_STOP
	UITextStandard.attach(_idle_btn, UITextStandard.Role.HEADER, {
		"base_size": 14, "keep_color": true, "outlined": false, "context": EIWidgets.TEXT_CONTEXT,
	})
	_idle_btn.clip_text = true
	_idle_btn.pressed.connect(_idle_pressed)
	_add_hotkey_badge(_idle_btn, badge, true)
	return _idle_btn


## Pin a hotkey badge ("⇧Q" / "1") to a button corner. `top_right` puts it at the top-right (build
## buttons); otherwise top-left (god abilities, with an enlarged number). Mouse-transparent, on top.
func _add_hotkey_badge(btn: Button, text: String, top_right: bool = false, font_size: int = 12) -> void:
	var badge := Label.new()
	badge.text = text
	UITextStandard.attach(badge, UITextStandard.Role.STAT, {
		"base_size": font_size, "color": Color(1.0, 0.96, 0.7), "outlined": true,
		"context": EIWidgets.TEXT_CONTEXT,
	})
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


## The center cluster: a resource TABLE (left) · the player profile picture (center) · the Research /
## Level Up buttons (right). The flanking columns are EQUAL-WIDTH expanders and the picture is a fixed
## width, so it sits at the EXACT screen center; the flanking panels fill their columns.
func _build_center_cluster(parent: Control) -> void:
	var box := HBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	box.size_flags_vertical = Control.SIZE_EXPAND_FILL
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(box)

	var left_wrap := HBoxContainer.new()
	left_wrap.alignment = BoxContainer.ALIGNMENT_END
	left_wrap.custom_minimum_size = Vector2(CENTER_SIDE_W, 0)
	left_wrap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left_wrap.size_flags_vertical = Control.SIZE_EXPAND_FILL
	left_wrap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(left_wrap)
	left_wrap.add_child(_build_resource_table())

	box.add_child(_build_profile_pic())

	var right_wrap := HBoxContainer.new()
	right_wrap.alignment = BoxContainer.ALIGNMENT_BEGIN
	right_wrap.custom_minimum_size = Vector2(CENTER_SIDE_W, 0)
	right_wrap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	right_wrap.size_flags_vertical = Control.SIZE_EXPAND_FILL
	right_wrap.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(right_wrap)
	right_wrap.add_child(_build_info_buttons())


## A thin rarity-tinted stylebox over a translucent dark fill, recolored to the civ tier by
## _update_rarity_borders. Used for the resource-table and info-button borders.
func _make_rarity_panel_style(width: int) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.0, 0.0, 0.0, 0.30)
	sb.set_corner_radius_all(4)
	sb.set_border_width_all(width)
	sb.border_color = Constants.RARITY_COLORS.get(Constants.Rarity.COMMON, Color.WHITE)
	sb.set_content_margin_all(6)
	return sb


## Panel style for the button GRIDS (building buttons / god abilities): the rarity-tier border PLUS a
## civ-colored FILL. The buttons are opaque and fill their cells, so only the grid's separation gaps and
## inner margin show this fill — painting a thick civ-tier border BETWEEN every button to match the outer
## frame. Recolored (border + fill together) by _update_rarity_borders as the civ levels up.
func _make_button_grid_panel_style() -> StyleBoxFlat:
	var sb := _make_rarity_panel_style(RARITY_PANEL_BORDER_W)
	sb.bg_color = Constants.RARITY_COLORS.get(Constants.Rarity.COMMON, Color.WHITE)
	return sb


## The resource readout as a TABLE (name | right-aligned value); Pop sits in the last row under Metal.
## The panel expands to fill the section width (rarity-colored border) and the 5 rows fill the bar height.
func _build_resource_table() -> Control:
	var panel := PanelContainer.new()
	panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_res_panel_style = _make_rarity_panel_style(RARITY_PANEL_BORDER_W)
	panel.add_theme_stylebox_override("panel", _res_panel_style)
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
	grid.add_child(_make_res_cell("Pop", Color(0.88, 0.9, 0.95), false))
	_pop_label = _make_res_cell("0/0", Color(0.88, 0.9, 0.95), true)
	grid.add_child(_pop_label)
	return panel


## One resource-table cell: a left-aligned name or a right-aligned value, in the resource's color.
func _make_res_cell(text: String, color: Color, value: bool) -> Label:
	var l := Label.new()
	l.text = text
	UITextStandard.attach(l, UITextStandard.Role.STAT, {
		"base_size": RES_FONT_SIZE, "color": color, "outlined": false,
		"context": EIWidgets.TEXT_CONTEXT,
	})
	l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	l.size_flags_vertical = Control.SIZE_EXPAND_FILL
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if value:
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return l


## The Research / Level Up buttons (right of the picture), wrapped in a rarity-colored border that fills
## the section width. Copies of the command-center popup's buttons (same EIProgressButton overlays +
## EICivCommands queue / affordability logic), acting on the faction's DEFAULT command center.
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

	# Empty button text: the title is an overlay label above the bottom cost strip (written by the shared
	# EICivCommands updater via the "title_label" meta). The progress getter is the LAST argument so the
	# inline lambda closes cleanly.
	# Plain "Research" button: keeps the progress ring (the active research fills it) but now OPENS the
	# research tree popup instead of researching the next item inline. The whole tech tree is authored +
	# browsed there (EIResearchPopup); per-item research happens by clicking a node.
	_bar_research_btn = EIWidgets.make_progress_button("",
		func() -> float: return EICivCommands.research_fraction(world.player_state()) if world != null else 0.0)
	_bar_research_btn.custom_minimum_size = Vector2(120, 44)
	_bar_research_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_bar_research_btn.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_bar_research_btn.pressed.connect(func() -> void:
		if _open_research.is_valid():
			_open_research.call())
	col.add_child(_bar_research_btn)
	var research_title: Label = _make_button_overlay_title(_bar_research_btn)
	research_title.text = "Research"
	_bar_research_btn.set_meta("title_label", research_title)

	_bar_levelup_btn = EIWidgets.make_progress_button("",
		func() -> float: return EICivCommands.levelup_fraction(world.player_state()) if world != null else 0.0)
	_bar_levelup_btn.custom_minimum_size = Vector2(120, 44)
	_bar_levelup_btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_bar_levelup_btn.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_bar_levelup_btn.pressed.connect(func() -> void:
		EICivCommands.levelup_or_queue(world.player_state())
		refresh())
	col.add_child(_bar_levelup_btn)
	_bar_levelup_btn.set_meta("title_label", _make_button_overlay_title(_bar_levelup_btn))
	_bar_levelup_cost = _make_button_bottom_cost(_bar_levelup_btn)
	return panel


## A cost caption pinned along the BOTTOM edge of a Research / Level Up button so the button visually
## ENCOMPASSES its resource cost. Sized explicitly (a corner-anchored fit_content label can collapse).
func _make_button_bottom_cost(btn: Button) -> RichTextLabel:
	var cost := EIWidgets.make_cost_label()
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
## bottom cost strip. Driven by the shared updater through the button's "title_label" meta.
func _make_button_overlay_title(btn: Button) -> Label:
	var t := Label.new()
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	t.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	t.clip_text = true
	_std_hud(t, UITextStandard.Role.HEADER, 15, false, true)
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


## The profile-picture panel: a fixed-width column filling the bar height, with a THICK rarity-colored
## border (recolored to the civ tier), the player's focus-cropped avatar, and a name strip along its
## bottom. The guild color shows through as the fallback.
func _build_profile_pic() -> Control:
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(PROFILE_WIDTH, 0)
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
	_profile_panel_style = _profile_border_style

	# A single content wrapper fills the panel; the avatar COVERS it (centered, cover-cropped) and the
	# translucent name strip FLOATS over its bottom edge — so the picture stays perfectly centered and
	# the label sits on top of it, instead of the strip stealing vertical space and pushing the pic up.
	var content := Control.new()
	content.size_flags_vertical = Control.SIZE_EXPAND_FILL
	content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	content.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(content)

	_profile_pic = TextureRect.new()
	_profile_pic.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_profile_pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_profile_pic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	_profile_pic.mouse_filter = Control.MOUSE_FILTER_IGNORE
	content.add_child(_profile_pic)

	var strip := PanelContainer.new()
	strip.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	strip.offset_top = -PROFILE_NAME_H
	strip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var strip_style := StyleBoxFlat.new()
	strip_style.bg_color = Color(0.0, 0.0, 0.0, 0.55)
	strip_style.set_content_margin_all(2)
	strip.add_theme_stylebox_override("panel", strip_style)
	content.add_child(strip)
	_profile_name_label = Label.new()
	_profile_name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_profile_name_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_profile_name_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	_profile_name_label.clip_text = true
	UITextStandard.attach(_profile_name_label, UITextStandard.Role.CAPTION, {
		"base_size": 14, "color": Color.WHITE, "outlined": false,
		"context": EIWidgets.TEXT_CONTEXT,
	})
	_profile_name_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	strip.add_child(_profile_name_label)
	return panel


## Set the profile picture + player name from ProfileMgr (square-cropped with the card's authored focus,
## the SAME consumer as the TCG profile pics). Recolors the fallback panel bg to the guild. Called once.
func _apply_profile_picture() -> void:
	if _profile_panel_style != null and world != null:
		var guild: Color = EILibrary.faction_fill_color(world.player_faction)
		_profile_panel_style.bg_color = guild
	var pm := _root.get_node_or_null("/root/ProfileMgr") if _root != null else null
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
	_profile_pic.texture = tex


## God-ability bar (1–8), filling the RIGHT section: a 2×4 grid showing each special's FULL widescreen
## card art + name (filled by _refresh_ability_bar), each with a top-left hotkey number + cooldown overlay.
func _build_ability_bar(parent: Control) -> void:
	var panel := PanelContainer.new()
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ability_panel_style = _make_button_grid_panel_style()
	panel.add_theme_stylebox_override("panel", _ability_panel_style)
	parent.add_child(panel)
	var grid := GridContainer.new()
	grid.columns = 4
	# Civ-colored fill shows through these gaps → a thick civ border between every ability button.
	grid.add_theme_constant_override("h_separation", BTN_GRID_SEP)
	grid.add_theme_constant_override("v_separation", BTN_GRID_SEP)
	grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.size_flags_vertical = Control.SIZE_EXPAND_FILL
	grid.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(grid)
	for i in range(EIGodAbilities.SLOT_COUNT):
		grid.add_child(_make_ability_cell(i))


## One god-ability cell: a stretching button (card art right + name bottom), an enlarged top-left hotkey
## number, and an EIAbilityCooldown overlay that greys it out + draws a circular countdown while cooling.
func _make_ability_cell(i: int) -> Control:
	var b := Button.new()
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.size_flags_vertical = Control.SIZE_EXPAND_FILL
	b.mouse_filter = Control.MOUSE_FILTER_STOP
	b.clip_contents = true
	b.pressed.connect(_arm_ability.bind(i))
	var parts := _make_ability_btn_content(b)
	var icon: TextureRect = parts["icon"]
	var nl: Label = parts["name_label"]
	var content: Control = parts["content"]
	var cd := EIAbilityCooldown.new()
	cd.remaining_source = func() -> float:
		if world == null:
			return 0.0
		var s := world.player_state()
		if s == null or s.god == null:
			return 0.0
		return s.god.cooldown_remaining(i)
	b.add_child(cd)
	_add_hotkey_badge(b, str(i + 1), false, ABILITY_NUM_FONT)
	_ability_entries.append({"button": b, "name_label": nl, "icon": icon, "content": content, "cooldown": cd, "slot": i})
	return b


# ---------------------------------------------------------------------------
# Refresh (data-binding from world / faction state)
# ---------------------------------------------------------------------------

func refresh() -> void:
	if world == null:
		return
	var eco := world.player_economy()
	var st := world.player_state()
	if eco != null:
		for res: int in _res_labels.keys():
			_res_labels[res].text = "%d" % eco.get_amount(res)
		_pop_label.text = "%d/%d" % [eco.pop_used, eco.pop_cap]
	if st != null:
		_update_rarity_borders(st.civ.current_tier)
		# The bar Research button is a plain popup-opener now (its ring still fills from research_fraction);
		# only the Level Up button keeps its inline title/cost refresh.
		EICivCommands.update_levelup_button(_bar_levelup_btn, _bar_levelup_cost, st, eco)
		if _idle_btn != null:
			var idle_count: int = world.get_idle_villagers(world.player_faction).size()
			_idle_btn.text = "IDLE: %d" % idle_count
			_idle_btn.disabled = idle_count <= 0
		_refresh_ability_bar(st)

	if not _profile_applied:
		_profile_applied = true
		_apply_profile_picture()

	_refresh_costs(eco)
	_refresh_build_names()


## Update every bottom-bar build button's in-button cost caption — each resource component green when
## affordable, red when not.
func _refresh_costs(eco: EIEconomy) -> void:
	for row: Dictionary in _cost_rows:
		var label: RichTextLabel = row["label"]
		if not is_instance_valid(label):
			continue
		var getter: Callable = row["cost"]
		if row.get("multiline", false):
			EIWidgets.set_cost_label_lines(label, getter.call(), eco)
		else:
			EIWidgets.set_cost_label(label, getter.call(), eco)


## Fill in each building button's image + faction-resolved name once the world (and faction) exist.
func _refresh_build_names() -> void:
	if world == null:
		return
	for entry: Dictionary in _build_entries:
		if entry.get("art_done", false):
			continue
		entry["art_done"] = true
		var def: EIBuildingDef = entry["def"]
		var icon: TextureRect = entry["icon"]
		var name_label: Label = entry["name_label"]
		name_label.text = EILibrary.display_name_for(def, world.player_faction)
		icon.texture = _building_button_texture(def)
	_layout_sections.call_deferred()


## Resolve a building's display image (cached per id, shared with the hover details popup): an editor-
## assigned 2D profile image wins; else a LIVE isometric render of the real 3D model (parked under
## _thumb_root); else the procedural pictograph.
func _building_button_texture(def: EIBuildingDef) -> Texture2D:
	if def == null:
		return null
	if _building_img_cache.has(def.id):
		return _building_img_cache[def.id]
	var faction: int = world.player_faction
	var thumb_img: Texture2D = EILibrary.load_image_texture(EILibrary.building_thumb_path(def.id, faction))
	if thumb_img != null:
		_building_img_cache[def.id] = thumb_img
		return thumb_img
	if _thumb_root != null:
		var thumb := EIModelThumbnail.new()
		_thumb_root.add_child(thumb)
		if thumb.setup_building(def.id, faction, 1):
			var tex: Texture2D = thumb.get_texture()
			_building_img_cache[def.id] = tex
			return tex
		thumb.queue_free()
	var picto: Texture2D = EIBuildingIcon.building_texture(def, faction)
	_building_img_cache[def.id] = picto
	return picto


## Fill each ability button with its special's CARD ART (baked once) + name, and reflect lock state.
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
		if icon.texture == null:
			var src: Texture2D = CardDatabase.get_card_texture(def.card_id)
			if src != null:
				icon.texture = src
			btn.tooltip_text = def.display_name
		cd_overlay.total = def.cooldown
		if not st.god.is_unlocked(slot):
			btn.disabled = true
			content.modulate = Color(1.0, 1.0, 1.0, 0.4)
			# The greyed-out/dimmed button already communicates "locked" — no redundant "(Locked)" text.
			nl.text = def.display_name
		else:
			btn.disabled = false
			content.modulate = Color(1.0, 1.0, 1.0, 1.0)
			nl.text = def.display_name


## Recolor the rarity-tinted borders (profile picture, resource table, info buttons) to the civ tier's
## rarity color as the command center levels up. Only runs when the tier actually changes.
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
	# The building / god-ability grids carry a civ-colored FILL too (not just a border): the fill shows
	# through the inter-button gaps, so recolor border + fill together to keep those dividers on-tier.
	if _build_panel_style != null:
		_build_panel_style.border_color = col
		_build_panel_style.bg_color = col
	if _ability_panel_style != null:
		_ability_panel_style.border_color = col
		_ability_panel_style.bg_color = col


# ---------------------------------------------------------------------------
# Build-button hover details popup
# ---------------------------------------------------------------------------

func _show_build_detail(def: EIBuildingDef, button: Control) -> void:
	if def == null or world == null or _root == null:
		return
	if _btn_detail_panel == null:
		# The shared hover card — same widget the match hover uses (see HoverInfoCard).
		_btn_detail_panel = HoverInfoCard.new()
		_btn_detail_panel.set_body_width(280)
		_root.add_child(_btn_detail_panel)

	_btn_detail_panel.set_header(
		EILibrary.display_name_for(def, world.player_faction),
		_building_role_text(def),
		_building_button_texture(def),
		EILibrary.faction_fill_color(world.player_faction))
	_btn_detail_panel.clear_body()
	_btn_detail_panel.add_rich_line(
		"Cost: %s" % EIWidgets.cost_markup(def.cost, world.player_economy()))
	for line: String in _building_detail_lines(def):
		_btn_detail_panel.add_line(line)

	_btn_detail_panel.reset_size()
	var sz: Vector2 = _btn_detail_panel.size
	var vp: Vector2 = _root.get_viewport_rect().size
	var br: Rect2 = (button as Control).get_global_rect()
	var p := Vector2(br.position.x, br.position.y - sz.y - 6.0)
	p.x = clampf(p.x, 8.0, maxf(8.0, vp.x - sz.x - 8.0))
	p.y = clampf(p.y, 8.0, maxf(8.0, vp.y - sz.y - 8.0))
	_btn_detail_panel.position = p
	_btn_detail_panel.visible = true


func _hide_build_detail() -> void:
	if _btn_detail_panel != null and is_instance_valid(_btn_detail_panel):
		_btn_detail_panel.visible = false


## Public hide for the build-button details popup — the controller calls this when arming a placement so
## a lingering hover popup doesn't sit over the map.
func hide_build_detail() -> void:
	_hide_build_detail()


## The same information the hover card carries, flattened to plain text for `tooltip_text` — which is
## what makes it reachable on a touchscreen, where `mouse_entered` never fires and the hover card is
## therefore unreachable. The global TouchTooltip autoload serves any Control with tooltip_text on
## press-and-hold, so this needs no per-button wiring.
##
## Set on touch devices ONLY (docs/systems/ui/text.md's gating rule): a mouse already gets the
## richer hover card, and adding tooltip_text there would pop Godot's native tooltip on top of it.
func _build_tooltip_text(def: EIBuildingDef) -> String:
	var lines: PackedStringArray = PackedStringArray()
	lines.append(EILibrary.display_name_for(def, world.player_faction))
	lines.append(_building_role_text(def))
	lines.append("Cost: %s" % _plain_cost(def.cost))
	for line: String in _building_detail_lines(def):
		lines.append(line)
	return "\n".join(lines)


## Plain "60 Food, 20 Metal" (no BBCode) in the same stable resource order EIWidgets.cost_markup uses.
## Affordability is deliberately not encoded — a tooltip is read once, and the live green/red cost
## label under the button remains the affordability readout.
func _plain_cost(cost: Dictionary) -> String:
	if cost == null or cost.is_empty():
		return "Free"
	var parts: PackedStringArray = PackedStringArray()
	for res: int in EILibrary.ALL_RESOURCES:
		if cost.has(res):
			parts.append("%d %s" % [int(cost[res]), EILibrary.RESOURCE_NAMES.get(res, "?")])
	return ", ".join(parts)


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
