## CardPreviewController — floating panel showing full card details + equipped gear.
## Appears 300ms after hovering a board creature or hand card; disappears immediately on mouse exit.
## Add as a child of CardBattleController (covers the full viewport rect, z_index 100).
## All children use MOUSE_FILTER_IGNORE so the preview never blocks board interaction.
##
## Layout (left 60% / right 40%):
##   Left: Stats (HP/DMG/SHD/SPD) → sub-labels → Name → Art → ATK → DEF → CLASS → Type·Rarity
##   Right: 5 gear slots (Amulet, Armor, Weapon, Shield, Potion)
class_name CardPreviewController
extends Control

const HOVER_DELAY: float = 0.3

# ---------------------------------------------------------------------------
# Pending hover state
# ---------------------------------------------------------------------------

var _preview_visible: bool = false
var _hover_timer: float = 0.0
var _pending_card: TCGCardInstance = null
var _pending_pos: Vector2 = Vector2.ZERO
var _pending_is_hand: bool = false

# ---------------------------------------------------------------------------
# UI references — panel
# ---------------------------------------------------------------------------

var _preview_panel: PanelContainer = null

# Card detail (left side) — new layout order
var _hp_stat: Label = null
var _dmg_stat: Label = null
var _shd_stat: Label = null
var _spd_stat: Label = null
var _hp_sub: Label = null
var _dmg_sub: Label = null
var _shd_sub: Label = null
var _spd_sub: Label = null
var _card_name_label: Label = null
var _art_rect: TextureRect = null
var _art_fallback: ColorRect = null
var _atk_ability_cell: PanelContainer = null
var _atk_ability_text: RichTextLabel = null
var _def_ability_cell: PanelContainer = null
var _def_ability_text: RichTextLabel = null
var _class_ability_cell: PanelContainer = null
var _class_ability_text: RichTextLabel = null
var _flavor_text_label: Label = null
var _type_rarity_panel: PanelContainer = null
var _type_rarity_label: Label = null

# Aura info (shown between stats and abilities when active auras exist)
var _aura_section: VBoxContainer = null
var _aura_text: Label = null

# Board context for aura description lookup (set via queue_preview when on board)
var _pending_board_state: TCGBoardState = null
var _pending_is_player: bool = true

# Gear slots (right side)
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

## Show card detail immediately, filling this node's natural bounds.
## Used by the card editor to embed this as a static detail view — no hover delay,
## no absolute positioning. Call again whenever the card data changes.
func show_card_static(card: TCGCardInstance) -> void:
	_populate_card_detail(card, false)
	_populate_aura_info(card, null, true)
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
	# Default style — overridden per-card by _style_preview_for_guild()
	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = Color(0.05, 0.05, 0.1, 0.92)
	style.border_color = Color(0.3, 0.3, 0.5, 0.8)
	style.set_border_width_all(3)
	style.set_corner_radius_all(6)
	style.content_margin_top = 8
	style.content_margin_bottom = 8
	style.content_margin_left = 10
	style.content_margin_right = 10
	_preview_panel.add_theme_stylebox_override("panel", style)
	add_child(_preview_panel)

	var split: HBoxContainer = HBoxContainer.new()
	split.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	split.size_flags_vertical = Control.SIZE_EXPAND_FILL
	split.add_theme_constant_override("separation", 8)
	split.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_preview_panel.add_child(split)

	var card_panel: VBoxContainer = _build_card_detail_panel()
	card_panel.size_flags_stretch_ratio = 0.6
	split.add_child(card_panel)

	var gear_side: VBoxContainer = _build_gear_panel()
	gear_side.size_flags_stretch_ratio = 0.4
	split.add_child(gear_side)

