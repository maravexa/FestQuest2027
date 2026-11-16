## CardPreviewController — floating hover panel showing creature details + equipped gear.
## Appears 300ms after hovering a board creature or hand card; disappears immediately on exit.
## Add as a child of CardBattleController (covers the full viewport rect, z_index 100).
## All children use MOUSE_FILTER_IGNORE so the preview never blocks board interaction.
##
## Shared inspection layout: a 5:7 portrait with fixed status/equipment side
## columns. Narrow windows scale the portrait while retaining text roles. Adapters supply
## presentation rows; rules, equipment ownership and hidden information remain upstream.
class_name CardPreviewController
extends Control

## Theme context for this widget's text roles (Unified Theme Editor → "Icons TCG — In-Match").
const TEXT_CONTEXT: StringName = &"tcg_play"

const HOVER_DELAY: float = 0.3
## Portrait card width-to-height ratio.
const CARD_ASPECT: float = 5.0 / 7.0
## Authored TCG flank widths at 1080p; track role growth, never fill spare viewport width.
const GEAR_PANEL_WIDTH: float = 200.0
const AURA_PANEL_WIDTH: float = 240.0
## Separation between adjacent inspection regions.
const SPLIT_SEPARATION: float = 8.0
## Horizontal chrome between a flank column's outer width and the text inside it: the guild panel's
## 10px content margins plus a row plate's 6px ones, both sides.
const FLANK_TEXT_INSET: float = 32.0
## Initial row pool. Additional rows are retained in the compact grid as needed.
const INITIAL_AURA_ROWS: int = 14

# ---------------------------------------------------------------------------
# Pending hover state
# ---------------------------------------------------------------------------

var _preview_visible: bool = false
var _hover_timer: float = 0.0
var _pending_card: TCGCardInstance = null
var _pending_pos: Vector2 = Vector2.ZERO
var _pending_is_hand: bool = false
var _pending_board_state: TCGBoardState = null
var _pending_is_player: bool = true
## True while the panel is being used as an embedded static detail view (show_card_static) rather
## than a floating hover/right-click preview. Static hosts own their own visibility, so the
## auto-hide guards below leave them alone.
var _static_mode: bool = false

# ---------------------------------------------------------------------------
# UI references
# ---------------------------------------------------------------------------

var _preview_panel: PanelContainer = null
var _creature_panel: CardDetailCreaturePanel = null
var _aura_scroll: ScrollContainer
var _gear_scroll: ScrollContainer
var _inspection_layout_queued := false
var _inspection_interactive := false
## Hosts opt in; browsing/Oracle views never acquire live match flanks.
var match_context := false
var hand_rect_provider: Callable
var _split_host: Control

# Aura side: styled PanelContainer wrapping a variable-length list of effect rows. Rows are
# pooled (built once, then shown/hidden) rather than freed and rebuilt on every hover.
var _aura_panel_container: PanelContainer = null
var _aura_side: VBoxContainer = null
var _aura_grid: GridContainer
var _aura_rows: Array[AuraSlotDisplay] = []
var _aura_overflow_label: Label = null

# Gear side: styled PanelContainer wrapping the slot VBoxContainer.
## Usable text width inside each flank, resolved by _apply_flank_widths. Re-applied to each row as
## it is populated: a row that is still hidden does not lay out, so a width pinned onto a hidden
## row can be stale by the time it is shown and measured.
var _aura_text_width: float = 0.0
var _gear_text_width: float = 0.0

var _gear_panel_container: PanelContainer = null
var _gear_side: VBoxContainer = null
var _elemental_pips_row: PanelContainer = null
var _elemental_pips_text: RichTextLabel = null
var _amulet_slot: GearSlotDisplay = null
var _armor_slot: GearSlotDisplay = null
var _weapon_slot: GearSlotDisplay = null
var _shield_slot: GearSlotDisplay = null
var _potion_slot: GearSlotDisplay = null

# ---------------------------------------------------------------------------
# Lifecycle
# ---------------------------------------------------------------------------

func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	z_index = 100
	_build_preview_panel()
	preload("res://shared/ui/overlay_host.gd").watch_inspection(self)
	_apply_flank_widths()
	hide_preview()
	# Flipping the "?" toggle off mid-hover must also take down a preview already on screen.
	MiniGameSettings.video_changed.connect(_on_video_setting_changed)
	# A floating preview must never outlive the screen that owns it. The panel is top_level, so it
	# is positioned in viewport space and draws at z 100 over everything — a host that merely HIDES
	# itself (a menu going away without being freed, a layer pushed on top) would otherwise leave a
	# card floating over whatever comes next, and leave _preview_visible true so the panel pops
	# straight back when the host is shown again. CanvasItem's visibility_changed propagates from
	# the parent chain, so this catches the host's hide as well as our own.
	visibility_changed.connect(_on_visibility_changed)
	tree_exiting.connect(_on_tree_exiting)
	get_viewport().size_changed.connect(_on_inspection_viewport_resized)

