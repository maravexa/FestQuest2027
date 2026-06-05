## CardPreviewController — floating hover panel showing creature details + equipped gear.
## Appears 300ms after hovering a board creature or hand card; disappears immediately on exit.
## Add as a child of CardBattleController (covers the full viewport rect, z_index 100).
## All children use MOUSE_FILTER_IGNORE so the preview never blocks board interaction.
##
## Layout:
##   Left: CardDetailCreaturePanel at fixed MTG card aspect ratio (5:7 portrait)
##   Right: Guild-styled gear panel with 5 slots — hidden when no gear is equipped
##
## The outer container is transparent; all visual styling lives on the gear panel.
## For contexts that only need the creature view (e.g. card editor), use
## CardDetailCreaturePanel directly instead of this wrapper.
class_name CardPreviewController
extends Control

const HOVER_DELAY: float = 0.3
## Standard MTG portrait card aspect ratio: 2.5" wide × 3.5" tall.
const MTG_ASPECT: float = 5.0 / 7.0
## Minimum width reserved for the gear column when it is visible.
const GEAR_PANEL_WIDTH: float = 200.0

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

# ---------------------------------------------------------------------------
# UI references
# ---------------------------------------------------------------------------

var _preview_panel: PanelContainer = null
var _creature_panel: CardDetailCreaturePanel = null

# Gear side: styled PanelContainer wrapping the slot VBoxContainer.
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
	hide_preview()

func _process(delta: float) -> void:
	if _pending_card != null and not _preview_visible:
		_hover_timer += delta
		if _hover_timer >= HOVER_DELAY:
			_show_pending()

# ---------------------------------------------------------------------------
# Public API
# ---------------------------------------------------------------------------

## Queue a card preview to appear after HOVER_DELAY seconds.
## If the preview is already visible, updates immediately.
## Pass board_state and is_player to enable aura description display for board creatures.
func queue_preview(card_instance: TCGCardInstance, hover_global_pos: Vector2, is_hand_card: bool = false, board_state: TCGBoardState = null, is_player: bool = true) -> void:
	_pending_card = card_instance
	_pending_pos = hover_global_pos
	_pending_is_hand = is_hand_card
	_pending_board_state = board_state
	_pending_is_player = is_player
	if _preview_visible:
		_show_pending()
	else:
		_hover_timer = 0.0

## Hide the preview and cancel any pending hover timer.
func hide_preview() -> void:
	_pending_card = null
	_hover_timer = 0.0
	_preview_panel.visible = false
	_preview_visible = false

## Whether the floating preview is currently on screen.
func is_preview_visible() -> bool:
	return _preview_visible

## Show the floating detail preview immediately (no hover delay) for a card, positioned at the
## given cursor location. Used by the deck builder's right-click toggle.
func show_card_floating(card_instance: TCGCardInstance, hover_global_pos: Vector2) -> void:
	_pending_card = card_instance
	_pending_pos = hover_global_pos
	_pending_is_hand = true
	_pending_board_state = null
	_pending_is_player = true
	_show_pending()

## Show card detail immediately, filling this node's natural bounds.
## Used to embed this as a static detail view — no hover delay, no absolute positioning.
## Call again whenever the card data changes.
func show_card_static(card: TCGCardInstance) -> void:
	_creature_panel.apply_guild_style(card.definition.faction)
	_creature_panel.update_card(card, false, null, true)
	_populate_gear_slots(card)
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

	var split: HBoxContainer = HBoxContainer.new()
	split.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	split.size_flags_vertical = Control.SIZE_EXPAND_FILL
	split.add_theme_constant_override("separation", 8)
	split.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_preview_panel.add_child(split)

	# Left column: creature detail at fixed MTG aspect ratio (5:7 portrait).
	# Width is set in _update_preview_size; does not expand to fill spare space.
	_creature_panel = CardDetailCreaturePanel.new()
	_creature_panel.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_creature_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_creature_panel.add_theme_stylebox_override("panel", StyleBoxEmpty.new())
	split.add_child(_creature_panel)

	# Right column: gear slots inside a guild-styled panel — hidden until gear is equipped.
	_gear_panel_container = PanelContainer.new()
	_gear_panel_container.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_gear_panel_container.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_gear_panel_container.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_gear_panel_container.visible = false
	split.add_child(_gear_panel_container)

	_gear_side = _build_gear_panel()
	_gear_panel_container.add_child(_gear_side)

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
	pips_header.add_theme_font_size_override("font_size", 11)
	pips_header.add_theme_color_override("font_color", Color("#888888"))
	pips_header.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pips_inner.add_child(pips_header)

	_elemental_pips_text = RichTextLabel.new()
	_elemental_pips_text.bbcode_enabled = true
	_elemental_pips_text.scroll_active = false
	_elemental_pips_text.fit_content = true
	_elemental_pips_text.add_theme_font_size_override("normal_font_size", 10)
	_elemental_pips_text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_elemental_pips_text.mouse_filter = Control.MOUSE_FILTER_IGNORE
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
	_creature_panel.apply_guild_style(card.definition.faction)
	_creature_panel.update_card(card, is_hand, board_state, is_player)
	_populate_gear_slots(card)
	_style_preview_for_guild(card.definition.faction)
	_update_preview_size()
	_position_preview(pos)
	_preview_panel.visible = true
	_preview_visible = true