func _build_card_detail_panel() -> VBoxContainer:
	var vbox: VBoxContainer = VBoxContainer.new()
	vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vbox.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vbox.add_theme_constant_override("separation", 4)
	vbox.mouse_filter = Control.MOUSE_FILTER_IGNORE

	# Stats row: 4 bold color-coded numbers (HP/DMG/SHD/SPD) — large font
	var stats_row: HBoxContainer = HBoxContainer.new()
	stats_row.add_theme_constant_override("separation", 8)
	stats_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vbox.add_child(stats_row)

	_hp_stat = _make_stat_label()
	_hp_stat.add_theme_color_override("font_color", Color("#22CC22"))
	stats_row.add_child(_hp_stat)

	_dmg_stat = _make_stat_label()
	_dmg_stat.add_theme_color_override("font_color", Color("#CC2222"))
	stats_row.add_child(_dmg_stat)

	_shd_stat = _make_stat_label()
	_shd_stat.add_theme_color_override("font_color", Color("#4488FF"))
	stats_row.add_child(_shd_stat)

	_spd_stat = _make_stat_label()
	_spd_stat.add_theme_color_override("font_color", Color("#AA44FF"))
	stats_row.add_child(_spd_stat)

	# Sub-labels row: dim gray labels ("HP", "DMG", "SHD", "SPD")
	var sub_row: HBoxContainer = HBoxContainer.new()
	sub_row.add_theme_constant_override("separation", 8)
	sub_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vbox.add_child(sub_row)

	_hp_sub = _make_sub_label("HP")
	sub_row.add_child(_hp_sub)
	_dmg_sub = _make_sub_label("DMG")
	sub_row.add_child(_dmg_sub)
	_shd_sub = _make_sub_label("SHD")
	sub_row.add_child(_shd_sub)
	_spd_sub = _make_sub_label("SPD")
	sub_row.add_child(_spd_sub)

	# Card art — full uncropped 756×512, STRETCH_KEEP_ASPECT
	var art_container: PanelContainer = PanelContainer.new()
	art_container.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	art_container.size_flags_vertical = Control.SIZE_EXPAND_FILL
	art_container.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var art_style: StyleBoxFlat = StyleBoxFlat.new()
	art_style.bg_color = Color(0.1, 0.1, 0.15, 1.0)
	art_style.set_corner_radius_all(4)
	art_container.add_theme_stylebox_override("panel", art_style)
	vbox.add_child(art_container)

	# Card name — same font size and outline weight as ATK/DEF/CLASS headings
	_card_name_label = Label.new()
	_card_name_label.add_theme_font_size_override("font_size", 14)
	_card_name_label.add_theme_constant_override("outline_size", 2)
	_card_name_label.add_theme_color_override("font_color", Color.WHITE)
	_card_name_label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	_card_name_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_card_name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	_card_name_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vbox.add_child(_card_name_label)

	_art_fallback = ColorRect.new()
	_art_fallback.set_anchors_preset(Control.PRESET_FULL_RECT)
	_art_fallback.color = Color(0.2, 0.2, 0.3, 0.5)
	_art_fallback.mouse_filter = Control.MOUSE_FILTER_IGNORE
	art_container.add_child(_art_fallback)

	_art_rect = TextureRect.new()
	_art_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	_art_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT
	_art_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_art_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_art_rect.visible = false
	art_container.add_child(_art_rect)

	# Abilities: ATK + DEF side by side, CLASS full width below
	var atk_def_row: HBoxContainer = HBoxContainer.new()
	atk_def_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	atk_def_row.add_theme_constant_override("separation", 3)
	atk_def_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vbox.add_child(atk_def_row)

	_atk_ability_cell = PanelContainer.new()
	_atk_ability_cell.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_atk_ability_cell.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_atk_ability_cell.mouse_filter = Control.MOUSE_FILTER_IGNORE
	atk_def_row.add_child(_atk_ability_cell)

	_atk_ability_text = _make_ability_label()
	_atk_ability_cell.add_child(_atk_ability_text)

	_def_ability_cell = PanelContainer.new()
	_def_ability_cell.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_def_ability_cell.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_def_ability_cell.mouse_filter = Control.MOUSE_FILTER_IGNORE
	atk_def_row.add_child(_def_ability_cell)

	_def_ability_text = _make_ability_label()
	_def_ability_cell.add_child(_def_ability_text)

	_class_ability_cell = PanelContainer.new()
	_class_ability_cell.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_class_ability_cell.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vbox.add_child(_class_ability_cell)

	_class_ability_text = _make_ability_label()
	_class_ability_cell.add_child(_class_ability_text)

	# Aura section — hidden when no active auras; shown in light green above flavor text
	_aura_section = VBoxContainer.new()
	_aura_section.add_theme_constant_override("separation", 1)
	_aura_section.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_aura_section.visible = false
	vbox.add_child(_aura_section)

	_aura_text = Label.new()
	_aura_text.add_theme_font_size_override("font_size", 10)
	_aura_text.add_theme_color_override("font_color", Color("#88CC88"))
	_aura_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_aura_text.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	_aura_text.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_aura_section.add_child(_aura_text)

	# Flavor text — italic dimmed gray, hidden when empty
	_flavor_text_label = Label.new()
	_flavor_text_label.add_theme_font_size_override("font_size", 9)
	_flavor_text_label.add_theme_color_override("font_color", Color(0.55, 0.55, 0.55, 0.9))
	_flavor_text_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_flavor_text_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	_flavor_text_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_flavor_text_label.visible = false
	vbox.add_child(_flavor_text_label)

	# Type footer — rarity-colored panel with centered type text
	_type_rarity_panel = PanelContainer.new()
	_type_rarity_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_type_rarity_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vbox.add_child(_type_rarity_panel)

	_type_rarity_label = Label.new()
	_type_rarity_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_type_rarity_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_type_rarity_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_type_rarity_panel.add_child(_type_rarity_label)

	return vbox