func _on_inspection_viewport_resized() -> void:
	if _preview_visible and not _static_mode:
		_update_preview_size()
		_position_preview(_pending_pos)

func _process(delta: float) -> void:
	if _pending_card != null and not _preview_visible:
		_hover_timer += delta
		if _hover_timer >= HOVER_DELAY:
			_show_pending()

## Hidden (directly or because a parent hid) — drop the floating preview and the pending hover so
## nothing is left on screen and nothing reappears when the host comes back. The embedded static
## view is exempt: its host owns its visibility and expects the panel to still be there on return.
func _on_visibility_changed() -> void:
	if not _static_mode and not is_visible_in_tree():
		hide_preview()

## Leaving the tree — same reasoning as _on_visibility_changed, for hosts that reparent rather
## than free.
func _on_tree_exiting() -> void:
	if not _static_mode:
		hide_preview()

# ---------------------------------------------------------------------------
# Public API
# ---------------------------------------------------------------------------

## Queue a card preview to appear after HOVER_DELAY seconds.
## If the preview is already visible, updates immediately.
## Pass board_state and is_player to enable aura description display for board creatures.
##
## `immediate` skips the hover delay. The delay exists so a mouse sweeping across the board does not
## strobe previews; a keyboard or controller press is a deliberate request for THIS card's detail and
## has no sweep to protect against, so the keyboard cursor asks for the panel straight away.
func queue_preview(card_instance: TCGCardInstance, hover_global_pos: Vector2, is_hand_card: bool = false, board_state: TCGBoardState = null, is_player: bool = true, immediate: bool = false) -> void:
	# Hover info can be switched off (the match top bar's "?" toggle / Settings -> Video ->
	# Card Hover Info): on touch a tap is hover and click at once, and this panel can cover
	# the squares the player is about to play. Deliberate views (show_card_floating, the
	# static embed) are not gated.
	if not hover_info_enabled():
		return
	set_inspection_interactive(false)
	_pending_card = card_instance
	_pending_pos = hover_global_pos
	_pending_is_hand = is_hand_card
	_pending_board_state = board_state
	_pending_is_player = is_player
	_static_mode = false
	if _preview_visible or immediate:
		_show_pending()
	else:
		_hover_timer = 0.0

func _on_video_setting_changed(game: StringName, key: StringName) -> void:
	if game == &"tcg" and key in [&"hover_info",&""]:
		hide_preview()

## Whether the hover-driven previews are enabled (Settings -> Video -> Card Hover Info).
static func hover_info_enabled() -> bool:
	return MiniGameSettings.video_index(&"tcg", &"hover_info")>0

func show_match_status() -> bool:
	return match_context and MiniGameSettings.video_index(&"tcg",&"hover_info")==2

func _uses_key_value_effects() -> bool:
	return false

func _hand_avoid_rect() -> Rect2:
	return hand_rect_provider.call() if match_context and hand_rect_provider.is_valid() else Rect2()

## Hide the preview and cancel any pending hover timer.
func hide_preview() -> void:
	_pending_card = null
	_hover_timer = 0.0
	_preview_panel.visible = false
	_preview_visible = false
	_static_mode = false

## Whether the floating preview is currently on screen.
func is_preview_visible() -> bool:
	return _preview_visible

## The floating panel's on-screen rect, for hosts that need to test whether a click landed on the
## preview (the panel is MOUSE_FILTER_IGNORE, so it never reports a click of its own). The panel is
## top_level, so this is already in viewport coordinates — the same space an InputEventMouseButton's
## global_position is in. An empty Rect2 while nothing is showing, which no point is inside.
func get_preview_rect() -> Rect2:
	if not _preview_visible or _preview_panel == null:
		return Rect2()
	return _preview_panel.get_global_rect()

## Show the floating detail preview immediately (no hover delay) for a card, positioned at the
## given cursor location. Used by the deck builder's right-click toggle.
func show_card_floating(card_instance: TCGCardInstance, hover_global_pos: Vector2) -> void:
	set_inspection_interactive(true)
	_pending_card = card_instance
	_pending_pos = hover_global_pos
	_pending_is_hand = true
	_pending_board_state = null
	_pending_is_player = true
	_static_mode = false
	_show_pending()