func _update_preview_size() -> void:
	var viewport: Vector2 = get_viewport_rect().size
	if viewport.y < 100:
		viewport = Vector2(1280.0, 720.0)

	var min_padding: float = 20.0
	var target_height: float = min(viewport.y * 0.825, 750.0)
	target_height = min(target_height, viewport.y - min_padding * 2)

	# Card detail column: fixed MTG portrait ratio (5:7), never expands beyond this width.
	var creature_width: float = target_height * MTG_ASPECT

	# Total panel width includes gear column only when it is visible.
	var total_width: float = creature_width
	if _gear_panel_container != null and _gear_panel_container.visible:
		total_width += 8.0 + GEAR_PANEL_WIDTH  # 8 = HBox separation constant
	total_width = min(total_width, viewport.x - min_padding * 2)

	_creature_panel.custom_minimum_size = Vector2(creature_width, 0)
	if _gear_panel_container != null and _gear_panel_container.visible:
		_gear_panel_container.custom_minimum_size = Vector2(GEAR_PANEL_WIDTH, 0)

	_preview_panel.custom_minimum_size = Vector2(total_width, target_height)
	_preview_panel.size = Vector2(total_width, target_height)

	# Scale the creature panel's fonts to the final height *now*, before the container lays it
	# out. The creature panel expand-fills to ~target_height inside the HBox, so this matches its
	# laid-out height and keeps its minimum size correct on the first show — preventing the
	# intermittent oversize/stretch that happened when the deferred resized scaling ran first.
	_creature_panel.scale_to_height(target_height)

func _position_preview(_hovered_card_global_pos: Vector2) -> void:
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

	var cursor: Vector2 = get_global_mouse_position()
	var cursor_offset: float = 20.0

	# Horizontal: prefer right of cursor; flip left if it would overflow.
	var x: float = cursor.x + cursor_offset
	if x + panel_size.x > viewport_size.x - margin:
		x = cursor.x - panel_size.x - cursor_offset

	# Vertical: prefer below cursor; flip above if it would overflow.
	var y: float = cursor.y + cursor_offset
	if y + panel_size.y > viewport_size.y - margin:
		y = cursor.y - panel_size.y - cursor_offset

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
		_elemental_pips_text.bbcode_text = "[color=#444444]—[/color]"
	else:
		_elemental_pips_text.bbcode_text = "  ".join(parts)

func _populate_gear_slots(card: TCGCardInstance) -> void:
	_populate_elemental_pips(card)
	_amulet_slot.update_slot(card.equipped_amulet, "Amulet", "")
	_armor_slot.update_slot(card.equipped_armor, "Armor", "")
	_weapon_slot.update_slot(card.equipped_weapon, "Weapon", "")
	_shield_slot.update_slot(card.equipped_shield_gear, "Shield", "")

	# Potion slot — shows equipped consumable, single-use per turn
	_potion_slot.update_slot(card.equipped_consumable, "Potion", "")
	if card.consumable_used_this_turn:
		_potion_slot.set_status_text("Used this turn")
	else:
		_potion_slot.set_status_text("Ready")

	var any_equipped: bool = (
		card.equipped_amulet != null
		or card.equipped_armor != null
		or card.equipped_weapon != null
		or card.equipped_shield_gear != null
		or card.equipped_consumable != null
	)
	_gear_panel_container.visible = any_equipped
