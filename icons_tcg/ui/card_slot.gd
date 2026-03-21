## CardSlot — a single board slot that displays an empty state or a creature card.
## Supports portrait (attack stance) and landscape (defense stance) layouts.
## Emits signals for click interactions. Used by GameBoardController.
class_name CardSlot
extends PanelContainer

signal slot_clicked(slot_index: int, is_front_row: bool, is_player: bool)
signal slot_right_clicked(slot_index: int, is_front_row: bool, is_player: bool)
signal slot_hovered(slot_index: int, is_front_row: bool, is_player: bool)
signal slot_hover_exited(slot_index: int, is_front_row: bool, is_player: bool)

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

## Resize debounce timer — prevents layout thrash on rapid resize.
var _resize_timer: Timer = null

# ---------------------------------------------------------------------------
# Design constants
# ---------------------------------------------------------------------------

const EMPTY_BG := Color(0.5, 0.5, 0.5, 0.12)
const EMPTY_BORDER := Color(0.5, 0.5, 0.5, 0.15)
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
# Stats bar — 4 bold color-coded numbers (HP/D/S/T), each 25% width
var _portrait_title_row: HBoxContainer = null
var _portrait_hp_label: Label = null
var _portrait_d_label: Label = null
var _portrait_s_label: Label = null
var _portrait_t_label: Label = null
# Art
var _portrait_art_panel: PanelContainer = null
var _portrait_art_rect: TextureRect = null
var _portrait_guild_fallback: ColorRect = null
# Stance row — two element-colored cells side by side
var _portrait_stance_row: HBoxContainer = null
var _portrait_atk_cell: PanelContainer = null
var _portrait_atk_mod_label: Label = null
var _portrait_def_cell: PanelContainer = null
var _portrait_def_mod_label: Label = null

# ---------------------------------------------------------------------------
# UI references — landscape layout (DEFENSE stance)
# ---------------------------------------------------------------------------

var _landscape_layout: HBoxContainer = null
var _landscape_art_panel: PanelContainer = null
var _landscape_art_rect: TextureRect = null
var _landscape_guild_fallback: ColorRect = null
var _landscape_info_col: VBoxContainer = null
# Stats bar — 4 bold color-coded numbers (HP/D/S/T), each 25% width
var _landscape_title_row: HBoxContainer = null
var _landscape_hp_label: Label = null
var _landscape_d_label: Label = null
var _landscape_s_label: Label = null
var _landscape_t_label: Label = null
# Stance row — two element-colored cells side by side
var _landscape_stance_row: HBoxContainer = null
var _landscape_atk_cell: PanelContainer = null
var _landscape_atk_mod_label: Label = null
var _landscape_def_cell: PanelContainer = null
var _landscape_def_mod_label: Label = null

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
	mouse_exited.connect(_on_mouse_exited)
	resized.connect(_enforce_square)
	_enforce_square()
	clear_display()
	# Make all child nodes ignore mouse so only the root CardSlot catches clicks.
	_set_children_mouse_passthrough(self)
	_update_font_sizes()
	_resize_timer = Timer.new()
	_resize_timer.one_shot = true
	_resize_timer.wait_time = 0.1
	_resize_timer.timeout.connect(_do_resize_update)
	add_child(_resize_timer)
	get_viewport().size_changed.connect(_on_viewport_resized)

func _on_viewport_resized() -> void:
	# Kill any active stance-switch tween before recalculating layout.
	if _tween != null and _tween.is_valid():
		_tween.kill()
		_tween = null
	_resize_timer.start()

func _do_resize_update() -> void:
	if size.x < 10 or size.y < 10:
		return
	_update_font_sizes()

func _update_font_sizes() -> void:
	if _portrait_hp_label == null:
		return
	var sz_stat: int = ResponsiveUI.scaled_font(6.0)
	var sz_stance: int = ResponsiveUI.scaled_font_dense(6.0)
	for lbl: Label in [_portrait_hp_label, _portrait_d_label, _portrait_s_label, _portrait_t_label,
			_landscape_hp_label, _landscape_d_label, _landscape_s_label, _landscape_t_label]:
		lbl.add_theme_font_size_override("font_size", sz_stat)
	for lbl: Label in [_portrait_atk_mod_label, _portrait_def_mod_label,
			_landscape_atk_mod_label, _landscape_def_mod_label]:
		lbl.add_theme_font_size_override("font_size", sz_stance)

