## CardEditorController — card creation/editing tool launched from the Icons TCG menu.
## Attached to icons_tcg/scenes/card_editor.tscn.
##
## Three-column layout: preview (left), editor form (middle), art selector (right).
## All form changes update four live preview instances in real time.
class_name CardEditorController
extends PanelContainer

signal back_requested

const CARD_SLOT_SCENE: String = "res://icons_tcg/ui/card_slot.tscn"
const HAND_CARD_SCENE: String = "res://icons_tcg/ui/hand_card.tscn"

# -- Preview state --
var _preview_definition: CardDefinition
var _preview_instance: TCGCardInstance

# -- Node references (built in _ready) --
var _top_bar: HBoxContainer
var _title_label: Label
var _save_btn: Button
var _back_btn: Button

var _main_content: HBoxContainer
var _preview_column: VBoxContainer
var _editor_scroll: ScrollContainer
var _editor_form: VBoxContainer
var _art_column: VBoxContainer

var _bottom_bar: HBoxContainer
var _my_cards_container: HBoxContainer
var _delete_btn: Button
var _new_btn: Button

# -- Art selector state --
var _selected_art_id: StringName = &""
var _selected_art_texture: Texture2D = null
var _art_tab: String = "core"

const CUSTOM_ART_DIR := "user://mods/_custom_cards/art/"
const CUSTOM_MOD_PATH := "user://mods/_custom_cards/"
const CUSTOM_MOD_ID := "_custom_cards"

var _editing_card_id: String = ""

# -- Art selector nodes --
var _core_art_tab: Button
var _my_art_tab: Button
var _art_grid_scroll: ScrollContainer
var _art_grid: FlowContainer
var _import_button: Button

# -- Mini preview strip (top ~20% of left pane) --
var _mini_strip: PanelContainer = null
var _mini_hand_preview: Control = null
var _mini_attack_preview: Control = null
var _mini_defense_preview: Control = null

# -- Detail view (bottom ~80% of left pane) --
var _detail_panel: PanelContainer = null
var _detail_art_rect: TextureRect = null
var _detail_art_fallback: ColorRect = null
var _detail_name_label: Label = null
var _detail_cost_label: Label = null
var _detail_guild_badge: Label = null
var _detail_element_badge: Label = null
var _detail_type_badge: Label = null
var _detail_rarity_badge: Label = null
var _detail_living_badge: Label = null
var _detail_atk_value: Label = null
var _detail_def_value: Label = null
var _detail_hp_value: Label = null
var _detail_spd_value: Label = null
var _detail_keyword_flow: HBoxContainer = null
var _detail_abilities_vbox: VBoxContainer = null
var _detail_flavor_label: Label = null

# -- Form inputs --
var _name_input: LineEdit
var _guild_dropdown: OptionButton
var _type_dropdown: OptionButton
var _rarity_dropdown: OptionButton
var _living_dropdown: OptionButton

var _hp_spin: Dictionary   # {container, spin}
var _dmg_spin: Dictionary
var _shd_spin: Dictionary
var _spd_spin: Dictionary

var _atk_data: Dictionary  # stance ability input refs
var _def_data: Dictionary

var _class_keyword_dropdown: OptionButton
var _flavor_input: TextEdit

func _ready() -> void:
	_build_layout()
	_save_btn.pressed.connect(_on_save_pressed)
	_delete_btn.pressed.connect(_on_delete_pressed)
	_new_btn.pressed.connect(_on_new_pressed)
	_init_preview_data()
	_build_editor_form()
	_setup_previews()
	_setup_art_tabs()
	_populate_core_art()
	_refresh_all_previews()
	_refresh_my_cards_bar()

# ===========================================================================
# Layout construction
# ===========================================================================

func _build_layout() -> void:
	MenuStyle.apply_black_background(self)

	var root_vbox := VBoxContainer.new()
	root_vbox.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	root_vbox.size_flags_vertical = Control.SIZE_EXPAND_FILL
	add_child(root_vbox)

	# -- Top bar --
	_top_bar = HBoxContainer.new()
	_top_bar.custom_minimum_size.y = 40
	_top_bar.add_theme_constant_override("separation", 8)
	root_vbox.add_child(_top_bar)

	_title_label = Label.new()
	_title_label.text = "Card Editor"
	_title_label.add_theme_font_size_override("font_size", 20)
	_title_label.add_theme_color_override("font_color", Color.WHITE)
	_title_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_top_bar.add_child(_title_label)

	var top_spacer := Control.new()
	top_spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_top_bar.add_child(top_spacer)

	_save_btn = Button.new()
	_save_btn.text = "Save"
	MenuStyle.style_menu_button(_save_btn, 14, 80, 32)
	_top_bar.add_child(_save_btn)

	_back_btn = Button.new()
	_back_btn.text = "Back"
	MenuStyle.style_menu_button(_back_btn, 14, 80, 32)
	_back_btn.pressed.connect(func(): back_requested.emit())
	_top_bar.add_child(_back_btn)

	# -- Main content (three columns) --
	_main_content = HBoxContainer.new()
	_main_content.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_main_content.add_theme_constant_override("separation", 8)
	root_vbox.add_child(_main_content)

	# Preview column — 20%
	_preview_column = VBoxContainer.new()
	_preview_column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_preview_column.size_flags_stretch_ratio = 1
	_preview_column.add_theme_constant_override("separation", 8)
	_main_content.add_child(_preview_column)

	# Editor column — 40%
	_editor_scroll = ScrollContainer.new()
	_editor_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_editor_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_editor_scroll.size_flags_stretch_ratio = 2
	_editor_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_main_content.add_child(_editor_scroll)

	_editor_form = VBoxContainer.new()
	_editor_form.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_editor_scroll.add_child(_editor_form)

	# Art column — 40%
	_art_column = VBoxContainer.new()
	_art_column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_art_column.size_flags_stretch_ratio = 2
	_art_column.add_theme_constant_override("separation", 8)
	_main_content.add_child(_art_column)

	var art_label := Label.new()
	art_label.text = "Card Art"
	art_label.add_theme_font_size_override("font_size", 14)
	art_label.add_theme_color_override("font_color", Color(0.7, 0.7, 0.8))
	art_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_art_column.add_child(art_label)

	var art_tab_bar := HBoxContainer.new()
	art_tab_bar.add_theme_constant_override("separation", 4)
	_art_column.add_child(art_tab_bar)

	_core_art_tab = Button.new()
	_core_art_tab.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	art_tab_bar.add_child(_core_art_tab)

	_my_art_tab = Button.new()
	_my_art_tab.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	art_tab_bar.add_child(_my_art_tab)

	_art_grid_scroll = ScrollContainer.new()
	_art_grid_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_art_grid_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_art_grid_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_art_grid_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	_art_column.add_child(_art_grid_scroll)

	_art_grid = FlowContainer.new()
	_art_grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_art_grid.add_theme_constant_override("h_separation", 6)
	_art_grid.add_theme_constant_override("v_separation", 6)
	_art_grid_scroll.add_child(_art_grid)

	_import_button = Button.new()
	_art_column.add_child(_import_button)

	# -- Bottom bar --
	_bottom_bar = HBoxContainer.new()
	_bottom_bar.custom_minimum_size.y = 40
	_bottom_bar.add_theme_constant_override("separation", 8)
	root_vbox.add_child(_bottom_bar)

	_my_cards_container = HBoxContainer.new()
	_my_cards_container.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_my_cards_container.add_theme_constant_override("separation", 4)
	_bottom_bar.add_child(_my_cards_container)

	var bottom_spacer := Control.new()
	bottom_spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_bottom_bar.add_child(bottom_spacer)

	_delete_btn = Button.new()
	_delete_btn.text = "Delete"
	MenuStyle.style_menu_button(_delete_btn, 14, 80, 32)
	_bottom_bar.add_child(_delete_btn)

	_new_btn = Button.new()
	_new_btn.text = "+ New"
	MenuStyle.style_menu_button(_new_btn, 14, 80, 32)
	_bottom_bar.add_child(_new_btn)

# ===========================================================================
# Preview setup
# ===========================================================================

