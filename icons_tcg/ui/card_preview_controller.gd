## CardPreviewController — floating hover panel showing creature details + equipped gear.
## Appears 300ms after hovering a board creature or hand card; disappears immediately on exit.
## Add as a child of CardBattleController (covers the full viewport rect, z_index 100).
## All children use MOUSE_FILTER_IGNORE so the preview never blocks board interaction.
##
## Layout:
##   Left:   Guild-styled Active Effects panel — auras, temporary buffs, kill bonuses and
##           status, each with its remaining duration. BOARD PREVIEWS ONLY: hidden entirely for
##           hand cards and the static/embedded detail view, and for a board creature with none.
##   Centre: CardDetailCreaturePanel at a fixed 5:7 portrait aspect ratio
##   Right:  Guild-styled gear panel with 5 slots — hidden when no gear is equipped
##
## The two flanking columns share their guild styling and row-widget shape, but not their width:
## the gear side is five fixed slot rows, while the effects side carries wrapping prose and is 20%
## wider for it (see AURA_PANEL_WIDTH). _update_preview_size sums the two independently, so the
## card column stays at its own fixed ratio between them either way. The outer container is
## transparent; all visual styling lives on the flanks.
## For contexts that only need the creature view (e.g. card editor), use
## CardDetailCreaturePanel directly instead of this wrapper.
class_name CardPreviewController
extends Control

## Theme context for this widget's text roles (Unified Theme Editor → "Icons TCG — In-Match").
const TEXT_CONTEXT: StringName = &"tcg_play"

const HOVER_DELAY: float = 0.3
## Portrait card width-to-height ratio.
const CARD_ASPECT: float = 5.0 / 7.0
## Minimum width reserved for the gear column when it is visible. Both flank widths are authored
## at the 1080p reference and multiplied by UITextStandard.growth_for_role in _apply_flank_widths,
## tracking the responsive fonts the flank rows now use.
const GEAR_PANEL_WIDTH: float = 200.0
## Minimum width reserved for the Active Effects column when it is visible. 20% wider than the gear
## column: the gear side is five fixed slot rows, while this side carries wrapping prose — the
## Living-type rules, a resist's real coverage — and every pixel it lacks becomes another wrapped
## line. The two flanks are therefore deliberately unequal, and _update_preview_size already sums
## them independently, so the card still sits between them without either being clipped.
const AURA_PANEL_WIDTH: float = 240.0
## Gap between the three columns. Used both as the HBox separation constant and in the width
## math in _update_preview_size — they must stay identical, hence the single constant.
const SPLIT_SEPARATION: float = 8.0
## Horizontal chrome between a flank column's outer width and the text inside it: the guild panel's
## 10px content margins plus a row plate's 6px ones, both sides.
const FLANK_TEXT_INSET: float = 32.0
## Most effect rows the Active Effects column will render. The column cannot scroll (every node
## is MOUSE_FILTER_IGNORE), so anything beyond this collapses into a "+N more" line.
##
## Raised from 8 when the collector grew past auras and buffs to also state the creature's Living-
## type rules, its live stance ability, its passive, every damage reduction and its dodge total: a
## geared-up Icon under two auras now routinely produces a dozen rows, and at 8 the situational
## half — the buffs and status a player is actually checking for — was the half that fell off.
const MAX_AURA_ROWS: int = 14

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

# Aura side: styled PanelContainer wrapping a variable-length list of effect rows. Rows are
# pooled (built once, then shown/hidden) rather than freed and rebuilt on every hover.
var _aura_panel_container: PanelContainer = null
var _aura_side: VBoxContainer = null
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
	if game == &"tcg" and key == &"hover_info" and not hover_info_enabled():
		hide_preview()

