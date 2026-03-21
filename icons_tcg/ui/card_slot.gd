## CardSlot — a single board slot that displays an empty state or a creature card.
## Emits signals for click interactions. Used by GameBoardController.
class_name CardSlot
extends PanelContainer

signal slot_clicked(slot_index: int, is_front_row: bool, is_player: bool)
signal slot_right_clicked(slot_index: int, is_front_row: bool, is_player: bool)
signal slot_hovered(slot_index: int, is_front_row: bool, is_player: bool)

## Slot identity — set by parent board controller.
var slot_index: int = 0
var is_front_row: bool = true
var is_player: bool = true

## Currently displayed card (null = empty).
var _card: TCGCardInstance = null

## Visual state tracking.
var _highlight_type: String = "none"
var _can_attack: bool = false

# ---------------------------------------------------------------------------
# Design constants
# ---------------------------------------------------------------------------

const EMPTY_BG := Color("#2A2A3E")
const EMPTY_BORDER := Color("#444466")
const BOARD_BG := Color("#1A1A2E")
const STUN_OVERLAY := Color(0.2, 0.2, 0.2, 0.5)
const FROZEN_COLOR := Color("#44DDFF")
const HP_GREEN := Color("#22CC22")
const HP_YELLOW := Color("#CCCC22")
const HP_RED := Color("#CC2222")
const DMG_COLOR := Color("#FFFFFF")
const SHD_COLOR := Color("#4488FF")

# ---------------------------------------------------------------------------
# UI references
# ---------------------------------------------------------------------------

var _content: VBoxContainer = null
var _name_label: Label = null
var _stance_label: Label = null
var _class_label: Label = null
var _art_panel: PanelContainer = null
var _card_art_rect: TextureRect = null
var _guild_color_fallback: Panel = null
var _stats_label: RichTextLabel = null
var _elements_label: RichTextLabel = null
var _gear_label: Label = null
var _overlay_panel: PanelContainer = null
var _overlay_label: Label = null
var _undead_icon: Label = null
var _sleep_panel: PanelContainer = null
var _sleep_label: Label = null
var _awakening_icon: Label = null
var _attack_indicator: Panel = null

# ---------------------------------------------------------------------------
# Style
# ---------------------------------------------------------------------------

var _base_style: StyleBoxFlat = null

func _ready() -> void:
	_build_ui()
	mouse_filter = Control.MOUSE_FILTER_STOP
	gui_input.connect(_on_gui_input)
	mouse_entered.connect(_on_mouse_entered)
	clear_display()