func _enforce_square() -> void:
	if size.x < 10:
		return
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

	# Stats bar: 10% of card height — 4 bold color-coded numbers (HP/D/S/T)
	_portrait_title_row = HBoxContainer.new()
	_portrait_title_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_portrait_title_row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_portrait_title_row.size_flags_stretch_ratio = 0.1
	_portrait_title_row.add_theme_constant_override("separation", 0)
	_portrait_layout.add_child(_portrait_title_row)

	_portrait_hp_label = _make_stat_label()
	_portrait_d_label = _make_stat_label()
	_portrait_s_label = _make_stat_label()
	_portrait_t_label = _make_stat_label()
	_portrait_title_row.add_child(_portrait_hp_label)
	_portrait_title_row.add_child(_portrait_d_label)
	_portrait_title_row.add_child(_portrait_s_label)
	_portrait_title_row.add_child(_portrait_t_label)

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

	# Stance row: 10% of card height — two element-colored cells with 2px gap
	_portrait_stance_row = HBoxContainer.new()
	_portrait_stance_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_portrait_stance_row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_portrait_stance_row.size_flags_stretch_ratio = 0.1
	_portrait_stance_row.add_theme_constant_override("separation", 2)
	_portrait_layout.add_child(_portrait_stance_row)

	_portrait_atk_cell = PanelContainer.new()
	_portrait_atk_cell.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_portrait_atk_cell.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_portrait_stance_row.add_child(_portrait_atk_cell)

	_portrait_atk_mod_label = Label.new()
	_portrait_atk_mod_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_portrait_atk_mod_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_portrait_atk_mod_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_portrait_atk_mod_label.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_portrait_atk_cell.add_child(_portrait_atk_mod_label)

	_portrait_def_cell = PanelContainer.new()
	_portrait_def_cell.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_portrait_def_cell.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_portrait_stance_row.add_child(_portrait_def_cell)

	_portrait_def_mod_label = Label.new()
	_portrait_def_mod_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_portrait_def_mod_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_portrait_def_mod_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_portrait_def_mod_label.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_portrait_def_cell.add_child(_portrait_def_mod_label)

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

	# Stats bar: 50% of info column height — 4 bold color-coded numbers (HP/D/S/T)
	_landscape_title_row = HBoxContainer.new()
	_landscape_title_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_landscape_title_row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_landscape_title_row.size_flags_stretch_ratio = 0.5
	_landscape_title_row.add_theme_constant_override("separation", 0)
	_landscape_info_col.add_child(_landscape_title_row)

	_landscape_hp_label = _make_stat_label()
	_landscape_d_label = _make_stat_label()
	_landscape_s_label = _make_stat_label()
	_landscape_t_label = _make_stat_label()
	_landscape_title_row.add_child(_landscape_hp_label)
	_landscape_title_row.add_child(_landscape_d_label)
	_landscape_title_row.add_child(_landscape_s_label)
	_landscape_title_row.add_child(_landscape_t_label)

	# Stance row: 50% of info column height — two element-colored cells with 2px gap
	_landscape_stance_row = HBoxContainer.new()
	_landscape_stance_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_landscape_stance_row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_landscape_stance_row.size_flags_stretch_ratio = 0.5
	_landscape_stance_row.add_theme_constant_override("separation", 2)
	_landscape_info_col.add_child(_landscape_stance_row)

	_landscape_atk_cell = PanelContainer.new()
	_landscape_atk_cell.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_landscape_atk_cell.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_landscape_stance_row.add_child(_landscape_atk_cell)

	_landscape_atk_mod_label = Label.new()
	_landscape_atk_mod_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_landscape_atk_mod_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_landscape_atk_mod_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_landscape_atk_mod_label.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_landscape_atk_cell.add_child(_landscape_atk_mod_label)

	_landscape_def_cell = PanelContainer.new()
	_landscape_def_cell.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_landscape_def_cell.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_landscape_stance_row.add_child(_landscape_def_cell)

	_landscape_def_mod_label = Label.new()
	_landscape_def_mod_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_landscape_def_mod_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_landscape_def_mod_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_landscape_def_mod_label.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_landscape_def_cell.add_child(_landscape_def_mod_label)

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
		_card_frame.visible = true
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

	_card_frame.visible = true

	# Update portrait layout
	_update_stats_bar(_card, _portrait_hp_label, _portrait_d_label, _portrait_s_label, _portrait_t_label)
	_update_art_panel(_portrait_art_panel, _portrait_art_rect, _portrait_guild_fallback, texture, guild_color)

	# Update landscape layout
	_update_stats_bar(_card, _landscape_hp_label, _landscape_d_label, _landscape_s_label, _landscape_t_label)
	_update_art_panel(_landscape_art_panel, _landscape_art_rect, _landscape_guild_fallback, texture, guild_color)

	# Update stance cells (shared across both layouts)
	_update_stance_cells(_card)

	# Overlays
	_update_overlays(_card)

	# Element pip counters
	_update_pips(_card)

func clear_display() -> void:
	_card = null
	_card_frame.visible = false
	_portrait_layout.visible = false
	_landscape_layout.visible = false
	_sleeping_card_back.visible = false
	_overlay_container.visible = false
	_attack_indicator.visible = false

	_base_style.bg_color = EMPTY_BG
	_base_style.border_color = EMPTY_BORDER
	_base_style.set_border_width_all(1)
	_update_pips(null)