func _init_preview_data() -> void:
	_preview_definition = CardDefinition.new()
	_preview_definition.id = StringName("editor_preview")
	_preview_definition.card_name = "New Card"
	_preview_definition.faction = Constants.GuildFaction.IMPERIAL_LEGION
	_preview_definition.card_class = Constants.CardClass.MINION
	_preview_definition.rarity = Constants.Rarity.COMMON
	_preview_definition.living_type = Constants.LivingType.LIVING
	_preview_definition.hp = 3
	_preview_definition.attack = 2
	_preview_definition.defense = 1
	_preview_definition.speed = 1
	_preview_definition.season = Constants.Season.MOD
	_preview_definition.keywords = []

func _setup_previews() -> void:
	_setup_mini_preview_strip()
	_setup_detail_view()

# ---------------------------------------------------------------------------
# Mini Preview Strip — three card instances (Hand, ATK, DEF) in a horizontal row
# ---------------------------------------------------------------------------

func _setup_mini_preview_strip() -> void:
	var colors: CyberDeckColorScheme = CyberDeckThemeMgr.active_colors

	_mini_strip = PanelContainer.new()
	_mini_strip.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_mini_strip.size_flags_stretch_ratio = 1.0  # ~20% (detail gets ratio 4)
	var strip_style := StyleBoxFlat.new()
	strip_style.bg_color = Color(0.08, 0.08, 0.1, 0.9)
	strip_style.border_color = colors.faint if colors else Color(0.0, 0.4, 0.4, 0.3)
	strip_style.border_width_bottom = 1
	strip_style.set_corner_radius_all(4)
	strip_style.set_content_margin_all(10)
	strip_style.content_margin_top = 6
	_mini_strip.add_theme_stylebox_override("panel", strip_style)
	_preview_column.add_child(_mini_strip)

	var strip_vbox := VBoxContainer.new()
	strip_vbox.add_theme_constant_override("separation", 4)
	_mini_strip.add_child(strip_vbox)

	var strip_label := Label.new()
	strip_label.text = "CARD INSTANCES"
	strip_label.add_theme_font_size_override("font_size", 9)
	strip_label.add_theme_color_override("font_color", colors.faint if colors else Color(0.0, 0.4, 0.4, 0.6))
	strip_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	strip_label.uppercase = true
	strip_vbox.add_child(strip_label)

	var card_row := HBoxContainer.new()
	card_row.alignment = BoxContainer.ALIGNMENT_CENTER
	card_row.add_theme_constant_override("separation", 8)
	card_row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	strip_vbox.add_child(card_row)

	var faint_color: Color = colors.faint if colors else Color(0.0, 0.4, 0.4, 0.6)

	# Hand preview
	var hand_slot := VBoxContainer.new()
	hand_slot.alignment = BoxContainer.ALIGNMENT_CENTER
	hand_slot.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card_row.add_child(hand_slot)

	var hand_scene: PackedScene = load(HAND_CARD_SCENE)
	if hand_scene:
		_mini_hand_preview = hand_scene.instantiate()
		_mini_hand_preview.custom_minimum_size = Vector2(70, 98)
		hand_slot.add_child(_mini_hand_preview)

	var hand_label := Label.new()
	hand_label.text = "HAND"
	hand_label.add_theme_font_size_override("font_size", 8)
	hand_label.add_theme_color_override("font_color", faint_color)
	hand_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hand_label.uppercase = true
	hand_slot.add_child(hand_label)

	# ATK preview (portrait — attack stance)
	var atk_slot := VBoxContainer.new()
	atk_slot.alignment = BoxContainer.ALIGNMENT_CENTER
	atk_slot.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card_row.add_child(atk_slot)

	var atk_scene: PackedScene = load(CARD_SLOT_SCENE)
	if atk_scene:
		_mini_attack_preview = atk_scene.instantiate()
		_mini_attack_preview.custom_minimum_size = Vector2(70, 70)
		atk_slot.add_child(_mini_attack_preview)

	var atk_label := Label.new()
	atk_label.text = "ATK"
	atk_label.add_theme_font_size_override("font_size", 8)
	atk_label.add_theme_color_override("font_color", faint_color)
	atk_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	atk_label.uppercase = true
	atk_slot.add_child(atk_label)

	# Stance indicator bar under ATK
	var atk_bar := ColorRect.new()
	atk_bar.custom_minimum_size = Vector2(0, 2)
	atk_bar.color = Color("#ff6644")
	atk_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	atk_slot.add_child(atk_bar)

	# DEF preview (landscape — defense stance)
	var def_slot := VBoxContainer.new()
	def_slot.alignment = BoxContainer.ALIGNMENT_CENTER
	def_slot.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card_row.add_child(def_slot)

	var def_scene: PackedScene = load(CARD_SLOT_SCENE)
	if def_scene:
		_mini_defense_preview = def_scene.instantiate()
		_mini_defense_preview.custom_minimum_size = Vector2(70, 70)
		def_slot.add_child(_mini_defense_preview)

	var def_label := Label.new()
	def_label.text = "DEF"
	def_label.add_theme_font_size_override("font_size", 8)
	def_label.add_theme_color_override("font_color", faint_color)
	def_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	def_label.uppercase = true
	def_slot.add_child(def_label)

	# Stance indicator bar under DEF
	var def_bar := ColorRect.new()
	def_bar.custom_minimum_size = Vector2(0, 2)
	def_bar.color = Color("#4488ff")
	def_bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	def_slot.add_child(def_bar)

# ---------------------------------------------------------------------------
# Detailed Card View — full card breakdown panel
# ---------------------------------------------------------------------------

