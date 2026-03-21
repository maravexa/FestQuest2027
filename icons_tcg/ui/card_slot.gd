## CardSlot — a single board slot that displays an empty state or a creature card.
## Supports portrait (attack stance) and landscape (defense stance) layouts.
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
var _tween: Tween = null

# ---------------------------------------------------------------------------
# Design constants
# ---------------------------------------------------------------------------

const EMPTY_BG := Color("#2A2A3E")
const EMPTY_BORDER := Color("#444466")
const STUN_OVERLAY := Color(0.2, 0.2, 0.2, 0.5)
const FROZEN_COLOR := Color("#44DDFF")

# ---------------------------------------------------------------------------
# UI references — portrait layout (ATTACK stance)
# ---------------------------------------------------------------------------

var _portrait_layout: VBoxContainer = null
var _portrait_top_row: HBoxContainer = null
var _portrait_undead_icon: Label = null
var _portrait_name_label: Label = null
var _portrait_stats_label: RichTextLabel = null
var _portrait_art_panel: PanelContainer = null
var _portrait_art_rect: TextureRect = null
var _portrait_guild_fallback: ColorRect = null
var _portrait_stance_row: RichTextLabel = null

# ---------------------------------------------------------------------------
# UI references — landscape layout (DEFENSE stance)
# ---------------------------------------------------------------------------

var _landscape_layout: HBoxContainer = null
var _landscape_art_panel: PanelContainer = null
var _landscape_art_rect: TextureRect = null
var _landscape_guild_fallback: ColorRect = null
var _landscape_info_col: VBoxContainer = null
var _landscape_top_row: HBoxContainer = null
var _landscape_undead_icon: Label = null
var _landscape_name_label: Label = null
var _landscape_stats_label: RichTextLabel = null
var _landscape_stance_row: RichTextLabel = null

# ---------------------------------------------------------------------------
# UI references — overlays
# ---------------------------------------------------------------------------

var _overlay_container: Control = null
var _overlay_label: Label = null
var _sleeping_card_back: PanelContainer = null
var _attack_indicator: Panel = null

# ---------------------------------------------------------------------------
# UI references — pip overlay
# ---------------------------------------------------------------------------

var _pip_overlay: Control = null
var _pip_row: HBoxContainer = null

const _PIP_SCENE := preload("res://icons_tcg/ui/element_pip.tscn")

# ---------------------------------------------------------------------------
# Style
# ---------------------------------------------------------------------------

var _base_style: StyleBoxFlat = null

func _ready() -> void:
	_build_ui()
	mouse_filter = Control.MOUSE_FILTER_STOP
	gui_input.connect(_on_gui_input)
	mouse_entered.connect(_on_mouse_entered)
	resized.connect(_enforce_square)
	_enforce_square()
	clear_display()

func _enforce_square() -> void:
	# Keep height equal to width so both portrait and landscape card orientations
	# render cleanly — portrait centers horizontally, landscape centers vertically.
	custom_minimum_size.y = size.x

func _build_ui() -> void:
	_base_style = StyleBoxFlat.new()
	_base_style.bg_color = EMPTY_BG
	_base_style.border_color = EMPTY_BORDER
	_base_style.set_border_width_all(1)
	_base_style.set_corner_radius_all(3)
	_base_style.set_content_margin_all(3)
	add_theme_stylebox_override("panel", _base_style)

	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_SHRINK_CENTER

	_build_portrait_layout()
	_build_landscape_layout()
	_build_overlays()
	_build_pip_overlay()

