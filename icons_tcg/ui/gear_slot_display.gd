## GearSlotDisplay — a single gear slot row for the card preview panel.
## Shows the slot icon, gear name (or "Empty"), stat modifier text, and the equipped card's
## full-width landscape art in the remaining space.
## Used by CardPreviewController for the five gear slots: Amulet, Armor, Weapon, Shield, Potion.
class_name GearSlotDisplay
extends PanelContainer

## Theme context for this widget's text roles (Unified Theme Editor → "Icons TCG — In-Match").
const TEXT_CONTEXT: StringName = &"tcg_play"

var compact_inspection := false
var _compact_turns: Label
var _art_host: Control
var _slot_icon_label: Label = null
var _gear_name_label: Label = null
var _modifier_text: RichTextLabel = null  # BBCode for per-stat color (DMG red, SHD blue, HP green)
var _art_rect: TextureRect = null
var _art_fallback: ColorRect = null
var _turn_badge: CenterContainer = null   # Potion slot only — rounds until the potion expires
var _equipped_style: StyleBoxFlat = null
var _empty_style: StyleBoxFlat = null

func _ready() -> void:
	_build_ui()
	mouse_filter = Control.MOUSE_FILTER_IGNORE

func _build_ui() -> void:
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	clip_contents = true

	_empty_style = StyleBoxFlat.new()
	_empty_style.bg_color = Color(0.0, 0.0, 0.0, 0.0)
	_empty_style.set_border_width_all(0)
	_empty_style.content_margin_left = 6
	_empty_style.content_margin_right = 6
	_empty_style.content_margin_top = 3
	_empty_style.content_margin_bottom = 3
	add_theme_stylebox_override("panel", _empty_style)

	_equipped_style = StyleBoxFlat.new()
	_equipped_style.bg_color = Color(0.1, 0.1, 0.18, 0.6)
	_equipped_style.border_width_bottom = 1
	_equipped_style.border_color = Color(0.3, 0.3, 0.5, 0.4)
	_equipped_style.content_margin_left = 6
	_equipped_style.content_margin_right = 6
	_equipped_style.content_margin_top = 3
	_equipped_style.content_margin_bottom = 3

	var content: VBoxContainer = VBoxContainer.new()
	content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	content.size_flags_vertical = Control.SIZE_EXPAND_FILL
	content.add_theme_constant_override("separation", 1)
	content.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(content)

	var header: VBoxContainer = VBoxContainer.new()
	header.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_theme_constant_override("separation", 6)
	header.mouse_filter = Control.MOUSE_FILTER_IGNORE
	content.add_child(header)

	# Text roles follow UITextStandard (responsive, floor-clamped): the slot tag is a SECTION
	# micro-header, the gear name is BODY with the standard fake-bold outline, and the modifier
	# line is CAPTION. keep_color leaves the per-state colours (Empty vs equipped, BBCode stat
	# tints) to this script.
	_slot_icon_label = Label.new()
	_slot_icon_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	UITextStandard.attach(_slot_icon_label, UITextStandard.Role.SECTION, {"context": TEXT_CONTEXT})
	header.add_child(_slot_icon_label)

	_gear_name_label = Label.new()
	_gear_name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_gear_name_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_gear_name_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	UITextStandard.attach(_gear_name_label, UITextStandard.Role.CAPTION if compact_inspection else UITextStandard.Role.BODY, {"context": TEXT_CONTEXT, "outlined": true, "keep_color": true})
	header.add_child(_gear_name_label)

	_modifier_text = RichTextLabel.new()
	_modifier_text.bbcode_enabled = true
	_modifier_text.scroll_active = false
	_modifier_text.fit_content = true
	_modifier_text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_modifier_text.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_modifier_text.visible = false
	UITextStandard.attach(_modifier_text, UITextStandard.Role.CAPTION, {"context": TEXT_CONTEXT, "keep_color": true})
	content.add_child(_modifier_text)

	# Equipped gear art fills the otherwise-empty lower half of each expanded slot row. Keep the
	# original source texture (rather than the square portrait crop used on the board/reels): these
	# authored images are landscape and this strip is where their full-screen composition belongs.
	_art_fallback = ColorRect.new()
	_art_fallback.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_art_fallback.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_art_fallback.custom_minimum_size.y = 24.0
	_art_fallback.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_art_fallback.visible = false
	content.add_child(_art_fallback)

	_art_rect = TextureRect.new()
	_art_rect.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_art_rect.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_art_rect.custom_minimum_size.y = 24.0
	_art_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_art_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_art_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_art_rect.visible = false
	content.add_child(_art_rect)

	# Centered duration badge. Only the potion slot ever drives it; every other slot leaves it
	# hidden, so the row's layout is unchanged for permanent gear.
	_turn_badge = TurnCounterBadge.build()
	content.add_child(_turn_badge)
	if compact_inspection:
		var split := HBoxContainer.new()
		remove_child(content); add_child(split)
		_art_host = Control.new(); _art_host.custom_minimum_size = Vector2(60,60)
		_art_host.mouse_filter = Control.MOUSE_FILTER_IGNORE
		split.add_child(_art_host)
		for art: Control in [_art_rect,_art_fallback]:
			art.reparent(_art_host)
			art.custom_minimum_size = Vector2.ZERO
			art.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		split.add_child(content)
		content.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		content.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		_compact_turns = Label.new()
		_compact_turns.mouse_filter = Control.MOUSE_FILTER_IGNORE
		UITextStandard.attach(_compact_turns,UITextStandard.Role.CAPTION,{"context":TEXT_CONTEXT})
		_compact_turns.hide(); content.add_child(_compact_turns)

