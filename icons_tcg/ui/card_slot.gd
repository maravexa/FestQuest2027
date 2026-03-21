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
const CARD_ASPECT_RATIO := 5.0 / 7.0  # width / height (standard playing card)

# ---------------------------------------------------------------------------
# UI references — card frame (aspect-ratio card rectangle inside square slot)
# ---------------------------------------------------------------------------

var _center_container: CenterContainer = null
var _card_frame: PanelContainer = null
var _card_frame_style: StyleBoxFlat = null

# ---------------------------------------------------------------------------
# UI references — portrait layout (ATTACK stance)
# ---------------------------------------------------------------------------

var _portrait_layout: VBoxContainer = null
# Title row — split-anchored: name left (z=0), stats right (z=1, opaque bg)
var _portrait_title_row: Control = null
var _portrait_name_label: Label = null
var _portrait_stats_label: RichTextLabel = null
# Art
var _portrait_art_panel: PanelContainer = null
var _portrait_art_rect: TextureRect = null
var _portrait_guild_fallback: ColorRect = null
# Stance row — split-anchored: ATK left, | center, DEF right
var _portrait_stance_row: Control = null
var _portrait_atk_label: RichTextLabel = null
var _portrait_divider_label: Label = null
var _portrait_def_label: RichTextLabel = null

# ---------------------------------------------------------------------------
# UI references — landscape layout (DEFENSE stance)
# ---------------------------------------------------------------------------

var _landscape_layout: HBoxContainer = null
var _landscape_art_panel: PanelContainer = null
var _landscape_art_rect: TextureRect = null
var _landscape_guild_fallback: ColorRect = null
var _landscape_info_col: VBoxContainer = null
# Title row — split-anchored: name left (z=0), stats right (z=1, opaque bg)
var _landscape_title_row: Control = null
var _landscape_name_label: Label = null
var _landscape_stats_label: RichTextLabel = null
# Stance row — split-anchored: ATK left, | center, DEF right
var _landscape_stance_row: Control = null
var _landscape_atk_label: RichTextLabel = null
var _landscape_divider_label: Label = null
var _landscape_def_label: RichTextLabel = null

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
	# Make all child nodes ignore mouse so only the root CardSlot catches clicks.
	_set_children_mouse_passthrough(self)
	_update_font_sizes()
	get_viewport().size_changed.connect(_on_viewport_resized)

func _on_viewport_resized() -> void:
	_update_font_sizes()

func _update_font_sizes() -> void:
	if _portrait_name_label == null:
		return
	var sz_normal: int = ResponsiveUI.font_normal()
	var sz_small: int = ResponsiveUI.font_small()
	_portrait_name_label.add_theme_font_size_override("font_size", sz_normal)
	_portrait_stats_label.add_theme_font_size_override("normal_font_size", sz_normal)
	_portrait_atk_label.add_theme_font_size_override("normal_font_size", sz_small)
	_portrait_divider_label.add_theme_font_size_override("font_size", sz_small)
	_portrait_def_label.add_theme_font_size_override("normal_font_size", sz_small)
	_landscape_name_label.add_theme_font_size_override("font_size", sz_normal)
	_landscape_stats_label.add_theme_font_size_override("normal_font_size", sz_normal)
	_landscape_atk_label.add_theme_font_size_override("normal_font_size", sz_small)
	_landscape_divider_label.add_theme_font_size_override("font_size", sz_small)
	_landscape_def_label.add_theme_font_size_override("normal_font_size", sz_small)

func _enforce_square() -> void:
	# Keep height equal to width so both portrait and landscape card orientations
	# render cleanly — portrait centers horizontally, landscape centers vertically.
	custom_minimum_size.y = size.x
	_update_card_frame_size()