func _build_portrait_layout() -> void:
	_portrait_layout = VBoxContainer.new()
	_portrait_layout.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_portrait_layout.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_portrait_layout.add_theme_constant_override("separation", 1)
	add_child(_portrait_layout)

	# Top row: undead skull + name + stats
	_portrait_top_row = HBoxContainer.new()
	_portrait_top_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_portrait_top_row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_portrait_top_row.size_flags_stretch_ratio = 2.0
	_portrait_top_row.add_theme_constant_override("separation", 1)
	_portrait_layout.add_child(_portrait_top_row)

	_portrait_undead_icon = Label.new()
	_portrait_undead_icon.text = "💀"
	_portrait_undead_icon.visible = false
	_portrait_undead_icon.add_theme_font_size_override("font_size", 9)
	_portrait_undead_icon.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_portrait_top_row.add_child(_portrait_undead_icon)

	_portrait_name_label = Label.new()
	_portrait_name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_portrait_name_label.add_theme_font_size_override("font_size", 9)
	_portrait_name_label.clip_text = true
	_portrait_name_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_portrait_top_row.add_child(_portrait_name_label)

	_portrait_stats_label = RichTextLabel.new()
	_portrait_stats_label.bbcode_enabled = true
	_portrait_stats_label.fit_content = true
	_portrait_stats_label.scroll_active = false
	_portrait_stats_label.size_flags_horizontal = Control.SIZE_SHRINK_END
	_portrait_stats_label.add_theme_font_size_override("normal_font_size", 8)
	_portrait_top_row.add_child(_portrait_stats_label)

	# Art container
	_portrait_art_panel = PanelContainer.new()
	_portrait_art_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_portrait_art_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_portrait_art_panel.size_flags_stretch_ratio = 7.0
	var portrait_art_style: StyleBoxFlat = StyleBoxFlat.new()
	portrait_art_style.bg_color = Color(0.2, 0.2, 0.3, 0.3)
	portrait_art_style.set_corner_radius_all(2)
	_portrait_art_panel.add_theme_stylebox_override("panel", portrait_art_style)
	_portrait_layout.add_child(_portrait_art_panel)

	_portrait_guild_fallback = ColorRect.new()
	_portrait_guild_fallback.set_anchors_preset(Control.PRESET_FULL_RECT)
	_portrait_guild_fallback.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_portrait_guild_fallback.color = Color(0.2, 0.2, 0.3, 0.3)
	_portrait_art_panel.add_child(_portrait_guild_fallback)

	_portrait_art_rect = TextureRect.new()
	_portrait_art_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	_portrait_art_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	_portrait_art_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_portrait_art_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_portrait_art_rect.visible = false
	_portrait_art_panel.add_child(_portrait_art_rect)

	# Stance modifier row
	_portrait_stance_row = RichTextLabel.new()
	_portrait_stance_row.bbcode_enabled = true
	_portrait_stance_row.fit_content = true
	_portrait_stance_row.scroll_active = false
	_portrait_stance_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_portrait_stance_row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_portrait_stance_row.size_flags_stretch_ratio = 2.0
	_portrait_stance_row.add_theme_font_size_override("normal_font_size", 8)
	_portrait_layout.add_child(_portrait_stance_row)