## Show card detail immediately, filling this node's natural bounds.
## Used to embed this as a static detail view — no hover delay, no absolute positioning.
## Call again whenever the card data changes.
func cancel_floating_preview() -> void:
	if not _static_mode: hide_preview()

func show_card_static(card: TCGCardInstance) -> void:
	preload("res://shared/ui/overlay_host.gd").release(_preview_panel)
	set_inspection_interactive(true)
	_static_mode = true
	_creature_panel.apply_guild_style(card.definition.faction)
	_creature_panel.update_card(card, false, null, true)
	_populate_gear_slots(card)
	# No board state in the static/embedded view, so auras cannot be derived — column stays hidden.
	_populate_aura_panel(card, null, true, true)
	if not show_match_status():
		_aura_panel_container.hide();_gear_panel_container.hide()
	_style_preview_for_guild(card.definition.faction)
	# Remove absolute sizing/positioning so the panel fills its parent container naturally.
	_preview_panel.custom_minimum_size = Vector2.ZERO
	_preview_panel.set_anchors_preset(Control.PRESET_FULL_RECT)
	_preview_panel.visible = true
	_preview_visible = true
	_layout_preview_columns()

# ---------------------------------------------------------------------------
# Build
# ---------------------------------------------------------------------------

func _build_preview_panel() -> void:
	_preview_panel = PanelContainer.new()
	_preview_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# top_level detaches the panel from the parent transform so _position_preview's
	# viewport-space coordinates land correctly even when this controller lives inside an
	# offset parent (e.g. the deck builder's 50%-width grid). No-op when the parent is at
	# the viewport origin (the full-screen battle scene).
	_preview_panel.top_level = true
	# top_level also detaches z ordering from the parent, so the controller's own z_index (100) no
	# longer carries down to the panel — it would default to 0 and render BEHIND the hand panel
	# (z 10). Stamp the intended 100 directly on the panel so the hover preview always floats on top.
	_preview_panel.z_index = 100
	# Outer container is invisible — all visual chrome lives on _gear_panel_container.
	_preview_panel.add_theme_stylebox_override("panel", StyleBoxEmpty.new())
	add_child(_preview_panel)

	# A plain host prevents wrapping content from inflating the bounded outer panel.
	_split_host = Control.new()
	_split_host.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_split_host.set_anchors_preset(Control.PRESET_FULL_RECT)
	_preview_panel.add_child(_split_host)
	_aura_panel_container = PanelContainer.new()
	_gear_panel_container = PanelContainer.new()
	for flank: PanelContainer in [_aura_panel_container, _gear_panel_container]:
		flank.mouse_filter = Control.MOUSE_FILTER_IGNORE
		flank.hide()
		_split_host.add_child(flank)
	_aura_side = _build_aura_panel()
	_gear_side = _build_gear_panel()
	_aura_scroll = _wrap_inspection_list(_aura_panel_container, _aura_side)
	_gear_scroll = _wrap_inspection_list(_gear_panel_container, _gear_side)
	_gear_side.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_creature_panel = _create_detail_panel()
	_creature_panel.inspection_font_roles = true
	_creature_panel.add_theme_stylebox_override("panel", StyleBoxEmpty.new())
	_split_host.add_child(_creature_panel)
	_preview_panel.resized.connect(_layout_preview_columns)
	_creature_panel.minimum_size_changed.connect(_queue_inspection_layout)
	_aura_panel_container.minimum_size_changed.connect(_queue_inspection_layout)
	_gear_panel_container.minimum_size_changed.connect(_queue_inspection_layout)
	_aura_side.minimum_size_changed.connect(_queue_inspection_layout)
	_gear_side.minimum_size_changed.connect(_queue_inspection_layout)

func _wrap_inspection_list(panel: PanelContainer, body: VBoxContainer) -> ScrollContainer:
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_NEVER
	# Height is supplied from visible content; do not let cached scroll minima
	# enlarge a flank beyond the card. No gesture is routed here.
	scroll.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(scroll)
	body.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	scroll.add_child(body)
	return scroll

## Alternate rulesets provide their detail view without replacing an initialized child.
func _create_detail_panel() -> CardDetailCreaturePanel:
	return CardDetailCreaturePanel.new()