func _update_card_frame_size() -> void:
	if _card_frame == null:
		return
	var slot_size: float = min(size.x, size.y)
	if slot_size <= 0.0:
		return
	var card_w: float
	var card_h: float
	var is_portrait: bool = (_portrait_layout == null or _portrait_layout.visible)
	if is_portrait:
		# Portrait: height fills slot, width derived from aspect ratio
		card_h = slot_size
		card_w = slot_size * CARD_ASPECT_RATIO
	else:
		# Landscape: width fills slot, height derived from aspect ratio
		card_w = slot_size
		card_h = slot_size * CARD_ASPECT_RATIO
	_card_frame.custom_minimum_size = Vector2(card_w, card_h)
	_card_frame.size = Vector2(card_w, card_h)

func _build_ui() -> void:
	# Slot background — plain square, no content margin, slot-level highlights go here
	_base_style = StyleBoxFlat.new()
	_base_style.bg_color = EMPTY_BG
	_base_style.border_color = EMPTY_BORDER
	_base_style.set_border_width_all(1)
	_base_style.set_corner_radius_all(3)
	add_theme_stylebox_override("panel", _base_style)

	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_SHRINK_CENTER

	# CenterContainer fills the slot and centers the card frame within it
	_center_container = CenterContainer.new()
	_center_container.set_anchors_preset(Control.PRESET_FULL_RECT)
	_center_container.mouse_filter = Control.MOUSE_FILTER_PASS
	add_child(_center_container)

	# CardFrame is the actual card rectangle with guild-colored border
	_card_frame = PanelContainer.new()
	_card_frame_style = StyleBoxFlat.new()
	_card_frame_style.bg_color = Color("#1E1E2E")
	_card_frame_style.border_color = EMPTY_BORDER
	_card_frame_style.set_border_width_all(2)
	_card_frame_style.set_corner_radius_all(4)
	_card_frame.add_theme_stylebox_override("panel", _card_frame_style)
	_center_container.add_child(_card_frame)

	_build_portrait_layout()
	_build_landscape_layout()
	_build_overlays()
	_build_pip_overlay()

func _build_portrait_layout() -> void:
	_portrait_layout = VBoxContainer.new()
	_portrait_layout.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_portrait_layout.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_portrait_layout.add_theme_constant_override("separation", 1)
	_card_frame.add_child(_portrait_layout)

	# Title row: 10% of card height via stretch ratio
	_portrait_title_row = Control.new()
	_portrait_title_row.clip_contents = true
	_portrait_title_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_portrait_title_row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_portrait_title_row.size_flags_stretch_ratio = 0.1
	_portrait_layout.add_child(_portrait_title_row)

	_portrait_name_label = Label.new()
	_portrait_name_label.set_anchors_preset(Control.PRESET_FULL_RECT)
	_portrait_name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	_portrait_name_label.text_overrun_behavior = TextServer.OVERRUN_NO_TRIMMING
	_portrait_name_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	_portrait_name_label.z_index = 0
	_portrait_title_row.add_child(_portrait_name_label)

	_portrait_stats_label = RichTextLabel.new()
	_portrait_stats_label.bbcode_enabled = true
	_portrait_stats_label.scroll_active = false
	_portrait_stats_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	_portrait_stats_label.fit_content = true
	_portrait_stats_label.z_index = 1
	_portrait_stats_label.set_anchors_preset(Control.PRESET_RIGHT_WIDE)
	_portrait_stats_label.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_portrait_title_row.add_child(_portrait_stats_label)

	# Art container: 80% of card height via stretch ratio
	_portrait_art_panel = PanelContainer.new()
	_portrait_art_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_portrait_art_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_portrait_art_panel.size_flags_stretch_ratio = 0.8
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

	# Stance row: 10% of card height via stretch ratio
	_portrait_stance_row = Control.new()
	_portrait_stance_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_portrait_stance_row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_portrait_stance_row.size_flags_stretch_ratio = 0.1
	_portrait_layout.add_child(_portrait_stance_row)

	_portrait_atk_label = RichTextLabel.new()
	_portrait_atk_label.bbcode_enabled = true
	_portrait_atk_label.scroll_active = false
	_portrait_atk_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	_portrait_atk_label.fit_content = true
	_portrait_atk_label.set_anchors_preset(Control.PRESET_CENTER_LEFT)
	_portrait_atk_label.grow_horizontal = Control.GROW_DIRECTION_END
	_portrait_atk_label.grow_vertical = Control.GROW_DIRECTION_BOTH
	_portrait_stance_row.add_child(_portrait_atk_label)

	_portrait_divider_label = Label.new()
	_portrait_divider_label.text = "|"
	_portrait_divider_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_portrait_divider_label.set_anchors_preset(Control.PRESET_CENTER)
	_portrait_divider_label.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_portrait_divider_label.grow_vertical = Control.GROW_DIRECTION_BOTH
	_portrait_divider_label.add_theme_color_override("font_color", Color("#666666"))
	_portrait_stance_row.add_child(_portrait_divider_label)

	_portrait_def_label = RichTextLabel.new()
	_portrait_def_label.bbcode_enabled = true
	_portrait_def_label.scroll_active = false
	_portrait_def_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	_portrait_def_label.fit_content = true
	_portrait_def_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_portrait_def_label.set_anchors_preset(Control.PRESET_CENTER_RIGHT)
	_portrait_def_label.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_portrait_def_label.grow_vertical = Control.GROW_DIRECTION_BOTH
	_portrait_stance_row.add_child(_portrait_def_label)