func set_highlight(highlight_type: String) -> void:
	_highlight_type = highlight_type
	match highlight_type:
		"spawn_valid":
			_base_style.bg_color = Color(1.0, 1.0, 0.0, 0.25)
			_base_style.border_color = Color(1.0, 1.0, 0.0, 0.6)
			_base_style.set_border_width_all(2)
		"attackable":
			_base_style.bg_color = Color(1.0, 1.0, 0.0, 0.2)
			_base_style.border_color = Color(1.0, 1.0, 0.0, 0.5)
			_base_style.set_border_width_all(2)
		"selected":
			_base_style.bg_color = Color(1.0, 0.95, 0.7, 0.35)
			_base_style.border_color = Color(1.0, 0.95, 0.7, 0.8)
			_base_style.set_border_width_all(3)
		"valid_target":
			_base_style.bg_color = Color(0.8, 0.1, 0.1, 0.25)
			_base_style.border_color = Color(0.8, 0.1, 0.1, 0.6)
			_base_style.set_border_width_all(2)
		"heal_living":
			_base_style.bg_color = Color(0.1, 0.8, 0.1, 0.25)
			_base_style.border_color = Color(0.1, 0.8, 0.1, 0.6)
			_base_style.set_border_width_all(2)
		"heal_undead":
			_base_style.bg_color = Color(0.8, 0.1, 0.1, 0.25)
			_base_style.border_color = Color(0.8, 0.1, 0.1, 0.6)
			_base_style.set_border_width_all(2)
		_:
			_base_style.bg_color = EMPTY_BG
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

func _make_stat_label() -> Label:
	var lbl: Label = Label.new()
	lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lbl.size_flags_vertical = Control.SIZE_EXPAND_FILL
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	lbl.text_overrun_behavior = TextServer.OVERRUN_NO_TRIMMING
	lbl.autowrap_mode = TextServer.AUTOWRAP_OFF
	return lbl

func _update_stats_bar(
	card_instance: TCGCardInstance,
	hp_label: Label, d_label: Label, s_label: Label, t_label: Label
) -> void:
	hp_label.text = str(card_instance.current_hp)
	hp_label.add_theme_color_override("font_color", Color("#22CC22"))
	d_label.text = str(card_instance.get_effective_attack())
	d_label.add_theme_color_override("font_color", Color("#CC2222"))
	s_label.text = str(card_instance.get_effective_shield())
	s_label.add_theme_color_override("font_color", Color("#4488FF"))
	t_label.text = str(card_instance.current_speed)
	t_label.add_theme_color_override("font_color", Color("#AA44FF"))

func _update_stance_cells(card_instance: TCGCardInstance) -> void:
	var atk_element: Constants.ElementType = Constants.ElementType.PHYSICAL
	var atk_mod: int = 0
	if card_instance.definition.attack_ability != null:
		atk_element = card_instance.definition.attack_ability.element
		atk_mod = card_instance.definition.attack_ability.damage_modifier

	var def_element: Constants.ElementType = Constants.ElementType.PHYSICAL
	var def_mod: int = 0
	if card_instance.definition.defense_ability != null:
		def_element = card_instance.definition.defense_ability.element
		def_mod = card_instance.definition.defense_ability.shield_modifier

	var atk_color: Color = Constants.ELEMENT_COLORS.get(atk_element, Color("#B09980"))
	var def_color: Color = Constants.ELEMENT_COLORS.get(def_element, Color("#B09980"))

	_style_cell(_portrait_atk_cell, _portrait_atk_mod_label, atk_color, atk_mod)
	_style_cell(_portrait_def_cell, _portrait_def_mod_label, def_color, def_mod)
	_style_cell(_landscape_atk_cell, _landscape_atk_mod_label, atk_color, atk_mod)
	_style_cell(_landscape_def_cell, _landscape_def_mod_label, def_color, def_mod)

func _style_cell(cell: PanelContainer, label: Label, element_color: Color, modifier: int) -> void:
	var style := StyleBoxFlat.new()
	style.bg_color = element_color
	style.corner_radius_top_left = 2
	style.corner_radius_top_right = 2
	style.corner_radius_bottom_left = 2
	style.corner_radius_bottom_right = 2
	style.content_margin_top = 1
	style.content_margin_bottom = 1
	style.content_margin_left = 2
	style.content_margin_right = 2
	cell.add_theme_stylebox_override("panel", style)

	var sign_str: String = "+" if modifier >= 0 else ""
	label.text = "%s%d" % [sign_str, modifier]
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER

	var brightness: float = element_color.r * 0.299 + element_color.g * 0.587 + element_color.b * 0.114
	if brightness > 0.5:
		label.add_theme_color_override("font_color", Color("#1A1A1A"))
		label.add_theme_color_override("font_outline_color", Color("#BBBBBB"))
	else:
		label.add_theme_color_override("font_color", Color("#EEEEEE"))
		label.add_theme_color_override("font_outline_color", Color("#333333"))
	label.add_theme_constant_override("outline_size", 2)
	label.add_theme_font_size_override("font_size", ResponsiveUI.scaled_font_dense(6.0))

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

func _on_mouse_exited() -> void:
	slot_hover_exited.emit(slot_index, is_front_row, is_player)

func _set_children_mouse_passthrough(node: Node) -> void:
	for child: Node in node.get_children():
		if child is Control and child != self:
			(child as Control).mouse_filter = Control.MOUSE_FILTER_IGNORE
		_set_children_mouse_passthrough(child)