func _build_aura_panel() -> VBoxContainer:
	var vbox: VBoxContainer = VBoxContainer.new()
	vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vbox.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vbox.add_theme_constant_override("separation", 2)
	vbox.mouse_filter = Control.MOUSE_FILTER_IGNORE

	var header: Label = Label.new()
	header.text = "STATUS" if _uses_key_value_effects() else "ACTIVE EFFECTS"
	header.mouse_filter = Control.MOUSE_FILTER_IGNORE
	UITextStandard.attach(header, UITextStandard.Role.SECTION, {"context": TEXT_CONTEXT})
	vbox.add_child(header)

	_aura_grid = GridContainer.new()
	_aura_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_aura_grid.add_theme_constant_override("h_separation",4)
	_aura_grid.add_theme_constant_override("v_separation",2)
	vbox.add_child(_aura_grid)
	# Pool the rows up front so a hover never allocates. Unused rows are simply hidden.
	for _i: int in range(INITIAL_AURA_ROWS):
		var row: AuraSlotDisplay = AuraSlotDisplay.new()
		row.compact_inspection = _uses_key_value_effects()
		row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
		row.visible = false
		_aura_rows.append(row)
		_aura_grid.add_child(row)

	_aura_overflow_label = Label.new()
	_aura_overflow_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	UITextStandard.attach(_aura_overflow_label, UITextStandard.Role.CAPTION, {"context": TEXT_CONTEXT})
	_aura_overflow_label.visible = false
	vbox.add_child(_aura_overflow_label)

	return vbox

func _build_gear_panel() -> VBoxContainer:
	var vbox: VBoxContainer = VBoxContainer.new()
	vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vbox.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vbox.add_theme_constant_override("separation", 2)
	vbox.mouse_filter = Control.MOUSE_FILTER_IGNORE

	# Row 1: Elemental Pips — shows active stacking elements on this card.
	_elemental_pips_row = PanelContainer.new()
	_elemental_pips_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_elemental_pips_row.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	_elemental_pips_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var pips_style: StyleBoxFlat = StyleBoxFlat.new()
	pips_style.bg_color = Color(0.0, 0.0, 0.0, 0.0)
	pips_style.set_border_width_all(0)
	pips_style.content_margin_left = 6
	pips_style.content_margin_right = 6
	pips_style.content_margin_top = 3
	pips_style.content_margin_bottom = 3
	_elemental_pips_row.add_theme_stylebox_override("panel", pips_style)
	vbox.add_child(_elemental_pips_row)

	var pips_inner: VBoxContainer = VBoxContainer.new()
	pips_inner.add_theme_constant_override("separation", 1)
	pips_inner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_elemental_pips_row.add_child(pips_inner)

	var pips_header: Label = Label.new()
	pips_header.text = "ELEMENTAL PIPS"
	pips_header.mouse_filter = Control.MOUSE_FILTER_IGNORE
	UITextStandard.attach(pips_header, UITextStandard.Role.SECTION, {"context": TEXT_CONTEXT})
	pips_inner.add_child(pips_header)

	_elemental_pips_text = RichTextLabel.new()
	_elemental_pips_text.bbcode_enabled = true
	_elemental_pips_text.scroll_active = false
	_elemental_pips_text.fit_content = true
	_elemental_pips_text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_elemental_pips_text.mouse_filter = Control.MOUSE_FILTER_IGNORE
	UITextStandard.attach(_elemental_pips_text, UITextStandard.Role.CAPTION, {"context": TEXT_CONTEXT, "keep_color": true})
	pips_inner.add_child(_elemental_pips_text)

	# Rows 2–6: gear slots.
	_amulet_slot = GearSlotDisplay.new()
	_armor_slot = GearSlotDisplay.new()
	_weapon_slot = GearSlotDisplay.new()
	_shield_slot = GearSlotDisplay.new()
	_potion_slot = GearSlotDisplay.new()

	for slot: GearSlotDisplay in [_amulet_slot, _armor_slot, _weapon_slot, _shield_slot, _potion_slot]:
		slot.compact_inspection = true
		slot.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		slot.size_flags_vertical = Control.SIZE_EXPAND_FILL
		vbox.add_child(slot)

	return vbox

# ---------------------------------------------------------------------------
# Internal — show / populate
# ---------------------------------------------------------------------------