func _build_landscape_layout() -> void:
	_landscape_layout = HBoxContainer.new()
	_landscape_layout.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_landscape_layout.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_landscape_layout.add_theme_constant_override("separation", 2)
	_landscape_layout.visible = false
	_card_frame.add_child(_landscape_layout)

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

	# Title row: 50% of info column height via stretch ratio
	_landscape_title_row = Control.new()
	_landscape_title_row.clip_contents = true
	_landscape_title_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_landscape_title_row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_landscape_title_row.size_flags_stretch_ratio = 0.5
	_landscape_info_col.add_child(_landscape_title_row)

	_landscape_name_label = Label.new()
	_landscape_name_label.set_anchors_preset(Control.PRESET_FULL_RECT)
	_landscape_name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	_landscape_name_label.text_overrun_behavior = TextServer.OVERRUN_NO_TRIMMING
	_landscape_name_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	_landscape_name_label.z_index = 0
	_landscape_title_row.add_child(_landscape_name_label)

	_landscape_stats_label = RichTextLabel.new()
	_landscape_stats_label.bbcode_enabled = true
	_landscape_stats_label.scroll_active = false
	_landscape_stats_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	_landscape_stats_label.fit_content = true
	_landscape_stats_label.z_index = 1
	_landscape_stats_label.set_anchors_preset(Control.PRESET_RIGHT_WIDE)
	_landscape_stats_label.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_landscape_title_row.add_child(_landscape_stats_label)

	# Stance row: 50% of info column height via stretch ratio
	_landscape_stance_row = Control.new()
	_landscape_stance_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_landscape_stance_row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_landscape_stance_row.size_flags_stretch_ratio = 0.5
	_landscape_info_col.add_child(_landscape_stance_row)

	_landscape_atk_label = RichTextLabel.new()
	_landscape_atk_label.bbcode_enabled = true
	_landscape_atk_label.scroll_active = false
	_landscape_atk_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	_landscape_atk_label.fit_content = true
	_landscape_atk_label.set_anchors_preset(Control.PRESET_CENTER_LEFT)
	_landscape_atk_label.grow_horizontal = Control.GROW_DIRECTION_END
	_landscape_atk_label.grow_vertical = Control.GROW_DIRECTION_BOTH
	_landscape_stance_row.add_child(_landscape_atk_label)

	_landscape_divider_label = Label.new()
	_landscape_divider_label.text = "|"
	_landscape_divider_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_landscape_divider_label.set_anchors_preset(Control.PRESET_CENTER)
	_landscape_divider_label.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_landscape_divider_label.grow_vertical = Control.GROW_DIRECTION_BOTH
	_landscape_divider_label.add_theme_color_override("font_color", Color("#666666"))
	_landscape_stance_row.add_child(_landscape_divider_label)

	_landscape_def_label = RichTextLabel.new()
	_landscape_def_label.bbcode_enabled = true
	_landscape_def_label.scroll_active = false
	_landscape_def_label.autowrap_mode = TextServer.AUTOWRAP_OFF
	_landscape_def_label.fit_content = true
	_landscape_def_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_landscape_def_label.set_anchors_preset(Control.PRESET_CENTER_RIGHT)
	_landscape_def_label.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_landscape_def_label.grow_vertical = Control.GROW_DIRECTION_BOTH
	_landscape_stance_row.add_child(_landscape_def_label)