func _build_gear_panel() -> VBoxContainer:
	var vbox: VBoxContainer = VBoxContainer.new()
	vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	vbox.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vbox.add_theme_constant_override("separation", 2)
	vbox.mouse_filter = Control.MOUSE_FILTER_IGNORE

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
	_populate_card_detail(card, is_hand)
	_populate_aura_info(card, board_state, is_player)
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

	var max_width: float = viewport.x * 0.40
	var max_height: float = viewport.y * 0.55

	var target_height: float = min(max_height, 500.0)
	var target_width: float = min(max_width, target_height * 1.4)

	var min_padding: float = 20.0
	target_width = min(target_width, viewport.x - min_padding * 2)
	target_height = min(target_height, viewport.y - min_padding * 2)

	_preview_panel.custom_minimum_size = Vector2(target_width, target_height)
	_preview_panel.size = Vector2(target_width, target_height)

func _position_preview(hovered_card_global_pos: Vector2) -> void:
	var viewport_size: Vector2 = get_viewport_rect().size
	if viewport_size.x < 10 or viewport_size.y < 10:
		return
	var vh: float = viewport_size.y
	var panel_height: float = vh * 0.45
	var panel_width: float = panel_height * 1.4
	var panel_size: Vector2 = Vector2(panel_width, panel_height)
	var margin: float = 16.0

	# Horizontal: default right. If hovering right half of screen → pop to left.
	var x: float
	if hovered_card_global_pos.x > viewport_size.x * 0.5:
		x = margin
	else:
		x = viewport_size.x - panel_size.x - margin

	# Vertical: default top. If hovering top half of screen → pop to bottom.
	var y: float
	if hovered_card_global_pos.y < viewport_size.y * 0.5:
		y = viewport_size.y - panel_size.y - margin
	else:
		y = margin

	_preview_panel.position = Vector2(x, y)

func _style_preview_for_guild(guild: Constants.GuildFaction) -> void:
	var guild_color: Color = Constants.GUILD_FILL_COLORS.get(guild, Color.GRAY)
	# Background: guild color heavily darkened + semi-transparent
	var bg_color: Color = guild_color.lerp(Color.BLACK, 0.8)
	bg_color.a = 0.88
	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = bg_color
	style.border_color = guild_color  # full vivid guild color for border
	style.set_border_width_all(3)
	style.set_corner_radius_all(6)
	style.content_margin_top = 8
	style.content_margin_bottom = 8
	style.content_margin_left = 10
	style.content_margin_right = 10
	_preview_panel.add_theme_stylebox_override("panel", style)

func _populate_card_detail(card: TCGCardInstance, _is_hand_card: bool) -> void:
	# Stats — live effective values (large colored numbers)
	_hp_stat.text = str(card.current_hp)
	_dmg_stat.text = str(card.get_effective_attack())
	_shd_stat.text = "%d / %d" % [card.current_shield, card.get_effective_shield()]
	_spd_stat.text = str(card.get_effective_speed())

	# Card name
	_card_name_label.text = card.definition.card_name

	# Art
	var texture: Texture2D = CardDatabase.get_card_texture(card.definition.id)
	if texture != null:
		_art_rect.texture = texture
		_art_rect.visible = true
		_art_fallback.visible = false
	else:
		_art_rect.visible = false
		var guild_fill: Color = Constants.GUILD_FILL_COLORS.get(card.definition.faction, Color.GRAY)
		_art_fallback.color = guild_fill * Color(1, 1, 1, 0.3)
		_art_fallback.visible = true

	# Abilities — ATK/DEF side by side with element colors, CLASS full width below
	_style_ability_cell(_atk_ability_cell, _atk_ability_text, card.definition.attack_ability, "ATK")
	_style_ability_cell(_def_ability_cell, _def_ability_text, card.definition.defense_ability, "DEF")
	_style_class_ability_cell(_class_ability_cell, _class_ability_text, card.definition.class_ability, card.definition.faction)

	# Flavor text
	_update_flavor_text(card)

	# Type · Rarity line at bottom
	_update_type_rarity(card)