func _setup_detail_view() -> void:
	var colors: CyberDeckColorScheme = CyberDeckThemeMgr.active_colors
	var bg_cell_color: Color = colors.bg_cell if colors else Color(0.12, 0.12, 0.14, 0.75)
	var border_faint_color: Color = colors.border_faint if colors else Color(0.0, 0.4, 0.4, 0.3)
	var primary_color: Color = colors.primary if colors else Color(0.0, 1.0, 1.0, 1.0)
	var dim_color: Color = colors.dim if colors else Color(0.0, 0.7, 0.7, 1.0)
	var faint_color: Color = colors.faint if colors else Color(0.0, 0.4, 0.4, 0.6)

	_detail_panel = PanelContainer.new()
	_detail_panel.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_detail_panel.size_flags_stretch_ratio = 4.0  # ~80%
	var detail_style := StyleBoxFlat.new()
	detail_style.bg_color = bg_cell_color
	detail_style.border_color = border_faint_color
	detail_style.set_border_width_all(1)
	detail_style.set_corner_radius_all(8)
	detail_style.set_content_margin_all(0)
	_detail_panel.add_theme_stylebox_override("panel", detail_style)
	_preview_column.add_child(_detail_panel)

	var scroll := ScrollContainer.new()
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	_detail_panel.add_child(scroll)

	var body_vbox := VBoxContainer.new()
	body_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	body_vbox.add_theme_constant_override("separation", 8)
	scroll.add_child(body_vbox)

	# -- Art area with name/cost overlay --
	var art_container := PanelContainer.new()
	art_container.custom_minimum_size = Vector2(0, 150)
	art_container.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var art_panel_style := StyleBoxFlat.new()
	art_panel_style.bg_color = Color(0.08, 0.08, 0.12)
	art_panel_style.set_content_margin_all(0)
	art_container.add_theme_stylebox_override("panel", art_panel_style)
	body_vbox.add_child(art_container)

	_detail_art_fallback = ColorRect.new()
	_detail_art_fallback.set_anchors_preset(Control.PRESET_FULL_RECT)
	_detail_art_fallback.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_detail_art_fallback.color = Color(0.15, 0.15, 0.2)
	art_container.add_child(_detail_art_fallback)

	_detail_art_rect = TextureRect.new()
	_detail_art_rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	_detail_art_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	_detail_art_rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_detail_art_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_detail_art_rect.visible = false
	art_container.add_child(_detail_art_rect)

	# Name/cost overlay anchored to bottom of art area
	var name_overlay := HBoxContainer.new()
	name_overlay.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	name_overlay.offset_top = -36
	name_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	name_overlay.add_theme_constant_override("separation", 6)
	art_container.add_child(name_overlay)

	# Semi-transparent bg strip behind name
	var name_bg := ColorRect.new()
	name_bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	name_bg.color = Color(0.0, 0.0, 0.0, 0.6)
	name_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	name_overlay.add_child(name_bg)
	name_overlay.move_child(name_bg, 0)

	_detail_name_label = Label.new()
	_detail_name_label.add_theme_font_size_override("font_size", 16)
	_detail_name_label.add_theme_color_override("font_color", Color.WHITE)
	_detail_name_label.add_theme_constant_override("outline_size", 3)
	_detail_name_label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
	_detail_name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_detail_name_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_detail_name_label.clip_text = true
	name_overlay.add_child(_detail_name_label)

	_detail_cost_label = Label.new()
	_detail_cost_label.add_theme_font_size_override("font_size", 16)
	_detail_cost_label.add_theme_color_override("font_color", primary_color)
	_detail_cost_label.add_theme_constant_override("outline_size", 3)
	_detail_cost_label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
	_detail_cost_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_detail_cost_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	name_overlay.add_child(_detail_cost_label)

	# -- Content area below art (with padding) --
	var content_vbox := VBoxContainer.new()
	content_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	content_vbox.add_theme_constant_override("separation", 8)
	body_vbox.add_child(content_vbox)

	# Left/right padding wrapper
	var padded := MarginContainer.new()
	padded.add_theme_constant_override("margin_left", 10)
	padded.add_theme_constant_override("margin_right", 10)
	padded.add_theme_constant_override("margin_top", 2)
	padded.add_theme_constant_override("margin_bottom", 6)
	padded.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	padded.size_flags_vertical = Control.SIZE_EXPAND_FILL
	content_vbox.add_child(padded)

	var inner_vbox := VBoxContainer.new()
	inner_vbox.add_theme_constant_override("separation", 8)
	inner_vbox.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	padded.add_child(inner_vbox)

	# -- Type line badges --
	var type_line := HBoxContainer.new()
	type_line.add_theme_constant_override("separation", 4)
	inner_vbox.add_child(type_line)

	_detail_guild_badge = _make_detail_badge("Guild", Color(0.5, 0.5, 0.5))
	_detail_element_badge = _make_detail_badge("Element", Color(0.5, 0.5, 0.5))
	_detail_type_badge = _make_detail_badge("Type", Color(0.5, 0.5, 0.5))
	_detail_rarity_badge = _make_detail_badge("Rarity", Color(0.5, 0.5, 0.5))
	_detail_living_badge = _make_detail_badge("Living", Color(0.5, 0.5, 0.5))
	type_line.add_child(_detail_guild_badge)
	type_line.add_child(_detail_element_badge)
	type_line.add_child(_detail_type_badge)
	type_line.add_child(_detail_rarity_badge)
	type_line.add_child(_detail_living_badge)

	# -- Stats grid (4 stat cells) --
	var stats_row := HBoxContainer.new()
	stats_row.add_theme_constant_override("separation", 6)
	inner_vbox.add_child(stats_row)

	_detail_atk_value = _make_stat_cell("ATK", "0", Color("#ff6644"))
	_detail_def_value = _make_stat_cell("DEF", "0", Color("#4488ff"))
	_detail_hp_value = _make_stat_cell("HP", "0", Color("#44ff88"))
	_detail_spd_value = _make_stat_cell("SPD", "0", Color("#aa44ff"))
	stats_row.add_child(_detail_atk_value.get_parent())
	stats_row.add_child(_detail_def_value.get_parent())
	stats_row.add_child(_detail_hp_value.get_parent())
	stats_row.add_child(_detail_spd_value.get_parent())

	# -- Keyword flow --
	_detail_keyword_flow = HBoxContainer.new()
	_detail_keyword_flow.add_theme_constant_override("separation", 4)
	inner_vbox.add_child(_detail_keyword_flow)

	# -- Abilities --
	_detail_abilities_vbox = VBoxContainer.new()
	_detail_abilities_vbox.add_theme_constant_override("separation", 6)
	inner_vbox.add_child(_detail_abilities_vbox)

	# -- Flavor text --
	_detail_flavor_label = Label.new()
	_detail_flavor_label.add_theme_font_size_override("font_size", 10)
	_detail_flavor_label.add_theme_color_override("font_color", faint_color)
	_detail_flavor_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_detail_flavor_label.visible = false
	inner_vbox.add_child(_detail_flavor_label)

# ---------------------------------------------------------------------------
# Detail view helpers — badge and stat cell builders
# ---------------------------------------------------------------------------

func _make_detail_badge(text: String, bg_color: Color) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", 9)
	label.add_theme_color_override("font_color", bg_color.lightened(0.6))
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(bg_color, 0.2)
	sb.border_color = Color(bg_color, 0.4)
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(3)
	sb.content_margin_left = 5
	sb.content_margin_right = 5
	sb.content_margin_top = 1
	sb.content_margin_bottom = 1
	label.add_theme_stylebox_override("normal", sb)
	return label

func _make_stat_cell(label_text: String, value_text: String, color: Color) -> Label:
	var cell := PanelContainer.new()
	cell.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(color, 0.1)
	sb.border_color = Color(color, 0.3)
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(4)
	sb.set_content_margin_all(4)
	cell.add_theme_stylebox_override("panel", sb)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 0)
	vbox.alignment = BoxContainer.ALIGNMENT_CENTER
	cell.add_child(vbox)

	var lbl := Label.new()
	lbl.text = label_text
	lbl.add_theme_font_size_override("font_size", 8)
	lbl.add_theme_color_override("font_color", Color(color, 0.6))
	lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(lbl)

	var val := Label.new()
	val.text = value_text
	val.add_theme_font_size_override("font_size", 14)
	val.add_theme_color_override("font_color", color)
	val.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	vbox.add_child(val)

	return val

# ===========================================================================
# Preview refresh
# ===========================================================================

func _rebuild_preview_instance() -> void:
	_preview_instance = TCGCardInstance.create_from_definition(_preview_definition, true)
	# Fix face-down bug: force ACTIVE state so editor previews always show face-up.
	# Without this, ICONs get SLEEPING (sickness=2) and show the "ZZZ" card-back overlay.
	_preview_instance.creature_state = Constants.CreatureState.ACTIVE
	_preview_instance.turns_until_active = 0

func _refresh_all_previews() -> void:
	_rebuild_preview_instance()

	if _selected_art_texture:
		CardDatabase._texture_cache[_preview_definition.id] = _selected_art_texture
	else:
		CardDatabase._texture_cache.erase(_preview_definition.id)

	# Mini preview: attack stance (portrait)
	if _mini_attack_preview:
		_preview_instance.stance = Constants.Stance.ATTACK
		_mini_attack_preview.update_display(_preview_instance)
		call_deferred("_deferred_update_mini_attack")

	# Mini preview: defense stance (landscape)
	if _mini_defense_preview:
		_preview_instance.stance = Constants.Stance.DEFENSE
		_mini_defense_preview.update_display(_preview_instance)
		call_deferred("_deferred_update_mini_defense")

	# Mini preview: hand card
	if _mini_hand_preview:
		_preview_instance.stance = Constants.Stance.ATTACK
		_mini_hand_preview.setup(_preview_instance, 0)

	# Detail view
	_update_detail_preview()

func _deferred_update_mini_attack() -> void:
	if _mini_attack_preview and _preview_instance:
		_preview_instance.stance = Constants.Stance.ATTACK
		_mini_attack_preview.update_display(_preview_instance)

func _deferred_update_mini_defense() -> void:
	if _mini_defense_preview and _preview_instance:
		_preview_instance.stance = Constants.Stance.DEFENSE
		_mini_defense_preview.update_display(_preview_instance)