func _show_pending() -> void:
	if _pending_card == null:
		return
	preload("res://shared/ui/overlay_host.gd").own(_preview_panel, false, self, true)
	var card: TCGCardInstance = _pending_card
	var pos: Vector2 = _pending_pos
	var is_hand: bool = _pending_is_hand
	var board_state: TCGBoardState = _pending_board_state
	var is_player: bool = _pending_is_player
	_pending_card = null
	_pending_board_state = null
	_hover_timer = 0.0
	# Columns get their width BEFORE any text goes into them. Both flanks carry RichTextLabels with
	# fit_content, and such a label reports the height its text needs AT ITS CURRENT WIDTH — so
	# filling them while the columns are still unsized made every one of them measure its content
	# in a zero-width column and demand an enormous height. That fed straight into the panel's
	# combined minimum size, which is what made the first hover of a match cover the screen and
	# then converge over the next two hovers as the columns kept their previously-laid-out width.
	_apply_flank_widths()
	_creature_panel.apply_guild_style(card.definition.faction)
	_creature_panel.update_card(card, is_hand, board_state, is_player)
	_populate_gear_slots(card)
	_populate_aura_panel(card, board_state, is_player, is_hand)
	if not show_match_status():
		_aura_panel_container.hide();_gear_panel_container.hide()
	_style_preview_for_guild(card.definition.faction)
	_update_preview_size()
	_position_preview(pos)
	_preview_panel.visible = true
	_preview_visible = true

## Seed wrapping widths before population; layout replaces them with allocated widths.
func _apply_flank_widths() -> void:
	if _aura_grid != null: _aura_grid.columns = 1
	var growth := UITextStandard.growth_for_role(UITextStandard.Role.BODY,self)
	_set_flank_text_widths(AURA_PANEL_WIDTH*growth,GEAR_PANEL_WIDTH*growth)

func _set_flank_text_widths(aura_width: float, gear_width: float) -> void:
	# Reserve panel and row padding before dividing the compact grid.
	var columns := _aura_grid.columns if _aura_grid != null else 1
	var key_width := 0.0
	var value_width := 0.0
	for row: AuraSlotDisplay in _aura_rows:
		if row.visible and row.compact_inspection:
			key_width = maxf(key_width,row.natural_key_width())
			value_width = maxf(value_width,row.natural_value_width())
	_aura_text_width = maxf(48.0,(aura_width-FLANK_TEXT_INSET-4.0*(columns-1))/columns)
	_gear_text_width = maxf(48.0, gear_width-FLANK_TEXT_INSET)
	for row: AuraSlotDisplay in _aura_rows:
		row.key_column_width = key_width
		row.value_column_width = value_width
		row.set_content_width(_aura_text_width)
	for slot: GearSlotDisplay in [_amulet_slot, _armor_slot, _weapon_slot, _shield_slot, _potion_slot]:
		if slot != null:
			slot.set_content_width(_gear_text_width)
	if _elemental_pips_text != null:
		_elemental_pips_text.custom_minimum_size.x = _gear_text_width
		_elemental_pips_text.size.x = _gear_text_width

func _update_preview_size() -> void:
	_preview_panel.scale = Vector2.ONE
	_layout_preview_columns()

## Rich text settles its minimum after first show. Reapply the allocated portrait
## rectangle when that happens; a stale minimum must not leave it oversized.
func _queue_inspection_layout() -> void:
	if _inspection_layout_queued: return
	_inspection_layout_queued = true
	_settle_inspection_layout.call_deferred()

func _settle_inspection_layout() -> void:
	_inspection_layout_queued = false
	if _preview_visible:
		_layout_preview_columns()
		if not _static_mode: _position_preview(_pending_pos)