func _build_ui() -> void:
	_base_style = StyleBoxFlat.new()
	_base_style.bg_color = EMPTY_BG
	_base_style.border_color = EMPTY_BORDER
	_base_style.set_border_width_all(1)
	_base_style.set_corner_radius_all(3)
	_base_style.set_content_margin_all(3)
	add_theme_stylebox_override("panel", _base_style)

	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL

	_content = VBoxContainer.new()
	_content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_content.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_content.add_theme_constant_override("separation", 0)
	add_child(_content)

	# Name Row — 15% of card height
	var top_row: HBoxContainer = HBoxContainer.new()
	top_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top_row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	top_row.size_flags_stretch_ratio = 3.0  # 15% (3/20)
	_content.add_child(top_row)

	_undead_icon = Label.new()
	_undead_icon.text = "💀"
	_undead_icon.visible = false
	_undead_icon.add_theme_font_size_override("font_size", 10)
	top_row.add_child(_undead_icon)

	_name_label = Label.new()
	_name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_name_label.add_theme_font_size_override("font_size", 10)
	_name_label.clip_text = true
	_name_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	top_row.add_child(_name_label)

	_awakening_icon = Label.new()
	_awakening_icon.text = "⏳"
	_awakening_icon.visible = false
	_awakening_icon.add_theme_font_size_override("font_size", 10)
	top_row.add_child(_awakening_icon)

	_class_label = Label.new()
	_class_label.add_theme_font_size_override("font_size", 8)
	_class_label.size_flags_horizontal = Control.SIZE_SHRINK_END
	top_row.add_child(_class_label)

	_stance_label = Label.new()
	_stance_label.add_theme_font_size_override("font_size", 9)
	_stance_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_stance_label.size_flags_horizontal = Control.SIZE_SHRINK_END
	top_row.add_child(_stance_label)

	# Art area — 45% of card height (guild-colored panel with art overlay)
	_art_panel = PanelContainer.new()
	_art_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_art_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_art_panel.size_flags_stretch_ratio = 9.0  # 45% (9/20)
	var art_style: StyleBoxFlat = StyleBoxFlat.new()
	art_style.bg_color = Color(0.2, 0.2, 0.3, 0.3)
	art_style.set_corner_radius_all(2)
	_art_panel.add_theme_stylebox_override("panel", art_style)
	_content.add_child(_art_panel)

	_guild_color_fallback = Panel.new()
	_guild_color_fallback.set_anchors_preset(Control.PRESET_FULL_RECT)
	_guild_color_fallback.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var fallback_style: StyleBoxFlat = StyleBoxFlat.new()
	fallback_style.bg_color = Color(0.2, 0.2, 0.3, 0.3)
	_guild_color_fallback.add_theme_stylebox_override("panel", fallback_style)
	_art_panel.add_child(_guild_color_fallback)

	_card_art_rect = TextureRect.new()
	_card_art_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	_card_art_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	_card_art_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_card_art_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_card_art_rect.visible = false
	_art_panel.add_child(_card_art_rect)

	# Stats Row — 15% of card height
	_stats_label = RichTextLabel.new()
	_stats_label.bbcode_enabled = true
	_stats_label.fit_content = false
	_stats_label.scroll_active = false
	_stats_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_stats_label.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_stats_label.size_flags_stretch_ratio = 3.0  # 15% (3/20)
	_stats_label.add_theme_font_size_override("normal_font_size", 10)
	_content.add_child(_stats_label)

	# Element Pips Row — 10% of card height
	_elements_label = RichTextLabel.new()
	_elements_label.bbcode_enabled = true
	_elements_label.fit_content = false
	_elements_label.scroll_active = false
	_elements_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_elements_label.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_elements_label.size_flags_stretch_ratio = 2.0  # 10% (2/20)
	_elements_label.add_theme_font_size_override("normal_font_size", 9)
	_content.add_child(_elements_label)

	# Gear Row — 15% of card height
	_gear_label = Label.new()
	_gear_label.add_theme_font_size_override("font_size", 9)
	_gear_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_gear_label.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_gear_label.size_flags_stretch_ratio = 3.0  # 15% (3/20)
	_content.add_child(_gear_label)

	# Overlays (stunned/frozen) — on top of content
	_overlay_panel = PanelContainer.new()
	_overlay_panel.visible = false
	_overlay_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_overlay_panel.set_anchors_preset(Control.PRESET_FULL_RECT)
	var overlay_style: StyleBoxFlat = StyleBoxFlat.new()
	overlay_style.bg_color = STUN_OVERLAY
	_overlay_panel.add_theme_stylebox_override("panel", overlay_style)
	add_child(_overlay_panel)

	_overlay_label = Label.new()
	_overlay_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_overlay_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_overlay_label.add_theme_font_size_override("font_size", 12)
	_overlay_label.add_theme_color_override("font_color", Color.WHITE)
	_overlay_panel.add_child(_overlay_label)

	# Sleep panel (card-back design)
	_sleep_panel = PanelContainer.new()
	_sleep_panel.visible = false
	_sleep_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_sleep_panel.set_anchors_preset(Control.PRESET_FULL_RECT)
	var sleep_style: StyleBoxFlat = StyleBoxFlat.new()
	sleep_style.bg_color = Color(0.3, 0.3, 0.3, 0.8)
	sleep_style.set_border_width_all(2)
	sleep_style.border_color = Color(0.5, 0.5, 0.5, 0.6)
	sleep_style.set_corner_radius_all(3)
	_sleep_panel.add_theme_stylebox_override("panel", sleep_style)
	add_child(_sleep_panel)

	_sleep_label = Label.new()
	_sleep_label.text = "ZZZ"
	_sleep_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_sleep_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_sleep_label.add_theme_font_size_override("font_size", 14)
	_sleep_label.add_theme_color_override("font_color", Color(0.7, 0.7, 0.7, 0.5))
	_sleep_panel.add_child(_sleep_label)

	# Attack indicator (subtle glow at bottom)
	_attack_indicator = Panel.new()
	_attack_indicator.visible = false
	_attack_indicator.custom_minimum_size = Vector2(0, 2)
	_attack_indicator.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var atk_style: StyleBoxFlat = StyleBoxFlat.new()
	atk_style.bg_color = Color(1.0, 0.9, 0.2, 0.8)
	_attack_indicator.add_theme_stylebox_override("panel", atk_style)
	_content.add_child(_attack_indicator)