func _update_detail_preview() -> void:
	if not _detail_name_label:
		return

	# Name and cost
	_detail_name_label.text = _preview_definition.card_name if _preview_definition.card_name != "" else "Unnamed"
	_detail_cost_label.text = str(_get_spawn_cost())

	# Art
	var art_tex: Texture2D = CardDatabase._texture_cache.get(_preview_definition.id, null)
	if art_tex:
		_detail_art_rect.texture = art_tex
		_detail_art_rect.visible = true
	else:
		_detail_art_rect.visible = false

	# Art fallback color — guild-tinted
	var guild_fill: Color = Constants.GUILD_FILL_COLORS.get(_preview_definition.faction, Color(0.3, 0.3, 0.3))
	_detail_art_fallback.color = guild_fill.darkened(0.7)

	# Type line badges
	var guild_name: String = Constants.GUILD_DISPLAY_NAMES.get(_preview_definition.faction, "Unknown")
	var guild_color: Color = Constants.GUILD_FILL_COLORS.get(_preview_definition.faction, Color.GRAY)
	_update_badge(_detail_guild_badge, guild_name, guild_color)

	var element_name: String = _get_primary_element_name()
	var element_val: int = _get_primary_element_value()
	var element_color: Color = Constants.ELEMENT_COLORS.get(element_val, Color(0.5, 0.5, 0.5))
	_update_badge(_detail_element_badge, element_name, element_color)

	var type_name: String = Constants.CardClass.keys()[_preview_definition.card_class]
	_update_badge(_detail_type_badge, type_name.capitalize(), Color(0.5, 0.6, 0.7))

	var rarity_name: String = Constants.Rarity.keys()[_preview_definition.rarity]
	var rarity_color: Color = Constants.RARITY_COLORS.get(_preview_definition.rarity, Color.GRAY)
	_update_badge(_detail_rarity_badge, rarity_name.capitalize(), rarity_color)

	var living_name: String = Constants.LivingType.keys()[_preview_definition.living_type]
	_update_badge(_detail_living_badge, living_name.capitalize(), Color(0.5, 0.6, 0.5))

	# Stats
	_detail_atk_value.text = str(_preview_definition.attack)
	_detail_def_value.text = str(_preview_definition.defense)
	_detail_hp_value.text = str(_preview_definition.hp)
	_detail_spd_value.text = str(_preview_definition.speed)

	# Keywords — clear and rebuild
	for child: Node in _detail_keyword_flow.get_children():
		child.queue_free()
	var all_kw: Array[StringName] = _preview_definition.keywords.duplicate()
	# Also gather ability keywords not already in the top-level list
	for ability: CardAbility in [_preview_definition.attack_ability, _preview_definition.defense_ability, _preview_definition.class_ability]:
		if ability and ability.keyword != &"" and ability.keyword not in all_kw:
			all_kw.append(ability.keyword)
	for kw: StringName in all_kw:
		var tag := _make_keyword_tag(str(kw))
		_detail_keyword_flow.add_child(tag)
	_detail_keyword_flow.visible = all_kw.size() > 0

	# Abilities — clear and rebuild
	for child: Node in _detail_abilities_vbox.get_children():
		child.queue_free()
	_add_ability_block(_preview_definition.attack_ability, "Attack")
	_add_ability_block(_preview_definition.defense_ability, "Defense")
	_add_ability_block(_preview_definition.class_ability, "Class")
	_detail_abilities_vbox.visible = _detail_abilities_vbox.get_child_count() > 0

	# Flavor text
	if _preview_definition.flavor_text != "":
		_detail_flavor_label.text = _preview_definition.flavor_text
		_detail_flavor_label.visible = true
	else:
		_detail_flavor_label.text = ""
		_detail_flavor_label.visible = false

# ---------------------------------------------------------------------------
# Detail preview helpers
# ---------------------------------------------------------------------------

func _get_spawn_cost() -> int:
	match _preview_definition.card_class:
		Constants.CardClass.ICON:
			return Constants.SPAWN_COST_ICON
		Constants.CardClass.MINION:
			if _preview_definition.rarity == Constants.Rarity.ODD or _preview_definition.rarity == Constants.Rarity.RARE or _preview_definition.rarity == Constants.Rarity.EXOTIC:
				return Constants.SPAWN_COST_MINION_ODD
			return Constants.SPAWN_COST_MINION_COMMON
		_:
			return 0

func _get_primary_element_name() -> String:
	for ability: CardAbility in [_preview_definition.attack_ability, _preview_definition.defense_ability]:
		if ability:
			return Constants.ElementType.keys()[ability.element]
	return "PHYSICAL"

func _get_primary_element_value() -> int:
	for ability: CardAbility in [_preview_definition.attack_ability, _preview_definition.defense_ability]:
		if ability:
			return ability.element
	return Constants.ElementType.PHYSICAL

func _update_badge(badge: Label, text: String, color: Color) -> void:
	badge.text = text
	badge.add_theme_color_override("font_color", color.lightened(0.4))
	var sb := badge.get_theme_stylebox("normal") as StyleBoxFlat
	if sb:
		sb.bg_color = Color(color, 0.2)
		sb.border_color = Color(color, 0.4)

func _make_keyword_tag(text: String) -> Label:
	var colors: CyberDeckColorScheme = CyberDeckThemeMgr.active_colors
	var primary: Color = colors.primary if colors else Color(0.0, 1.0, 1.0)
	var dim: Color = colors.dim if colors else Color(0.0, 0.7, 0.7)

	var tag := Label.new()
	tag.text = text
	tag.add_theme_font_size_override("font_size", 9)
	tag.add_theme_color_override("font_color", dim)
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(primary, 0.06)
	sb.border_color = Color(primary, 0.08)
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(3)
	sb.content_margin_left = 7
	sb.content_margin_right = 7
	sb.content_margin_top = 2
	sb.content_margin_bottom = 2
	tag.add_theme_stylebox_override("normal", sb)
	return tag

func _add_ability_block(ability: CardAbility, stance_label: String) -> void:
	if ability == null:
		return
	# Only show if ability has meaningful content (keyword or modifiers)
	if ability.keyword == &"" and ability.damage_modifier == 0 and ability.shield_modifier == 0 and ability.speed_modifier == 0:
		return

	var colors: CyberDeckColorScheme = CyberDeckThemeMgr.active_colors
	var primary: Color = colors.primary if colors else Color(0.0, 1.0, 1.0)
	var faint: Color = colors.faint if colors else Color(0.0, 0.4, 0.4, 0.6)
	var dim: Color = colors.dim if colors else Color(0.0, 0.7, 0.7)

	var panel := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(primary, 0.03)
	sb.border_color = faint
	sb.border_width_left = 2
	sb.set_corner_radius_all(4)
	sb.corner_radius_top_left = 0
	sb.corner_radius_bottom_left = 0
	sb.set_content_margin_all(6)
	sb.content_margin_left = 10
	panel.add_theme_stylebox_override("panel", sb)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 2)
	panel.add_child(vbox)

	var name_label := Label.new()
	var ability_title: String = stance_label
	if ability.keyword != &"":
		ability_title += ": " + str(ability.keyword)
	name_label.text = ability_title
	name_label.add_theme_font_size_override("font_size", 10)
	name_label.add_theme_color_override("font_color", primary)
	vbox.add_child(name_label)

	# Build modifier description
	var parts: PackedStringArray = []
	var element_name: String = Constants.ElementType.keys()[ability.element]
	var atk_type_name: String = Constants.AttackType.keys()[ability.attack_type]
	parts.append("%s %s" % [element_name.capitalize(), atk_type_name.capitalize()])
	if ability.damage_modifier != 0:
		parts.append("DMG%+d" % ability.damage_modifier)
	if ability.shield_modifier != 0:
		parts.append("SHD%+d" % ability.shield_modifier)
	if ability.speed_modifier != 0:
		parts.append("SPD%+d" % ability.speed_modifier)
	if ability.elemental_chance > 0:
		parts.append("%d%% proc" % ability.elemental_chance)

	var desc_label := Label.new()
	desc_label.text = " | ".join(parts)
	desc_label.add_theme_font_size_override("font_size", 9)
	desc_label.add_theme_color_override("font_color", dim)
	desc_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	vbox.add_child(desc_label)

	_detail_abilities_vbox.add_child(panel)

# ===========================================================================
# Editor form construction
# ===========================================================================

func _build_editor_form() -> void:
	_editor_form.add_child(_build_identity_section())
	_editor_form.add_child(_build_stats_section())
	_editor_form.add_child(_build_ability_section("Attack", true))
	_editor_form.add_child(_build_ability_section("Defense", false))
	_editor_form.add_child(_build_class_ability_section())
	_editor_form.add_child(_build_flavor_section())
	_editor_form.add_theme_constant_override("separation", 16)

# ---------------------------------------------------------------------------
# Card Identity section
# ---------------------------------------------------------------------------

