## CardPreviewController — floating panel showing full card details + equipped gear.
## Appears 300ms after hovering a board creature or hand card; disappears immediately on mouse exit.
## Add as a child of CardBattleController (covers the full viewport rect, z_index 100).
## All children use MOUSE_FILTER_IGNORE so the preview never blocks board interaction.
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

# Card detail (left side)
var _card_name_label: Label = null
var _class_guild_label: Label = null
var _rarity_label: Label = null
var _art_rect: TextureRect = null
var _art_fallback: ColorRect = null
var _hp_stat: Label = null
var _dmg_stat: Label = null
var _shd_stat: Label = null
var _spd_stat: Label = null
var _state_label: Label = null
var _element_stacks_label: RichTextLabel = null
var _atk_ability_text: RichTextLabel = null
var _def_ability_text: RichTextLabel = null
var _class_ability_text: RichTextLabel = null
var _keywords_label: Label = null
var _flavor_label: Label = null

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
func queue_preview(card_instance: TCGCardInstance, hover_global_pos: Vector2, is_hand_card: bool = false) -> void:
	_pending_card = card_instance
	_pending_pos = hover_global_pos
	_pending_is_hand = is_hand_card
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

# ---------------------------------------------------------------------------
# Build
# ---------------------------------------------------------------------------

func _build_preview_panel() -> void:
	_preview_panel = PanelContainer.new()
	_preview_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE

	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = Color(0.05, 0.05, 0.1, 0.92)
	style.border_color = Color(0.3, 0.3, 0.5, 0.8)
	style.set_border_width_all(1)
	style.set_corner_radius_all(8)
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

	# Header: name, class·guild, rarity
	_card_name_label = Label.new()
	_card_name_label.add_theme_font_size_override("font_size", ResponsiveUI.font_medium())
	_card_name_label.add_theme_color_override("font_color", Color.WHITE)
	_card_name_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_card_name_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vbox.add_child(_card_name_label)

	_class_guild_label = Label.new()
	_class_guild_label.add_theme_font_size_override("font_size", ResponsiveUI.font_small())
	_class_guild_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vbox.add_child(_class_guild_label)

	_rarity_label = Label.new()
	_rarity_label.add_theme_font_size_override("font_size", ResponsiveUI.font_small())
	_rarity_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vbox.add_child(_rarity_label)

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

	# Stats row: HP (green), DMG (red), SHD (blue), SPD (purple)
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

	# State label (ACTIVE / AWAKENING / SLEEPING / STUNNED / FROZEN / In Hand)
	_state_label = Label.new()
	_state_label.add_theme_font_size_override("font_size", ResponsiveUI.font_small())
	_state_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vbox.add_child(_state_label)

	# Element stacks (hidden when no active stacks)
	_element_stacks_label = RichTextLabel.new()
	_element_stacks_label.bbcode_enabled = true
	_element_stacks_label.scroll_active = false
	_element_stacks_label.fit_content = true
	_element_stacks_label.add_theme_font_size_override("normal_font_size", ResponsiveUI.font_small())
	_element_stacks_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_element_stacks_label.visible = false
	vbox.add_child(_element_stacks_label)

	# Abilities: ATK, DEF, CLASS
	_atk_ability_text = _make_ability_label()
	vbox.add_child(_atk_ability_text)

	_def_ability_text = _make_ability_label()
	vbox.add_child(_def_ability_text)

	_class_ability_text = _make_ability_label()
	vbox.add_child(_class_ability_text)

	# Keywords (hidden when empty)
	_keywords_label = Label.new()
	_keywords_label.add_theme_font_size_override("font_size", ResponsiveUI.font_small())
	_keywords_label.add_theme_color_override("font_color", Color.WHITE)
	_keywords_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_keywords_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vbox.add_child(_keywords_label)

	# Flavor text (hidden when empty), italic dimmed color
	_flavor_label = Label.new()
	_flavor_label.add_theme_font_size_override("font_size", ResponsiveUI.font_tiny())
	_flavor_label.add_theme_color_override("font_color", Color("#888888"))
	_flavor_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_flavor_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vbox.add_child(_flavor_label)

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
	_pending_card = null
	_hover_timer = 0.0
	_populate_card_detail(card, is_hand)
	_populate_gear_slots(card)
	_update_preview_size()
	_position_preview(pos)
	_preview_panel.visible = true
	_preview_visible = true

func _update_preview_size() -> void:
	var vh: float = get_viewport_rect().size.y
	var panel_height: float = vh * 0.45
	var panel_width: float = panel_height * 1.4
	_preview_panel.custom_minimum_size = Vector2(panel_width, panel_height)

func _position_preview(hovered_card_global_pos: Vector2) -> void:
	var viewport_size: Vector2 = get_viewport_rect().size
	# Use calculated size from _update_preview_size instead of panel.size (may be stale)
	var vh: float = viewport_size.y
	var panel_height: float = vh * 0.45
	var panel_width: float = panel_height * 1.4
	var panel_size: Vector2 = Vector2(panel_width, panel_height)
	var margin: float = 16.0

	# Default: top-right corner
	var target_pos: Vector2 = Vector2(viewport_size.x - panel_size.x - margin, margin)

	# If the hovered card is in the top-right quadrant → shift preview to bottom-right
	if hovered_card_global_pos.x > viewport_size.x * 0.5 and hovered_card_global_pos.y < viewport_size.y * 0.5:
		target_pos.y = viewport_size.y - panel_size.y - margin

	_preview_panel.position = target_pos