func _build_overlays() -> void:
	# Sleeping card back — covers the card frame (portrait orientation)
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
	_card_frame.add_child(_sleeping_card_back)

	# Stun/frozen overlay — covers the card frame contents
	_overlay_container = Control.new()
	_overlay_container.visible = false
	_overlay_container.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_overlay_container.set_anchors_preset(Control.PRESET_FULL_RECT)
	_card_frame.add_child(_overlay_container)

	_overlay_label = Label.new()
	_overlay_label.set_anchors_preset(Control.PRESET_FULL_RECT)
	_overlay_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_overlay_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_overlay_label.add_theme_font_size_override("font_size", 11)
	_overlay_label.add_theme_color_override("font_color", Color.WHITE)
	_overlay_container.add_child(_overlay_label)

	# Attack indicator — subtle glow strip at bottom of the slot (not the card frame)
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
	# Pip overlay anchored to the bottom edge of the slot — pips straddle the border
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
		_update_card_frame_size()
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
		_update_card_frame_size()

	# Build shared data
	var guild_color: Color = Constants.GUILD_FILL_COLORS.get(_card.definition.faction, Color.GRAY)
	var texture: Texture2D = CardDatabase.get_card_texture(_card.definition.id)

	# Card frame border color = guild fill color
	_card_frame_style.border_color = guild_color

	# Update portrait layout
	_update_title_row(_card, _portrait_name_label, _portrait_stats_label)
	_update_stance_row(_card, _portrait_atk_label, _portrait_def_label)
	_update_art_panel(_portrait_art_panel, _portrait_art_rect, _portrait_guild_fallback, texture, guild_color)

	# Update landscape layout
	_update_title_row(_card, _landscape_name_label, _landscape_stats_label)
	_update_stance_row(_card, _landscape_atk_label, _landscape_def_label)
	_update_art_panel(_landscape_art_panel, _landscape_art_rect, _landscape_guild_fallback, texture, guild_color)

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
	_portrait_atk_label.text = ""
	_portrait_def_label.text = ""
	_portrait_art_rect.visible = false
	_portrait_art_rect.texture = null
	_portrait_guild_fallback.visible = true
	_portrait_guild_fallback.color = Color(0.2, 0.2, 0.3, 0.3)

	_landscape_name_label.text = ""
	_landscape_stats_label.text = ""
	_landscape_atk_label.text = ""
	_landscape_def_label.text = ""
	_landscape_art_rect.visible = false
	_landscape_art_rect.texture = null
	_landscape_guild_fallback.visible = true
	_landscape_guild_fallback.color = Color(0.2, 0.2, 0.3, 0.3)

	_card_frame_style.border_color = EMPTY_BORDER
	_base_style.bg_color = EMPTY_BG
	_update_pips(null)
	_update_card_frame_size()