func _build_landscape_layout() -> void:
	_landscape_layout = HBoxContainer.new()
	_landscape_layout.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_landscape_layout.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_landscape_layout.add_theme_constant_override("separation", 2)
	_landscape_layout.visible = false
	add_child(_landscape_layout)

	# Art on left (35% of width)
	_landscape_art_panel = PanelContainer.new()
	_landscape_art_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_landscape_art_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_landscape_art_panel.size_flags_stretch_ratio = 3.5
	var landscape_art_style: StyleBoxFlat = StyleBoxFlat.new()
	landscape_art_style.bg_color = Color(0.2, 0.2, 0.3, 0.3)
	landscape_art_style.set_corner_radius_all(2)
	_landscape_art_panel.add_theme_stylebox_override("panel", landscape_art_style)
	_landscape_layout.add_child(_landscape_art_panel)

	_landscape_guild_fallback = ColorRect.new()
	_landscape_guild_fallback.set_anchors_preset(Control.PRESET_FULL_RECT)
	_landscape_guild_fallback.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_landscape_guild_fallback.color = Color(0.2, 0.2, 0.3, 0.3)
	_landscape_art_panel.add_child(_landscape_guild_fallback)

	_landscape_art_rect = TextureRect.new()
	_landscape_art_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	_landscape_art_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	_landscape_art_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_landscape_art_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_landscape_art_rect.visible = false
	_landscape_art_panel.add_child(_landscape_art_rect)

	# Info column on right (65% of width)
	_landscape_info_col = VBoxContainer.new()
	_landscape_info_col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_landscape_info_col.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_landscape_info_col.size_flags_stretch_ratio = 6.5
	_landscape_info_col.add_theme_constant_override("separation", 1)
	_landscape_layout.add_child(_landscape_info_col)

	# Top row: undead skull + name + stats
	_landscape_top_row = HBoxContainer.new()
	_landscape_top_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_landscape_top_row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_landscape_top_row.size_flags_stretch_ratio = 1.0
	_landscape_top_row.add_theme_constant_override("separation", 1)
	_landscape_info_col.add_child(_landscape_top_row)

	_landscape_undead_icon = Label.new()
	_landscape_undead_icon.text = "💀"
	_landscape_undead_icon.visible = false
	_landscape_undead_icon.add_theme_font_size_override("font_size", 9)
	_landscape_undead_icon.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	_landscape_top_row.add_child(_landscape_undead_icon)

	_landscape_name_label = Label.new()
	_landscape_name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_landscape_name_label.add_theme_font_size_override("font_size", 9)
	_landscape_name_label.clip_text = true
	_landscape_name_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_landscape_top_row.add_child(_landscape_name_label)

	_landscape_stats_label = RichTextLabel.new()
	_landscape_stats_label.bbcode_enabled = true
	_landscape_stats_label.fit_content = true
	_landscape_stats_label.scroll_active = false
	_landscape_stats_label.size_flags_horizontal = Control.SIZE_SHRINK_END
	_landscape_stats_label.add_theme_font_size_override("normal_font_size", 8)
	_landscape_top_row.add_child(_landscape_stats_label)

	# Stance modifier row
	_landscape_stance_row = RichTextLabel.new()
	_landscape_stance_row.bbcode_enabled = true
	_landscape_stance_row.fit_content = true
	_landscape_stance_row.scroll_active = false
	_landscape_stance_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_landscape_stance_row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_landscape_stance_row.size_flags_stretch_ratio = 1.0
	_landscape_stance_row.add_theme_font_size_override("normal_font_size", 8)
	_landscape_info_col.add_child(_landscape_stance_row)

func _build_overlays() -> void:
	# Sleeping card back — covers both layouts
	_sleeping_card_back = PanelContainer.new()
	_sleeping_card_back.visible = false
	_sleeping_card_back.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_sleeping_card_back.set_anchors_preset(Control.PRESET_FULL_RECT)
	var sleep_style: StyleBoxFlat = StyleBoxFlat.new()
	sleep_style.bg_color = Color(0.3, 0.3, 0.3, 0.8)
	sleep_style.set_border_width_all(2)
	sleep_style.border_color = Color(0.5, 0.5, 0.5, 0.6)
	sleep_style.set_corner_radius_all(3)
	_sleeping_card_back.add_theme_stylebox_override("panel", sleep_style)
	var sleep_label: Label = Label.new()
	sleep_label.text = "ZZZ"
	sleep_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sleep_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	sleep_label.add_theme_font_size_override("font_size", 14)
	sleep_label.add_theme_color_override("font_color", Color(0.7, 0.7, 0.7, 0.5))
	sleep_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sleep_label.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_sleeping_card_back.add_child(sleep_label)
	add_child(_sleeping_card_back)

	# Stun/frozen overlay — on top of both layouts
	_overlay_container = Control.new()
	_overlay_container.visible = false
	_overlay_container.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_overlay_container.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(_overlay_container)

	_overlay_label = Label.new()
	_overlay_label.set_anchors_preset(Control.PRESET_FULL_RECT)
	_overlay_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_overlay_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_overlay_label.add_theme_font_size_override("font_size", 11)
	_overlay_label.add_theme_color_override("font_color", Color.WHITE)
	_overlay_container.add_child(_overlay_label)

	# Attack indicator — subtle glow strip at bottom
	_attack_indicator = Panel.new()
	_attack_indicator.visible = false
	_attack_indicator.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_attack_indicator.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	_attack_indicator.custom_minimum_size = Vector2(0, 2)
	var atk_style: StyleBoxFlat = StyleBoxFlat.new()
	atk_style.bg_color = Color(1.0, 0.9, 0.2, 0.8)
	_attack_indicator.add_theme_stylebox_override("panel", atk_style)
	add_child(_attack_indicator)