func _layout_preview_columns() -> void:
	if _creature_panel == null: return
	var viewport := _preview_panel.size if _static_mode else get_viewport_rect().size
	var available := Vector2(maxf(1.0,viewport.x-32.0),maxf(1.0,viewport.y-32.0))
	var hand := _hand_avoid_rect()
	if hand.has_area():
		if hand.size.y>hand.size.x: available.x = minf(available.x,maxf(1,hand.position.x-32))
		else: available.y = minf(available.y,maxf(1,hand.position.y-24))
	var top_margin := float(CombatLogController.bar_height()+8) if match_context else 16.0
	available.y = maxf(1,available.y-maxf(0,top_margin-16))
	var growth := UITextStandard.growth_for_role(UITextStandard.Role.BODY,self)
	var aura_width := _preferred_status_width(growth) if _aura_panel_container.visible else 0.0
	var gear_width := GEAR_PANEL_WIDTH*growth if _gear_panel_container.visible else 0.0
	var gaps := SPLIT_SEPARATION*(int(aura_width>0)+int(gear_width>0))
	var flank_budget := maxf(0.0,available.x-gaps-minf(128.0,available.x*.25))
	var flank_total := aura_width+gear_width
	if flank_total>flank_budget and flank_total>0:
		aura_width *= flank_budget/flank_total
		gear_width *= flank_budget/flank_total
	_set_flank_text_widths(aura_width,gear_width)
	var height_limit := minf(available.y,viewport.y*.825)
	# Once a dense list needs two tables, preserve both widths on deferred relayout.
	if _uses_key_value_effects() and _aura_panel_container.visible and (_aura_grid.columns==2 or _aura_side.get_combined_minimum_size().y+20.0>height_limit):
		_aura_grid.columns = 2
		aura_width = minf(maxf(AURA_PANEL_WIDTH*growth,_preferred_status_width(growth,false))*2+4,flank_budget)
		_set_flank_text_widths(aura_width,gear_width)
	if aura_width>0:aura_width=maxf(aura_width,_aura_panel_container.get_combined_minimum_size().x)
	if gear_width>0:gear_width=maxf(gear_width,_gear_panel_container.get_combined_minimum_size().x)
	var flank_span := aura_width+gear_width
	var card_height := minf(minf(viewport.y*.825,750.0),(available.x-flank_span-gaps)/CARD_ASPECT)
	card_height = maxf(1.0,minf(card_height,available.y))
	var card_width := card_height*CARD_ASPECT
	# Card composition has its own reference canvas; fit it uniformly so child
	# minimum sizes cannot distort the portrait in a narrow two-panel inspection.
	var logical_height := maxf(750.0,card_height)
	_creature_panel.custom_minimum_size = Vector2.ZERO
	_creature_panel.set_inspection_scale(card_height/logical_height)
	_creature_panel.scale_to_height(logical_height)
	_creature_panel.size = Vector2(logical_height*CARD_ASPECT,logical_height)
	_creature_panel.scale = Vector2.ONE*(card_height/logical_height)
	# Match flanks retain the original card-height silhouette, including empty gear slots.
	if not _static_mode:
		_preview_panel.custom_minimum_size = Vector2.ZERO
		_preview_panel.size = Vector2(card_width+flank_span+gaps,card_height)
	var card_x := aura_width+SPLIT_SEPARATION if aura_width>0 else 0.0
	_creature_panel.position = Vector2(card_x,0)
	if aura_width>0:
		_aura_panel_container.position = Vector2.ZERO
		_aura_panel_container.size = Vector2(aura_width,card_height)
	if gear_width>0:
		_gear_panel_container.position = Vector2(card_x+card_width+SPLIT_SEPARATION,0)
		_gear_panel_container.size = Vector2(gear_width,card_height)

func _preferred_status_width(growth: float, enforce_limit := true) -> float:
	var limit := AURA_PANEL_WIDTH*growth
	if not _uses_key_value_effects():return limit
	var keys := 0.0;var values := 0.0
	for row: AuraSlotDisplay in _aura_rows:
		if not row.visible:continue
		keys=maxf(keys,row.natural_key_width());values=maxf(values,row.natural_value_width())
	var header := _aura_side.get_child(0) as Label
	var heading := header.get_theme_font("font").get_string_size(header.text,HORIZONTAL_ALIGNMENT_LEFT,-1,header.get_theme_font_size("font_size")).x+20
	var desired := maxf(heading,keys+values+FLANK_TEXT_INSET+12)
	return minf(limit,desired) if enforce_limit else desired

func _inspection_content_height(panel: PanelContainer, body: VBoxContainer) -> float:
	var chrome := panel.get_theme_stylebox("panel").get_minimum_size().y
	return body.get_combined_minimum_size().y+chrome

## Battle inspection remains transparent. Only deliberate card-rule reading scrolls.
func set_inspection_interactive(enabled: bool) -> void:
	_inspection_interactive = enabled
	if _creature_panel != null:
		for label: RichTextLabel in [_creature_panel._atk_ability_text,_creature_panel._def_ability_text,_creature_panel._passive_ability_text]:
			if label != null: label.scroll_active = enabled
	for scroll: ScrollContainer in [_aura_scroll, _gear_scroll]:
		scroll.mouse_filter = Control.MOUSE_FILTER_STOP if enabled else Control.MOUSE_FILTER_IGNORE
		scroll.get_v_scroll_bar().mouse_filter = scroll.mouse_filter

func scroll_inspection(_direction: float, _at: Vector2) -> bool:
	# Status/equipment are fixed inspection surfaces; keep the existing call seam.
	return false