# ---------------------------------------------------------------------------
# Public API
# ---------------------------------------------------------------------------

## Pins the wrapping modifier line to the width this row will actually get. See
## AuraSlotDisplay.set_content_width for why this must happen before the text is set.
func set_content_width(px: float) -> void:
	if compact_inspection and _modifier_text != null:
		var art_edge := clampf(px*.28,24.0,60.0)
		_art_host.custom_minimum_size = Vector2.ONE*art_edge
		var text_width := maxf(24.0,px-art_edge-8.0)
		_gear_name_label.custom_minimum_size.x = text_width; _gear_name_label.size.x = text_width
		_modifier_text.custom_minimum_size.x = text_width; _modifier_text.size.x = text_width
		return
	if _modifier_text == null or px <= 0.0:
		return
	_gear_name_label.custom_minimum_size.x = px
	_gear_name_label.size.x = px
	_art_rect.custom_minimum_size.y = clampf(px * 0.65, 72.0, 180.0)
	_art_fallback.custom_minimum_size.y = _art_rect.custom_minimum_size.y
	_modifier_text.custom_minimum_size.x = px
	_modifier_text.size.x = px

## Update this slot with a gear card instance (null = empty slot).
## slot_label is the logical name (e.g. "Amulet") displayed as gray uppercase text.
func update_slot(gear_card: TCGCardInstance, slot_label: String, _slot_icon: String) -> void:
	_slot_icon_label.text = slot_label.to_upper()

	if gear_card == null:
		_gear_name_label.text = "Empty"
		# Muted, not invisible: the old #444444 was indistinguishable from the panel behind it.
		_gear_name_label.add_theme_color_override("font_color", UITextStandard.COLOR_MUTED)
		_modifier_text.visible = false
		_art_rect.texture = null
		_art_rect.visible = false
		_art_fallback.visible = false
		_turn_badge.visible = false
		add_theme_stylebox_override("panel", _empty_style)
	else:
		_gear_name_label.text = gear_card.definition.card_name
		_gear_name_label.tooltip_text = gear_card.definition.card_name
		_gear_name_label.add_theme_color_override("font_color", Color.WHITE)
		var mod_text: String = _format_gear_mods(gear_card)
		if mod_text != "":
			_modifier_text.text = mod_text
			_modifier_text.visible = true
		else:
			_modifier_text.visible = false
		var texture: Texture2D = CardDatabase.get_active_card_texture(gear_card.definition.id)
		if texture != null:
			_art_rect.texture = texture
			_art_rect.visible = true
			_art_fallback.visible = false
		else:
			_art_rect.texture = null
			_art_rect.visible = false
			var guild_fill: Color = Constants.GUILD_FILL_COLORS.get(
				gear_card.definition.faction, Color("#222233"))
			_art_fallback.color = guild_fill.darkened(0.45)
			_art_fallback.visible = true
		add_theme_stylebox_override("panel", _equipped_style)

## Show a centered "N TURNS LEFT" badge below the gear name. Potion slot only — permanent gear
## has no duration and never calls this. `turns` of 0 or less hides the badge.
## Call this AFTER update_slot(), which resets the badge when the slot is empty.
func set_turn_counter(turns: int) -> void:
	if compact_inspection:
		_turn_badge.hide()
		_compact_turns.text = "%d turns" % turns
		_compact_turns.visible = turns > 0
	else: TurnCounterBadge.set_value(_turn_badge, turns)

# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------

## The gear's static stat block, its REGENERATE tick, and — for a potion — its recurring per-turn
## effect. Uses != 0 so a negative gear stat is visible, and includes speed and the ability's
## health_modifier — both of which this row used to drop, hiding Stamina Potion's whole effect.
func _format_gear_mods(gear_card: TCGCardInstance) -> String:
	var parts: Array[String] = []
	var def: CardDefinition = gear_card.definition
	if def.attack != 0:
		parts.append(StatDisplay.bbcode("dmg", "%+d DMG" % def.attack))
	if def.defense != 0:
		parts.append(StatDisplay.bbcode("shd", "%+d SHD" % def.defense))
	if def.speed != 0:
		parts.append(StatDisplay.bbcode("spd", "%+d SPD" % def.speed))
	var ga: CardAbility = def.get_gear_ability()
	var hp_boost: int = def.hp + (ga.health_modifier if ga != null else 0)
	if hp_boost != 0:
		parts.append(StatDisplay.bbcode("hp", "%+d HP" % hp_boost))
	# REGENERATE gear heals its wearer every turn, and that amount lives on the ability's keyword —
	# NOT in the stat block or health_modifier that the +HP figure above reads. Without this a
	# regenerating amulet whose stats are all zero (Misha's Amulet) rendered as a blank row, and one
	# that also carries a flat stat (Branded Apron) advertised only the flat half.
	var regen: int = TCGUpkeepResolver.gear_regen_per_turn(def)
	if regen != 0:
		parts.append(StatDisplay.bbcode("hp", "%+d HP/turn" % regen))
	# Potions carry their real payload on the ability, ticking once per turn — without this a
	# Health Potion (all stats 0) would render as an empty row.
	var per_turn: String = PotionEffect.describe_per_turn(def)
	if per_turn != "":
		parts.append("[color=#AACCFF]%s[/color]" % per_turn)
	return ", ".join(parts)
