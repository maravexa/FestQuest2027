## CardDetailCreaturePanel — creature-only detail view.
## Shows stats, art, name, ATK/DEF/PASSIVE ability cells, aura info, flavor text, and type/rarity.
##
## Use this component directly in contexts that only need creature info (e.g. the card editor).
## Use CardPreviewController for the full two-column layout (creature + gear side by side).
##
## Layout (60/40 vertical split):
##   TOP 60%  — base stats filling above, card art anchored to bottom
##   BOTTOM 40% — title (10%), ATK/DEF abilities (40%), passive ability (40%),
##               footer (10%): guild (left) · card type (center) · subclass (right)
##
## All text auto-scales proportionally to card height via _scale_fonts().
##
## Public API:
##   update_card(card, is_hand_card, board_state, is_player) — populates all fields
##   apply_guild_style(guild) — applies guild-themed background/border to this panel
class_name CardDetailCreaturePanel
extends PanelContainer

const ArtworkService = preload("res://icons_tcg/scripts/presentation/card_artwork_service.gd")
## Shop previews request selected art at higher priority without blocking menu construction.
var asynchronous_artwork := false
var _detail_art_subscription := 0
var _detail_art_generation := 0

func _exit_tree() -> void:
	if _detail_art_subscription != 0:
		ArtworkService.shared().cancel(_detail_art_subscription)
	_detail_art_generation += 1

func _apply_detail_art(texture: Texture2D, generation: int) -> void:
	if generation != _detail_art_generation or _current_card == null:
		return
	_art_rect.texture = texture
	_art_rect.visible = texture != null
	_art_fallback.visible = texture == null

func _retry_detail_art() -> void:
	if _detail_art_subscription < 0 and _current_card != null:
		_detail_art_subscription = ArtworkService.shared().subscribe(
			CardDatabase.get_active_card_artwork_reference(_current_card.definition.id), self,
			_apply_detail_art.bind(_detail_art_generation), 20)
		if _detail_art_subscription < 0:
			get_tree().process_frame.connect(_retry_detail_art, CONNECT_ONE_SHOT)

func release_art() -> void:
	_detail_art_generation += 1
	if _detail_art_subscription != 0:
		ArtworkService.shared().cancel(_detail_art_subscription)
	_detail_art_subscription = 0
	_current_card = null
	if _art_rect != null:
		_art_rect.texture = null
		_art_rect.hide()

const FactionTheme = preload("res://icons_tcg/scripts/faction_theme.gd")
var _guild_orb: TextureRect
var _orb_faction := 0

## Emitted when a card region is clicked while interactive mode is on (off by default). The region
## name is one of: "art" (card image), "stats" (the top stats bar), "name" (the card-name line),
## "atk"/"def" (the ability cells), "passive" (the passive-ability cell). The card editor uses this to
## drive its context-sensitive edit panel from clicks on the live preview.
signal region_clicked(region: StringName)

## Emitted in EDITABLE mode (off by default) when an inline edit on the card face is committed. The
## card editor connects this and writes the value back into the live card definition. `path` names the
## field:
##   "card_name" · "hp" · "attack" · "defense" · "speed" · "flavor_text" · "subclass" (text/int)
##   "faction" · "card_class" · "season" · "living_type" (enum id)
##   "<slot>.name" · "<slot>.description" · "<slot>.attack_type" where <slot> is atk/def/passive/gear/special
## `value` is a String for text, or an int for stats / enum ids / attack types.
signal edit_committed(path: StringName, value: Variant)

# ---------------------------------------------------------------------------
# UI references
# ---------------------------------------------------------------------------

var _hp_stat: Label = null
var _dmg_stat: Label = null
var _shd_stat: Label = null
var _spd_stat: Label = null
var _hp_sub: Label = null
var _dmg_sub: Label = null
var _shd_sub: Label = null
var _spd_sub: Label = null
var _card_name_label: Label = null
var _living_type_icon: TextureRect = null
var _living_type_icon_bg: PanelContainer = null
var _living_type_spacer: Control = null
var _season_badge_bg: PanelContainer = null
var _season_label: Label = null
var _season_spacer: Control = null
var _art_rect: TextureRect = null
var _art_fallback: ColorRect = null
var _atk_ability_cell: PanelContainer = null
var _atk_ability_text: RichTextLabel = null
var _atk_attack_icon: TextureRect = null
var _def_ability_cell: PanelContainer = null
var _def_ability_text: RichTextLabel = null
var _def_attack_icon: TextureRect = null
var _passive_ability_cell: PanelContainer = null
var _passive_ability_text: RichTextLabel = null
var _flavor_text_label: Label = null
var _type_label: Label = null
var _guild_label: Label = null
var _subclass_label: Label = null
var _rarity_label: Label = null
var _name_panel: PanelContainer = null
var _footer_panel: PanelContainer = null
var _aura_section: VBoxContainer = null
var _aura_text: Label = null
var _last_scaled_height: float = -1.0
var _art_container_style: StyleBoxFlat = null
var _current_guild_accent: Color = Color.GRAY
var _rarity_panel_style: StyleBoxFlat = null
## The two top-half regions kept as members so interactive mode can make them clickable (the rest of
## the clickable regions — name panel, ability cells, footer — are already members above).
var _stats_area: VBoxContainer = null
var _top_section: VBoxContainer
var _bottom_section: VBoxContainer
var _primary_ability_row: HBoxContainer

## Alternate rules can allocate space without depending on this component's node hierarchy.
func set_section_proportions(top: float, bottom: float, primary_ability: float) -> void:
	_top_section.size_flags_stretch_ratio = maxf(0.01, top)
	_bottom_section.size_flags_stretch_ratio = maxf(0.01, bottom)
	_primary_ability_row.size_flags_stretch_ratio = maxf(0.01, primary_ability)

func set_primary_attack_icon_visible(shown: bool) -> void:
	_atk_attack_icon.visible = shown
	(_atk_attack_icon.get_parent() as Control).visible = shown

## Named stat cells keep value/caption visibility and alignment together.
func set_stat_display(key: StringName, value: String, caption: String, shown: bool = true) -> void:
	var cells := stat_controls(key)
	if cells.is_empty():
		return
	cells.value.text = value
	cells.caption.text = caption
	cells.value.visible = shown
	cells.caption.visible = shown

func stat_controls(key: StringName) -> Dictionary:
	match key:
		&"hp": return {"value": _hp_stat, "caption": _hp_sub}
		&"damage": return {"value": _dmg_stat, "caption": _dmg_sub}
		&"shield": return {"value": _shd_stat, "caption": _shd_sub}
		&"speed": return {"value": _spd_stat, "caption": _spd_sub}
	return {}
var _art_container: PanelContainer = null
## Interactive (editor) mode: when on, the card regions emit region_clicked on a left click.
var _interactive_regions: bool = false
var _interactive_wired: bool = false
## A golden border drawn over the currently-highlighted region (editor only) so the card shows which
## area the right-hand settings panel is editing. A single top_level overlay repositioned over the
## region's rect; hidden when no region is highlighted.
var _region_highlight: Panel = null
var _highlighted_region: StringName = &""

## EDITABLE (card-editor) mode — strictly gated; OFF for every read-only consumer (shop / hover /
## detail views), so their rendering is byte-for-byte unchanged. When ON, the four base-stat numbers
## catch left-clicks and open a compact inline editor (a stat-coloured textbox + −/+ buttons) right on
## the card; everything else is edited via the right-hand panel (see set_interactive / region_clicked).
var _editable: bool = false
var _editable_wired: bool = false
## The card currently shown — the inline stat editor reads the BASE value from its definition (the
## visible stat text is effective cur/max, so we can't parse the edit target out of the label).
var _current_card: TCGCardInstance = null
## Inspection uses UI text floors; compact authored card faces keep geometric sizing.
var inspection_font_roles := false
var inspection_render_scale := 1.0

func set_inspection_scale(value: float) -> void:
	if is_equal_approx(value,inspection_render_scale): return
	inspection_render_scale = maxf(.01,value)
	_last_scaled_height = -1
	_scale_fonts()

## The active transient inline stat editor overlay (the −/+ textbox HBox), or null.
var _inline_editor: Control = null

# ---------------------------------------------------------------------------
# Lifecycle
# ---------------------------------------------------------------------------

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	_apply_default_style()
	add_child(_build_detail_vbox())
	_build_region_highlight()
	FactionTheme.events.changed.connect(_refresh_faction_orb)
	ProfileMgr.profile_switched.connect(_refresh_faction_orb)
	ProfileMgr.profile_created.connect(_refresh_faction_orb)
	ProfileMgr.profile_deleted.connect(_refresh_faction_orb)
	resized.connect(_scale_fonts)
	resized.connect(_reposition_region_highlight)
	call_deferred("_scale_fonts")
	# ESC-to-cancel for the inline editor is only needed in editable mode; set_editable() turns it on.
	set_process_unhandled_key_input(false)
	set_process(false)

## Builds the golden region-highlight overlay (a top_level Panel floating over the card, like the
## inline editor). Hidden until a region is highlighted via set_highlighted_region().
func _build_region_highlight() -> void:
	_region_highlight = Panel.new()
	_region_highlight.top_level = true
	_region_highlight.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_region_highlight.visible = false
	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = Color(1.0, 1.0, 1.0, 0.0)  # transparent fill — only the border reads
	style.border_color = Color("#FFC23B")
	style.set_border_width_all(3)
	style.set_corner_radius_all(5)
	_region_highlight.add_theme_stylebox_override("panel", style)
	add_child(_region_highlight)