func _populate_card_detail(card: TCGCardInstance, is_hand_card: bool) -> void:
	# Header
	_card_name_label.text = card.definition.card_name

	var class_name_str: String = Constants.CardClass.keys()[card.definition.card_class]
	var guild_name: String = Constants.GUILD_DISPLAY_NAMES.get(card.definition.faction, "Unknown")
	var guild_color: Color = Constants.GUILD_ALT_COLORS.get(card.definition.faction, Color.WHITE)
	_class_guild_label.text = "%s · %s" % [class_name_str, guild_name]
	_class_guild_label.add_theme_color_override("font_color", guild_color)

	var rarity_name: String = Constants.Rarity.keys()[card.definition.rarity]
	_rarity_label.text = rarity_name
	var rarity_color: Color = Constants.RARITY_COLORS.get(card.definition.rarity, Color.WHITE)
	_rarity_label.add_theme_color_override("font_color", rarity_color)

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

	# Stats — live effective values
	_hp_stat.text = "HP: %d" % card.current_hp
	_dmg_stat.text = "DMG: %d" % card.get_effective_attack()
	_shd_stat.text = "SHD: %d" % card.get_effective_shield()
	_spd_stat.text = "SPD: %d" % card.current_speed

	# State
	if is_hand_card:
		_state_label.text = "In Hand"
		_state_label.add_theme_color_override("font_color", Color("#888888"))
	elif card.is_stunned:
		_state_label.text = "State: STUNNED"
		_state_label.add_theme_color_override("font_color", Color("#CCCC22"))
	elif card.is_frozen:
		_state_label.text = "State: FROZEN"
		_state_label.add_theme_color_override("font_color", Color("#44DDFF"))
	else:
		var state_name: String = Constants.CreatureState.keys()[card.creature_state]
		_state_label.text = "State: %s" % state_name
		_state_label.add_theme_color_override("font_color", Color.WHITE)

	# Element stacks
	_populate_element_stacks(card)

	# Abilities
	_atk_ability_text.bbcode_text = _format_ability("ATK", card.definition.attack_ability)
	_def_ability_text.bbcode_text = _format_ability("DEF", card.definition.defense_ability)
	_class_ability_text.bbcode_text = _format_ability("CLASS", card.definition.class_ability)

	# Keywords
	if card.definition.keywords.size() > 0:
		var kw_strings: Array[String] = []
		for kw: StringName in card.definition.keywords:
			kw_strings.append(str(kw))
		_keywords_label.text = "Keywords: %s" % ", ".join(kw_strings)
		_keywords_label.visible = true
	else:
		_keywords_label.visible = false

	# Flavor text
	if card.definition.flavor_text != "":
		_flavor_label.text = '"%s"' % card.definition.flavor_text
		_flavor_label.visible = true
	else:
		_flavor_label.visible = false

func _populate_element_stacks(card: TCGCardInstance) -> void:
	var stack_parts: Array[String] = []
	for element: Constants.ElementType in Constants.STACKING_ELEMENTS:
		var count: int = card.element_stacks.get(element, 0)
		if count > 0:
			var elem_name: String = Constants.ElementType.keys()[element]
			var elem_color: String = Constants.ELEMENT_COLORS.get(element, Color.WHITE).to_html(false)
			stack_parts.append("[color=#%s]%s: %d[/color]" % [elem_color, elem_name, count])

	if stack_parts.size() > 0:
		_element_stacks_label.bbcode_text = "Stacks: %s" % ", ".join(stack_parts)
		_element_stacks_label.visible = true
	else:
		_element_stacks_label.visible = false

func _populate_gear_slots(card: TCGCardInstance) -> void:
	_amulet_slot.update_slot(card.equipped_amulet, "Amulet", "💎")
	_armor_slot.update_slot(card.equipped_armor, "Armor", "🪖")
	_weapon_slot.update_slot(card.equipped_weapon, "Weapon", "⚔️")
	_shield_slot.update_slot(card.equipped_shield_gear, "Shield", "🛡️")

	# Potion slot — consumable status (single-use per turn)
	_potion_slot.update_slot(null, "Potion", "🧪")
	if card.consumable_used_this_turn:
		_potion_slot.set_status_text("Used this turn")
	else:
		_potion_slot.set_status_text("Ready")

# ---------------------------------------------------------------------------
# Formatting helpers
# ---------------------------------------------------------------------------

func _make_stat_label() -> Label:
	var lbl: Label = Label.new()
	lbl.add_theme_font_size_override("font_size", ResponsiveUI.font_small())
	lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return lbl

func _make_ability_label() -> RichTextLabel:
	var rtl: RichTextLabel = RichTextLabel.new()
	rtl.bbcode_enabled = true
	rtl.scroll_active = false
	rtl.fit_content = true
	rtl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	rtl.add_theme_font_size_override("normal_font_size", ResponsiveUI.font_tiny())
	rtl.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return rtl

func _format_ability(label: String, ability: CardAbility) -> String:
	if ability == null:
		return "[color=#666666]%s: none[/color]" % label

	var elem_color: String = Constants.ELEMENT_COLORS.get(
		ability.element, Color(0.7, 0.6, 0.5)
	).to_html(false)
	var elem_name: String = Constants.ElementType.keys()[ability.element]

	var mods: String = ""
	if ability.damage_modifier != 0:
		mods += " [color=#CC2222]%+d DMG[/color]" % ability.damage_modifier
	if ability.shield_modifier != 0:
		mods += " [color=#4488FF]%+d SHD[/color]" % ability.shield_modifier
	if ability.speed_modifier != 0:
		mods += " [color=#AA44FF]%+d SPD[/color]" % ability.speed_modifier
	if ability.elemental_chance > 0:
		mods += " [color=#%s]%d%% elemental[/color]" % [elem_color, ability.elemental_chance]

	var desc: String = ability.description if ability.description != "" else ""
	return "[b]%s:[/b] [color=#%s]%s (%s)[/color]\n%s%s" % [
		label, elem_color, ability.ability_name, elem_name, desc, mods
	]