## Whether the hover-driven previews are enabled (Settings -> Video -> Card Hover Info).
static func hover_info_enabled() -> bool:
	return bool(MiniGameSettings.video_value(&"tcg", &"hover_info"))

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
func show_card_static(card: TCGCardInstance) -> void:
	_static_mode = true
	_creature_panel.apply_guild_style(card.definition.faction)
	_creature_panel.update_card(card, false, null, true)
	_populate_gear_slots(card)
	# No board state in the static/embedded view, so auras cannot be derived — column stays hidden.
	_populate_aura_panel(card, null, true, true)
	_style_preview_for_guild(card.definition.faction)
	# Remove absolute sizing/positioning so the panel fills its parent container naturally.
	_preview_panel.custom_minimum_size = Vector2.ZERO
	_preview_panel.set_anchors_preset(Control.PRESET_FULL_RECT)
	_preview_panel.visible = true
	_preview_visible = true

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

	# A plain Control between the panel and the columns, for the same reason card_slot.gd keeps a
	# `_frame_host`: Control::get_minimum_size() ignores children — only Containers aggregate them —
	# so this host reports zero and the columns can no longer inflate the panel that frames them.
	#
	# They used to. Wrapping text cannot report its true height until it has been laid out once at
	# its real width, so on the frame a column was filled it measured every line as if the column
	# were zero-wide: the Active Effects side asked for 1162 px where it truly needed 271, and the
	# card column 1124 against 356. PanelContainer honoured those minimums, which is exactly why the
	# first hover of a match covered the screen and then shrank over the next two hovers as the
	# columns gradually retained a laid-out width. Deferring the reveal cannot fix it — a hidden
	# control never lays out, so the inflation simply moved to the moment it was shown.
	#
	# The panel's size is therefore authoritative (_update_preview_size sets it outright) and the
	# columns fit inside it. That is the intended design anyway: the effects column caps itself at
	# MAX_AURA_ROWS and folds the rest into a "+N more" line rather than growing.
	var split_host: Control = Control.new()
	split_host.mouse_filter = Control.MOUSE_FILTER_IGNORE
	split_host.clip_contents = true
	split_host.set_anchors_preset(Control.PRESET_FULL_RECT)
	_preview_panel.add_child(split_host)

	var split: HBoxContainer = HBoxContainer.new()
	split.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	split.size_flags_vertical = Control.SIZE_EXPAND_FILL
	split.add_theme_constant_override("separation", int(SPLIT_SEPARATION))
	split.mouse_filter = Control.MOUSE_FILTER_IGNORE
	split.set_anchors_preset(Control.PRESET_FULL_RECT)
	split_host.add_child(split)

	# Left column: active effects — added to the HBox FIRST, which is what puts it on the left
	# of the card. Hidden until the creature actually has something active.
	_aura_panel_container = PanelContainer.new()
	_aura_panel_container.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_aura_panel_container.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_aura_panel_container.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_aura_panel_container.visible = false
	split.add_child(_aura_panel_container)

	_aura_side = _build_aura_panel()
	_aura_panel_container.add_child(_aura_side)

	# Centre column: creature detail at a fixed 5:7 portrait aspect ratio.
	# Width is set in _update_preview_size; does not expand to fill spare space.
	_creature_panel = _create_detail_panel()
	_creature_panel.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_creature_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_creature_panel.add_theme_stylebox_override("panel", StyleBoxEmpty.new())
	split.add_child(_creature_panel)

	# Right column: gear slots inside a guild-styled panel — hidden until gear is equipped.
	# Mirror of the aura column above.
	_gear_panel_container = PanelContainer.new()
	_gear_panel_container.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_gear_panel_container.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_gear_panel_container.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_gear_panel_container.visible = false
	split.add_child(_gear_panel_container)

	_gear_side = _build_gear_panel()
	_gear_panel_container.add_child(_gear_side)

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
	header.text = "ACTIVE EFFECTS"
	header.mouse_filter = Control.MOUSE_FILTER_IGNORE
	UITextStandard.attach(header, UITextStandard.Role.SECTION, {"context": TEXT_CONTEXT})
	vbox.add_child(header)

	# Pool the rows up front so a hover never allocates. Unused rows are simply hidden.
	for _i: int in range(MAX_AURA_ROWS):
		var row: AuraSlotDisplay = AuraSlotDisplay.new()
		row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.size_flags_vertical = Control.SIZE_EXPAND_FILL
		row.visible = false
		_aura_rows.append(row)
		vbox.add_child(row)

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
	_elemental_pips_row.size_flags_vertical = Control.SIZE_EXPAND_FILL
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
	_style_preview_for_guild(card.definition.faction)
	_update_preview_size()
	_position_preview(pos)
	_preview_panel.visible = true
	_preview_visible = true

## Pins both flank columns to their target width. Called before the columns are populated (see
## _show_pending) and again from _ready, so a fit_content label never measures its text in a
## zero-width column. The widths depend only on the window, never on the card being shown.
##
## The flanks' text is UITextStandard-responsive, so the columns track the same growth their text
## sees — a fixed-width column holding grown text would just wrap more, which is the original
## "unreadable on some screens" defect in a new shape. BODY is the role the flank rows headline
## with, so it sets the pace for the column.
func _apply_flank_widths() -> void:
	var growth: float = UITextStandard.growth_for_role(UITextStandard.Role.BODY, self)
	var aura_w: float = AURA_PANEL_WIDTH * growth
	var gear_w: float = GEAR_PANEL_WIDTH * growth
	if _aura_panel_container != null:
		_aura_panel_container.custom_minimum_size = Vector2(aura_w, 0)
	if _gear_panel_container != null:
		_gear_panel_container.custom_minimum_size = Vector2(gear_w, 0)

	# Pinning the COLUMN is not enough: the wrapping labels inside it are what get measured, and
	# they are still at zero width until a layout pass runs. Push the usable width down to each of
	# them too, so their first measurement is already the right one.
	_aura_text_width = aura_w - FLANK_TEXT_INSET
	_gear_text_width = gear_w - FLANK_TEXT_INSET
	for row: AuraSlotDisplay in _aura_rows:
		row.set_content_width(_aura_text_width)
	for slot: GearSlotDisplay in [_amulet_slot, _armor_slot, _weapon_slot, _shield_slot, _potion_slot]:
		if slot != null:
			slot.set_content_width(_gear_text_width)
	if _elemental_pips_text != null:
		_elemental_pips_text.custom_minimum_size.x = _gear_text_width
		_elemental_pips_text.size.x = _gear_text_width