# ---------------------------------------------------------------------------
# Public API
# ---------------------------------------------------------------------------

## Populate all creature detail fields from a TCGCardInstance.
## Pass board_state and is_player to show active aura descriptions (board context).
func update_card(card: TCGCardInstance, is_hand_card: bool = false, board_state: TCGBoardState = null, is_player: bool = true) -> void:
	_populate_card_detail(card, is_hand_card)
	_populate_aura_info(card, board_state, is_player)
	# Cell visibility / sizes can shift with the new card (e.g. GEAR hides DEF/PASSIVE), so re-fit the
	# region highlight once the new layout settles.
	if _region_highlight != null:
		call_deferred("_reposition_region_highlight")

## Apply guild-themed background and border to this panel.
## Call after update_card() when the card's faction changes.
func apply_guild_style(guild: Constants.GuildFaction) -> void:
	var guild_fill: Color = Constants.GUILD_FILL_COLORS.get(guild, Color.GRAY)
	var guild_accent: Color = Constants.GUILD_ALT_COLORS.get(guild, guild_fill)
	_current_guild_accent = guild_accent
	var bg_color: Color = guild_fill.lerp(Color.BLACK, 0.5)
	bg_color.a = 0.85
	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = bg_color
	style.border_color = guild_accent
	style.set_border_width_all(3)
	style.set_corner_radius_all(6)
	style.content_margin_top = 8
	style.content_margin_bottom = 8
	style.content_margin_left = 10
	style.content_margin_right = 10
	add_theme_stylebox_override("panel", style)
	if _art_container_style != null:
		_art_container_style.border_color = guild_accent
		_art_container_style.set_border_width_all(2)
	if _rarity_panel_style != null:
		_rarity_panel_style.border_color = guild_accent
		var rarity_bg: Color = guild_fill
		rarity_bg.a = 0.05
		_rarity_panel_style.bg_color = rarity_bg
	if _name_panel != null:
		var name_style: StyleBoxFlat = StyleBoxFlat.new()
		name_style.bg_color = Color(0.0, 0.0, 0.0, 0.0)
		name_style.border_color = guild_accent
		name_style.set_border_width_all(1)
		name_style.set_corner_radius_all(3)
		name_style.content_margin_top = 2
		name_style.content_margin_bottom = 2
		name_style.content_margin_left = 4
		name_style.content_margin_right = 4
		_name_panel.add_theme_stylebox_override("panel", name_style)

# ---------------------------------------------------------------------------
# Interactive regions (editor only)
# ---------------------------------------------------------------------------

## Enable (or disable) click routing on the card regions. Off by default, so every other use of this
## panel — the floating hover preview, the deck-builder shop preview — stays fully mouse-transparent.
## With it on, the art image, stats bar, name line, ATK/DEF cells, and passive cell catch left-clicks and
## emit region_clicked(<region>); the card editor maps those to its context-sensitive edit panel.
func set_interactive(on: bool) -> void:
	_interactive_regions = on
	var regions: Dictionary = _interactive_region_map()
	for region: StringName in regions:
		var ctrl: Control = regions[region]
		if ctrl == null:
			continue
		ctrl.mouse_filter = Control.MOUSE_FILTER_STOP if on else Control.MOUSE_FILTER_IGNORE
		if on:
			ctrl.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	# Wire the gui_input handlers once (the bound Callable can't be cheaply checked with is_connected).
	if on and not _interactive_wired:
		_interactive_wired = true
		for region: StringName in regions:
			var ctrl: Control = regions[region]
			if ctrl != null:
				ctrl.gui_input.connect(_on_region_gui_input.bind(region))

## The clickable regions keyed by the region name emitted to region_clicked.
##
## The ATK cell is listed ONCE, under &"atk". A GEAR / SPECIAL card renders its single ability into
## that same cell (see the card_class match in the refresh), so the cell answers to three names — but
## it may only be WIRED once, or one click would emit three times. The extra names are resolved on the
## way out (_resolve_region) and on the way back in (_region_control), not by duplicating the entry.
func _interactive_region_map() -> Dictionary:
	return {
		&"art": _art_container,
		&"stats": _stats_area,
		&"name": _name_panel,
		&"atk": _atk_ability_cell,
		&"def": _def_ability_cell,
		&"passive": _passive_ability_cell,
		&"footer": _footer_panel,
	}

## The region name a click on `region` reports. Everything is itself except the shared ability cell,
## which reports what it is CURRENTLY RENDERING: &"gear" on a GEAR card, &"special" on a SPECIAL card,
## &"atk" on a creature. Without this the card editor received &"atk" for every card class and opened
## the Attack form over a gear or special card, which has no attack ability to edit.
func _resolve_region(region: StringName) -> StringName:
	if region != &"atk" or _current_card == null or _current_card.definition == null:
		return region
	match _current_card.definition.card_class:
		Constants.CardClass.GEAR:
			return &"gear"
		Constants.CardClass.SPECIAL:
			return &"special"
	return region

## The Control a region name highlights — the inverse of _resolve_region, so the golden border still
## lands on the shared ability cell when the editor asks to highlight &"gear" / &"special".
func _region_control(region: StringName) -> Control:
	if region == &"gear" or region == &"special":
		return _atk_ability_cell
	return _interactive_region_map().get(region, null) as Control

func _on_region_gui_input(event: InputEvent, region: StringName) -> void:
	if not _interactive_regions:
		return
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		region_clicked.emit(_resolve_region(region))
		accept_event()

## Draws the golden highlight border over `region` (one of the _interactive_region_map keys), or
## clears it when the region is empty/unknown/hidden. The card editor calls this on a region click so
## the card shows which area the right-hand panel is editing.
func set_highlighted_region(region: StringName) -> void:
	_highlighted_region = region
	set_process(not region.is_empty())
	_reposition_region_highlight()

## Repositions the highlight overlay over the currently-highlighted region's on-screen rect, or hides
## it. Re-run on resize and after each card refresh (region rects shift with layout).
func _reposition_region_highlight() -> void:
	if _region_highlight == null:
		return
	var ctrl: Control = _region_control(_highlighted_region)
	if ctrl == null or not ctrl.is_visible_in_tree():
		_region_highlight.visible = false
		return
	var r: Rect2 = ctrl.get_global_rect()
	if r.size.x <= 0.0 or r.size.y <= 0.0:
		_region_highlight.visible = false
		return
	_region_highlight.global_position = r.position
	_region_highlight.size = r.size / _region_highlight.get_global_transform().get_scale().abs()
	_region_highlight.visible = true

# ---------------------------------------------------------------------------
# Inline editing on the card face (editor only)
# ---------------------------------------------------------------------------

## Turn the card face into a live-edit surface (off by default — read-only consumers never call this).
## Only the four base-stat numbers are inline-editable on the card (a compact, stat-coloured textbox
## with −/+ step buttons — see _begin_stat_inline_edit). Everything else (name, abilities, identity,
## footer) is edited via the right-hand settings panel, reached by clicking the card region
## (set_interactive / region_clicked), so those elements stay mouse-transparent and pass their clicks
## down to their region container. Each committed stat edit is reported through edit_committed(path, value).
func set_editable(on: bool) -> void:
	_editable = on
	# ESC cancels an open inline editor — only listen while editable so read-only consumers stay inert.
	set_process_unhandled_key_input(on)
	if on and not _editable_wired:
		_editable_wired = true
		for path: StringName in _editable_targets():
			var c: Control = _editable_targets()[path]
			if c != null:
				c.gui_input.connect(_on_editable_gui_input.bind(path))
	# Toggle hit-testing + cursor on the four stat numbers; the rest of the card face stays transparent.
	var filter: Control.MouseFilter = Control.MOUSE_FILTER_STOP if on else Control.MOUSE_FILTER_IGNORE
	for path: StringName in _editable_targets():
		var c: Control = _editable_targets()[path]
		if c != null:
			c.mouse_filter = filter
			if on:
				c.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND

## The inline click-to-edit elements keyed by the edit path — the four base-stat numbers only.
func _editable_targets() -> Dictionary:
	return {
		&"hp": _hp_stat,
		&"attack": _dmg_stat,
		&"defense": _shd_stat,
		&"speed": _spd_stat,
	}