func set_highlight(highlight_type: String) -> void:
	_highlight_type = highlight_type
	match highlight_type:
		"attackable", "spawn_valid":
			_base_style.border_color = Color(1.0, 1.0, 0.0, 0.6)
			_base_style.set_border_width_all(2)
		"selected":
			_base_style.border_color = Color(1.0, 0.95, 0.7, 0.8)
			_base_style.set_border_width_all(3)
		"valid_target":
			_base_style.border_color = Color(0.8, 0.1, 0.1, 0.6)
			_base_style.set_border_width_all(2)
		"heal_living":
			_base_style.border_color = Color(0.1, 0.8, 0.1, 0.6)
			_base_style.set_border_width_all(2)
		"heal_undead":
			_base_style.border_color = Color(0.8, 0.1, 0.1, 0.6)
			_base_style.set_border_width_all(2)
		_:
			_base_style.set_border_width_all(1)
			_base_style.border_color = EMPTY_BORDER
			if _card != null:
				_card_frame_style.border_color = Constants.GUILD_FILL_COLORS.get(
					_card.definition.faction, EMPTY_BORDER
				)

func set_attackable(can_attack: bool) -> void:
	_can_attack = can_attack
	_attack_indicator.visible = can_attack

# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------

func _get_card_background_color() -> Color:
	return _card_frame_style.bg_color

func _update_title_row(card_instance: TCGCardInstance, name_label: Label, stats_label: RichTextLabel) -> void:
	var is_undead: bool = (card_instance.definition.living_type == Constants.LivingType.UNDEAD)
	var is_awakening: bool = (card_instance.creature_state == Constants.CreatureState.AWAKENING)

	var prefix: String = ""
	if is_awakening:
		prefix = "⏳ "
	elif is_undead:
		prefix = "💀"
	name_label.text = prefix + card_instance.definition.card_name

	var hp: int = card_instance.current_hp
	var dmg: int = card_instance.get_effective_attack()
	var shd: int = card_instance.get_effective_shield()
	var turns: int = card_instance.current_speed
	stats_label.bbcode_text = "([color=#22CC22]%d[/color]/[color=#CC2222]%d[/color]/[color=#4488FF]%d[/color]/[color=#AA44FF]%d[/color])" % [hp, dmg, shd, turns]

	# Opaque background so stats cleanly cover the name text underneath
	var bg_style: StyleBoxFlat = StyleBoxFlat.new()
	bg_style.bg_color = _get_card_background_color()
	bg_style.content_margin_left = 4
	stats_label.add_theme_stylebox_override("normal", bg_style)

func _update_stance_row(card_instance: TCGCardInstance, atk_label: RichTextLabel, def_label: RichTextLabel) -> void:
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

	# ATK label: element-colored "ATK" + red modifier value
	atk_label.bbcode_text = "[color=#%s]ATK[/color] [color=#CC2222]%s%d[/color]" % [atk_element_color, atk_sign, atk_mod]

	# DEF label: element-colored "DEF" + blue modifier value
	def_label.bbcode_text = "[color=#%s]DEF[/color] [color=#4488FF]%s%d[/color]" % [def_element_color, def_sign, def_mod]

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
		# Reset scale so the new animation always starts from a visible state.
		# Without this, an interrupted tween can leave scale:x at 0 (invisible).
		_card_frame.scale.x = 1.0
	_tween = create_tween()
	# Animate the card frame flip, not the entire slot
	_tween.tween_property(_card_frame, "scale:x", 0.0, 0.1)
	_tween.tween_callback(func() -> void:
		_portrait_layout.visible = to_portrait
		_landscape_layout.visible = not to_portrait
		_update_card_frame_size()
	)
	_tween.tween_property(_card_frame, "scale:x", 1.0, 0.1)

# ---------------------------------------------------------------------------
# Input
# ---------------------------------------------------------------------------

func _on_gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed:
		var mb: InputEventMouseButton = event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT:
			slot_clicked.emit(slot_index, is_front_row, is_player)
			accept_event()
		elif mb.button_index == MOUSE_BUTTON_RIGHT:
			slot_right_clicked.emit(slot_index, is_front_row, is_player)
			accept_event()

func _on_mouse_entered() -> void:
	slot_hovered.emit(slot_index, is_front_row, is_player)

func _set_children_mouse_passthrough(node: Node) -> void:
	for child: Node in node.get_children():
		if child is Control and child != self:
			(child as Control).mouse_filter = Control.MOUSE_FILTER_IGNORE
		_set_children_mouse_passthrough(child)