func _build_pip_overlay() -> void:
	# Pip overlay anchored to the bottom edge — pips straddle the border
	_pip_overlay = Control.new()
	_pip_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_pip_overlay.z_index = 1
	_pip_overlay.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	_pip_overlay.offset_top = -8.0    # 8px above bottom border
	_pip_overlay.offset_bottom = 8.0  # 8px below bottom border
	add_child(_pip_overlay)

	_pip_row = HBoxContainer.new()
	_pip_row.alignment = BoxContainer.ALIGNMENT_CENTER
	_pip_row.add_theme_constant_override("separation", 4)
	_pip_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_pip_row.set_anchors_preset(Control.PRESET_FULL_RECT)
	_pip_overlay.add_child(_pip_row)

# ---------------------------------------------------------------------------
# Public API
# ---------------------------------------------------------------------------

func update_display(card_instance: TCGCardInstance) -> void:
	_card = card_instance
	if _card == null:
		clear_display()
		return

	# Priority 1: Sleeping — show card-back only, no pips
	if _card.creature_state == Constants.CreatureState.SLEEPING:
		_portrait_layout.visible = false
		_landscape_layout.visible = false
		_sleeping_card_back.visible = true
		_overlay_container.visible = false
		_update_pips(null)
		return

	_sleeping_card_back.visible = false

	# Determine which layout to show based on stance
	var is_portrait: bool = (_card.stance == Constants.Stance.ATTACK)
	var currently_portrait: bool = _portrait_layout.visible

	if currently_portrait != is_portrait and (_portrait_layout.visible or _landscape_layout.visible):
		# Animate flip to new stance
		_animate_stance_switch(is_portrait)
	else:
		_portrait_layout.visible = is_portrait
		_landscape_layout.visible = not is_portrait

	# Build shared data
	var display_name: String = _card.definition.card_name
	if _card.creature_state == Constants.CreatureState.AWAKENING:
		display_name = "⏳ " + display_name

	var is_undead: bool = (_card.definition.living_type == Constants.LivingType.UNDEAD)
	var guild_color: Color = Constants.GUILD_FILL_COLORS.get(_card.definition.faction, Color.GRAY)
	var texture: Texture2D = CardDatabase.get_card_texture(_card.definition.id)

	var hp: int = _card.current_hp
	var dmg: int = _card.get_effective_attack()
	var shd: int = _card.get_effective_shield()
	var turns: int = _card.current_speed
	var stats_bbcode: String = _build_stats_bbcode(hp, dmg, shd, turns)
	var stance_bbcode: String = _build_stance_bbcode(_card)

	# Update portrait layout
	_portrait_name_label.text = display_name
	_portrait_undead_icon.visible = is_undead
	_portrait_stats_label.text = stats_bbcode
	_portrait_stance_row.text = stance_bbcode
	_update_art_panel(_portrait_art_panel, _portrait_art_rect, _portrait_guild_fallback, texture, guild_color)

	# Update landscape layout
	_landscape_name_label.text = display_name
	_landscape_undead_icon.visible = is_undead
	_landscape_stats_label.text = stats_bbcode
	_landscape_stance_row.text = stance_bbcode
	_update_art_panel(_landscape_art_panel, _landscape_art_rect, _landscape_guild_fallback, texture, guild_color)

	# Border color = guild fill color
	_base_style.border_color = guild_color

	# Overlays
	_update_overlays(_card)

	# Element pip counters
	_update_pips(_card)

func clear_display() -> void:
	_card = null
	_portrait_layout.visible = true
	_landscape_layout.visible = false
	_sleeping_card_back.visible = false
	_overlay_container.visible = false
	_attack_indicator.visible = false

	_portrait_name_label.text = ""
	_portrait_stats_label.text = ""
	_portrait_stance_row.text = ""
	_portrait_undead_icon.visible = false
	_portrait_art_rect.visible = false
	_portrait_art_rect.texture = null
	_portrait_guild_fallback.visible = true
	_portrait_guild_fallback.color = Color(0.2, 0.2, 0.3, 0.3)

	_landscape_name_label.text = ""
	_landscape_stats_label.text = ""
	_landscape_stance_row.text = ""
	_landscape_undead_icon.visible = false
	_landscape_art_rect.visible = false
	_landscape_art_rect.texture = null
	_landscape_guild_fallback.visible = true
	_landscape_guild_fallback.color = Color(0.2, 0.2, 0.3, 0.3)

	_base_style.border_color = EMPTY_BORDER
	_base_style.bg_color = EMPTY_BG
	_update_pips(null)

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