# ---------------------------------------------------------------------------
# Public API
# ---------------------------------------------------------------------------

func update_display(card_instance: TCGCardInstance) -> void:
	_card = card_instance
	if _card == null:
		clear_display()
		return

	_content.visible = true
	_sleep_panel.visible = false
	_overlay_panel.visible = false

	# Priority 1: Sleeping — show card-back
	if _card.creature_state == Constants.CreatureState.SLEEPING:
		_content.visible = false
		_sleep_panel.visible = true
		return

	# Name
	_name_label.text = _card.definition.card_name

	# Undead indicator
	_undead_icon.visible = _card.definition.living_type == Constants.LivingType.UNDEAD
	if _undead_icon.visible:
		_art_panel.modulate = Color(0.8, 0.8, 0.8)
	else:
		_art_panel.modulate = Color.WHITE

	# Awakening indicator
	_awakening_icon.visible = (_card.creature_state == Constants.CreatureState.AWAKENING)

	# Stance badge
	if _card.stance == Constants.Stance.ATTACK:
		_stance_label.text = "ATK"
		_stance_label.add_theme_color_override("font_color", Color.WHITE)
	else:
		_stance_label.text = "DEF"
		_stance_label.add_theme_color_override("font_color", SHD_COLOR)

	# Class badge
	var class_names: Array[String] = ["ICON", "MINION", "GEAR", "SPECIAL"]
	var cls: String = class_names[_card.definition.card_class] if _card.definition.card_class < class_names.size() else "?"
	_class_label.text = cls
	var guild_color: Color = Constants.GUILD_FILL_COLORS.get(_card.definition.faction, Color.GRAY)
	_class_label.add_theme_color_override("font_color", guild_color)

	# Guild-colored art area
	var art_style: StyleBoxFlat = _art_panel.get_theme_stylebox("panel").duplicate() as StyleBoxFlat
	art_style.bg_color = guild_color * Color(1, 1, 1, 0.2)
	art_style.border_color = guild_color
	art_style.set_border_width_all(1)
	_art_panel.add_theme_stylebox_override("panel", art_style)

	# Card art image (convention-based lookup, falls back to guild-color panel)
	var texture: Texture2D = CardDatabase.get_card_texture(_card.definition.id)
	if texture:
		_card_art_rect.texture = texture
		_card_art_rect.visible = true
		_guild_color_fallback.visible = false
	else:
		_card_art_rect.visible = false
		_guild_color_fallback.visible = true
		var fallback_style: StyleBoxFlat = _guild_color_fallback.get_theme_stylebox("panel").duplicate() as StyleBoxFlat
		fallback_style.bg_color = guild_color * Color(1, 1, 1, 0.3)
		_guild_color_fallback.add_theme_stylebox_override("panel", fallback_style)

	# Border color = guild fill color
	_base_style.border_color = guild_color

	# Stats
	var hp_color: String = _get_hp_color_hex(_card.current_hp, _card.max_hp)
	var stats_text: String = "[color=%s]♥%d[/color] [color=#FFFFFF]⚔%d[/color] [color=#4488FF]🛡%d[/color]" % [
		hp_color, _card.current_hp,
		_card.get_effective_attack(),
		_card.get_effective_shield()
	]
	_stats_label.text = stats_text

	# Element pips
	var elem_text: String = ""
	for element: Constants.ElementType in _card.element_stacks:
		var stacks: int = _card.element_stacks[element]
		if stacks > 0:
			var ec: Color = Constants.ELEMENT_COLORS.get(element, Color.WHITE)
			var hex: String = ec.to_html(false)
			elem_text += "[color=#%s]●[/color]" % hex
			if stacks > 1:
				elem_text += "%d " % stacks
			else:
				elem_text += " "
	_elements_label.text = elem_text
	_elements_label.visible = not elem_text.is_empty()

	# Gear indicators
	var gear_text: String = ""
	if _card.equipped_weapon != null:
		gear_text += "⚔ "
	if _card.equipped_shield_gear != null:
		gear_text += "🛡 "
	if _card.equipped_armor != null:
		gear_text += "🪖 "
	if _card.equipped_amulet != null:
		gear_text += "💎 "
	_gear_label.text = gear_text
	_gear_label.visible = not gear_text.is_empty()

	# Priority 2: Stunned overlay
	if _card.is_stunned:
		_overlay_panel.visible = true
		_overlay_label.text = "STUNNED"
		_overlay_label.add_theme_color_override("font_color", Color.WHITE)
	# Priority 3: Frozen overlay
	elif _card.is_frozen:
		_overlay_panel.visible = true
		_overlay_label.text = "FROZEN"
		_overlay_label.add_theme_color_override("font_color", FROZEN_COLOR)

