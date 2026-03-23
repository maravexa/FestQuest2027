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

# -- Art selector nodes --
var _core_art_tab: Button
var _my_art_tab: Button
var _art_grid_scroll: ScrollContainer
var _art_grid: FlowContainer
var _import_button: Button

# -- Preview slots --
var _attack_preview: Control = null
var _defense_preview: Control = null
var _hand_preview: Control = null
var _detail_preview: PanelContainer = null
var _detail_name_label: Label = null
var _detail_stats_label: Label = null
var _detail_keywords_label: Label = null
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
	_init_preview_data()
	_build_editor_form()
	_setup_previews()
	_setup_art_tabs()
	_populate_core_art()
	_refresh_all_previews()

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
	var preview_label := Label.new()
	preview_label.text = "Preview"
	preview_label.add_theme_font_size_override("font_size", 14)
	preview_label.add_theme_color_override("font_color", Color(0.7, 0.7, 0.8))
	preview_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_preview_column.add_child(preview_label)

	# Attack preview slot
	var atk_scene: PackedScene = load(CARD_SLOT_SCENE)
	if atk_scene:
		_attack_preview = atk_scene.instantiate()
		_attack_preview.custom_minimum_size = Vector2(100, 100)
		_preview_column.add_child(_attack_preview)

	# Defense preview slot
	var def_scene: PackedScene = load(CARD_SLOT_SCENE)
	if def_scene:
		_defense_preview = def_scene.instantiate()
		_defense_preview.custom_minimum_size = Vector2(100, 100)
		_preview_column.add_child(_defense_preview)

	# Hand card preview
	var hand_scene: PackedScene = load(HAND_CARD_SCENE)
	if hand_scene:
		_hand_preview = hand_scene.instantiate()
		_hand_preview.custom_minimum_size = Vector2(100, 140)
		_preview_column.add_child(_hand_preview)

	# Detail preview
	_detail_preview = PanelContainer.new()
	_detail_preview.custom_minimum_size = Vector2(0, 200)
	_detail_preview.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var detail_style := StyleBoxFlat.new()
	detail_style.bg_color = Color(0.1, 0.1, 0.15)
	detail_style.set_corner_radius_all(4)
	detail_style.set_content_margin_all(8)
	_detail_preview.add_theme_stylebox_override("panel", detail_style)

	var detail_vbox := VBoxContainer.new()
	detail_vbox.add_theme_constant_override("separation", 4)
	_detail_preview.add_child(detail_vbox)

	_detail_name_label = Label.new()
	_detail_name_label.add_theme_font_size_override("font_size", 14)
	_detail_name_label.add_theme_color_override("font_color", Color.WHITE)
	detail_vbox.add_child(_detail_name_label)

	_detail_stats_label = Label.new()
	_detail_stats_label.add_theme_font_size_override("font_size", 11)
	_detail_stats_label.add_theme_color_override("font_color", Color(0.7, 0.7, 0.7))
	detail_vbox.add_child(_detail_stats_label)

	_detail_keywords_label = Label.new()
	_detail_keywords_label.add_theme_font_size_override("font_size", 11)
	_detail_keywords_label.add_theme_color_override("font_color", Color(0.6, 0.8, 1.0))
	_detail_keywords_label.autowrap_mode = TextServer.AUTOWRAP_WORD
	detail_vbox.add_child(_detail_keywords_label)

	_detail_flavor_label = Label.new()
	_detail_flavor_label.add_theme_font_size_override("font_size", 10)
	_detail_flavor_label.add_theme_color_override("font_color", Color(0.5, 0.5, 0.6))
	_detail_flavor_label.autowrap_mode = TextServer.AUTOWRAP_WORD
	_detail_flavor_label.size_flags_vertical = Control.SIZE_EXPAND_FILL
	detail_vbox.add_child(_detail_flavor_label)

	_preview_column.add_child(_detail_preview)

# ===========================================================================
# Preview refresh
# ===========================================================================

func _rebuild_preview_instance() -> void:
	_preview_instance = TCGCardInstance.create_from_definition(_preview_definition, true)

func _refresh_all_previews() -> void:
	_rebuild_preview_instance()

	# Attack stance preview
	if _attack_preview:
		_preview_instance.stance = Constants.Stance.ATTACK
		_attack_preview.update_display(_preview_instance)
		call_deferred("_deferred_update_attack_preview")

	# Defense stance preview
	if _defense_preview:
		_preview_instance.stance = Constants.Stance.DEFENSE
		_defense_preview.update_display(_preview_instance)
		call_deferred("_deferred_update_defense_preview")

	# Hand card preview (attack stance)
	if _hand_preview:
		_preview_instance.stance = Constants.Stance.ATTACK
		_hand_preview.setup(_preview_instance, 0)

	# Detail preview
	_update_detail_preview()

func _deferred_update_attack_preview() -> void:
	if _attack_preview and _preview_instance:
		_preview_instance.stance = Constants.Stance.ATTACK
		_attack_preview.update_display(_preview_instance)

func _deferred_update_defense_preview() -> void:
	if _defense_preview and _preview_instance:
		_preview_instance.stance = Constants.Stance.DEFENSE
		_defense_preview.update_display(_preview_instance)

func _update_detail_preview() -> void:
	if not _detail_name_label:
		return
	_detail_name_label.text = _preview_definition.card_name if _preview_definition.card_name != "" else "Unnamed"

	var guild_name: String = Constants.GUILD_DISPLAY_NAMES.get(_preview_definition.faction, "Unknown")
	var type_name: String = Constants.CardClass.keys()[_preview_definition.card_class]
	var rarity_name: String = Constants.Rarity.keys()[_preview_definition.rarity]
	_detail_stats_label.text = "%s | %s | %s | HP:%d DMG:%d SHD:%d SPD:%d" % [
		guild_name, type_name.capitalize(), rarity_name.capitalize(),
		_preview_definition.hp, _preview_definition.attack,
		_preview_definition.defense, _preview_definition.speed
	]

	if _preview_definition.keywords.size() > 0:
		var kw_strings: PackedStringArray = []
		for kw: StringName in _preview_definition.keywords:
			kw_strings.append(str(kw))
		_detail_keywords_label.text = "Keywords: " + ", ".join(kw_strings)
		_detail_keywords_label.visible = true
	else:
		_detail_keywords_label.text = ""
		_detail_keywords_label.visible = false

	if _preview_definition.flavor_text != "":
		_detail_flavor_label.text = _preview_definition.flavor_text
		_detail_flavor_label.visible = true
	else:
		_detail_flavor_label.text = ""
		_detail_flavor_label.visible = false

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