func _build_identity_section() -> VBoxContainer:
	var section := VBoxContainer.new()
	section.add_theme_constant_override("separation", 8)
	section.add_child(_make_section_header("Card Identity"))

	# Name
	_name_input = LineEdit.new()
	_name_input.placeholder_text = "Card Name"
	_name_input.text = "New Card"
	_name_input.add_theme_font_size_override("font_size", 14)
	_name_input.text_changed.connect(func(text: String):
		_preview_definition.card_name = text
		_refresh_all_previews()
	)
	section.add_child(_make_labeled_row("Name:", _name_input))

	# Guild
	_guild_dropdown = OptionButton.new()
	for guild: int in Constants.GuildFaction.values():
		_guild_dropdown.add_item(Constants.GUILD_DISPLAY_NAMES.get(guild, "Unknown"), guild)
	_guild_dropdown.add_theme_font_size_override("font_size", 13)
	_guild_dropdown.item_selected.connect(func(idx: int):
		_preview_definition.faction = _guild_dropdown.get_item_id(idx)
		_refresh_all_previews()
	)
	section.add_child(_make_labeled_row("Guild:", _guild_dropdown))

	# Card type
	_type_dropdown = OptionButton.new()
	_type_dropdown.add_item("Minion", Constants.CardClass.MINION)
	_type_dropdown.add_item("Icon", Constants.CardClass.ICON)
	_type_dropdown.add_item("Gear", Constants.CardClass.GEAR)
	_type_dropdown.add_item("Special", Constants.CardClass.SPECIAL)
	_type_dropdown.add_theme_font_size_override("font_size", 13)
	_type_dropdown.item_selected.connect(func(idx: int):
		_preview_definition.card_class = _type_dropdown.get_item_id(idx)
		_refresh_all_previews()
	)
	section.add_child(_make_labeled_row("Type:", _type_dropdown))

	# Rarity
	_rarity_dropdown = OptionButton.new()
	_rarity_dropdown.add_item("Common", Constants.Rarity.COMMON)
	_rarity_dropdown.add_item("Odd", Constants.Rarity.ODD)
	_rarity_dropdown.add_item("Rare", Constants.Rarity.RARE)
	_rarity_dropdown.add_item("Exotic", Constants.Rarity.EXOTIC)
	_rarity_dropdown.add_theme_font_size_override("font_size", 13)
	_rarity_dropdown.item_selected.connect(func(idx: int):
		_preview_definition.rarity = _rarity_dropdown.get_item_id(idx)
		_refresh_all_previews()
	)
	section.add_child(_make_labeled_row("Rarity:", _rarity_dropdown))

	# Living type
	_living_dropdown = OptionButton.new()
	_living_dropdown.add_item("Living", Constants.LivingType.LIVING)
	_living_dropdown.add_item("Undead", Constants.LivingType.UNDEAD)
	_living_dropdown.add_theme_font_size_override("font_size", 13)
	_living_dropdown.item_selected.connect(func(idx: int):
		_preview_definition.living_type = _living_dropdown.get_item_id(idx)
		_refresh_all_previews()
	)
	section.add_child(_make_labeled_row("Living:", _living_dropdown))

	return section

# ---------------------------------------------------------------------------
# Base Stats section
# ---------------------------------------------------------------------------

func _build_stats_section() -> VBoxContainer:
	var section := VBoxContainer.new()
	section.add_theme_constant_override("separation", 8)
	section.add_child(_make_section_header("Base Stats"))

	var stats_row := HBoxContainer.new()
	stats_row.add_theme_constant_override("separation", 16)

	_hp_spin = _make_stat_spin("HP", Color("#22CC22"), 1, 20, 3)
	_dmg_spin = _make_stat_spin("DMG", Color("#CC2222"), 0, 10, 2)
	_shd_spin = _make_stat_spin("SHD", Color("#4488FF"), 0, 10, 1)
	_spd_spin = _make_stat_spin("SPD", Color("#AA44FF"), 1, 5, 1)

	stats_row.add_child(_hp_spin.container)
	stats_row.add_child(_dmg_spin.container)
	stats_row.add_child(_shd_spin.container)
	stats_row.add_child(_spd_spin.container)

	section.add_child(stats_row)
	return section

func _make_stat_spin(label_text: String, color: Color, min_val: int, max_val: int, default_val: int) -> Dictionary:
	var container := HBoxContainer.new()
	container.add_theme_constant_override("separation", 4)

	var label := Label.new()
	label.text = label_text + ":"
	label.add_theme_font_size_override("font_size", 13)
	label.add_theme_color_override("font_color", color)
	container.add_child(label)

	var spin := SpinBox.new()
	spin.min_value = min_val
	spin.max_value = max_val
	spin.value = default_val
	spin.custom_minimum_size.x = 65
	spin.add_theme_font_size_override("font_size", 12)
	spin.value_changed.connect(func(_val: float):
		_apply_stats()
		_refresh_all_previews()
	)
	container.add_child(spin)

	return {container = container, spin = spin}

func _apply_stats() -> void:
	_preview_definition.hp = int(_hp_spin.spin.value)
	_preview_definition.attack = int(_dmg_spin.spin.value)
	_preview_definition.defense = int(_shd_spin.spin.value)
	_preview_definition.speed = int(_spd_spin.spin.value)

# ---------------------------------------------------------------------------
# Stance Ability sections
# ---------------------------------------------------------------------------

func _build_ability_section(title: String, is_attack: bool) -> VBoxContainer:
	var section := VBoxContainer.new()
	section.add_theme_constant_override("separation", 6)
	section.add_child(_make_section_header("%s Stance" % title))

	var data := {}

	# Element
	data.element = OptionButton.new()
	for element: int in Constants.ElementType.values():
		data.element.add_item(Constants.ElementType.keys()[element], element)
	data.element.add_theme_font_size_override("font_size", 12)
	data.element.item_selected.connect(func(_idx: int): _apply_ability(is_attack, data); _refresh_all_previews())
	section.add_child(_make_labeled_row("Element:", data.element))

	# Attack type
	data.atk_type = OptionButton.new()
	data.atk_type.add_item("Melee", Constants.AttackType.MELEE)
	data.atk_type.add_item("Ranged", Constants.AttackType.RANGED)
	data.atk_type.add_item("Spell", Constants.AttackType.SPELL)
	data.atk_type.add_theme_font_size_override("font_size", 12)
	data.atk_type.item_selected.connect(func(_idx: int): _apply_ability(is_attack, data); _refresh_all_previews())
	section.add_child(_make_labeled_row("Type:", data.atk_type))

	# Modifier row
	var mod_row := HBoxContainer.new()
	mod_row.add_theme_constant_override("separation", 12)

	data.dmg_mod = _make_small_spin("DMG", Color("#CC2222"), -5, 10, 2 if is_attack else 0)
	data.shd_mod = _make_small_spin("SHD", Color("#4488FF"), -5, 10, 0 if is_attack else 1)
	data.spd_mod = _make_small_spin("SPD", Color("#AA44FF"), -3, 3, 0)

	mod_row.add_child(data.dmg_mod.container)
	mod_row.add_child(data.shd_mod.container)
	mod_row.add_child(data.spd_mod.container)
	section.add_child(mod_row)

	for spin_data: Dictionary in [data.dmg_mod, data.shd_mod, data.spd_mod]:
		spin_data.spin.value_changed.connect(func(_val: float): _apply_ability(is_attack, data); _refresh_all_previews())

	# Elemental chance
	data.ele_chance = SpinBox.new()
	data.ele_chance.min_value = 0
	data.ele_chance.max_value = 100
	data.ele_chance.suffix = "%"
	data.ele_chance.custom_minimum_size.x = 80
	data.ele_chance.add_theme_font_size_override("font_size", 12)
	data.ele_chance.value_changed.connect(func(_val: float): _apply_ability(is_attack, data); _refresh_all_previews())
	section.add_child(_make_labeled_row("Ele %:", data.ele_chance))

	# Keyword
	data.keyword = OptionButton.new()
	data.keyword.add_item("(none)", 0)
	for i: int in range(Constants.ALL_KEYWORDS.size()):
		data.keyword.add_item(str(Constants.ALL_KEYWORDS[i]), i + 1)
	data.keyword.add_theme_font_size_override("font_size", 12)
	data.keyword.item_selected.connect(func(_idx: int): _apply_ability(is_attack, data); _refresh_all_previews())
	section.add_child(_make_labeled_row("Keyword:", data.keyword))

	if is_attack:
		_atk_data = data
	else:
		_def_data = data

	return section