func scroll_primary_inspection(direction: float, _prefer_equipment := false) -> void:
	if _inspection_interactive: _creature_panel.scroll_rules(direction)

func _input(event: InputEvent) -> void:
	if not _preview_visible or _static_mode or not _inspection_interactive: return
	if event is InputEventMouseButton and event.pressed and event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
		var direction := 1.0 if event.button_index == MOUSE_BUTTON_WHEEL_DOWN else -1.0
		if scroll_inspection(direction, event.position):
			get_viewport().set_input_as_handled()
		elif _creature_panel.get_global_rect().has_point(event.position):
			_creature_panel.scroll_rules(direction)
			get_viewport().set_input_as_handled()

	elif event is InputEventPanGesture and scroll_inspection(event.delta.y, event.position):
		get_viewport().set_input_as_handled()

func _position_preview(hovered_card_global_pos: Vector2) -> void:
	var viewport_size: Vector2 = get_viewport_rect().size
	if viewport_size.x < 10 or viewport_size.y < 10:
		return

	var margin: float = 8.0

	# Use the larger of the explicitly-set size and the layout's combined minimum size so the
	# clamp accounts for the panel's *actual* rendered footprint (a PanelContainer grows to fit
	# its content on the next layout pass, which would otherwise overflow the clamp).
	var panel_size: Vector2 = _preview_panel.size
	var min_size: Vector2 = _preview_panel.get_combined_minimum_size()
	panel_size.x = maxf(panel_size.x, min_size.x)
	panel_size.y = maxf(panel_size.y, min_size.y)
	if panel_size.x < 10:
		panel_size.x = _preview_panel.custom_minimum_size.x
	if panel_size.y < 10:
		panel_size.y = _preview_panel.custom_minimum_size.y

	# The panel can never be wider/taller than the viewport, or no placement keeps it fully
	# on-screen. _update_preview_size already caps it, but guard here too.
	panel_size.x = minf(panel_size.x, viewport_size.x - margin * 2.0)
	panel_size.y = minf(panel_size.y, viewport_size.y - margin * 2.0)

	var hand := _hand_avoid_rect()
	if hand.has_area():
		_preview_panel.scale = Vector2.ONE
		var top := maxf(margin,CombatLogController.bar_height()+8)
		var right := hand.position.x-16 if hand.size.y>hand.size.x else viewport_size.x-margin
		var bottom := viewport_size.y-margin if hand.size.y>hand.size.x else hand.position.y-16
		var x := right-panel_size.x if hand.size.y>hand.size.x else hovered_card_global_pos.x-panel_size.x-20
		_preview_panel.position=Vector2(clampf(x,margin,maxf(margin,right-panel_size.x)),clampf(hovered_card_global_pos.y-panel_size.y*.5,top,maxf(top,bottom-panel_size.y)))
		return
	var cursor: Vector2 = hovered_card_global_pos
	var cursor_offset: float = 20.0
	var right_space: float = viewport_size.x - margin - cursor.x - cursor_offset
	var left_space: float = cursor.x - cursor_offset - margin
	var place_right: bool = panel_size.x <= right_space \
		or (panel_size.x > left_space and right_space >= left_space)
	# Preserve readable UI font floors. When neither side fits, the bounded preview
	# overlaps the source and is clamped to the screen rather than shrinking all text.
	_preview_panel.scale = Vector2.ONE

	# Float beside the source and vertically centre it. This keeps the field above
	# and below the pressed card readable while horizontal flipping avoids the edge.
	var x: float = cursor.x + cursor_offset if place_right else cursor.x - panel_size.x - cursor_offset
	var y: float = cursor.y - panel_size.y * 0.5

	# Final clamp guarantees the whole panel stays inside the viewport, never clipped.
	x = clampf(x, margin, viewport_size.x - panel_size.x - margin)
	y = clampf(y, margin, viewport_size.y - panel_size.y - margin)

	_preview_panel.position = Vector2(x, y)

func _style_preview_for_guild(guild: Constants.GuildFaction) -> void:
	var guild_fill: Color = Constants.GUILD_FILL_COLORS.get(guild, Color.GRAY)
	var guild_accent: Color = Constants.GUILD_ALT_COLORS.get(guild, guild_fill)
	var bg_color: Color = guild_fill.lerp(Color.BLACK, 0.5)
	bg_color.a = 0.85
	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = bg_color
	style.border_color = guild_accent  # accent color for border
	style.set_border_width_all(3)
	style.set_corner_radius_all(6)
	style.content_margin_top = 8
	style.content_margin_bottom = 8
	style.content_margin_left = 10
	style.content_margin_right = 10
	_gear_panel_container.add_theme_stylebox_override("panel", style)
	# Both flanks share one stylebox so they read as a matched pair around the card. StyleBoxes
	# are resources and are safe to reference from two nodes — neither mutates it.
	_aura_panel_container.add_theme_stylebox_override("panel", style)