func _update_preview_size() -> void:
	_preview_panel.scale = Vector2.ONE
	var viewport: Vector2 = get_viewport_rect().size
	if viewport.y < 100:
		viewport = Vector2(1280.0, 720.0)

	var min_padding: float = 20.0
	var target_height: float = min(viewport.y * 0.825, 750.0)
	target_height = min(target_height, viewport.y - min_padding * 2)
	# A single-card inspection keeps its portrait aspect within the available width.
	# Flanked battle inspections retain their separate active-effects/equipment contract.
	if not _aura_panel_container.visible and not _gear_panel_container.visible:
		target_height = minf(target_height, (viewport.x - min_padding * 2) / CARD_ASPECT)

	# Card detail column: fixed 5:7 portrait ratio, never expands beyond this width.
	var creature_width: float = target_height * CARD_ASPECT

	# Already applied by _apply_flank_widths() before the columns were filled; re-derived here only
	# to add them up.
	var aura_width: float = _aura_panel_container.custom_minimum_size.x
	var gear_width: float = _gear_panel_container.custom_minimum_size.x

	# Total panel width includes each flanking column only when that column is visible.
	var total_width: float = creature_width
	if _aura_panel_container != null and _aura_panel_container.visible:
		total_width += SPLIT_SEPARATION + aura_width
	if _gear_panel_container != null and _gear_panel_container.visible:
		total_width += SPLIT_SEPARATION + gear_width
	total_width = min(total_width, viewport.x - min_padding * 2)

	_creature_panel.custom_minimum_size = Vector2(creature_width, 0)

	_preview_panel.custom_minimum_size = Vector2(total_width, target_height)
	_preview_panel.size = Vector2(total_width, target_height)

	# Scale the creature panel's fonts to the final height *now*, before the container lays it
	# out. The creature panel expand-fills to ~target_height inside the HBox, so this matches its
	# laid-out height and keeps its minimum size correct on the first show — preventing the
	# intermittent oversize/stretch that happened when the deferred resized scaling ran first.
	_creature_panel.scale_to_height(target_height)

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

	var cursor: Vector2 = hovered_card_global_pos
	var cursor_offset: float = 20.0
	var right_space: float = viewport_size.x - margin - cursor.x - cursor_offset
	var left_space: float = cursor.x - cursor_offset - margin
	var place_right: bool = panel_size.x <= right_space \
		or (panel_size.x > left_space and right_space >= left_space)
	var side_space: float = right_space if place_right else left_space
	# On a genuinely narrow layout neither side can hold the authored card. Scale
	# the complete preview uniformly rather than stretching it or covering the
	# finger/source point. Ordinary landscape windows remain at scale 1.
	var preview_scale: float = minf(1.0, maxf(0.1, side_space) / panel_size.x)
	_preview_panel.scale = Vector2.ONE * preview_scale
	panel_size *= preview_scale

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
		_elemental_pips_text.bbcode_text = "[color=#8A90A2]—[/color]"
	else:
		_elemental_pips_text.bbcode_text = "  ".join(parts)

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
	var shown: int = mini(effects.size(), MAX_AURA_ROWS)

	for i: int in range(_aura_rows.size()):
		var row: AuraSlotDisplay = _aura_rows[i]
		if i < shown:
			row.visible = true
			row.set_content_width(_aura_text_width)
			row.update_effect(effects[i])
		else:
			row.visible = false

	var hidden: int = effects.size() - shown
	_aura_overflow_label.text = "+%d more" % hidden
	_aura_overflow_label.visible = hidden > 0

	_aura_panel_container.visible = not effects.is_empty()

func _populate_gear_slots(card: TCGCardInstance) -> void:
	for slot: GearSlotDisplay in [_amulet_slot, _armor_slot, _weapon_slot, _shield_slot, _potion_slot]:
		slot.set_content_width(_gear_text_width)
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