func _apply_ability(is_attack: bool, data: Dictionary) -> void:
	var ability := CardAbility.new()
	ability.element = data.element.get_selected_id()
	ability.attack_type = data.atk_type.get_selected_id()
	ability.damage_modifier = int(data.dmg_mod.spin.value)
	ability.shield_modifier = int(data.shd_mod.spin.value)
	ability.speed_modifier = int(data.spd_mod.spin.value)
	ability.elemental_chance = int(data.ele_chance.value)

	var kw_idx: int = data.keyword.selected
	if kw_idx > 0:
		ability.keyword = Constants.ALL_KEYWORDS[kw_idx - 1]
	else:
		ability.keyword = &""

	if is_attack:
		_preview_definition.attack_ability = ability
	else:
		_preview_definition.defense_ability = ability

	_rebuild_keywords_from_abilities()

# ---------------------------------------------------------------------------
# Class Ability section
# ---------------------------------------------------------------------------

func _build_class_ability_section() -> VBoxContainer:
	var section := VBoxContainer.new()
	section.add_theme_constant_override("separation", 6)
	section.add_child(_make_section_header("Class Ability"))

	_class_keyword_dropdown = OptionButton.new()
	_class_keyword_dropdown.add_item("(none)", 0)
	for i: int in range(Constants.ALL_KEYWORDS.size()):
		_class_keyword_dropdown.add_item(str(Constants.ALL_KEYWORDS[i]), i + 1)
	_class_keyword_dropdown.add_theme_font_size_override("font_size", 12)
	_class_keyword_dropdown.item_selected.connect(func(_idx: int):
		_apply_class_ability()
		_refresh_all_previews()
	)
	section.add_child(_make_labeled_row("Keyword:", _class_keyword_dropdown))
	return section

func _apply_class_ability() -> void:
	var kw_idx: int = _class_keyword_dropdown.selected
	if kw_idx > 0:
		if _preview_definition.class_ability == null:
			_preview_definition.class_ability = CardAbility.new()
		_preview_definition.class_ability.keyword = Constants.ALL_KEYWORDS[kw_idx - 1]
	else:
		_preview_definition.class_ability = null
	_rebuild_keywords_from_abilities()

# ---------------------------------------------------------------------------
# Flavor Text section
# ---------------------------------------------------------------------------

func _build_flavor_section() -> VBoxContainer:
	var section := VBoxContainer.new()
	section.add_child(_make_section_header("Flavor Text"))

	_flavor_input = TextEdit.new()
	_flavor_input.placeholder_text = "Enter flavor text..."
	_flavor_input.custom_minimum_size.y = 50
	_flavor_input.add_theme_font_size_override("font_size", 11)
	_flavor_input.text_changed.connect(func():
		_preview_definition.flavor_text = _flavor_input.text
		_refresh_all_previews()
	)
	section.add_child(_flavor_input)
	return section

# ---------------------------------------------------------------------------
# Keywords helper
# ---------------------------------------------------------------------------

func _rebuild_keywords_from_abilities() -> void:
	_preview_definition.keywords.clear()
	for ability: CardAbility in [_preview_definition.attack_ability, _preview_definition.defense_ability, _preview_definition.class_ability]:
		if ability and ability.keyword != &"":
			if ability.keyword not in _preview_definition.keywords:
				_preview_definition.keywords.append(ability.keyword)

# ===========================================================================
# Art selector
# ===========================================================================

func _setup_art_tabs() -> void:
	_core_art_tab.text = "Core Art"
	_core_art_tab.add_theme_font_size_override("font_size", 13)
	_core_art_tab.add_theme_color_override("font_color", Color.WHITE)
	_core_art_tab.pressed.connect(func(): _switch_to_core_art())

	_my_art_tab.text = "My Art"
	_my_art_tab.add_theme_font_size_override("font_size", 13)
	_my_art_tab.add_theme_color_override("font_color", Color.WHITE)
	_my_art_tab.disabled = false
	_my_art_tab.pressed.connect(func(): _switch_to_custom_art())

	_import_button.text = "Import Image"
	_import_button.add_theme_font_size_override("font_size", 13)
	_import_button.disabled = false
	_import_button.pressed.connect(_on_import_pressed)

func _switch_to_core_art() -> void:
	_art_tab = "core"
	_core_art_tab.add_theme_color_override("font_color", Color.WHITE)
	_my_art_tab.add_theme_color_override("font_color", Color(0.5, 0.5, 0.5))
	_populate_core_art()

func _switch_to_custom_art() -> void:
	_art_tab = "custom"
	_my_art_tab.add_theme_color_override("font_color", Color.WHITE)
	_core_art_tab.add_theme_color_override("font_color", Color(0.5, 0.5, 0.5))
	_populate_custom_art()

func _populate_core_art() -> void:
	for child: Node in _art_grid.get_children():
		_art_grid.remove_child(child)
		child.queue_free()

	for card_def: CardDefinition in CardDatabase.get_all_cards():
		if card_def.season == Constants.Season.MOD:
			continue
		var texture: Texture2D = CardDatabase.get_card_texture(card_def.id)
		if texture == null:
			continue

		var thumb := TextureRect.new()
		thumb.texture = texture
		thumb.custom_minimum_size = Vector2(80, 54)
		thumb.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		thumb.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		thumb.mouse_filter = Control.MOUSE_FILTER_STOP
		thumb.tooltip_text = card_def.card_name

		var card_id := card_def.id
		var tex := texture
		thumb.gui_input.connect(func(event: InputEvent):
			if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
				_select_art(card_id, tex)
		)

		thumb.mouse_entered.connect(func(): thumb.modulate = Color(1.3, 1.3, 1.3))
		thumb.mouse_exited.connect(func(): thumb.modulate = Color.WHITE)

		_art_grid.add_child(thumb)

func _populate_custom_art() -> void:
	for child: Node in _art_grid.get_children():
		_art_grid.remove_child(child)
		child.queue_free()

	if not DirAccess.dir_exists_absolute(CUSTOM_ART_DIR):
		var placeholder := Label.new()
		placeholder.text = "No custom art yet.\nClick 'Import Image' to add some."
		placeholder.add_theme_font_size_override("font_size", 12)
		placeholder.add_theme_color_override("font_color", Color(0.4, 0.4, 0.5))
		placeholder.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_art_grid.add_child(placeholder)
		return

	var dir := DirAccess.open(CUSTOM_ART_DIR)
	if dir == null:
		return

	var found_any := false
	dir.list_dir_begin()
	var filename := dir.get_next()
	while filename != "":
		if not dir.current_is_dir() and (filename.ends_with(".png") or filename.ends_with(".jpg")):
			var full_path := CUSTOM_ART_DIR + filename
			var image := Image.new()
			var err := image.load(full_path)
			if err == OK:
				var texture := ImageTexture.create_from_image(image)
				var art_id := StringName(filename.get_basename())

				var thumb := TextureRect.new()
				thumb.texture = texture
				thumb.custom_minimum_size = Vector2(80, 54)
				thumb.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
				thumb.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
				thumb.mouse_filter = Control.MOUSE_FILTER_STOP
				thumb.tooltip_text = filename.get_basename()

				var tex := texture
				var aid := art_id
				thumb.gui_input.connect(func(event: InputEvent):
					if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
						_select_art(aid, tex)
				)
				thumb.mouse_entered.connect(func(): thumb.modulate = Color(1.3, 1.3, 1.3))
				thumb.mouse_exited.connect(func(): thumb.modulate = Color.WHITE)

				_art_grid.add_child(thumb)
				found_any = true
		filename = dir.get_next()
	dir.list_dir_end()

	if not found_any:
		var placeholder := Label.new()
		placeholder.text = "No custom art yet.\nClick 'Import Image' to add some."
		placeholder.add_theme_font_size_override("font_size", 12)
		placeholder.add_theme_color_override("font_color", Color(0.4, 0.4, 0.5))
		placeholder.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_art_grid.add_child(placeholder)