func _build_stats_bbcode(hp: int, dmg: int, shd: int, turns: int) -> String:
	return "([color=#22CC22]%d[/color]/[color=#CC2222]%d[/color]/[color=#4488FF]%d[/color]/[color=#AA44FF]%d[/color])" % [hp, dmg, shd, turns]

func _build_stance_bbcode(card_instance: TCGCardInstance) -> String:
	var atk_element_color: String = "B09980"  # default tan (physical)
	var def_element_color: String = "B09980"
	var atk_mod: int = 0
	var def_mod: int = 0

	if card_instance.definition.attack_ability != null:
		var ec: Color = Constants.ELEMENT_COLORS.get(
			card_instance.definition.attack_ability.element, Color(0.7, 0.6, 0.5)
		)
		atk_element_color = ec.to_html(false)
		atk_mod = card_instance.definition.attack_ability.damage_modifier

	if card_instance.definition.defense_ability != null:
		var ec: Color = Constants.ELEMENT_COLORS.get(
			card_instance.definition.defense_ability.element, Color(0.7, 0.6, 0.5)
		)
		def_element_color = ec.to_html(false)
		def_mod = card_instance.definition.defense_ability.shield_modifier

	var atk_sign: String = "+" if atk_mod >= 0 else ""
	var def_sign: String = "+" if def_mod >= 0 else ""

	return "[color=#%s]ATK[/color] [color=#CC2222]%s%d[/color]  [color=#666666]|[/color]  [color=#%s]DEF[/color] [color=#4488FF]%s%d[/color]" % [
		atk_element_color, atk_sign, atk_mod,
		def_element_color, def_sign, def_mod
	]

func _update_art_panel(
	art_panel: PanelContainer,
	art_rect: TextureRect,
	fallback: ColorRect,
	texture: Texture2D,
	guild_color: Color
) -> void:
	var art_style: StyleBoxFlat = StyleBoxFlat.new()
	art_style.bg_color = guild_color * Color(1, 1, 1, 0.2)
	art_style.border_color = guild_color
	art_style.set_border_width_all(1)
	art_style.set_corner_radius_all(2)
	art_panel.add_theme_stylebox_override("panel", art_style)

	if texture != null:
		art_rect.texture = texture
		art_rect.visible = true
		fallback.visible = false
	else:
		art_rect.visible = false
		fallback.visible = true
		fallback.color = guild_color * Color(1, 1, 1, 0.3)

func _update_pips(card_instance: TCGCardInstance) -> void:
	for child: Node in _pip_row.get_children():
		child.queue_free()

	if card_instance == null:
		return

	for element: Constants.ElementType in Constants.STACKING_ELEMENTS:
		var stacks: int = card_instance.element_stacks.get(element, 0)
		if stacks > 0:
			var pip: ElementPip = _PIP_SCENE.instantiate() as ElementPip
			var color: Color = Constants.ELEMENT_COLORS.get(element, Color.WHITE)
			pip.setup(color, stacks)
			_pip_row.add_child(pip)

func _update_overlays(card_instance: TCGCardInstance) -> void:
	_overlay_container.visible = false

	if card_instance.is_stunned:
		_overlay_container.visible = true
		_overlay_label.text = "STUNNED"
		_overlay_label.add_theme_color_override("font_color", Color.WHITE)
		_overlay_container.modulate = Color(0.2, 0.2, 0.2, 0.5)
	elif card_instance.is_frozen:
		_overlay_container.visible = true
		_overlay_label.text = "FROZEN"
		_overlay_label.add_theme_color_override("font_color", FROZEN_COLOR)
		_overlay_container.modulate = Color(0.1, 0.2, 0.3, 0.5)

func _animate_stance_switch(to_portrait: bool) -> void:
	if _tween != null and _tween.is_running():
		_tween.kill()
	_tween = create_tween()
	_tween.tween_property(self, "scale:x", 0.0, 0.1)
	_tween.tween_callback(func() -> void:
		_portrait_layout.visible = to_portrait
		_landscape_layout.visible = not to_portrait
	)
	_tween.tween_property(self, "scale:x", 1.0, 0.1)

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