func _populate_elemental_pips(card: TCGCardInstance) -> void:
	var parts: Array[String] = []
	for element: Constants.ElementType in Constants.STACKING_ELEMENTS:
		var count: int = card.element_stacks.get(element, 0)
		if count > 0:
			var elem_color: Color = Constants.ELEMENT_COLORS.get(element, Color.WHITE)
			var hex: String = elem_color.to_html(false)
			var elem_name: String = Constants.ElementType.keys()[element]
			parts.append("[color=#%s]%s %d[/color]" % [hex, elem_name, count])
	if parts.is_empty():
		_elemental_pips_text.text = "[color=#8A90A2]—[/color]"
	else:
		_elemental_pips_text.text = "  ".join(parts)

## Fills the left column from ActiveEffectCollector and hides it when there is nothing to show.
## board_state may be null (hand cards, deck builder) — auras need the live board, so without it
## the collector returns only the effects it can derive from the instance alone.
##
## `is_hand` suppresses the column entirely. Active Effects describe what is happening to a card
## RIGHT NOW on the board — auras it stands in, buffs and status it is carrying, damage it is
## currently reducing. A card still in hand is in none of that: without a board state the collector
## can only restate the card's own printed rules, which the centre panel already prints, so the
## column was adding a second copy of the card text and a lot of width to every hand hover. Board
## previews (and only board previews) keep it.
func _populate_aura_panel(card: TCGCardInstance, board_state: TCGBoardState, is_player: bool, is_hand: bool = false) -> void:
	if is_hand:
		for row: AuraSlotDisplay in _aura_rows:
			row.visible = false
		_aura_overflow_label.visible = false
		_aura_panel_container.visible = false
		return

	var effects: Array[Dictionary] = ActiveEffectCollector.collect(card, board_state, is_player)
	populate_inspection_effects(effects)

## Shared row schema; adapters own the meaning and redaction of their data.
func populate_inspection_effects(effects: Array[Dictionary]) -> void:
	while _aura_rows.size() < effects.size():
		var row := AuraSlotDisplay.new()
		row.compact_inspection = _uses_key_value_effects()
		_aura_grid.add_child(row)
		_aura_rows.append(row)
	for index: int in _aura_rows.size():
		var row := _aura_rows[index]
		row.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
		row.visible = index < effects.size()
		if row.visible:
			row.set_content_width(_aura_text_width)
			row.update_effect(effects[index])
	_aura_overflow_label.hide()
	_aura_panel_container.visible = not effects.is_empty()
	_aura_scroll.scroll_vertical = 0

func _populate_gear_slots(card: TCGCardInstance) -> void:
	_gear_scroll.scroll_vertical = 0
	for slot: GearSlotDisplay in [_amulet_slot, _armor_slot, _weapon_slot, _shield_slot, _potion_slot]:
		slot.set_content_width(_gear_text_width)
		slot.show()
	_elemental_pips_row.show()
	_populate_elemental_pips(card)
	_amulet_slot.update_slot(card.equipped_amulet, "Amulet", "")
	_armor_slot.update_slot(card.equipped_armor, "Armor", "")
	_weapon_slot.update_slot(card.equipped_weapon, "Weapon", "")
	_shield_slot.update_slot(card.equipped_shield_gear, "Shield", "")

	# Potion slot — shows the equipped consumable plus a centered countdown of the rounds it has
	# left before it expires (Constants.POTION_DURATION_TURNS on equip, ticked at the holder's
	# upkeep). Unlike the other slots the potion's stat mods stay visible alongside the badge.
	_potion_slot.update_slot(card.equipped_consumable, "Potion", "")
	_potion_slot.set_turn_counter(card.consumable_turns_remaining)

	# The column also carries the ELEMENTAL PIPS row, so a creature that is burning or poisoned
	# with no gear equipped still needs it — otherwise its stacks would be invisible here.
	var any_equipped: bool = (
		card.equipped_amulet != null
		or card.equipped_armor != null
		or card.equipped_weapon != null
		or card.equipped_shield_gear != null
		or card.equipped_consumable != null
		or not card.element_stacks.is_empty()
	)
	_gear_panel_container.visible = any_equipped