func _on_import_pressed() -> void:
	var dialog := FileDialog.new()
	dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	dialog.access = FileDialog.ACCESS_FILESYSTEM
	dialog.filters = PackedStringArray(["*.png ; PNG Images", "*.jpg ; JPEG Images", "*.jpeg ; JPEG Images"])
	dialog.title = "Import Card Art"
	dialog.file_selected.connect(_on_image_file_selected)
	dialog.canceled.connect(func(): dialog.queue_free())
	add_child(dialog)
	dialog.popup_centered(Vector2(700, 500))

func _on_image_file_selected(path: String) -> void:
	DirAccess.make_dir_recursive_absolute(CUSTOM_ART_DIR)

	var image := Image.new()
	var err := image.load(path)
	if err != OK:
		push_warning("Card Editor: Failed to load image: %s" % path)
		return

	if image.get_width() != 756 or image.get_height() != 512:
		image.resize(756, 512, Image.INTERPOLATE_LANCZOS)

	var filename := path.get_file().get_basename() + ".png"
	var dest := CUSTOM_ART_DIR + filename
	image.save_png(dest)

	push_warning("Card Editor: Imported '%s' → %s" % [path.get_file(), dest])

	_switch_to_custom_art()

	var texture := ImageTexture.create_from_image(image)
	_select_art(StringName(filename.get_basename()), texture)

func _select_art(art_id: StringName, texture: Texture2D) -> void:
	_selected_art_id = art_id
	_selected_art_texture = texture
	CardDatabase._texture_cache[_preview_definition.id] = texture
	_refresh_all_previews()

# ===========================================================================
# Shared UI builder helpers
# ===========================================================================

func _make_section_header(text: String) -> Label:
	var label := Label.new()
	label.text = "── %s ──" % text
	label.add_theme_font_size_override("font_size", 14)
	label.add_theme_color_override("font_color", Color(0.7, 0.7, 0.8))
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	return label

func _make_labeled_row(label_text: String, control: Control) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	var label := Label.new()
	label.text = label_text
	label.add_theme_font_size_override("font_size", 13)
	label.add_theme_color_override("font_color", Color(0.7, 0.7, 0.7))
	label.custom_minimum_size.x = 70
	row.add_child(label)
	control.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(control)
	return row

func _make_small_spin(label_text: String, color: Color, min_val: int, max_val: int, default_val: int) -> Dictionary:
	var container := HBoxContainer.new()
	container.add_theme_constant_override("separation", 2)
	var label := Label.new()
	label.text = label_text
	label.add_theme_font_size_override("font_size", 11)
	label.add_theme_color_override("font_color", color)
	container.add_child(label)
	var spin := SpinBox.new()
	spin.min_value = min_val
	spin.max_value = max_val
	spin.value = default_val
	spin.custom_minimum_size.x = 55
	spin.add_theme_font_size_override("font_size", 11)
	container.add_child(spin)
	return {container = container, spin = spin}

# ===========================================================================
# Apply all form fields to the preview definition
# ===========================================================================

func _apply_all_fields() -> void:
	_apply_stats()
	_apply_ability(true, _atk_data)
	_apply_ability(false, _def_data)
	_apply_class_ability()

# ===========================================================================
# Save pipeline
# ===========================================================================

func _on_save_pressed() -> void:
	if _name_input.text.strip_edges() == "":
		push_warning("Card Editor: Card name is empty")
		return

	DirAccess.make_dir_recursive_absolute(CUSTOM_MOD_PATH)
	DirAccess.make_dir_recursive_absolute(CUSTOM_MOD_PATH + "art/")

	# Generate card ID from name
	var raw_id: String = _name_input.text.strip_edges().to_lower().replace(" ", "_")
	var clean_id := ""
	for c: String in raw_id:
		if c.is_valid_identifier() or c == "_":
			clean_id += c
	var card_id: String = clean_id if clean_id != "" else "custom_%d" % Time.get_ticks_msec()

	# Save art if selected
	if _selected_art_texture:
		var image: Image = _selected_art_texture.get_image()
		if image:
			image.save_png(CUSTOM_MOD_PATH + "art/" + card_id + ".png")

	# Build card JSON and upsert into cards.json
	var card_json := _definition_to_json(card_id)
	var all_cards: Array = _load_existing_custom_cards()
	all_cards = all_cards.filter(func(c: Dictionary) -> bool: return c.get("id", "") != card_id)
	all_cards.append(card_json)
	_save_json_file(CUSTOM_MOD_PATH + "cards.json", all_cards)

	# Update mod.json manifest
	var manifest := {
		"mod_id": CUSTOM_MOD_ID,
		"name": "My Custom Cards",
		"author": "Player",
		"version": "1.0.0",
		"description": "Custom cards created in the Card Editor",
		"card_count": all_cards.size(),
		"season": "MOD",
	}
	_save_json_file(CUSTOM_MOD_PATH + "mod.json", manifest)

	# Reload the custom mod so it's live in CardDatabase
	var mod_loader: Node = get_node_or_null("/root/ModLoader")
	if mod_loader:
		mod_loader.unregister_mod(CUSTOM_MOD_ID)
		mod_loader._load_mod(CUSTOM_MOD_PATH, CUSTOM_MOD_ID)

	_editing_card_id = card_id
	_refresh_my_cards_bar()

	push_warning("Card Editor: Saved card '%s' (id: %s)" % [_name_input.text, card_id])


func _definition_to_json(card_id: String) -> Dictionary:
	var json: Dictionary = {
		"id": card_id,
		"name": _preview_definition.card_name,
		"guild": Constants.GuildFaction.keys()[_preview_definition.faction],
		"card_class": Constants.CardClass.keys()[_preview_definition.card_class],
		"rarity": Constants.Rarity.keys()[_preview_definition.rarity],
		"base_health": _preview_definition.hp,
		"base_damage": _preview_definition.attack,
		"base_shield": _preview_definition.defense,
		"base_speed": _preview_definition.speed,
		"default_life_state": Constants.LivingType.keys()[_preview_definition.living_type],
		"flavor_text": _preview_definition.flavor_text,
		"subclass": _preview_definition.subclass,
		"keywords": [],
	}

	if _preview_definition.attack_ability:
		json["attack_ability"] = _ability_to_json(_preview_definition.attack_ability)
	if _preview_definition.defense_ability:
		json["defense_ability"] = _ability_to_json(_preview_definition.defense_ability)
	if _preview_definition.class_ability:
		json["class_ability"] = _ability_to_json(_preview_definition.class_ability)

	# Collect keywords from all abilities
	for ability: CardAbility in [_preview_definition.attack_ability, _preview_definition.defense_ability, _preview_definition.class_ability]:
		if ability and ability.keyword != &"":
			var kw_str := str(ability.keyword)
			if kw_str not in json["keywords"]:
				json["keywords"].append(kw_str)

	return json


func _ability_to_json(ability: CardAbility) -> Dictionary:
	return {
		"name": ability.ability_name,
		"description": ability.description,
		"keyword": str(ability.keyword) if ability.keyword != &"" else "",
		"damage_modifier": ability.damage_modifier,
		"shield_modifier": ability.shield_modifier,
		"speed_modifier": ability.speed_modifier,
		"attack_type": Constants.AttackType.keys()[ability.attack_type],
		"element": Constants.ElementType.keys()[ability.element],
		"elemental_chance": ability.elemental_chance,
	}

# ===========================================================================
# File I/O helpers
# ===========================================================================

func _load_existing_custom_cards() -> Array:
	var path := CUSTOM_MOD_PATH + "cards.json"
	if not FileAccess.file_exists(path):
		return []
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return []
	var text := file.get_as_text()
	file.close()
	var json := JSON.new()
	if json.parse(text) != OK:
		return []
	if json.data is Array:
		return json.data
	return []


func _save_json_file(path: String, data: Variant) -> void:
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		push_warning("Card Editor: Cannot write to '%s'" % path)
		return
	file.store_string(JSON.stringify(data, "  "))
	file.close()

# ===========================================================================
# Bottom bar — My Cards list
# ===========================================================================