func _update_type_rarity(card: TCGCardInstance) -> void:
	var type_str: String = Constants.CardClass.keys()[card.definition.card_class]
	var rarity_color: Color = Constants.RARITY_COLORS.get(card.definition.rarity, Color("#835220"))

	var style := StyleBoxFlat.new()
	style.bg_color = rarity_color
	style.corner_radius_bottom_left = 4
	style.corner_radius_bottom_right = 4
	style.content_margin_left = 6
	style.content_margin_right = 6
	style.content_margin_top = 3
	style.content_margin_bottom = 3
	_type_rarity_panel.add_theme_stylebox_override("panel", style)

	_type_rarity_label.text = type_str
	_type_rarity_label.add_theme_font_size_override("font_size", 11)
	_type_rarity_label.add_theme_color_override("font_color", Color.WHITE)
	_type_rarity_label.add_theme_constant_override("outline_size", 2)
	_type_rarity_label.add_theme_color_override("font_outline_color", Color.BLACK)

func _update_flavor_text(card: TCGCardInstance) -> void:
	if card.definition.flavor_text != null and card.definition.flavor_text != "":
		_flavor_text_label.text = '"%s"' % card.definition.flavor_text
		_flavor_text_label.visible = true
	else:
		_flavor_text_label.visible = false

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

func _populate_gear_slots(card: TCGCardInstance) -> void:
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
	lbl.add_theme_font_size_override("font_size", 11)
	lbl.add_theme_color_override("font_color", Color("#666666"))
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return lbl

func _make_ability_label() -> RichTextLabel:
	var rtl: RichTextLabel = RichTextLabel.new()
	rtl.bbcode_enabled = true
	rtl.scroll_active = false
	rtl.fit_content = true
	rtl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	rtl.add_theme_font_size_override("normal_font_size", 11)
	rtl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return rtl

func _style_ability_cell(cell: PanelContainer, text_label: RichTextLabel, ability: CardAbility, label_prefix: String) -> void:
	if ability == null:
		cell.visible = false
		return
	cell.visible = true

	var element_color: Color = Constants.ELEMENT_COLORS.get(ability.element, Color("#947A66"))
	var style := StyleBoxFlat.new()
	style.bg_color = element_color.lerp(Color.BLACK, 0.6)
	style.border_color = element_color
	style.set_border_width_all(1)
	style.set_corner_radius_all(3)
	style.content_margin_top = 4
	style.content_margin_bottom = 4
	style.content_margin_left = 6
	style.content_margin_right = 6
	cell.add_theme_stylebox_override("panel", style)

	var elem_name: String = Constants.ElementType.keys()[ability.element]
	var lines: String = "[b]%s[/b]: %s\n" % [label_prefix, ability.ability_name]
	if ability.damage_modifier != 0:
		lines += "[color=#CC2222]%d DMG[/color] " % ability.damage_modifier
	if ability.shield_modifier != 0:
		lines += "[color=#4488FF]%d SHD[/color] " % ability.shield_modifier
	if ability.speed_modifier != 0:
		lines += "[color=#AA44FF]%d SPD[/color] " % ability.speed_modifier
	lines += "%s" % elem_name
	if ability.elemental_chance > 0:
		lines += "\n%d%% elemental" % ability.elemental_chance
	if ability.description != "" and ability.description != ability.ability_name:
		lines += "\n%s" % ability.description
	text_label.bbcode_text = lines

func _style_class_ability_cell(cell: PanelContainer, text_label: RichTextLabel, ability: CardAbility, guild: Constants.GuildFaction) -> void:
	if ability == null:
		cell.visible = false
		return
	cell.visible = true

	var muted_color: Color = Constants.GUILD_COLORS.get(guild, Color(0.08, 0.08, 0.12))
	var vibrant_color: Color = Constants.GUILD_FILL_COLORS.get(guild, Color.GRAY)

	var style := StyleBoxFlat.new()
	style.bg_color = muted_color
	style.border_color = vibrant_color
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

	var lines: String = "[b]CLASS[/b]: %s" % ability.ability_name
	if ability.description != "":
		lines += "\n%s" % ability.description
	text_label.bbcode_text = lines