func _on_editable_gui_input(event: InputEvent, path: StringName) -> void:
	if not _editable:
		return
	if event is InputEventMouseButton and (event as InputEventMouseButton).pressed \
			and (event as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT:
		# Editing a stat also surfaces the base-stats settings + highlight on the right (the whole top
		# bar reads as one region), so a stat-number click and a top-bar-background click behave alike.
		region_clicked.emit(&"stats")
		_open_edit_for_path(path)
		accept_event()

## Opens the compact, stat-coloured inline editor for one of the four base stats, seeded from the live
## definition's BASE value (the on-card number is the effective cur/max, so it can't be parsed back).
func _open_edit_for_path(path: StringName) -> void:
	if _current_card == null:
		return
	var d: CardDefinition = _current_card.definition
	match path:
		&"hp":
			_begin_stat_inline_edit(path, _hp_stat, d.hp, Constants.STAT_COLORS.hp)
		&"attack":
			_begin_stat_inline_edit(path, _dmg_stat, d.attack, Constants.STAT_COLORS.dmg)
		&"defense":
			_begin_stat_inline_edit(path, _shd_stat, d.defense, Constants.STAT_COLORS.shd)
		&"speed":
			_begin_stat_inline_edit(path, _spd_stat, d.speed, Constants.STAT_COLORS.spd)

# ── The compact base-stat inline editor ───────────────────────────────────────────────────────────

## Spawns the compact stat editor centred over the clicked stat number: a 3-character-wide textbox
## flanked by −/+ step buttons, all painted in the stat's colour (HP green, DMG red, SHD blue, SPD
## purple) — so a stat keeps its identity while editing instead of turning white. The buttons step the
## value by ±1; typing or stepping commits live through edit_committed(path, value). The editor floats
## as a top_level child over the card; any previously open editor commits first.
func _begin_stat_inline_edit(path: StringName, anchor: Control, current: Variant, accent: Color) -> void:
	_close_inline_editor(true)
	if anchor == null:
		return
	var fs: int = _inline_font_size()
	var le_w: float = maxf(float(fs) * 1.9, 26.0)   # ~three digits wide
	var btn_w: float = maxf(float(fs) * 1.1, 16.0)

	var box: HBoxContainer = HBoxContainer.new()
	box.top_level = true
	box.mouse_filter = Control.MOUSE_FILTER_STOP    # catch clicks so they don't fall through to the card
	box.add_theme_constant_override("separation", 2)
	box.set_meta("edit_path", path)
	box.set_meta("edit_kind", "stat")

	var minus: Button = _make_stat_step_button("-", accent, fs)
	var le: LineEdit = LineEdit.new()
	le.text = str(int(current))
	le.alignment = HORIZONTAL_ALIGNMENT_CENTER
	le.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	le.size_flags_vertical = Control.SIZE_FILL
	le.custom_minimum_size = Vector2(le_w, 0.0)
	_style_inline_editor(le)
	le.add_theme_color_override("font_color", accent)  # keep the stat colour while editing (not white)
	var plus: Button = _make_stat_step_button("+", accent, fs)

	box.add_child(minus)
	box.add_child(le)
	box.add_child(plus)
	box.set_meta("line_edit", le)
	add_child(box)

	# Size to its content and centre on the stat number it replaces.
	var r: Rect2 = anchor.get_global_rect()
	var total_w: float = btn_w * 2.0 + le_w + 2.0 * 2.0
	var total_h: float = maxf(r.size.y, float(fs) + 10.0)
	box.size = Vector2(total_w, total_h)
	box.global_position = Vector2(
		r.position.x + (r.size.x - total_w) * 0.5,
		r.position.y + (r.size.y - total_h) * 0.5)
	minus.custom_minimum_size = Vector2(btn_w, total_h)
	plus.custom_minimum_size = Vector2(btn_w, total_h)

	_inline_editor = box

	le.text_submitted.connect(func(_t: String) -> void: _commit_editor_if_current(box))
	# Close (commit) only when focus leaves the WHOLE editor — clicking a step button keeps it open.
	for c: Control in [minus, le, plus]:
		c.focus_exited.connect(func() -> void: _maybe_close_stat_editor.call_deferred(box))
	minus.pressed.connect(func() -> void: _step_stat(box, le, -1))
	plus.pressed.connect(func() -> void: _step_stat(box, le, 1))

	le.grab_focus()
	le.select_all()

## A −/+ step button painted in the stat colour, on the same golden-bordered dark chrome as the textbox.
func _make_stat_step_button(glyph: String, accent: Color, fs: int) -> Button:
	var b: Button = Button.new()
	b.text = glyph
	b.focus_mode = Control.FOCUS_CLICK
	b.add_theme_font_size_override("font_size", maxi(12, fs))
	for col: String in ["font_color", "font_pressed_color", "font_focus_color"]:
		b.add_theme_color_override(col, accent)
	b.add_theme_color_override("font_hover_color", accent.lightened(0.3))
	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = Color(0.06, 0.06, 0.09, 0.98)
	style.border_color = Color("#FFC23B")
	style.set_border_width_all(2)
	style.set_corner_radius_all(3)
	for slot_name: String in ["normal", "hover", "pressed", "focus"]:
		b.add_theme_stylebox_override(slot_name, style)
	return b

## Steps the stat in the textbox by `delta` (clamped to 0–99) and commits it live.
func _step_stat(box: HBoxContainer, le: LineEdit, delta: int) -> void:
	var v: int = int(le.text) if le.text.strip_edges().is_valid_int() else 0
	v = clampi(v + delta, 0, 99)
	le.text = str(v)
	le.caret_column = le.text.length()
	var path: StringName = box.get_meta("edit_path", &"")
	if path != &"":
		edit_committed.emit(path, v)

## Deferred focus-out check: keeps the stat editor open while focus is still on one of its own controls
## (so clicking − or + doesn't tear it down), and commits + closes once focus leaves it entirely.
func _maybe_close_stat_editor(box: Control) -> void:
	if box != _inline_editor or not is_instance_valid(box):
		return
	var focus_owner: Control = get_viewport().gui_get_focus_owner()
	if focus_owner != null and (focus_owner == box or box.is_ancestor_of(focus_owner)):
		return
	_close_inline_editor(true)

## Cancels any open inline editor without committing — called by the card editor before loading a
## different card so a stale editor can't write the old value onto the freshly loaded one.
func cancel_inline_edit() -> void:
	_close_inline_editor(false)

## The inline editor font size, proportional to card height (shared by the styling + the size floor).
##
## Unlike the card's own composition text (_scale_fonts), this is an EDITING affordance laid over the
## card rather than part of it, so it takes the standard's short-window compensation: the panel and
## the canvas both shrink on a 1366x768 screen, which compounded to put the textbox under the
## physical floor at exactly the sizes where a mistyped stat is hardest to notice.
func _inline_font_size() -> int:
	var authored: float = maxf(12.0, size.y * 0.03)
	return roundi(authored * UITextStandard.growth_for(authored, self))

## Golden-bordered, dark styling for the inline stat textbox (the caller overrides font_color so the
## stat keeps its own colour). Applied to every relevant theme slot; unused slots are simply ignored.
func _style_inline_editor(ctrl: Control) -> void:
	ctrl.add_theme_font_size_override("font_size", _inline_font_size())
	var box: StyleBoxFlat = StyleBoxFlat.new()
	box.bg_color = Color(0.06, 0.06, 0.09, 0.98)
	box.border_color = Color("#FFC23B")  # golden highlight border around the element being edited
	box.set_border_width_all(2)
	box.set_corner_radius_all(3)
	box.set_content_margin_all(3)
	for slot_name: String in ["normal", "focus", "hover", "pressed", "read_only"]:
		ctrl.add_theme_stylebox_override(slot_name, box)
	ctrl.add_theme_color_override("font_color", Color.WHITE)

## Commit + tear down the open editor, but only if `ed` is still the active one (a stale editor losing
## focus during teardown is ignored, so it can't clobber a newly opened editor).
func _commit_editor_if_current(ed: Control) -> void:
	if ed != _inline_editor:
		return
	_close_inline_editor(true)

## ESC discards the open inline stat edit. Only processed in editable mode while an editor is open
## (set_editable toggles the listener).
func _unhandled_key_input(event: InputEvent) -> void:
	if _inline_editor == null:
		return
	var key: InputEventKey = event as InputEventKey
	if key != null and key.pressed and not key.echo and key.keycode == KEY_ESCAPE:
		_close_inline_editor(false)
		get_viewport().set_input_as_handled()

func _close_inline_editor(commit: bool) -> void:
	if _inline_editor == null or not is_instance_valid(_inline_editor):
		_inline_editor = null
		return
	var ed: Control = _inline_editor
	_inline_editor = null  # clear first so a focus_exited re-entry no-ops
	if commit:
		_emit_editor_value(ed)
	ed.queue_free()

## Reads the committed value off the open stat editor (its textbox child) and emits it, clamped to 0–99.
func _emit_editor_value(ed: Control) -> void:
	var path: StringName = ed.get_meta("edit_path", &"")
	if path == &"":
		return
	var le: LineEdit = ed.get_meta("line_edit", null) as LineEdit
	if le == null:
		return
	var t: String = le.text.strip_edges()
	if t.is_valid_int():
		edit_committed.emit(path, clampi(int(t), 0, 99))

# ---------------------------------------------------------------------------
# Build
# ---------------------------------------------------------------------------

func _apply_default_style() -> void:
	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = Color(0.1, 0.08, 0.15, 0.85)
	style.border_color = Color(0.3, 0.3, 0.5, 0.8)
	style.set_border_width_all(3)
	style.set_corner_radius_all(6)
	style.content_margin_top = 8
	style.content_margin_bottom = 8
	style.content_margin_left = 10
	style.content_margin_right = 10
	add_theme_stylebox_override("panel", style)

func _build_detail_vbox() -> VBoxContainer:
	var main_vbox: VBoxContainer = VBoxContainer.new()
	main_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	main_vbox.size_flags_vertical = Control.SIZE_EXPAND_FILL
	main_vbox.add_theme_constant_override("separation", 0)
	main_vbox.mouse_filter = Control.MOUSE_FILTER_IGNORE

	# ---- TOP HALF (60%) — stats fill above, art anchored at bottom ----
	var top_half: VBoxContainer = VBoxContainer.new()
	_top_section = top_half
	top_half.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top_half.size_flags_vertical = Control.SIZE_EXPAND_FILL
	top_half.size_flags_stretch_ratio = 0.8 if inspection_font_roles else 1.5
	top_half.add_theme_constant_override("separation", 4)
	top_half.mouse_filter = Control.MOUSE_FILTER_IGNORE
	main_vbox.add_child(top_half)

	# Stats area — shrinks to minimum height so art_container absorbs all remaining space.
	var stats_area: VBoxContainer = VBoxContainer.new()
	_stats_area = stats_area
	stats_area.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	stats_area.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	stats_area.add_theme_constant_override("separation", 2)
	stats_area.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top_half.add_child(stats_area)

	# Stats row: 4 bold color-coded numbers (HP/DMG/SHD/SPD)
	var stats_row: HBoxContainer = HBoxContainer.new()
	stats_row.add_theme_constant_override("separation", 8)
	stats_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stats_area.add_child(stats_row)

	_hp_stat = _make_stat_label()
	_hp_stat.add_theme_color_override("font_color", Constants.STAT_COLORS.hp)
	stats_row.add_child(_hp_stat)

	_dmg_stat = _make_stat_label()
	_dmg_stat.add_theme_color_override("font_color", Constants.STAT_COLORS.dmg)
	stats_row.add_child(_dmg_stat)

	_shd_stat = _make_stat_label()
	_shd_stat.add_theme_color_override("font_color", Constants.STAT_COLORS.shd)
	stats_row.add_child(_shd_stat)

	_spd_stat = _make_stat_label()
	_spd_stat.add_theme_color_override("font_color", Constants.STAT_COLORS.spd)
	stats_row.add_child(_spd_stat)

	# Sub-labels row: dim gray labels (HP, DMG, SHD, SPD)
	var sub_row: HBoxContainer = HBoxContainer.new()
	sub_row.add_theme_constant_override("separation", 8)
	sub_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stats_area.add_child(sub_row)

	_hp_sub = _make_sub_label("HP")
	sub_row.add_child(_hp_sub)
	_dmg_sub = _make_sub_label("DMG")
	sub_row.add_child(_dmg_sub)
	_shd_sub = _make_sub_label("SHD")
	sub_row.add_child(_shd_sub)
	_spd_sub = _make_sub_label("SPD")
	sub_row.add_child(_spd_sub)

	# Card art — fills the remaining space in the top half.
	# SIZE_EXPAND_FILL with stretch_ratio 2.0 gives art ~2/3 of top half, stats ~1/3.
	# custom_minimum_size.y prevents collapse when no texture is assigned.
	var art_container: PanelContainer = PanelContainer.new()
	_art_container = art_container
	art_container.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	art_container.size_flags_vertical = Control.SIZE_EXPAND_FILL
	art_container.size_flags_stretch_ratio = 2.0
	art_container.custom_minimum_size = Vector2(0.0, 60.0)
	art_container.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_art_container_style = StyleBoxFlat.new()
	_art_container_style.bg_color = Color(0.1, 0.1, 0.15, 1.0)
	_art_container_style.set_corner_radius_all(4)
	art_container.add_theme_stylebox_override("panel", _art_container_style)
	top_half.add_child(art_container)

	_art_fallback = ColorRect.new()
	_art_fallback.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_art_fallback.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_art_fallback.color = Color(0.2, 0.2, 0.3, 0.5)
	_art_fallback.mouse_filter = Control.MOUSE_FILTER_IGNORE
	art_container.add_child(_art_fallback)

	_art_rect = TextureRect.new()
	_art_rect.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_art_rect.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_art_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	_art_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_art_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_art_rect.visible = false
	art_container.add_child(_art_rect)

	# ---- BOTTOM HALF (40%) — title 10%, atk/def 40%, passive 40%, type/rarity 10% ----
	var bottom_half: VBoxContainer = VBoxContainer.new()
	_bottom_section = bottom_half
	bottom_half.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bottom_half.size_flags_vertical = Control.SIZE_EXPAND_FILL
	bottom_half.size_flags_stretch_ratio = 1.2 if inspection_font_roles else 1.0
	bottom_half.add_theme_constant_override("separation", 2)
	bottom_half.mouse_filter = Control.MOUSE_FILTER_IGNORE
	main_vbox.add_child(bottom_half)

	# Title row — 10% of bottom half; guild-accented border applied in apply_guild_style().
	_name_panel = PanelContainer.new()
	_name_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_name_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_name_panel.size_flags_stretch_ratio = 0.1
	_name_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var name_default_style: StyleBoxFlat = StyleBoxFlat.new()
	name_default_style.bg_color = Color(0.0, 0.0, 0.0, 0.0)
	name_default_style.border_color = Color(0.3, 0.3, 0.5, 0.8)
	name_default_style.set_border_width_all(1)
	name_default_style.set_corner_radius_all(3)
	name_default_style.content_margin_top = 2
	name_default_style.content_margin_bottom = 2
	name_default_style.content_margin_left = 4
	name_default_style.content_margin_right = 4
	_name_panel.add_theme_stylebox_override("panel", name_default_style)
	bottom_half.add_child(_name_panel)

	# Name row — card name fills, with the Living Type icon docked at the far right.
	var name_row: HBoxContainer = HBoxContainer.new()
	name_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	name_row.add_theme_constant_override("separation", 4)
	name_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_name_panel.add_child(name_row)

	# Season badge: a grey chip docked at the far LEFT of the name line showing S25 / S26 / S27 in
	# black text (mirroring the Living badge on the right). Same light-grey background as the Living /
	# attack-type icons. Its width is set in _scale_fonts(). The name stays centered because the two
	# mirror spacers below balance both badges (left spacer ↔ living badge, right spacer ↔ season chip).
	_season_badge_bg = PanelContainer.new()
	_season_badge_bg.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_season_badge_bg.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_season_badge_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var season_bg_style: StyleBoxFlat = StyleBoxFlat.new()
	season_bg_style.bg_color = Color(0.82, 0.82, 0.82, 0.9)
	season_bg_style.set_corner_radius_all(3)
	season_bg_style.set_content_margin_all(2)
	_season_badge_bg.add_theme_stylebox_override("panel", season_bg_style)
	_season_badge_bg.visible = false
	name_row.add_child(_season_badge_bg)

	_season_label = Label.new()
	_season_label.add_theme_color_override("font_color", Color.BLACK)
	_season_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_season_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_season_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_season_label.size_flags_vertical = Control.SIZE_EXPAND_FILL
	# clip_text so the label never inflates the square badge past its set size if a token runs long.
	_season_label.clip_text = true
	_season_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_season_badge_bg.add_child(_season_label)

	# Left spacer mirrors the Living Type badge's width so the centered name stays
	# centered in the full line rather than in the leftover space beside the icon.
	# Width is matched to the badge in _scale_fonts(); visibility tracks the badge.
	_living_type_spacer = Control.new()
	_living_type_spacer.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_living_type_spacer.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_living_type_spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_living_type_spacer.visible = false
	name_row.add_child(_living_type_spacer)

	_card_name_label = Label.new()
	_card_name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_card_name_label.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_card_name_label.add_theme_font_size_override("font_size", 14)
	_card_name_label.add_theme_constant_override("outline_size", 2)
	_card_name_label.add_theme_color_override("font_color", Color.WHITE)
	_card_name_label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	_card_name_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_card_name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_card_name_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_card_name_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	name_row.add_child(_card_name_label)

	# Right spacer mirrors the season chip's width so the centered name stays centered across the full
	# line (the left spacer above mirrors the living badge). Width set in _scale_fonts(); visibility
	# tracks the season chip.
	_season_spacer = Control.new()
	_season_spacer.size_flags_horizontal = Control.SIZE_SHRINK_END
	_season_spacer.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_season_spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_season_spacer.visible = false
	name_row.add_child(_season_spacer)

	# Living Type badge: heart glyph for Living, skull glyph for Undead, cog for Mech. Light-grey
	# background panel (matching the ATK/DEF attack-type icons) for contrast. Hidden for non-creatures
	# with no subclass glyph. Square size set in _scale_fonts(). Sits flush against the right edge.
	_living_type_icon_bg = PanelContainer.new()
	_living_type_icon_bg.size_flags_horizontal = Control.SIZE_SHRINK_END
	_living_type_icon_bg.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_living_type_icon_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var lt_bg_style: StyleBoxFlat = StyleBoxFlat.new()
	lt_bg_style.bg_color = Color(0.82, 0.82, 0.82, 0.9)
	lt_bg_style.set_corner_radius_all(3)
	lt_bg_style.set_content_margin_all(2)
	_living_type_icon_bg.add_theme_stylebox_override("panel", lt_bg_style)
	_living_type_icon_bg.visible = false
	name_row.add_child(_living_type_icon_bg)

	_living_type_icon = TextureRect.new()
	_living_type_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_living_type_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_living_type_icon.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_living_type_icon.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_living_type_icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_living_type_icon_bg.add_child(_living_type_icon)

	# ATK/DEF ability row — 40% of bottom half, split 50/50 horizontally
	var atk_def_row: HBoxContainer = HBoxContainer.new()
	_primary_ability_row = atk_def_row
	atk_def_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	atk_def_row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	atk_def_row.size_flags_stretch_ratio = 0.4
	atk_def_row.add_theme_constant_override("separation", 3)
	atk_def_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bottom_half.add_child(atk_def_row)

	_atk_ability_cell = PanelContainer.new()
	_atk_ability_cell.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_atk_ability_cell.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_atk_ability_cell.mouse_filter = Control.MOUSE_FILTER_IGNORE
	atk_def_row.add_child(_atk_ability_cell)

	_atk_ability_text = _make_ability_label()
	_atk_ability_cell.add_child(_atk_ability_text)
	_atk_attack_icon = _make_attack_icon_overlay(_atk_ability_cell)

	_def_ability_cell = PanelContainer.new()
	_def_ability_cell.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_def_ability_cell.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_def_ability_cell.mouse_filter = Control.MOUSE_FILTER_IGNORE
	atk_def_row.add_child(_def_ability_cell)

	_def_ability_text = _make_ability_label()
	_def_ability_cell.add_child(_def_ability_text)
	_def_attack_icon = _make_attack_icon_overlay(_def_ability_cell)

	# Passive ability section — 40% of bottom half, full width.
	# Also houses aura info and flavor text (contextual, hidden by default).
	_passive_ability_cell = PanelContainer.new()
	_passive_ability_cell.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_passive_ability_cell.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_passive_ability_cell.size_flags_stretch_ratio = 0.4
	_passive_ability_cell.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bottom_half.add_child(_passive_ability_cell)

	var passive_inner_vbox: VBoxContainer = VBoxContainer.new()
	passive_inner_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	passive_inner_vbox.size_flags_vertical = Control.SIZE_EXPAND_FILL
	passive_inner_vbox.add_theme_constant_override("separation", 2)
	passive_inner_vbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_passive_ability_cell.add_child(passive_inner_vbox)

	_passive_ability_text = _make_ability_label()
	passive_inner_vbox.add_child(_passive_ability_text)

	# Aura section — hidden when no active auras; shown in light green
	_aura_section = VBoxContainer.new()
	_aura_section.add_theme_constant_override("separation", 1)
	_aura_section.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_aura_section.visible = false
	passive_inner_vbox.add_child(_aura_section)

	_aura_text = Label.new()
	_aura_text.add_theme_font_size_override("font_size", 12)
	_aura_text.add_theme_color_override("font_color", Color("#88CC88"))
	_aura_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_aura_text.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	_aura_text.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_aura_section.add_child(_aura_text)

	# Flavor text — italic dimmed gray, hidden when empty
	_flavor_text_label = Label.new()
	_flavor_text_label.add_theme_font_size_override("font_size", 12)
	_flavor_text_label.add_theme_color_override("font_color", Color(0.72, 0.72, 0.76, 1.0))
	_flavor_text_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_flavor_text_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	_flavor_text_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_flavor_text_label.visible = false
	passive_inner_vbox.add_child(_flavor_text_label)

	# Type/rarity footer — 10% of bottom half.
	# Guild dark bg. Three equal-width columns: guild name (left), card type centered
	# in rarity color (enlarged), and subclass (right). _rarity_label left null.
	var rarity_wrapper: PanelContainer = PanelContainer.new()
	rarity_wrapper.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rarity_wrapper.size_flags_vertical = Control.SIZE_EXPAND_FILL
	rarity_wrapper.size_flags_stretch_ratio = 0.1
	rarity_wrapper.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_rarity_panel_style = StyleBoxFlat.new()
	_rarity_panel_style.bg_color = Color(0.08, 0.08, 0.12)
	_rarity_panel_style.set_border_width_all(1)
	_rarity_panel_style.border_color = Color.GRAY
	_rarity_panel_style.corner_radius_bottom_left = 3
	_rarity_panel_style.corner_radius_bottom_right = 3
	_rarity_panel_style.content_margin_top = 2
	_rarity_panel_style.content_margin_bottom = 2
	_rarity_panel_style.content_margin_left = 4
	_rarity_panel_style.content_margin_right = 4
	rarity_wrapper.add_theme_stylebox_override("panel", _rarity_panel_style)
	_footer_panel = rarity_wrapper
	bottom_half.add_child(rarity_wrapper)

	# Three equal-width columns keep the card type centered while flanking it with the
	# guild (left) and subclass (right). clip_text on each stops a long name from pushing
	# the centered type off-axis.
	var footer_row: HBoxContainer = HBoxContainer.new()
	footer_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	footer_row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	footer_row.add_theme_constant_override("separation", 4)
	footer_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rarity_wrapper.add_child(footer_row)

	var guild_cell := HBoxContainer.new()
	guild_cell.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	guild_cell.size_flags_vertical = Control.SIZE_EXPAND_FILL
	guild_cell.add_theme_constant_override("separation", 3)
	guild_cell.mouse_filter = Control.MOUSE_FILTER_IGNORE
	footer_row.add_child(guild_cell)
	_guild_orb = TextureRect.new()
	_guild_orb.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_guild_orb.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_guild_orb.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_guild_orb.mouse_filter = Control.MOUSE_FILTER_IGNORE
	guild_cell.add_child(_guild_orb)
	_guild_label = _make_footer_label(HORIZONTAL_ALIGNMENT_LEFT)
	guild_cell.add_child(_guild_label)

	_type_label = _make_footer_label(HORIZONTAL_ALIGNMENT_CENTER)
	_type_label.add_theme_color_override("font_color", Color.WHITE)
	footer_row.add_child(_type_label)

	_subclass_label = _make_footer_label(HORIZONTAL_ALIGNMENT_RIGHT)
	footer_row.add_child(_subclass_label)
	# _rarity_label stays null — card type in rarity color replaces the separate rarity badge

	return main_vbox

# ---------------------------------------------------------------------------
# Font auto-scaling
# ---------------------------------------------------------------------------

## Recalculate all font sizes proportional to card height.
## Scale all fonts to a known target height *immediately*, bypassing the deferred resized path.
## CardPreviewController calls this with the final panel height before the panel is laid out, so
## the content's minimum size is already correct on the very first show. Without it, the first
## hover of a match can briefly scale fonts against a stale (zero/oversized) `size.y`, ballooning
## the panel's minimum size so the PanelContainer renders giant/stretched until a re-hover resets it.
func scale_to_height(card_height: float) -> void:
	_scale_fonts(card_height)

## Connected to the resized signal (which passes no argument, so explicit_height stays -1 and the
## live `size.y` is used). Only sets font_size overrides — never custom_minimum_size.
func _scale_fonts(explicit_height: float = -1.0) -> void:
	# Clamp to a sane maximum so proportional sizes never exceed Godot's
	# 4096-px glyph-bitmap limit (text_server_adv rasterize_bitmap).
	var card_height: float = minf(explicit_height if explicit_height > 0.0 else size.y, 2048.0)
	if card_height <= 0.0:
		return
	# Guard against layout feedback loops: resized → _scale_fonts → font change →
	# fit_content RTL minimum size change → parent relayout → resized → ...
	# Skip if the height hasn't meaningfully changed since last scaling.
	if absf(card_height - _last_scaled_height) < 1.0:
		return
	_last_scaled_height = card_height

	var caption_floor := UITextStandard.size_for(UITextStandard.Role.CAPTION, self) if inspection_font_roles else 0
	var body_floor := UITextStandard.size_for(UITextStandard.Role.BODY, self) if inspection_font_roles else 0
	# Stat numbers (large colored values)
	var stat_size: int = maxi(body_floor, int(card_height * 0.028))
	for lbl: Label in [_hp_stat, _dmg_stat, _shd_stat, _spd_stat]:
		if lbl:
			lbl.add_theme_font_size_override("font_size", stat_size)

	# Sub-labels (HP, DMG, SHD, SPD)
	var sub_size: int = maxi(caption_floor, int(card_height * 0.020))
	for lbl: Label in [_hp_sub, _dmg_sub, _shd_sub, _spd_sub]:
		if lbl:
			lbl.add_theme_font_size_override("font_size", sub_size)

	# Card name
	var name_size: int = maxi(body_floor, int(card_height * 0.035))
	if _card_name_label:
		_card_name_label.add_theme_font_size_override("font_size", name_size)

	# Living Type badge — a square sized to the name line, docked at its far right.
	# The left spacer matches the badge width so the name stays centered in the full line.
	if _living_type_icon_bg:
		var lt_box: float = maxf(float(name_size) * 1.4, 16.0)
		_living_type_icon_bg.custom_minimum_size = Vector2(lt_box, lt_box)
		if _living_type_spacer:
			_living_type_spacer.custom_minimum_size = Vector2(lt_box, 0.0)
		# Season chip — a SQUARE grey badge (same box as the living badge) so the two read as a matched
		# pair. The season text (S25 / S26 / S27 / MOD) shrinks to fit the square ratio; its mirror
		# spacer matches the square width so the centered name reads centered across the whole line.
		var season_w: float = lt_box
		if _season_badge_bg:
			_season_badge_bg.custom_minimum_size = Vector2(season_w, lt_box)
		if _season_label:
			# Sub-floor by geometric necessity, not by oversight: the chip is a SQUARE matched to the
			# living badge (side = lt_box), and the text has to fit inside it. "MOD" at the 12px floor is
			# ~24px wide against a 21px square on a small preview, so the floor would overflow the badge
			# it labels. Identifying micro-text inside fixed card composition — the same class as
			# card_slot's _scaled() sizes, which docs/systems/ui/text.md exempts by name.
			_season_label.add_theme_font_size_override("font_size", maxi(7, int(float(name_size) * 0.46)))  # text-standard: allow
		if _season_spacer:
			_season_spacer.custom_minimum_size = Vector2(season_w, 0.0)

	# Ability text (RichTextLabel uses normal_font_size)
	var ability_size: int = ceili(UITextStandard.size_for(UITextStandard.Role.CAPTION,self)/inspection_render_scale) if inspection_font_roles else maxi(caption_floor, int(card_height * 0.022))
	for rtl: RichTextLabel in [_atk_ability_text, _def_ability_text, _passive_ability_text]:
		if rtl:
			for font_key: String in (["normal_font_size", "bold_font_size", "italics_font_size", "bold_italics_font_size"] if inspection_font_roles else ["normal_font_size"]):
				rtl.add_theme_font_size_override(font_key, ability_size)

	# Attack-type icon overlays — sized to span ~two lines of ability text,
	# anchored to the top-right corner of each ability cell.
	var icon_box: float = maxf(float(ability_size) * 2.4, 20.0)
	for icon: TextureRect in [_atk_attack_icon, _def_attack_icon]:
		if icon:
			var bg: Control = icon.get_parent() as Control
			if bg:
				bg.offset_top = 2.0
				bg.offset_right = -2.0
				bg.offset_left = -2.0 - icon_box
				bg.offset_bottom = 2.0 + icon_box

	# Aura and flavor (smaller contextual text)
	if _aura_text:
		_aura_text.add_theme_font_size_override("font_size", maxi(caption_floor, int(card_height * 0.018)))
	if _flavor_text_label:
		_flavor_text_label.add_theme_font_size_override("font_size", maxi(caption_floor, int(card_height * 0.016)))

	# Card type label fills the footer cell vertically (~double the old badge size)
	if _type_label:
		_type_label.add_theme_font_size_override("font_size", maxi(body_floor, int(card_height * 0.040)))
	# Guild / subclass flank the type at a smaller size so the centered type stays dominant.
	if _guild_orb:
		_guild_orb.custom_minimum_size = Vector2.ONE * clampf(card_height * 0.035, 10.0, 32.0)
	var footer_flank_size: int = maxi(caption_floor, int(card_height * 0.026))
	if _guild_label:
		_guild_label.add_theme_font_size_override("font_size", footer_flank_size)
	if _subclass_label:
		_subclass_label.add_theme_font_size_override("font_size", footer_flank_size)
	if _rarity_label:
		_rarity_label.add_theme_font_size_override("font_size", maxi(caption_floor, int(card_height * 0.020)))

# ---------------------------------------------------------------------------
# Populate
# ---------------------------------------------------------------------------

func _populate_card_detail(card: TCGCardInstance, _is_hand_card: bool) -> void:
	_current_card = card
	# Ensure guild accent is set before styling ability cells (in case apply_guild_style wasn't called first)
	_current_guild_accent = Constants.GUILD_ALT_COLORS.get(card.definition.faction, _current_guild_accent)

	# Stats — the detail panel is the ONE view that shows both stances at once.
	#
	# DMG and SHD each read "<attack stance> / <defense stance>", so a Recruit shows DMG 3 / 2 and
	# SHD 1 / 2: what it hits and blocks for in each stance, which is exactly the comparison a
	# player makes before flipping it. They used to disagree — DMG printed a single number for the
	# CURRENT stance while SHD printed current/effective — so the two slots read as different kinds
	# of value despite sitting side by side.
	#
	# HP keeps current/max: that is a depletion gauge, not a stance pair. Live current shield is not
	# lost by this — the board slot prints it under the creature (see CardSlot._update_stat_labels).
	_hp_stat.text = "%d / %d" % [card.current_hp, card.get_effective_max_hp()]
	_dmg_stat.text = "%d / %d" % [
		card.get_attack_in_stance(Constants.Stance.ATTACK),
		card.get_attack_in_stance(Constants.Stance.DEFENSE),
	]
	_shd_stat.text = "%d / %d" % [
		card.get_shield_in_stance(Constants.Stance.ATTACK),
		card.get_shield_in_stance(Constants.Stance.DEFENSE),
	]
	# SPD is a stance pair too, for the same reason DMG and SHD are: an ability can carry a
	# speed_modifier (Mama Trash Cat's Frenzy is +1 in ATTACK), and a single number gave no way to
	# see it without flipping the card. Most creatures read "1 / 1", which is the honest answer.
	# Gear and Specials have no speed (the field defaults to 1 they can never use), so they get the
	# same empty-stat dot the smaller card views paint rather than a misleading "1".
	_spd_stat.text = "%d / %d" % [
		card.get_speed_in_stance(Constants.Stance.ATTACK),
		card.get_speed_in_stance(Constants.Stance.DEFENSE),
	] if StatDisplay.speed_is_meaningful(card.definition.card_class) \
		else StatDisplay.EMPTY_STAT_GLYPH

	# Card name
	_card_name_label.text = card.definition.card_name
	if inspection_font_roles:
		_living_type_spacer.hide()
		_season_spacer.hide()
	_update_living_type_icon(card)
	_update_season_badge(card)

	# Art — resolve the player's active variant theme for this card (variants change art only, so the
	# DEFAULT theme returns the original base art unchanged).
	_detail_art_generation += 1
	if _detail_art_subscription != 0:
		ArtworkService.shared().cancel(_detail_art_subscription)
	_art_rect.texture = null
	var texture: Texture2D = null if asynchronous_artwork else CardDatabase.get_active_card_texture(card.definition.id)
	if texture != null:
		_art_rect.texture = texture
		_art_rect.visible = true
		_art_fallback.visible = false
	else:
		_art_rect.visible = false
		var guild_fill: Color = Constants.GUILD_FILL_COLORS.get(card.definition.faction, Color.GRAY)
		_art_fallback.color = guild_fill * Color(1, 1, 1, 0.3)
		_art_fallback.visible = true
	if asynchronous_artwork:
		_detail_art_subscription = ArtworkService.shared().subscribe(
			CardDatabase.get_active_card_artwork_reference(card.definition.id), self,
			_apply_detail_art.bind(_detail_art_generation), 20)
		if _detail_art_subscription < 0:
			get_tree().process_frame.connect(_retry_detail_art, CONNECT_ONE_SHOT)

	# Abilities — layout depends on card class.
	#   GEAR / SPECIAL cards carry a single ability and render one full-width cell
	#   (labelled GEAR / SPECIAL) instead of the creature ATK/DEF/PASSIVE triplet.
	#   Creatures (ICON / MINION) show ATK/DEF side by side with PASSIVE full width below.
	match card.definition.card_class:
		Constants.CardClass.GEAR:
			_style_gear_cell(_atk_ability_cell, _atk_ability_text, _atk_attack_icon, card.definition, "gear")
			_hide_ability_cell(_def_ability_cell, _def_attack_icon)
			_passive_ability_cell.visible = false
		Constants.CardClass.SPECIAL:
			_style_ability_cell(_atk_ability_cell, _atk_ability_text, _atk_attack_icon, card.definition.get_special_ability(), "SPECIAL", "special", card.definition)
			_hide_ability_cell(_def_ability_cell, _def_attack_icon)
			_passive_ability_cell.visible = false
		_:
			# ability_name must be non-empty to show the cell; null or empty name hides it gracefully.
			_style_ability_cell(_atk_ability_cell, _atk_ability_text, _atk_attack_icon, card.definition.attack_ability, "ATK", "atk", card.definition)
			_style_ability_cell(_def_ability_cell, _def_ability_text, _def_attack_icon, card.definition.defense_ability, "DEF", "def", card.definition)
			_style_passive_ability_cell(_passive_ability_cell, _passive_ability_text, card.definition.passive_ability, card.definition.faction, "passive")

	if inspection_font_roles:
		_primary_ability_row.visible = _atk_ability_cell.visible or _def_ability_cell.visible
	_update_flavor_text(card)
	_update_type_rarity(card)

## Sets the name-line badge. Creatures (and non-scroll specials) show the heart glyph for Living
## and the skull glyph for Undead, using the instance's effective living type so runtime conversions
## (Necromancy / Grave Robbing) are reflected. GEAR shows a subclass glyph (weapon/amulet/shield/
## armor/potion) and SPECIAL cards with the "Scroll" subclass show a scroll glyph. Mech, and any
## unmapped subclass, resolve to null and leave the badge hidden.
func _update_living_type_icon(card: TCGCardInstance) -> void:
	if _living_type_icon == null or _living_type_icon_bg == null:
		return
	var tex: Texture2D = Constants.get_card_detail_badge_icon(
		card.definition.card_class, card.definition.subclass, card.get_effective_living_type())
	_living_type_icon.texture = tex
	_living_type_icon_bg.visible = tex != null
	if _living_type_spacer != null:
		_living_type_spacer.visible = tex != null and not inspection_font_roles

## Sets the season chip at the far left of the name line (S25 / S26 / S27 / MOD). Its mirror spacer's
## visibility tracks the chip so the centered card name stays centered across the whole line.
func _update_season_badge(card: TCGCardInstance) -> void:
	if _season_label == null or _season_badge_bg == null:
		return
	var season: int = card.definition.season
	var keys: Array = Constants.Season.keys()
	var label: String = str(keys[season]) if season >= 0 and season < keys.size() else ""
	_season_label.text = label
	_season_badge_bg.visible = label != ""
	if _season_spacer != null:
		_season_spacer.visible = label != ""

func _populate_aura_info(card: TCGCardInstance, board_state: TCGBoardState, is_player: bool) -> void:
	if board_state == null or _aura_section == null:
		if _aura_section != null:
			_aura_section.visible = false
		return
	var descriptions: Array[String] = AuraCalculator.get_aura_descriptions(card, board_state, is_player)
	if descriptions.is_empty():
		_aura_section.visible = false
	else:
		_aura_section.visible = true
		_aura_text.text = "\n".join(descriptions)

func _update_type_rarity(card: TCGCardInstance) -> void:
	var type_str: String = Constants.CardClass.keys()[card.definition.card_class]
	var rarity_color: Color = Constants.RARITY_COLORS.get(card.definition.rarity, Color("#835220"))
	var guild_fill: Color = Constants.GUILD_FILL_COLORS.get(card.definition.faction, Color.GRAY)
	var guild_accent: Color = Constants.GUILD_ALT_COLORS.get(card.definition.faction, guild_fill)

	_type_label.text = type_str
	_type_label.add_theme_color_override("font_color", rarity_color)

	# Guild on the left in its bright accent; subclass on the right in a soft off-white.
	if _guild_label != null:
		_orb_faction = card.definition.faction
		_refresh_faction_orb()
		_guild_label.text = Constants.GUILD_DISPLAY_NAMES.get(card.definition.faction, "")
		_guild_label.add_theme_color_override("font_color", guild_accent)
	if _subclass_label != null:
		_subclass_label.text = card.definition.subclass
		_subclass_label.add_theme_color_override("font_color", Color(0.85, 0.85, 0.88))

	if _rarity_panel_style != null:
		var rarity_bg: Color = guild_fill
		rarity_bg.a = 0.05
		_rarity_panel_style.bg_color = rarity_bg

func _update_flavor_text(card: TCGCardInstance) -> void:
	if card.definition.flavor_text != null and card.definition.flavor_text != "":
		_flavor_text_label.text = '"%s"' % card.definition.flavor_text
		_flavor_text_label.visible = true
	else:
		_flavor_text_label.visible = false

# ---------------------------------------------------------------------------
# Formatting helpers
# ---------------------------------------------------------------------------

func _make_stat_label() -> Label:
	var lbl: Label = Label.new()
	lbl.add_theme_font_size_override("font_size", 15)
	lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return lbl

func _make_sub_label(text: String) -> Label:
	var lbl: Label = Label.new()
	lbl.text = text
	lbl.add_theme_font_size_override("font_size", 12)
	lbl.add_theme_color_override("font_color", UITextStandard.COLOR_MUTED)
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return lbl

## Footer label (guild / type / subclass). Equal-width expanding columns with
## clip_text so the centered type stays put regardless of the flanking text length.
func _make_footer_label(alignment: int) -> Label:
	var lbl: Label = Label.new()
	lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lbl.size_flags_vertical = Control.SIZE_EXPAND_FILL
	lbl.size_flags_stretch_ratio = 1.0
	lbl.horizontal_alignment = alignment
	lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	lbl.clip_text = true
	lbl.add_theme_font_size_override("font_size", 13)
	lbl.add_theme_color_override("font_color", Color.WHITE)
	lbl.add_theme_constant_override("outline_size", 2)
	lbl.add_theme_color_override("font_outline_color", Color.BLACK)
	lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return lbl

## Builds a floating attack-type icon overlay docked to the top-right corner of
## an ability cell. The overlay Control fills the PanelContainer (which forces
## children to fill) while the TextureRect inside it is anchored to the corner.
func _make_attack_icon_overlay(cell: PanelContainer) -> TextureRect:
	var overlay: Control = Control.new()
	overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	cell.add_child(overlay)

	# Light grey background panel for contrast, docked to the top-right corner.
	# Its square size is set in _scale_fonts() to span ~two lines of ability text.
	var bg: PanelContainer = PanelContainer.new()
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var bg_style: StyleBoxFlat = StyleBoxFlat.new()
	bg_style.bg_color = Color(0.82, 0.82, 0.82, 0.9)
	bg_style.set_corner_radius_all(3)
	bg_style.set_content_margin_all(2)
	bg.add_theme_stylebox_override("panel", bg_style)
	bg.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	bg.offset_top = 2.0
	bg.offset_right = -2.0
	bg.offset_left = -34.0
	bg.offset_bottom = 34.0
	bg.visible = false
	overlay.add_child(bg)

	var icon: TextureRect = TextureRect.new()
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	icon.size_flags_vertical = Control.SIZE_EXPAND_FILL
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bg.add_child(icon)
	return icon

## Formats a stat modifier with an explicit sign so boosts read as "+N".
func _format_modifier(value: int) -> String:
	return ("+%d" % value) if value > 0 else str(value)

func _make_ability_label() -> RichTextLabel:
	var rtl: RichTextLabel = RichTextLabel.new()
	rtl.bbcode_enabled = true
	rtl.scroll_active = inspection_font_roles
	rtl.fit_content = false
	rtl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rtl.size_flags_vertical = Control.SIZE_EXPAND_FILL
	rtl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	rtl.add_theme_font_size_override("normal_font_size", 12)
	# Mouse-transparent so clicks fall through to the ability cell (its region opens the right-hand
	# ability settings); ability fields are edited there, not inline on the card.
	rtl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return rtl

## Long authored rules remain readable without reducing the shared font floor.
func scroll_rules(direction: float) -> void:
	for label: RichTextLabel in [_atk_ability_text, _def_ability_text, _passive_ability_text]:
		if label != null and label.is_visible_in_tree():
			label.get_v_scroll_bar().value += direction * label.get_theme_font_size("normal_font_size") * 3

## Show or hide the ATK/DEF ability cell.
## Hidden when ability is null or has neither a name nor a description.
## Special cards (ability_name == "") show their description directly under the label prefix.
## `card_def` is the card the ability belongs to; it is needed only to resolve the ELEMENT PROC
## STANDARD, whose percentage depends on the card's class and rarity rather than on the ability.
## Optional so the editor's stand-alone cells keep working — they fall back to the authored number.
func _style_ability_cell(cell: PanelContainer, text_label: RichTextLabel, attack_icon: TextureRect, ability: CardAbility, label_prefix: String, slot: String = "", card_def: CardDefinition = null) -> void:
	# In editable mode a non-null but empty ability still shows (with click-to-edit placeholders) so it
	# can be filled in on the card; read-only mode keeps hiding the empty cell.
	var editable_slot: bool = _editable and slot != ""
	if ability == null or (not editable_slot and ability.ability_name == "" and ability.description == ""):
		cell.visible = false
		if attack_icon != null:
			var hidden_bg: Control = attack_icon.get_parent() as Control
			if hidden_bg != null:
				hidden_bg.visible = false
		return
	cell.visible = true

	var element_color: Color = Constants.GUILD_FILL_COLORS.get(card_def.faction, _current_guild_accent) \
		if ability.element == Constants.ElementType.NONE and card_def != null \
		else Constants.ELEMENT_COLORS.get(ability.element, Color("#947A66"))
	var style := StyleBoxFlat.new()
	style.bg_color = element_color.lerp(Color.BLACK, 0.6)
	style.border_color = _current_guild_accent
	style.set_border_width_all(1)
	style.set_corner_radius_all(3)
	style.content_margin_top = 4
	style.content_margin_bottom = 4
	style.content_margin_left = 6
	style.content_margin_right = 6
	cell.add_theme_stylebox_override("panel", style)

	var has_element: bool = ability.element != Constants.ElementType.NONE
	var elem_line: String = Constants.ElementType.keys()[ability.element] if has_element else ""
	if attack_icon != null:
		var tex: Texture2D = Constants.get_attack_type_icon(ability.attack_type)
		attack_icon.texture = tex
		var icon_bg: Control = attack_icon.get_parent() as Control
		if icon_bg != null:
			icon_bg.visible = tex != null
	var lines: String
	if editable_slot:
		var name_shown: String = ability.ability_name if ability.ability_name != "" else "(name)"
		lines = "[b]%s[/b]: %s\n" % [label_prefix, name_shown]
	elif ability.ability_name != "":
		lines = "[b]%s[/b]: %s\n" % [label_prefix, ability.ability_name]
	else:
		lines = "[b]%s[/b]\n" % label_prefix
	# ORDER: name, then ELEMENT + pip chance, then the stat modifiers, then the description. The
	# element leads because it is what the pips qualify — reading "HEX ●100% ●●50%" as one phrase
	# only works if the element name is next to it rather than parked after a run of stat tokens.
	lines += elem_line
	var proc_pct: int = card_def.proc_chance_for(ability) if card_def != null else ability.elemental_chance
	if has_element and proc_pct > 0:
		lines += " %s %d%%" % [AbilityText.proc_pips(ability.element, proc_pct, ability.stack_count), proc_pct]
	# A SPECIAL's buff has a lifetime, and without it the card reads as a permanent grant. Sourced
	# from SpecialResolver.buff_duration(), shared with resolution and hover previews,
	# so the number on the card and the number in the preview cannot drift apart. -1 means the card
	# grants no timed buff (a damage or heal special) and says nothing; 0 means the effect is
	# permanent and says so. It stays on the ELEMENT line because that is what it qualifies — alone
	# on the modifier line a bare "for 2 turns" reads as a fragment.
	if card_def != null and card_def.card_class == Constants.CardClass.SPECIAL:
		var buff_turns: int = SpecialResolver.buff_duration(card_def)
		var lower_description: String = ability.description.to_lower()
		var duration_is_authored: bool = (buff_turns == 0 and lower_description.contains("permanent")) \
			or (buff_turns > 0 and lower_description.contains("for %d turn" % buff_turns))
		if buff_turns == 0 and not duration_is_authored:
			lines += " (permanent)" if has_element else "Permanent"
		elif buff_turns > 0 and not duration_is_authored:
			lines += (" for" if has_element else "For") + " %d turn%s" % [buff_turns, "" if buff_turns == 1 else "s"]
	# The stat modifiers take their own line, but ONLY when the ability has any. An unconditional
	# newline here left a blank row under every ability that carries none — which is most of them,
	# Silk Climb included.
	var mods: String = ""
	if ability.damage_modifier != 0:
		mods += StatDisplay.bbcode("dmg", "%s DMG" % _format_modifier(ability.damage_modifier)) + " "
	if ability.shield_modifier != 0:
		mods += StatDisplay.bbcode("shd", "%s SHD" % _format_modifier(ability.shield_modifier)) + " "
	if ability.speed_modifier != 0:
		mods += StatDisplay.bbcode("spd", "%s SPD" % _format_modifier(ability.speed_modifier)) + " "
	if mods != "":
		lines += "\n" + mods.strip_edges()
	# The description is DERIVED when the author left it blank — AbilityText.describe() states the
	# keyword's own parameter ("20% chance to DODGE" for Silk Climb, which prints no description of
	# its own) and rewrites any " xN" stack shorthand into pips. Authored text always wins, so this
	# adds a sentence where there was none rather than overriding anyone's wording.
	var described: String = AbilityText.describe(ability)
	var description_separator: String = "" if lines.ends_with("\n") else "\n"
	if editable_slot:
		# The editor still distinguishes "nothing to say" from "nothing authored": a derived sentence
		# shows as the real text, and only a slot with neither keeps the click-to-edit placeholder.
		lines += description_separator + (described if described != "" else "(add description…)")
	elif described != "" and described != ability.ability_name:
		lines += description_separator + described
	# One colouring pass over the WHOLE assembled cell, so the authored description gets exactly the
	# same palette the derived stat tokens above already use. This is what fixed the inconsistency
	# the panel used to show: the DEF stance line drew a blue "+1 SHD" from shield_modifier while a
	# passive whose printed text says "+1 SHD" rendered it in plain white. Mod-authored text is plain
	# strings too, so it inherits the same treatment with nothing for the author to do.
	text_label.text = CardTextMarkup.colorize(lines)

## Hides an ability cell and its attack-type icon overlay.
func _hide_ability_cell(cell: PanelContainer, attack_icon: TextureRect) -> void:
	cell.visible = false
	if attack_icon != null:
		var bg: Control = attack_icon.get_parent() as Control
		if bg != null:
			bg.visible = false

## Render a GEAR card's cell. The stat boost comes from the card's Stats section
## (the source of truth); the gear ability only contributes element, keyword, and
## descriptive text.
func _style_gear_cell(cell: PanelContainer, text_label: RichTextLabel, attack_icon: TextureRect, card_def: CardDefinition, slot: String = "") -> void:
	cell.visible = true
	var editable_slot: bool = _editable and slot != ""
	var ability: CardAbility = card_def.get_gear_ability()
	var element: Constants.ElementType = ability.element if ability != null else Constants.ElementType.PHYSICAL

	var element_color: Color = Constants.GUILD_FILL_COLORS.get(card_def.faction, _current_guild_accent) \
		if element == Constants.ElementType.NONE \
		else Constants.ELEMENT_COLORS.get(element, Color("#947A66"))
	var style := StyleBoxFlat.new()
	style.bg_color = element_color.lerp(Color.BLACK, 0.6)
	style.border_color = _current_guild_accent
	style.set_border_width_all(1)
	style.set_corner_radius_all(3)
	style.content_margin_top = 4
	style.content_margin_bottom = 4
	style.content_margin_left = 6
	style.content_margin_right = 6
	cell.add_theme_stylebox_override("panel", style)

	if attack_icon != null:
		var tex: Texture2D = Constants.get_attack_type_icon(ability.attack_type) if ability != null else null
		attack_icon.texture = tex
		var icon_bg: Control = attack_icon.get_parent() as Control
		if icon_bg != null:
			icon_bg.visible = tex != null

	var lines: String = "[b]GEAR[/b]\n"
	var stat_parts: Array[String] = []
	# DMG / SHD, not ATK / DEF. Those are the names the stat used everywhere else on the card — the
	# creature stat row, the ability cells, the Active Effects column — and a gear card calling the
	# same two numbers something different made its line read as a third kind of stat.
	if card_def.attack != 0:
		stat_parts.append(StatDisplay.bbcode("dmg", "%s DMG" % _format_modifier(card_def.attack)))
	if card_def.defense != 0:
		stat_parts.append(StatDisplay.bbcode("shd", "%s SHD" % _format_modifier(card_def.defense)))
	if card_def.speed != 0:
		stat_parts.append(StatDisplay.bbcode("spd", "%s SPD" % _format_modifier(card_def.speed)))
	var hp_boost: int = card_def.hp + (ability.health_modifier if ability != null else 0)
	if hp_boost != 0:
		stat_parts.append(StatDisplay.bbcode("hp", "%s HP" % _format_modifier(hp_boost)))
	# REGENERATE gear heals its wearer every turn from the ability's keyword, which none of the
	# static figures above read — so a regenerating amulet showed no HP indicator at all.
	var regen: int = TCGUpkeepResolver.gear_regen_per_turn(card_def)
	if regen != 0:
		stat_parts.append(StatDisplay.bbcode("hp", "%s HP/turn" % _format_modifier(regen)))
	if not stat_parts.is_empty():
		lines += " ".join(stat_parts) + "\n"
	# A potion's recurring payload lives on its ability, not the stat block above — surface it so a
	# card whose stats are all zero (e.g. Health Potion) still shows what it does.
	var per_turn: String = PotionEffect.describe_per_turn(card_def)
	if per_turn != "":
		# Left PLAIN for CardTextMarkup to paint. It used to carry a bespoke pale-blue that made a
		# potion's "+2 HP per turn" a different colour from every other HP figure on the card.
		lines += "%s\n" % per_turn
	if element != Constants.ElementType.PHYSICAL and element != Constants.ElementType.NONE:
		var elem_line: String = Constants.ElementType.keys()[element]
		var gear_proc_pct: int = card_def.proc_chance_for(ability) if (card_def != null and ability != null) else 0
		if gear_proc_pct > 0:
			elem_line += " %s %d%%" % [AbilityText.proc_pips(ability.element, gear_proc_pct, ability.stack_count), gear_proc_pct]
		if ability != null and ability.elemental_chance_bonus != 0:
			elem_line += " +%d%% elemental chance" % ability.elemental_chance_bonus
		lines += "%s\n" % elem_line
	if editable_slot:
		var gear_desc: String = ability.description if (ability != null and ability.description != "") else "(add description…)"
		lines += gear_desc
	elif ability != null and ability.description != "":
		lines += ability.description
	# A potion is the one gear class that EXPIRES, and how long it lasts is as much a part of the
	# card as what it grants — a +3 DMG potion and a +3 DMG weapon are not the same purchase. Every
	# potion runs for Constants.POTION_DURATION_TURNS, so the figure is read from there rather than
	# authored per card, where it had rotted into three different hand-written phrasings.
	#
	# LAST, on its own line, because the duration qualifies everything above it. Appended to the stat
	# row instead, a potion with no stats (Health Poison) opens with a bare "for 2 turns" before
	# saying what lasts that long; placed before the description, the Magic Potion reads its lifetime
	# before its effect.
	if TCGCardInstance.is_consumable_gear(card_def):
		lines = lines.strip_edges() + "\nLasts %d turns" % Constants.POTION_DURATION_TURNS
	text_label.text = CardTextMarkup.colorize(lines.strip_edges())

## Show or hide the PASSIVE ability cell.
## Hidden when ability is null — passive ability is optional per the card schema.
func _style_passive_ability_cell(cell: PanelContainer, text_label: RichTextLabel, ability: CardAbility, guild: Constants.GuildFaction, slot: String = "") -> void:
	if ability == null:
		cell.visible = false
		return
	cell.visible = true
	var editable_slot: bool = _editable and slot != ""

	var muted_color: Color = Constants.GUILD_COLORS.get(guild, Color(0.08, 0.08, 0.12))
	var guild_fill: Color = Constants.GUILD_FILL_COLORS.get(guild, Color.GRAY)
	var guild_accent: Color = Constants.GUILD_ALT_COLORS.get(guild, guild_fill)

	var style := StyleBoxFlat.new()
	style.bg_color = muted_color
	style.border_color = guild_accent
	style.border_width_left = 2
	style.border_width_right = 2
	style.border_width_top = 2
	style.border_width_bottom = 2
	style.corner_radius_top_left = 3
	style.corner_radius_top_right = 3
	style.corner_radius_bottom_left = 3
	style.corner_radius_bottom_right = 3
	style.content_margin_top = 4
	style.content_margin_bottom = 4
	style.content_margin_left = 6
	style.content_margin_right = 6
	cell.add_theme_stylebox_override("panel", style)

	var lines: String
	if editable_slot:
		var cname: String = ability.ability_name if ability.ability_name != "" else "(name)"
		lines = "[b]PASSIVE[/b]: %s" % cname
		var cdesc: String = ability.description if ability.description != "" else "(add description…)"
		lines += "\n%s" % cdesc
	else:
		lines = "[b]PASSIVE[/b]: %s" % ability.ability_name
		if ability.description != "":
			lines += "\n%s" % ability.description
	text_label.text = CardTextMarkup.colorize(lines)


func _refresh_faction_orb(_profile_id := "", _username := "") -> void:
	if _guild_orb != null:
		_guild_orb.texture = FactionTheme.texture(_orb_faction)

func _process(_delta: float) -> void:
	# Only the editor's active highlight runs this: nested containers settle after
	# the outer preview resize, so follow the final region rectangle.
	_reposition_region_highlight()