func _refresh_my_cards_bar() -> void:
	for child: Node in _my_cards_container.get_children():
		_my_cards_container.remove_child(child)
		child.queue_free()

	var mod_loader: Node = get_node_or_null("/root/ModLoader")
	var cards := _load_existing_custom_cards()
	for card_data: Dictionary in cards:
		var card_name: String = card_data.get("name", card_data.get("id", "?"))
		var card_id: String = card_data.get("id", "")
		var guild_str: String = card_data.get("guild", "IMPERIAL_LEGION")

		var guild_color := Color.GRAY
		if mod_loader and ModLoader.GUILD_MAP.has(guild_str):
			guild_color = Constants.GUILD_FILL_COLORS.get(ModLoader.GUILD_MAP[guild_str], Color.GRAY)

		var button := Button.new()
		button.text = card_name
		button.add_theme_font_size_override("font_size", 12)

		if card_id == _editing_card_id:
			button.add_theme_color_override("font_color", Color.WHITE)
		else:
			button.add_theme_color_override("font_color", guild_color)

		var data := card_data
		button.pressed.connect(func(): _load_card_for_editing(data))
		_my_cards_container.add_child(button)


func _load_card_for_editing(card_data: Dictionary) -> void:
	_editing_card_id = card_data.get("id", "")

	_name_input.text = card_data.get("name", "")

	# Guild
	var guild_str: String = card_data.get("guild", "IMPERIAL_LEGION")
	for i: int in range(_guild_dropdown.get_item_count()):
		if Constants.GuildFaction.keys()[_guild_dropdown.get_item_id(i)] == guild_str:
			_guild_dropdown.selected = i
			break

	# Card type
	var class_str: String = card_data.get("card_class", "MINION")
	for i: int in range(_type_dropdown.get_item_count()):
		if Constants.CardClass.keys()[_type_dropdown.get_item_id(i)] == class_str:
			_type_dropdown.selected = i
			break

	# Rarity
	var rarity_str: String = card_data.get("rarity", "COMMON")
	for i: int in range(_rarity_dropdown.get_item_count()):
		if Constants.Rarity.keys()[_rarity_dropdown.get_item_id(i)] == rarity_str:
			_rarity_dropdown.selected = i
			break

	# Living type
	var life_str: String = card_data.get("default_life_state", "LIVING")
	_living_dropdown.selected = 1 if life_str == "UNDEAD" else 0

	# Stats
	_hp_spin.spin.value = card_data.get("base_health", 1)
	_dmg_spin.spin.value = card_data.get("base_damage", 1)
	_shd_spin.spin.value = card_data.get("base_shield", 1)
	_spd_spin.spin.value = card_data.get("base_speed", 1)

	# Abilities
	_load_ability_data(card_data.get("attack_ability", {}), _atk_data)
	_load_ability_data(card_data.get("defense_ability", {}), _def_data)

	# Class ability keyword
	var class_kw := ""
	if card_data.has("class_ability") and card_data["class_ability"] is Dictionary:
		class_kw = card_data["class_ability"].get("keyword", "")
	_select_keyword_in_dropdown(_class_keyword_dropdown, class_kw)

	# Flavor text
	_flavor_input.text = card_data.get("flavor_text", "")

	# Load saved art
	var art_path := CUSTOM_MOD_PATH + "art/" + _editing_card_id + ".png"
	if FileAccess.file_exists(art_path):
		var image := Image.new()
		if image.load(art_path) == OK:
			var texture := ImageTexture.create_from_image(image)
			_select_art(StringName(_editing_card_id), texture)
	else:
		_selected_art_id = &""
		_selected_art_texture = null

	_apply_all_fields()
	_refresh_all_previews()
	_refresh_my_cards_bar()


func _load_ability_data(ability_data: Dictionary, ui_data: Dictionary) -> void:
	if ability_data.is_empty():
		ui_data.element.selected = 0
		ui_data.atk_type.selected = 0
		ui_data.dmg_mod.spin.value = 0
		ui_data.shd_mod.spin.value = 0
		ui_data.spd_mod.spin.value = 0
		ui_data.ele_chance.value = 0
		_select_keyword_in_dropdown(ui_data.keyword, "")
		return

	# Element
	var elem_str: String = ability_data.get("element", "PHYSICAL")
	if ModLoader.ELEMENT_MAP.has(elem_str):
		var elem_val: int = ModLoader.ELEMENT_MAP[elem_str]
		for i: int in range(ui_data.element.get_item_count()):
			if ui_data.element.get_item_id(i) == elem_val:
				ui_data.element.selected = i
				break

	# Attack type
	var type_str: String = ability_data.get("attack_type", "MELEE")
	if ModLoader.ATTACK_TYPE_MAP.has(type_str):
		var type_val: int = ModLoader.ATTACK_TYPE_MAP[type_str]
		for i: int in range(ui_data.atk_type.get_item_count()):
			if ui_data.atk_type.get_item_id(i) == type_val:
				ui_data.atk_type.selected = i
				break

	ui_data.dmg_mod.spin.value = ability_data.get("damage_modifier", 0)
	ui_data.shd_mod.spin.value = ability_data.get("shield_modifier", 0)
	ui_data.spd_mod.spin.value = ability_data.get("speed_modifier", 0)
	ui_data.ele_chance.value = ability_data.get("elemental_chance", 0)
	_select_keyword_in_dropdown(ui_data.keyword, ability_data.get("keyword", ""))


func _select_keyword_in_dropdown(dropdown: OptionButton, keyword_str: String) -> void:
	if keyword_str == "":
		dropdown.selected = 0
		return
	for i: int in range(1, dropdown.get_item_count()):
		if dropdown.get_item_text(i) == keyword_str:
			dropdown.selected = i
			return
	dropdown.selected = 0

# ===========================================================================
# New card / Delete card
# ===========================================================================

func _on_new_pressed() -> void:
	_editing_card_id = ""
	_name_input.text = ""
	_guild_dropdown.selected = 0
	_type_dropdown.selected = 0
	_rarity_dropdown.selected = 0
	_living_dropdown.selected = 0

	_hp_spin.spin.value = 3
	_dmg_spin.spin.value = 2
	_shd_spin.spin.value = 1
	_spd_spin.spin.value = 1

	# Attack stance — Physical Melee, DMG+1
	_atk_data.element.selected = Constants.ElementType.PHYSICAL
	_atk_data.atk_type.selected = 0
	_atk_data.dmg_mod.spin.value = 1
	_atk_data.shd_mod.spin.value = 0
	_atk_data.spd_mod.spin.value = 0
	_atk_data.ele_chance.value = 0
	_atk_data.keyword.selected = 0

	# Defense stance — Physical Melee, SHD+1
	_def_data.element.selected = Constants.ElementType.PHYSICAL
	_def_data.atk_type.selected = 0
	_def_data.dmg_mod.spin.value = 0
	_def_data.shd_mod.spin.value = 1
	_def_data.spd_mod.spin.value = 0
	_def_data.ele_chance.value = 0
	_def_data.keyword.selected = 0

	_class_keyword_dropdown.selected = 0
	_flavor_input.text = ""
	_selected_art_id = &""
	_selected_art_texture = null

	_apply_all_fields()
	_refresh_all_previews()
	_refresh_my_cards_bar()


func _on_delete_pressed() -> void:
	if _editing_card_id == "":
		return

	var all_cards := _load_existing_custom_cards()
	all_cards = all_cards.filter(func(c: Dictionary) -> bool: return c.get("id", "") != _editing_card_id)
	_save_json_file(CUSTOM_MOD_PATH + "cards.json", all_cards)

	# Delete art file
	var art_path := CUSTOM_MOD_PATH + "art/" + _editing_card_id + ".png"
	if FileAccess.file_exists(art_path):
		DirAccess.remove_absolute(art_path)

	# Update manifest
	var manifest := {
		"mod_id": CUSTOM_MOD_ID,
		"name": "My Custom Cards",
		"author": "Player",
		"version": "1.0.0",
		"description": "Custom cards created in the Card Editor",
		"card_count": all_cards.size(),
		"season": "MOD",
	}
	_save_json_file(CUSTOM_MOD_PATH + "mod.json", manifest)

	# Reload mod
	var mod_loader: Node = get_node_or_null("/root/ModLoader")
	if mod_loader:
		mod_loader.unregister_mod(CUSTOM_MOD_ID)
		if all_cards.size() > 0:
			mod_loader._load_mod(CUSTOM_MOD_PATH, CUSTOM_MOD_ID)

	_on_new_pressed()
	_refresh_my_cards_bar()