func clear_display() -> void:
	_card = null
	_content.visible = true
	_sleep_panel.visible = false
	_overlay_panel.visible = false
	_attack_indicator.visible = false
	_name_label.text = ""
	_stance_label.text = ""
	_class_label.text = ""
	_stats_label.text = ""
	_elements_label.text = ""
	_elements_label.visible = false
	_gear_label.text = ""
	_gear_label.visible = false
	_undead_icon.visible = false
	_awakening_icon.visible = false
	_card_art_rect.visible = false
	_card_art_rect.texture = null
	_guild_color_fallback.visible = true
	_base_style.border_color = EMPTY_BORDER
	_base_style.bg_color = EMPTY_BG

func set_highlight(highlight_type: String) -> void:
	_highlight_type = highlight_type
	match highlight_type:
		"valid_target":
			_base_style.border_color = Color.YELLOW
			_base_style.set_border_width_all(2)
		"heal_living":
			_base_style.border_color = Color("#22CC22")
			_base_style.set_border_width_all(2)
		"heal_undead":
			_base_style.border_color = Color("#CC2222")
			_base_style.set_border_width_all(2)
		"selected":
			_base_style.border_color = Color.WHITE
			_base_style.set_border_width_all(2)
		_:
			_base_style.set_border_width_all(1)
			if _card != null:
				_base_style.border_color = Constants.GUILD_FILL_COLORS.get(
					_card.definition.faction, EMPTY_BORDER
				)
			else:
				_base_style.border_color = EMPTY_BORDER

func set_attackable(can_attack: bool) -> void:
	_can_attack = can_attack
	_attack_indicator.visible = can_attack

# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------

func _get_hp_color_hex(current: int, maximum: int) -> String:
	if maximum <= 0:
		return "#CC2222"
	var pct: float = float(current) / float(maximum) * 100.0
	if pct >= 60.0:
		return "#22CC22"
	elif pct >= 30.0:
		return "#CCCC22"
	return "#CC2222"

# ---------------------------------------------------------------------------
# Input
# ---------------------------------------------------------------------------

func _on_gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed:
		var mb: InputEventMouseButton = event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT:
			slot_clicked.emit(slot_index, is_front_row, is_player)
		elif mb.button_index == MOUSE_BUTTON_RIGHT:
			slot_right_clicked.emit(slot_index, is_front_row, is_player)

func _on_mouse_entered() -> void:
	slot_hovered.emit(slot_index, is_front_row, is_player)
