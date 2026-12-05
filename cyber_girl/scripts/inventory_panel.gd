## InventoryPanel — SkyUI-style inventory view for the CyberGIRL menu.
## Supports solo mode (browse inventory) and trading mode (dual-panel shop).
class_name InventoryPanel
extends PanelContainer

## Theme context for this screen's text roles. CyberGIRL paints its own cyan palette through
## CyberDeckThemeMgr, so roles are attached with `keep_color`: the role supplies size + outline,
## the palette keeps supplying colour.
const CG_TEXT_CONTEXT: StringName = &"cybergirl"

## Manual model-rotation speed (radians/sec) while Q / E are held in the 3D loadout preview.
const PREVIEW_ROTATE_SPEED: float = 1.6

## The framings the scroll wheel steps the loadout preview through (matches the Character Creator):
## full body, a chest-up portrait, and a tight face close-up. Each parks the camera at height `y`
## (screen-centred, looking straight ahead) and distance `z` from the model.
const ZOOM_VIEWS: Array[Dictionary] = [
	{"label": "Full Body", "y": 0.0,  "z": 3.4},
	{"label": "Portrait",  "y": 0.45, "z": 1.5},
	{"label": "Face",      "y": 0.72, "z": 0.85},
]

## Sentinel filter "category" for the Spells tab. Negative so it never collides with an
## ItemDatabase.Category value (those are 0+, and -1 is the "All" filter). When this is the active
## filter the list is populated from SpellData (equippable spells) instead of InventoryManager items.
const SPELLS_CATEGORY: int = -2

## Sentinel filters for the WEAPON sub-classes (Melee / Ranged / Spell). Like SPELLS_CATEGORY these are
## negative so they never collide with an ItemDatabase.Category. When active the list shows only
## WEAPON-category items whose ItemDatabase.weapon_class_of() matches the chosen sub-class.
const WCLASS_MELEE: int = -3
const WCLASS_RANGED: int = -4
const WCLASS_SPELL: int = -5

## The ItemDatabase.WeaponClass a sub-class sentinel filters to, or WeaponClass.NONE when `cat` isn't a
## weapon sub-class sentinel. (A function, not a const dict, so it doesn't reference another class's enum
## at parse time.)
func _weapon_class_for_filter(cat: int) -> int:
	match cat:
		WCLASS_MELEE:
			return ItemDatabase.WeaponClass.MELEE
		WCLASS_RANGED:
			return ItemDatabase.WeaponClass.RANGED
		WCLASS_SPELL:
			return ItemDatabase.WeaponClass.SPELL
	return ItemDatabase.WeaponClass.NONE

var back_callback: Callable

# --- Solo mode state ---
var _current_category: int = -1  # -1 = all
var _current_sort: String = "name"
var _sort_ascending: bool = true
var _selected_item_id: String = ""
## Transient message (e.g. a dual-wield gate rejection); built lazily by _toast().
var _toast_label: Label = null

# --- Trading mode state ---
var trading_mode: bool = false
var _active_shop_id: String = ""
var _active_shop_name: String = ""
var _active_shop_items: Array = []
var _selected_player_item: Dictionary = {}
var _selected_shop_item: Dictionary = {}
var _shop_stock_tracker: Dictionary = {}

# --- Solo mode nodes ---
var _title_label: Label
var _gold_label: Label
var _filter_buttons: Array[Button] = []
var _sort_buttons: Dictionary = {}
var _item_list_container: VBoxContainer
var _item_scroll: ScrollContainer
var _detail_name: Label
var _detail_category: Label
var _detail_rarity: Label
var _detail_description: RichTextLabel
var _detail_value: Label
var _detail_quantity: Label
var _detail_effect: Label
var _detail_eat_btn: Button
var _detail_equip_btn: Button
var _detail_spell_right_btn: Button
var _detail_spell_left_btn: Button
var _detail_panel: VBoxContainer
var _item_count_label: Label
var _back_btn: Button

# --- 3D loadout preview (solo mode) ---
var _preview_viewport: SubViewport
var _preview_camera: Camera3D
var _preview_model: Node3D
var _preview_title: Label
var _loadout_label: Label
var _zoom_index: int = 0

# --- Trading mode nodes ---
var _solo_content: Control
var _trading_content: Control
var _player_trade_list: VBoxContainer
var _shop_trade_list: VBoxContainer
var _player_gold_label: Label
var _shop_gold_label: Label
var _buy_btn: Button
var _sell_btn: Button
var _trade_price_label: Label
var _trade_header: Label
var _player_detail_name: Label
var _player_detail_info: Label
var _shop_detail_name: Label
var _shop_detail_info: Label
var _trade_msg_label: Label
var _trade_msg_tween: Tween

# --- Active filter highlight tracking ---
var _active_filter_btn: Button

# --- Pooled list rows (see ListPool) ---
# The three item lists reuse their rows across refreshes: a filter/sort click or an
# inventory_changed refresh costs label re-binds, not a teardown + rebuild of ~8 nodes per
# item — the panel's old population path froze the frame once inventories passed ~100 items.
var _item_pool: ListPool
var _shop_pool: ListPool
var _sell_pool: ListPool
## The data currently bound to each pool's rows, by row index. The update_row callbacks read
## these; they are replaced (never mutated in place) on every refresh.
var _solo_rows: Array[Dictionary] = []
var _shop_rows_data: Array[Dictionary] = []
var _sell_rows_data: Array[Dictionary] = []
## Shared row styleboxes — one instance per look, swapped onto rows by reference. The old
## path allocated a fresh StyleBoxFlat per row per refresh (and per row per selection).
var _row_bg_normal: StyleBoxFlat
var _row_bg_selected: StyleBoxFlat
var _row_bg_shop_selected: StyleBoxFlat
var _row_bg_sell_selected: StyleBoxFlat


func _ready() -> void:
	_build_ui()
	_row_bg_normal = _make_row_stylebox(Color(0.1, 0.1, 0.14, 0.6), Color(0.0, 0.0, 0.0, 0.0))
	_row_bg_selected = _make_row_stylebox(Color(0.18, 0.18, 0.28, 0.9), Color(0.4, 0.4, 0.6, 0.8))
	_row_bg_shop_selected = _make_row_stylebox(Color(0.08, 0.12, 0.22, 0.9), Color(0.3, 0.4, 0.7, 0.85))
	_row_bg_sell_selected = _make_row_stylebox(Color(0.07, 0.17, 0.1, 0.9), Color(0.2, 0.55, 0.35, 0.85))
	_item_pool = ListPool.new(_item_list_container, _make_solo_row)
	_shop_pool = ListPool.new(_shop_trade_list, _make_trade_row.bind(true))
	_sell_pool = ListPool.new(_player_trade_list, _make_trade_row.bind(false))
	add_to_group("inventory_panel")
	InventoryManager.inventory_changed.connect(_refresh_list)
	EquipmentMgr.loadout_changed.connect(_on_loadout_changed)
	_refresh_list()
	CyberDeckThemeMgr.theme_changed.connect(_apply_theme)
	_apply_theme()


## One shared row stylebox (all rows use the same corner radius + content margins; only the
## background/border vary per look). A transparent border draws nothing.
func _make_row_stylebox(bg: Color, border: Color) -> StyleBoxFlat:
	var sb: StyleBoxFlat = StyleBoxFlat.new()
	sb.bg_color = bg
	sb.border_color = border
	if border.a > 0.0:
		sb.set_border_width_all(1)
	sb.set_corner_radius_all(3)
	sb.content_margin_left = 4
	sb.content_margin_right = 8
	sb.content_margin_top = 4
	sb.content_margin_bottom = 4
	return sb


func _apply_theme() -> void:
	if _title_label:
		_title_label.add_theme_color_override("font_color", CyberDeckThemeMgr.get_color(&"primary"))
	if _trade_header:
		_trade_header.add_theme_color_override("font_color", CyberDeckThemeMgr.get_color(&"primary"))
	if _preview_title:
		_preview_title.add_theme_color_override("font_color", CyberDeckThemeMgr.get_color(&"primary"))
	for btn: Button in _filter_buttons:
		var is_active: bool = (btn == _active_filter_btn)
		btn.add_theme_color_override("font_color",
			CyberDeckThemeMgr.get_color(&"primary") if is_active else CyberDeckThemeMgr.get_color(&"dim"))


func setup(context: Dictionary) -> void:
	if context.get("mode", "") == "trade":
		open_trading(
			context.get("shop_id", ""),
			context.get("shop_name", ""),
			context.get("shop_items", [])
		)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		_handle_back()
		get_viewport().set_input_as_handled()


func _build_ui() -> void:
	MenuStyle.apply_black_background(self)
	anchors_preset = PRESET_FULL_RECT
	anchor_right = 1.0
	anchor_bottom = 1.0
	# Keep running while the tree is paused (CyberGIRL pauses the game) so the 3D preview can be
	# rotated with Q / E.
	process_mode = Node.PROCESS_MODE_ALWAYS

	# --- Solo content wrapper (a column that fills the panel; the rows below size to fit) ---
	_solo_content = VBoxContainer.new()
	_solo_content.add_theme_constant_override("separation", 10)
	add_child(_solo_content)

	# === HEADER ===
	var header: HBoxContainer = HBoxContainer.new()
	header.add_theme_constant_override("separation", 20)
	_solo_content.add_child(header)

	_title_label = Label.new()
	_title_label.text = "INVENTORY"
	UITextStandard.attach(_title_label, UITextStandard.Role.DISPLAY, {"keep_color": true, "context": CG_TEXT_CONTEXT})
	_title_label.add_theme_color_override("font_color", CyberDeckThemeMgr.get_color(&"primary"))
	_title_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(_title_label)

	_gold_label = Label.new()
	UITextStandard.attach(_gold_label, UITextStandard.Role.TITLE, {"keep_color": true, "context": CG_TEXT_CONTEXT})
	_gold_label.add_theme_color_override("font_color", Color(0.9, 0.8, 0.3))
	_gold_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	header.add_child(_gold_label)

	# === FILTER BAR \u2014 a flow container so the chips wrap to new lines instead of overflowing ===
	var filter_bar: HFlowContainer = HFlowContainer.new()
	filter_bar.add_theme_constant_override("h_separation", 4)
	filter_bar.add_theme_constant_override("v_separation", 4)
	_solo_content.add_child(filter_bar)

	var filter_categories: Array = [
		{"label": "All", "category": -1},
		{"label": "Weapons", "category": ItemDatabase.Category.WEAPON},
		{"label": "Ammo", "category": ItemDatabase.Category.AMMO},
		{"label": "Materials", "category": ItemDatabase.Category.MATERIAL},
		{"label": "Food", "category": ItemDatabase.Category.FOOD},
		{"label": "Herbs", "category": ItemDatabase.Category.HERB},
		{"label": "Datashards", "category": ItemDatabase.Category.DATASHARD},
		{"label": "Consumables", "category": ItemDatabase.Category.CONSUMABLE},
		{"label": "Quest", "category": ItemDatabase.Category.QUEST_ITEM},
		{"label": "Armor", "category": ItemDatabase.Category.ARMOR},
		{"label": "Currency", "category": ItemDatabase.Category.CURRENCY},
		{"label": "Spells", "category": SPELLS_CATEGORY},
	]
	for fc: Dictionary in filter_categories:
		var btn: Button = Button.new()
		btn.text = fc.label
		UITextStandard.attach(btn, UITextStandard.Role.HEADER, {"keep_color": true, "context": CG_TEXT_CONTEXT})
		btn.custom_minimum_size = Vector2(150, 48)
		_style_filter_button(btn, fc.category == _current_category)
		var cat: int = fc.category
		btn.pressed.connect(_on_filter_pressed.bind(cat, btn))
		filter_bar.add_child(btn)
		_filter_buttons.append(btn)
		if fc.category == -1:
			_active_filter_btn = btn

	# === SORT BAR ===
	var sort_bar: HBoxContainer = HBoxContainer.new()
	sort_bar.add_theme_constant_override("separation", 4)
	_solo_content.add_child(sort_bar)

	var sort_label: Label = Label.new()
	sort_label.text = "Sort:"
	UITextStandard.attach(sort_label, UITextStandard.Role.HEADER, {"keep_color": true, "context": CG_TEXT_CONTEXT})
	sort_label.add_theme_color_override("font_color", Color(0.6, 0.6, 0.6))
	sort_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	sort_bar.add_child(sort_label)

	var sort_fields: Array = [
		{"label": "Name", "field": "name"},
		{"label": "Rarity", "field": "rarity"},
		{"label": "Value", "field": "value"},
		{"label": "Qty", "field": "quantity"},
	]
	for sf: Dictionary in sort_fields:
		var btn: Button = Button.new()
		btn.text = sf.label + " \u25B2"
		UITextStandard.attach(btn, UITextStandard.Role.HEADER, {"keep_color": true, "context": CG_TEXT_CONTEXT})
		btn.custom_minimum_size = Vector2(120, 42)
		_style_sort_button(btn)
		var field: String = sf.field
		btn.pressed.connect(_on_sort_pressed.bind(field, btn))
		sort_bar.add_child(btn)
		_sort_buttons[sf.field] = btn

	# === CONTENT SPLIT: item list | detail | 3D loadout preview (fills remaining height) ===
	var content_split: HBoxContainer = HBoxContainer.new()
	content_split.size_flags_vertical = Control.SIZE_EXPAND_FILL
	content_split.add_theme_constant_override("separation", 12)
	_solo_content.add_child(content_split)

	# Left: item list in scroll
	_item_scroll = ScrollContainer.new()
	_item_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_item_scroll.size_flags_stretch_ratio = 1.5
	_item_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	content_split.add_child(_item_scroll)

	_item_list_container = VBoxContainer.new()
	_item_list_container.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_item_list_container.add_theme_constant_override("separation", 2)
	_item_scroll.add_child(_item_list_container)

	# Middle: detail panel
	var detail_scroll: ScrollContainer = ScrollContainer.new()
	detail_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	detail_scroll.size_flags_stretch_ratio = 1.2
	detail_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	content_split.add_child(detail_scroll)

	_detail_panel = VBoxContainer.new()
	_detail_panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_detail_panel.add_theme_constant_override("separation", 8)
	detail_scroll.add_child(_detail_panel)

	_detail_name = Label.new()
	UITextStandard.attach(_detail_name, UITextStandard.Role.TITLE, {"keep_color": true, "context": CG_TEXT_CONTEXT})
	_detail_name.text = "Select an item"
	_detail_name.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_detail_panel.add_child(_detail_name)

	_detail_category = Label.new()
	UITextStandard.attach(_detail_category, UITextStandard.Role.HEADER, {"keep_color": true, "context": CG_TEXT_CONTEXT})
	_detail_category.add_theme_color_override("font_color", Color(0.6, 0.6, 0.6))
	_detail_panel.add_child(_detail_category)

	_detail_rarity = Label.new()
	UITextStandard.attach(_detail_rarity, UITextStandard.Role.HEADER, {"keep_color": true, "context": CG_TEXT_CONTEXT})
	_detail_panel.add_child(_detail_rarity)

	_detail_panel.add_child(HSeparator.new())

	_detail_description = RichTextLabel.new()
	_detail_description.bbcode_enabled = false
	_detail_description.fit_content = true
	_detail_description.scroll_active = false
	_detail_description.custom_minimum_size = Vector2(0, 110)
	UITextStandard.attach(_detail_description, UITextStandard.Role.HEADER, {"keep_color": true, "context": CG_TEXT_CONTEXT})
	_detail_description.add_theme_color_override("default_color", Color(0.8, 0.8, 0.85))
	_detail_panel.add_child(_detail_description)

	_detail_value = Label.new()
	UITextStandard.attach(_detail_value, UITextStandard.Role.HEADER, {"keep_color": true, "context": CG_TEXT_CONTEXT})
	_detail_value.add_theme_color_override("font_color", Color(0.9, 0.8, 0.3))
	_detail_panel.add_child(_detail_value)

	_detail_quantity = Label.new()
	UITextStandard.attach(_detail_quantity, UITextStandard.Role.HEADER, {"keep_color": true, "context": CG_TEXT_CONTEXT})
	_detail_quantity.add_theme_color_override("font_color", Color(0.7, 0.7, 0.7))
	_detail_panel.add_child(_detail_quantity)

	# Food/herb effect summary + Eat button (only meaningful for edible items).
	_detail_effect = Label.new()
	UITextStandard.attach(_detail_effect, UITextStandard.Role.HEADER, {"keep_color": true, "context": CG_TEXT_CONTEXT})
	_detail_effect.add_theme_color_override("font_color", Color(0.5, 0.85, 0.55))
	_detail_effect.visible = false
	_detail_panel.add_child(_detail_effect)

	_detail_eat_btn = Button.new()
	_detail_eat_btn.text = "Eat"
	MenuStyle.style_menu_button(_detail_eat_btn, 22, 180, 52)
	_detail_eat_btn.visible = false
	_detail_eat_btn.pressed.connect(_on_eat_pressed)
	_detail_panel.add_child(_detail_eat_btn)

	# Equip / Unequip button (only for wearable equipment) \u2014 toggles EquipmentMgr.
	_detail_equip_btn = Button.new()
	_detail_equip_btn.text = "Equip"
	MenuStyle.style_menu_button(_detail_equip_btn, 22, 180, 52)
	_detail_equip_btn.visible = false
	_detail_equip_btn.pressed.connect(_on_equip_pressed)
	_detail_panel.add_child(_detail_equip_btn)

	# Spell hand-equip buttons (only for spells) — a spell can go into either hand, so equip into the
	# right or left hand independently. In the world, LEFT mouse casts the right-hand (primary) spell and
	# RIGHT mouse casts the left-hand (off-hand) spell.
	_detail_spell_right_btn = Button.new()
	_detail_spell_right_btn.text = "Equip Right Hand"
	MenuStyle.style_menu_button(_detail_spell_right_btn, 22, 220, 52)
	_detail_spell_right_btn.visible = false
	_detail_spell_right_btn.pressed.connect(func() -> void: _equip_hand(_selected_item_id, true))
	_detail_panel.add_child(_detail_spell_right_btn)

	_detail_spell_left_btn = Button.new()
	_detail_spell_left_btn.text = "Equip Left Hand"
	MenuStyle.style_menu_button(_detail_spell_left_btn, 22, 220, 52)
	_detail_spell_left_btn.visible = false
	_detail_spell_left_btn.pressed.connect(func() -> void: _equip_hand(_selected_item_id, false))
	_detail_panel.add_child(_detail_spell_left_btn)

	# Right: live 3D preview of the player wearing the current loadout.
	content_split.add_child(_build_player_preview())

	# === FOOTER ===
	var footer: HBoxContainer = HBoxContainer.new()
	footer.add_theme_constant_override("separation", 20)
	_solo_content.add_child(footer)

	_item_count_label = Label.new()
	UITextStandard.attach(_item_count_label, UITextStandard.Role.HEADER, {"keep_color": true, "context": CG_TEXT_CONTEXT})
	_item_count_label.add_theme_color_override("font_color", UITextStandard.COLOR_MUTED)
	_item_count_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_item_count_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	footer.add_child(_item_count_label)

	_back_btn = Button.new()
	_back_btn.text = "Back"
	MenuStyle.style_menu_button(_back_btn, 22, 180, 52)
	_back_btn.pressed.connect(_on_back_pressed)
	footer.add_child(_back_btn)

	# === TRADING CONTENT (hidden by default) ===
	_build_trading_ui()

	# Wrap the solo content in a padded margin that fills the whole panel, so it stays contained
	# and responsive no matter the panel size (the cause of the old cropping).
	var margin: MarginContainer = MarginContainer.new()
	margin.set_anchors_and_offsets_preset(PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 32)
	margin.add_theme_constant_override("margin_right", 32)
	margin.add_theme_constant_override("margin_top", 20)
	margin.add_theme_constant_override("margin_bottom", 20)
	remove_child(_solo_content)
	margin.add_child(_solo_content)
	add_child(margin)


## Builds the right-hand column: a framed SubViewport rendering the player humanoid wearing the
## current equipment loadout, plus a small equipped-slots summary. Mirrors the build-palette
## thumbnail setup (own World3D + ambient + directional light) so the toon model reads clearly.
func _build_player_preview() -> Control:
	var col: VBoxContainer = VBoxContainer.new()
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	col.size_flags_stretch_ratio = 1.0
	col.add_theme_constant_override("separation", 6)

	_preview_title = Label.new()
	_preview_title.text = "LOADOUT"
	UITextStandard.attach(_preview_title, UITextStandard.Role.SUBTITLE, {"keep_color": true, "context": CG_TEXT_CONTEXT})
	_preview_title.add_theme_color_override("font_color", CyberDeckThemeMgr.get_color(&"primary"))
	_preview_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	col.add_child(_preview_title)

	var frame: PanelContainer = PanelContainer.new()
	frame.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	frame.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var frame_style: StyleBoxFlat = StyleBoxFlat.new()
	frame_style.bg_color = Color(0.04, 0.05, 0.08, 0.95)
	frame_style.border_color = Color(0.3, 0.35, 0.5, 0.8)
	frame_style.set_border_width_all(1)
	frame_style.set_corner_radius_all(4)
	frame.add_theme_stylebox_override("panel", frame_style)
	col.add_child(frame)

	var svc: SubViewportContainer = SubViewportContainer.new()
	svc.stretch = true
	svc.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	svc.size_flags_vertical = Control.SIZE_EXPAND_FILL
	svc.custom_minimum_size = Vector2(200, 300)
	# Let the scroll wheel fall through the 3D viewport to the frame, which drives the zoom.
	svc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	frame.add_child(svc)
	frame.gui_input.connect(_on_preview_gui_input)

	_preview_viewport = SubViewport.new()
	_preview_viewport.own_world_3d = true
	_preview_viewport.transparent_bg = true
	_preview_viewport.render_target_update_mode = SubViewport.UPDATE_WHEN_VISIBLE
	_preview_viewport.msaa_3d = Viewport.MSAA_2X
	svc.add_child(_preview_viewport)

	var env: WorldEnvironment = WorldEnvironment.new()
	var environment: Environment = Environment.new()
	environment.background_mode = Environment.BG_CLEAR_COLOR
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color(0.55, 0.55, 0.62)
	environment.ambient_light_energy = 1.0
	env.environment = environment
	_preview_viewport.add_child(env)

	var light: DirectionalLight3D = DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-40.0, 35.0, 0.0)
	light.light_energy = 1.2
	_preview_viewport.add_child(light)

	var cam: Camera3D = Camera3D.new()
	cam.fov = 45.0
	cam.current = true
	_preview_viewport.add_child(cam)
	_preview_camera = cam
	_apply_zoom()  # park at the current framing (full body by default)

	_preview_model = Node3D.new()
	_preview_model.name = "PreviewModel"
	PlayerAvatar.build_player(_preview_model)  # the chosen character (GLB), or the humanoid fallback
	# Face the camera (which sits on +Z): the shared character art's front is its +Z, so no spin needed.
	_preview_model.rotation.y = 0.0
	_preview_viewport.add_child(_preview_model)
	PlayerAvatar.apply_loadout(_preview_model, EquipmentMgr.get_equipped(), EquipmentMgr.get_palettes())

	# Equipped-slots summary under the preview.
	_loadout_label = Label.new()
	UITextStandard.attach(_loadout_label, UITextStandard.Role.BODY, {"keep_color": true, "context": CG_TEXT_CONTEXT})
	_loadout_label.add_theme_color_override("font_color", Color(0.7, 0.75, 0.85))
	_loadout_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_loadout_label.custom_minimum_size = Vector2(0, 48)
	col.add_child(_loadout_label)
	_update_loadout_label()

	return col


func _build_trading_ui() -> void:
	_trading_content = VBoxContainer.new()
	_trading_content.visible = false
	_trading_content.anchors_preset = PRESET_FULL_RECT
	_trading_content.anchor_right = 1.0
	_trading_content.anchor_bottom = 1.0
	add_child(_trading_content)

	# Header
	_trade_header = Label.new()
	_trade_header.text = "TRADING"
	UITextStandard.attach(_trade_header, UITextStandard.Role.DISPLAY, {"keep_color": true, "context": CG_TEXT_CONTEXT})
	_trade_header.add_theme_color_override("font_color", CyberDeckThemeMgr.get_color(&"primary"))
	_trade_header.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_trading_content.add_child(_trade_header)

	# Dual panel split
	var trade_split: HBoxContainer = HBoxContainer.new()
	trade_split.size_flags_vertical = Control.SIZE_EXPAND_FILL
	trade_split.add_theme_constant_override("separation", 20)
	_trading_content.add_child(trade_split)

	# Player side
	var player_side: VBoxContainer = VBoxContainer.new()
	player_side.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	trade_split.add_child(player_side)

	var player_label: Label = Label.new()
	player_label.text = "YOUR INVENTORY"
	UITextStandard.attach(player_label, UITextStandard.Role.TITLE, {"keep_color": true, "context": CG_TEXT_CONTEXT})
	player_label.add_theme_color_override("font_color", Color(0.3, 0.8, 0.3))
	player_side.add_child(player_label)

	_player_gold_label = Label.new()
	UITextStandard.attach(_player_gold_label, UITextStandard.Role.TITLE, {"keep_color": true, "context": CG_TEXT_CONTEXT})
	_player_gold_label.add_theme_color_override("font_color", Color(0.9, 0.8, 0.3))
	player_side.add_child(_player_gold_label)

	var player_scroll: ScrollContainer = ScrollContainer.new()
	player_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	player_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	player_side.add_child(player_scroll)

	_player_trade_list = VBoxContainer.new()
	_player_trade_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_player_trade_list.add_theme_constant_override("separation", 2)
	player_scroll.add_child(_player_trade_list)

	# Player detail area (below list)
	var player_detail_bg: PanelContainer = PanelContainer.new()
	var player_detail_style: StyleBoxFlat = StyleBoxFlat.new()
	player_detail_style.bg_color = Color(0.08, 0.14, 0.1, 0.85)
	player_detail_style.set_corner_radius_all(3)
	player_detail_style.content_margin_left = 8
	player_detail_style.content_margin_right = 8
	player_detail_style.content_margin_top = 6
	player_detail_style.content_margin_bottom = 6
	player_detail_bg.add_theme_stylebox_override("panel", player_detail_style)
	player_detail_bg.visible = false
	player_side.add_child(player_detail_bg)

	var player_detail_vbox: VBoxContainer = VBoxContainer.new()
	player_detail_vbox.add_theme_constant_override("separation", 3)
	player_detail_bg.add_child(player_detail_vbox)

	_player_detail_name = Label.new()
	UITextStandard.attach(_player_detail_name, UITextStandard.Role.SUBTITLE, {"keep_color": true, "context": CG_TEXT_CONTEXT})
	_player_detail_name.add_theme_color_override("font_color", Color(0.9, 0.95, 0.9))
	player_detail_vbox.add_child(_player_detail_name)

	_player_detail_info = Label.new()
	UITextStandard.attach(_player_detail_info, UITextStandard.Role.HEADER, {"keep_color": true, "context": CG_TEXT_CONTEXT})
	_player_detail_info.add_theme_color_override("font_color", Color(0.85, 0.75, 0.3))
	player_detail_vbox.add_child(_player_detail_info)

	# Store a reference via metadata so we can show/hide it
	_player_trade_list.set_meta("detail_panel", player_detail_bg)

	# Shop side
	var shop_side: VBoxContainer = VBoxContainer.new()
	shop_side.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	trade_split.add_child(shop_side)

	var shop_label: Label = Label.new()
	shop_label.text = "SHOP"
	UITextStandard.attach(shop_label, UITextStandard.Role.TITLE, {"keep_color": true, "context": CG_TEXT_CONTEXT})
	shop_label.add_theme_color_override("font_color", Color(0.3, 0.5, 0.9))
	shop_side.add_child(shop_label)

	_shop_gold_label = Label.new()
	UITextStandard.attach(_shop_gold_label, UITextStandard.Role.TITLE, {"keep_color": true, "context": CG_TEXT_CONTEXT})
	_shop_gold_label.add_theme_color_override("font_color", Color(0.6, 0.6, 0.6))
	_shop_gold_label.text = "SHOP"
	shop_side.add_child(_shop_gold_label)

	var shop_scroll: ScrollContainer = ScrollContainer.new()
	shop_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	shop_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	shop_side.add_child(shop_scroll)

	_shop_trade_list = VBoxContainer.new()
	_shop_trade_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_shop_trade_list.add_theme_constant_override("separation", 2)
	shop_scroll.add_child(_shop_trade_list)

	# Shop detail area (below list)
	var shop_detail_bg: PanelContainer = PanelContainer.new()
	var shop_detail_style: StyleBoxFlat = StyleBoxFlat.new()
	shop_detail_style.bg_color = Color(0.06, 0.1, 0.2, 0.85)
	shop_detail_style.set_corner_radius_all(3)
	shop_detail_style.content_margin_left = 8
	shop_detail_style.content_margin_right = 8
	shop_detail_style.content_margin_top = 6
	shop_detail_style.content_margin_bottom = 6
	shop_detail_bg.add_theme_stylebox_override("panel", shop_detail_style)
	shop_detail_bg.visible = false
	shop_side.add_child(shop_detail_bg)

	var shop_detail_vbox: VBoxContainer = VBoxContainer.new()
	shop_detail_vbox.add_theme_constant_override("separation", 3)
	shop_detail_bg.add_child(shop_detail_vbox)

	_shop_detail_name = Label.new()
	UITextStandard.attach(_shop_detail_name, UITextStandard.Role.SUBTITLE, {"keep_color": true, "context": CG_TEXT_CONTEXT})
	_shop_detail_name.add_theme_color_override("font_color", Color(0.9, 0.92, 1.0))
	shop_detail_vbox.add_child(_shop_detail_name)

	_shop_detail_info = Label.new()
	UITextStandard.attach(_shop_detail_info, UITextStandard.Role.HEADER, {"keep_color": true, "context": CG_TEXT_CONTEXT})
	_shop_detail_info.add_theme_color_override("font_color", Color(0.85, 0.75, 0.3))
	shop_detail_vbox.add_child(_shop_detail_info)

	_shop_trade_list.set_meta("detail_panel", shop_detail_bg)

	# Trade action bar
	var action_bar: HBoxContainer = HBoxContainer.new()
	action_bar.alignment = BoxContainer.ALIGNMENT_CENTER
	action_bar.add_theme_constant_override("separation", 20)
	_trading_content.add_child(action_bar)

	_sell_btn = Button.new()
	_sell_btn.text = "Sell \u2192"
	_sell_btn.disabled = true
	MenuStyle.style_menu_button(_sell_btn, 36, 270, 90)
	_sell_btn.pressed.connect(_on_sell_pressed)
	action_bar.add_child(_sell_btn)

	_trade_msg_label = Label.new()
	_trade_msg_label.text = ""
	UITextStandard.attach(_trade_msg_label, UITextStandard.Role.TITLE, {"keep_color": true, "context": CG_TEXT_CONTEXT})
	_trade_msg_label.add_theme_color_override("font_color", Color(0.9, 0.85, 0.4))
	_trade_msg_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_trade_msg_label.custom_minimum_size = Vector2(495, 0)
	_trade_msg_label.visible = false
	action_bar.add_child(_trade_msg_label)

	# Keep _trade_price_label as a no-op placeholder so existing references don't break
	_trade_price_label = _trade_msg_label

	_buy_btn = Button.new()
	_buy_btn.text = "\u2190 Buy"
	_buy_btn.disabled = true
	MenuStyle.style_menu_button(_buy_btn, 36, 270, 90)
	_buy_btn.pressed.connect(_on_buy_pressed)
	action_bar.add_child(_buy_btn)

	# Trade back button
	var trade_footer: HBoxContainer = HBoxContainer.new()
	trade_footer.alignment = BoxContainer.ALIGNMENT_END
	_trading_content.add_child(trade_footer)

	var trade_back: Button = Button.new()
	trade_back.text = "Close Trade"
	MenuStyle.style_menu_button(trade_back, 36, 315, 81)
	trade_back.pressed.connect(close_trading)
	trade_footer.add_child(trade_back)


# ---------------------------------------------------------------------------
# Refresh / populate
# ---------------------------------------------------------------------------

func _refresh_list() -> void:
	if trading_mode:
		_refresh_trading()
		return
	if _current_category == SPELLS_CATEGORY:
		_refresh_spell_list()
		return
	var items: Array[Dictionary]
	if _current_category == WCLASS_MELEE or _current_category == WCLASS_RANGED or _current_category == WCLASS_SPELL:
		# Weapon sub-class tab: start from all WEAPON items, then keep the matching sub-class.
		var wclass: int = _weapon_class_for_filter(_current_category)
		items = InventoryManager.get_items_filtered(ItemDatabase.Category.WEAPON, _current_sort, _sort_ascending)
		items = items.filter(func(item: Dictionary) -> bool:
			return int(item.get("weapon_class", ItemDatabase.WeaponClass.NONE)) == wclass
		)
	else:
		items = InventoryManager.get_items_filtered(_current_category, _current_sort, _sort_ascending)
	_solo_rows = items
	_item_pool.populate(items.size(), _update_item_row)
	_update_item_count(items.size())
	_gold_label.text = "Gold: %d" % InventoryManager.get_gold()

	if not _selected_item_id.is_empty():
		_update_detail_panel(_selected_item_id)


## Populates the list with the equippable overworld spells (SpellData) for the Spells tab. Mirrors the
## item-list layout so selection / detail / the 3D preview all work unchanged.
func _refresh_spell_list() -> void:
	var spells: Array[Dictionary] = []
	for spell_id: String in SpellData.all_ids():
		spells.append({"id": spell_id})
	_solo_rows = spells
	_item_pool.populate(spells.size(), _update_spell_row)
	_update_item_count(spells.size())
	_gold_label.text = "Gold: %d" % InventoryManager.get_gold()
	if not _selected_item_id.is_empty():
		_update_detail_panel(_selected_item_id)


## Re-binds one pooled row to the spell at `index` in _solo_rows (the Spells tab layout:
## rarity bar + name + equipped-hand tag; the item-only columns and the star hide).
func _update_spell_row(row: Control, index: int) -> void:
	var spell_id: String = _solo_rows[index].id
	var spell: Dictionary = SpellData.get_spell(spell_id)
	var rarity: int = int(spell.get("rarity", ItemDatabase.Rarity.COMMON))
	var rarity_color: Color = ItemDatabase.get_rarity_color(rarity)
	var refs: Dictionary = row.get_meta(&"refs")
	row.set_meta(&"item_id", spell_id)
	(refs[&"rarity"] as ColorRect).color = rarity_color
	var name_label: Label = refs[&"name"]
	name_label.text = SpellData.get_display_name(spell_id)
	name_label.add_theme_color_override("font_color", rarity_color)
	# The shared info column wears the equipped-hand tag ("Left Hand" / "L + R" / "").
	var info_label: Label = refs[&"info"]
	info_label.text = _spell_hand_tag(spell_id)
	info_label.add_theme_color_override("font_color", Color(0.5, 0.7, 0.9))
	info_label.custom_minimum_size = Vector2(170, 0)
	info_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	# Spell rows never had qty/value/star columns — hide (not blank) so they take no space
	# and the hand tag stays flush right.
	(refs[&"qty"] as Label).visible = false
	(refs[&"val"] as Label).visible = false
	(refs[&"fav"] as Button).visible = false
	row.add_theme_stylebox_override("panel",
		_row_bg_selected if spell_id == _selected_item_id else _row_bg_normal)


## The "Left Hand" / "Right Hand" / "L + R" tag for a spell, or "" when it isn't equipped in either hand.
func _spell_hand_tag(spell_id: String) -> String:
	var in_left: bool = EquipmentMgr.equipped_in_slot(EquipmentData.Slot.SPELL_LEFT) == spell_id
	var in_right: bool = EquipmentMgr.equipped_in_slot(EquipmentData.Slot.SPELL_RIGHT) == spell_id
	if in_left and in_right:
		return "L + R"
	if in_left:
		return "Left Hand"
	if in_right:
		return "Right Hand"
	return ""


## Builds one blank pooled row for the solo list (items and spells share the layout: rarity
## bar + name + info column + qty + value + favorite star). Nodes are created and signals
## connected exactly ONCE per pooled row; _update_item_row / _update_spell_row re-bind the
## content, reading per-row identity from the &"item_id" metadata.
func _make_solo_row() -> Control:
	var row: PanelContainer = PanelContainer.new()
	row.custom_minimum_size = Vector2(0, 81)
	row.add_theme_stylebox_override("panel", _row_bg_normal)

	var hbox: HBoxContainer = HBoxContainer.new()
	hbox.add_theme_constant_override("separation", 8)
	row.add_child(hbox)

	var rarity_bar: ColorRect = ColorRect.new()
	rarity_bar.custom_minimum_size = Vector2(9, 0)
	rarity_bar.size_flags_vertical = Control.SIZE_EXPAND_FILL
	hbox.add_child(rarity_bar)

	var name_label: Label = Label.new()
	UITextStandard.attach(name_label, UITextStandard.Role.SUBTITLE, {"keep_color": true, "context": CG_TEXT_CONTEXT})
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hbox.add_child(name_label)

	# Item category on the items tabs; the equipped-hand tag on the Spells tab.
	var info_label: Label = Label.new()
	UITextStandard.attach(info_label, UITextStandard.Role.HEADER, {"keep_color": true, "context": CG_TEXT_CONTEXT})
	hbox.add_child(info_label)

	var qty_label: Label = Label.new()
	UITextStandard.attach(qty_label, UITextStandard.Role.SUBTITLE, {"keep_color": true, "context": CG_TEXT_CONTEXT})
	qty_label.add_theme_color_override("font_color", Color(0.7, 0.7, 0.7))
	qty_label.custom_minimum_size = Vector2(90, 0)
	qty_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	hbox.add_child(qty_label)

	var val_label: Label = Label.new()
	UITextStandard.attach(val_label, UITextStandard.Role.HEADER, {"keep_color": true, "context": CG_TEXT_CONTEXT})
	val_label.add_theme_color_override("font_color", Color(0.7, 0.65, 0.4))
	val_label.custom_minimum_size = Vector2(113, 0)
	val_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	hbox.add_child(val_label)

	# Favorite (★) toggle — stars the item for the overworld Q quick-equip popup (InventoryManager owns
	# the list + persistence). The Button consumes its own clicks, so starring never selects/equips the row.
	var fav_btn: Button = Button.new()
	fav_btn.toggle_mode = true
	fav_btn.focus_mode = Control.FOCUS_NONE
	fav_btn.custom_minimum_size = Vector2(48, 0)
	UITextStandard.attach(fav_btn, UITextStandard.Role.SUBTITLE, {"keep_color": true, "context": CG_TEXT_CONTEXT})
	fav_btn.add_theme_color_override("font_color", Color(0.95, 0.85, 0.3))
	fav_btn.tooltip_text = "Favorite (Q quick-equip)"
	fav_btn.toggled.connect(_on_fav_toggled.bind(fav_btn))
	hbox.add_child(fav_btn)

	row.set_meta(&"refs", {
		&"rarity": rarity_bar,
		&"name": name_label,
		&"info": info_label,
		&"qty": qty_label,
		&"val": val_label,
		&"fav": fav_btn,
	})
	row.gui_input.connect(_on_solo_row_input.bind(row))
	return row


## Re-binds one pooled row to the item at `index` in _solo_rows.
func _update_item_row(row: Control, index: int) -> void:
	var item: Dictionary = _solo_rows[index]
	var item_id: String = item.id
	var rarity_color: Color = ItemDatabase.get_rarity_color(item.rarity)
	var refs: Dictionary = row.get_meta(&"refs")
	row.set_meta(&"item_id", item_id)
	(refs[&"rarity"] as ColorRect).color = rarity_color
	var name_label: Label = refs[&"name"]
	name_label.text = item.name
	name_label.add_theme_color_override("font_color", rarity_color)
	var info_label: Label = refs[&"info"]
	info_label.text = ItemDatabase.CATEGORY_NAMES.get(item.category, "")
	info_label.add_theme_color_override("font_color", UITextStandard.COLOR_MUTED)
	info_label.custom_minimum_size = Vector2(180, 0)
	info_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	var qty_label: Label = refs[&"qty"]
	qty_label.visible = true
	qty_label.text = "x%d" % item.quantity if item.get("stackable", false) and item.quantity > 1 else ""
	var val_label: Label = refs[&"val"]
	val_label.visible = true
	val_label.text = "%dg" % item.value if item.value > 0 else ""
	var fav_btn: Button = refs[&"fav"]
	fav_btn.visible = true
	fav_btn.set_meta(&"item_id", item_id)
	var starred: bool = InventoryManager.is_favorite(item_id)
	fav_btn.set_pressed_no_signal(starred)
	fav_btn.text = "★" if starred else "☆"
	row.add_theme_stylebox_override("panel",
		_row_bg_selected if item_id == _selected_item_id else _row_bg_normal)


## Row click: single-click selects (shows the detail panel); DOUBLE-click equips an item —
## double-LEFT to the MAIN hand, double-RIGHT to the OFF hand (perk-gated for weapons; a
## toast fires on a gated refusal). Spell rows select on any left click, like before.
func _on_solo_row_input(event: InputEvent, row: PanelContainer) -> void:
	if not (event is InputEventMouseButton and event.pressed):
		return
	var item_id: String = str(row.get_meta(&"item_id", ""))
	if item_id.is_empty():
		return
	var is_spell: bool = SpellData.is_spell(item_id)
	if event.button_index == MOUSE_BUTTON_LEFT:
		if event.double_click and not is_spell:
			_equip_hand(item_id, true)
		else:
			_on_item_selected(item_id, row)
	elif event.button_index == MOUSE_BUTTON_RIGHT and event.double_click and not is_spell:
		_equip_hand(item_id, false)


## The pooled fav star's one-time handler; the row it currently represents travels in the
## button's &"item_id" metadata (re-set on every bind).
func _on_fav_toggled(on: bool, btn: Button) -> void:
	var item_id: String = str(btn.get_meta(&"item_id", ""))
	if item_id.is_empty():
		return
	InventoryManager.toggle_favorite(item_id)
	btn.text = "★" if on else "☆"


func _highlight_row(row: PanelContainer) -> void:
	row.add_theme_stylebox_override("panel", _row_bg_selected)


func _update_item_count(count: int) -> void:
	_item_count_label.text = "Showing %d item%s" % [count, "" if count == 1 else "s"]


func _update_detail_panel(item_id: String) -> void:
	# Spells are not ItemDatabase items — they get their own detail layout (and hand-equip buttons).
	if SpellData.is_spell(item_id):
		_update_spell_detail(item_id)
		return
	var item: Dictionary = ItemDatabase.get_item(item_id)
	if item.is_empty():
		_detail_name.text = "Select an item"
		_detail_category.text = ""
		_detail_rarity.text = ""
		_detail_description.text = ""
		_detail_value.text = ""
		_detail_quantity.text = ""
		_detail_effect.visible = false
		_detail_eat_btn.visible = false
		_detail_equip_btn.visible = false
		_detail_spell_right_btn.visible = false
		_detail_spell_left_btn.visible = false
		return

	var rarity_color: Color = ItemDatabase.get_rarity_color(item.rarity)
	_detail_name.text = item.name
	_detail_name.add_theme_color_override("font_color", rarity_color)
	_detail_category.text = ItemDatabase.CATEGORY_NAMES.get(item.category, "Unknown")

	var rarity_names: Array[String] = ["Common", "Uncommon", "Rare", "Epic", "Legendary"]
	var rarity_idx: int = int(item.rarity)
	_detail_rarity.text = rarity_names[rarity_idx] if rarity_idx < rarity_names.size() else "Unknown"
	_detail_rarity.add_theme_color_override("font_color", rarity_color)

	_detail_description.text = item.description
	_detail_value.text = "Value: %d gold" % item.value if item.value > 0 else "Value: Not sellable"
	var owned: int = InventoryManager.get_quantity(item_id)
	_detail_quantity.text = "Owned: %d" % owned

	# Edible items (FOOD or HERB) can be eaten: food restores health, herbs/infused meals
	# also grant an effect. Summarise that and offer the Eat button when one is in stock.
	var category: int = item.get("category", -1)
	var edible: bool = category == ItemDatabase.Category.FOOD or category == ItemDatabase.Category.HERB
	if edible:
		var parts: Array[String] = []
		var health: int = int(item.get("food_health", 0))
		if health > 0:
			parts.append("Restores %d HP" % health)
		var effect_id: String = item.get("herb_effect", "")
		if not effect_id.is_empty():
			var effect_label: String = ItemDatabase.HERB_EFFECTS.get(effect_id, {}).get("label", effect_id.capitalize())
			parts.append("Grants %s" % effect_label)
		_detail_effect.text = "  •  ".join(parts) if not parts.is_empty() else ""
		_detail_effect.visible = not parts.is_empty()
		_detail_eat_btn.visible = true
		_detail_eat_btn.disabled = owned < 1
	else:
		_detail_effect.visible = false
		_detail_eat_btn.visible = false

	# Weapons show per-HAND equip buttons (choose main / off hand — the off-hand + 2H single-wield are
	# perk-gated). Other wearables show the single Equip/Unequip. Non-equipment shows neither.
	if EquipmentData.is_weapon(item_id):
		_detail_equip_btn.visible = false
		var in_right: bool = EquipmentMgr.equipped_in_slot(EquipmentData.Slot.WEAPON) == item_id \
			or EquipmentMgr.equipped_in_slot(EquipmentData.Slot.TWO_HANDED) == item_id
		var in_left: bool = EquipmentMgr.equipped_in_slot(EquipmentData.Slot.OFFHAND) == item_id
		_detail_spell_right_btn.visible = true
		_detail_spell_left_btn.visible = true
		_detail_spell_right_btn.text = "Unequip Main Hand" if in_right else "Equip Main Hand"
		_detail_spell_left_btn.text = "Unequip Off Hand" if in_left else "Equip Off Hand"
	elif EquipmentData.is_equipment(item_id):
		_detail_equip_btn.visible = true
		_detail_equip_btn.text = "Unequip" if EquipmentMgr.is_equipped(item_id) else "Equip"
		_detail_spell_right_btn.visible = false
		_detail_spell_left_btn.visible = false
	else:
		_detail_equip_btn.visible = false
		_detail_spell_right_btn.visible = false
		_detail_spell_left_btn.visible = false


## Detail layout for a selected spell: name / rarity / description, its magic cost + duration, and the
## two hand-equip buttons (label reflecting whether this spell is in that hand). Hides the item-only rows.
func _update_spell_detail(spell_id: String) -> void:
	var spell: Dictionary = SpellData.get_spell(spell_id)
	var rarity: int = int(spell.get("rarity", ItemDatabase.Rarity.COMMON))
	var rarity_color: Color = ItemDatabase.get_rarity_color(rarity)

	_detail_name.text = SpellData.get_display_name(spell_id)
	_detail_name.add_theme_color_override("font_color", rarity_color)
	_detail_category.text = "Spell"

	var rarity_names: Array[String] = ["Common", "Uncommon", "Rare", "Epic", "Legendary"]
	_detail_rarity.text = rarity_names[rarity] if rarity < rarity_names.size() else "Unknown"
	_detail_rarity.add_theme_color_override("font_color", rarity_color)

	_detail_description.text = String(spell.get("description", ""))
	_detail_value.text = "Magic cost: %d" % SpellData.get_magic_cost(spell_id)
	_detail_quantity.text = "Duration: %ds" % int(SpellData.get_duration(spell_id))

	_detail_effect.visible = false
	_detail_eat_btn.visible = false
	_detail_equip_btn.visible = false

	# Hand-equip buttons: label toggles to Unequip when this spell is in that hand.
	var in_right: bool = EquipmentMgr.equipped_in_slot(EquipmentData.Slot.SPELL_RIGHT) == spell_id
	var in_left: bool = EquipmentMgr.equipped_in_slot(EquipmentData.Slot.SPELL_LEFT) == spell_id
	_detail_spell_right_btn.visible = true
	_detail_spell_left_btn.visible = true
	_detail_spell_right_btn.text = "Unequip Right Hand" if in_right else "Equip Right Hand"
	_detail_spell_left_btn.text = "Unequip Left Hand" if in_left else "Equip Left Hand"


# ---------------------------------------------------------------------------
# Filter / sort handlers
# ---------------------------------------------------------------------------

func _on_filter_pressed(category: int, btn: Button) -> void:
	_current_category = category
	if _active_filter_btn:
		_style_filter_button(_active_filter_btn, false)
	_style_filter_button(btn, true)
	_active_filter_btn = btn
	_refresh_list()


func _on_sort_pressed(sort_field: String, _btn: Button) -> void:
	if _current_sort == sort_field:
		_sort_ascending = not _sort_ascending
	else:
		_current_sort = sort_field
		_sort_ascending = true

	# Update sort button labels
	for field: String in _sort_buttons:
		var s_btn: Button = _sort_buttons[field]
		var base: String = s_btn.text.split(" ")[0]
		if field == _current_sort:
			s_btn.text = base + (" \u25B2" if _sort_ascending else " \u25BC")
		else:
			s_btn.text = base + " \u25B2"

	_refresh_list()


func _on_item_selected(item_id: String, row: PanelContainer) -> void:
	_selected_item_id = item_id
	# Reset every row to the shared normal box (reference swap, no allocation), then highlight.
	for child: Node in _item_list_container.get_children():
		if child is PanelContainer:
			child.add_theme_stylebox_override("panel", _row_bg_normal)
	_highlight_row(row)
	_update_detail_panel(item_id)


func _on_eat_pressed() -> void:
	if _selected_item_id.is_empty():
		return
	# PlayerVitals consumes one from the inventory and applies health + any herb effect;
	# its inventory_changed fan-out refreshes the list, and we re-render the detail panel.
	if PlayerVitals.eat(_selected_item_id):
		_update_detail_panel(_selected_item_id)


## Equips or unequips the selected wearable. EquipmentMgr.loadout_changed fans back to
## _on_loadout_changed, which re-skins the preview and refreshes the button + summary.
func _on_equip_pressed() -> void:
	_equip_or_toggle(_selected_item_id)


## Equips `item_id`, or unequips it if it's already worn — shared by the detail Equip button and the
## double-click-to-equip row shortcut. No-op for non-wearable items. EquipmentMgr.loadout_changed fans
## back to _on_loadout_changed to refresh the preview + summary.
func _equip_or_toggle(item_id: String) -> void:
	if item_id.is_empty() or not EquipmentData.is_equipment(item_id):
		return
	if EquipmentMgr.is_equipped(item_id):
		EquipmentMgr.unequip_item(item_id)
	else:
		EquipmentMgr.equip(item_id)


## Equips (or unequips) the selected spell into a hand slot (SPELL_RIGHT / SPELL_LEFT). Toggles off when
## that spell is already in that hand. EquipmentMgr.loadout_changed fans back to _on_loadout_changed,
## which re-skins the preview's hands and refreshes the buttons + summary.
func _on_spell_hand_pressed(slot: int) -> void:
	if not SpellData.is_spell(_selected_item_id):
		return
	if EquipmentMgr.equipped_in_slot(slot) == _selected_item_id:
		EquipmentMgr.unequip_slot(slot)
	else:
		EquipmentMgr.equip_spell(slot, _selected_item_id)


## Equips (or toggles off) `item_id` into a chosen hand — the RIGHT (main) hand when `is_right`, else the
## LEFT (off) hand. Spells route through equip_spell; weapons through equip_to_hand (perk-gated → a toast on
## refusal, and a 2H weapon in the main hand with no single-wield perk equips normally as a two-hander); all
## other wearables fall back to the plain equip toggle. Shared by the hand buttons + the row double-clicks.
func _equip_hand(item_id: String, is_right: bool) -> void:
	if item_id.is_empty():
		return
	if SpellData.is_spell(item_id):
		var slot: int = EquipmentData.Slot.SPELL_RIGHT if is_right else EquipmentData.Slot.SPELL_LEFT
		if EquipmentMgr.equipped_in_slot(slot) == item_id:
			EquipmentMgr.unequip_slot(slot)
		else:
			EquipmentMgr.equip_spell(slot, item_id)
		return
	if EquipmentData.is_weapon(item_id):
		var slot: int = EquipmentData.Slot.WEAPON if is_right else EquipmentData.Slot.OFFHAND
		# Toggle off when this weapon already occupies the target hand (or both hands, for the main button).
		if EquipmentMgr.equipped_in_slot(slot) == item_id \
				or (is_right and EquipmentMgr.equipped_in_slot(EquipmentData.Slot.TWO_HANDED) == item_id):
			EquipmentMgr.unequip_item(item_id)
			return
		# A two-handed weapon in the MAIN hand with no single-wield perk equips normally (both hands).
		if is_right and EquipmentData.weapon_hands_for(item_id) == 2 \
				and not SkillEffects.has_flag(SkillEffectDef.Channel.DUAL_WIELD_2H_MAIN):
			EquipmentMgr.equip(item_id)
			return
		if not EquipmentMgr.equip_to_hand(item_id, slot):
			_toast(_hand_lock_reason(item_id, is_right))
		return
	# Non-weapon, non-spell gear (shield / armor / prop): the plain equip toggle (shields go off-hand).
	_equip_or_toggle(item_id)


## The reason a hand-equip was refused (which dual-wield perk is missing), for the toast.
func _hand_lock_reason(item_id: String, is_right: bool) -> String:
	if EquipmentData.weapon_hands_for(item_id) == 2:
		return "Locked — needs Dual Wield %s (Might tree)" % ("II" if is_right else "III")
	return "Locked — needs Dual Wield I (Might tree)"


## Flashes a transient message (e.g. a dual-wield gate rejection), fading out. Built lazily as a top-level
## label so the PanelContainer layout doesn't reflow around it.
func _toast(message: String) -> void:
	if message == "":
		return
	if _toast_label == null:
		_toast_label = Label.new()
		_toast_label.top_level = true
		UITextStandard.attach(_toast_label, UITextStandard.Role.SUBTITLE, {"keep_color": true, "context": CG_TEXT_CONTEXT})
		_toast_label.add_theme_color_override("font_color", Color(1.0, 0.55, 0.4))
		_toast_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(_toast_label)
	_toast_label.text = message
	var r: Rect2 = get_global_rect()
	_toast_label.position = Vector2(r.position.x + r.size.x * 0.5 - 170.0, r.position.y + r.size.y - 64.0)
	_toast_label.modulate.a = 1.0
	_toast_label.visible = true
	var tw: Tween = create_tween()
	tw.tween_interval(1.6)
	tw.tween_property(_toast_label, "modulate:a", 0.0, 0.8)
	tw.tween_callback(_hide_toast)


func _hide_toast() -> void:
	if _toast_label != null and is_instance_valid(_toast_label):
		_toast_label.visible = false


## Re-applies the equipped loadout to the 3D preview and refreshes the summary + equip button
## whenever EquipmentMgr changes (from this panel or elsewhere). The live overworld player listens
## to the same signal, so equipping here also updates the character out in the world.
func _on_loadout_changed() -> void:
	if _preview_model != null and is_instance_valid(_preview_model):
		PlayerAvatar.apply_loadout(_preview_model, EquipmentMgr.get_equipped(), EquipmentMgr.get_palettes())
	_update_loadout_label()
	# Spell rows carry an equipped-hand tag, so rebuild the list (which also re-renders the detail)
	# when the Spells tab is up; otherwise just refresh the open detail panel.
	if _current_category == SPELLS_CATEGORY and not trading_mode:
		_refresh_list()
	elif not _selected_item_id.is_empty():
		_update_detail_panel(_selected_item_id)


## Rebuilds the "Worn: …" summary under the preview from the equipped slots, in slot order.
func _update_loadout_label() -> void:
	if _loadout_label == null:
		return
	var parts: Array[String] = []
	for slot: int in [EquipmentData.Slot.WEAPON, EquipmentData.Slot.OFFHAND, EquipmentData.Slot.HELMET,
			EquipmentData.Slot.ARMOR, EquipmentData.Slot.AMULET, EquipmentData.Slot.QUIVER]:
		var item_id: String = EquipmentMgr.equipped_in_slot(slot)
		if item_id.is_empty():
			continue
		var item: Dictionary = ItemDatabase.get_item(item_id)
		parts.append(str(item.get("name", item_id)))
	# Equipped spells (hand slots) — shown with their hand so dual-wielding reads clearly.
	var right_spell: String = EquipmentMgr.equipped_in_slot(EquipmentData.Slot.SPELL_RIGHT)
	if SpellData.is_spell(right_spell):
		parts.append("%s (R)" % SpellData.get_display_name(right_spell))
	var left_spell: String = EquipmentMgr.equipped_in_slot(EquipmentData.Slot.SPELL_LEFT)
	if SpellData.is_spell(left_spell):
		parts.append("%s (L)" % SpellData.get_display_name(left_spell))
	_loadout_label.text = "Worn: " + ", ".join(parts) if not parts.is_empty() else "Nothing equipped"


## Scroll wheel over the loadout preview steps the framing (wheel up = closer, toward the Face
## close-up; wheel down = wider, toward Full Body), clamped to the ZOOM_VIEWS range. Mirrors the
## Character Creator's scroll-zoom. Idle during trading (the preview is hidden then).
func _on_preview_gui_input(event: InputEvent) -> void:
	if trading_mode:
		return
	if event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP:
			_step_zoom(1)
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_step_zoom(-1)


## Moves the framing by `dir` (+1 = closer, -1 = wider), clamped to the ZOOM_VIEWS range, then re-parks
## the camera. No-op at the ends.
func _step_zoom(dir: int) -> void:
	var next: int = clampi(_zoom_index + dir, 0, ZOOM_VIEWS.size() - 1)
	if next == _zoom_index:
		return
	_zoom_index = next
	_apply_zoom()


## Parks the preview camera at the current framing's height + distance, looking straight ahead so the
## framing's `y` height is screen-centred on the model.
func _apply_zoom() -> void:
	if _preview_camera == null:
		return
	var view: Dictionary = ZOOM_VIEWS[_zoom_index]
	_preview_camera.position = Vector3(0.0, float(view["y"]), float(view["z"]))


## Manual rotation for the 3D preview: the model starts facing the player and is turned by holding
## Q / E (no auto-turntable). Runs while the tree is paused (process_mode = ALWAYS) and is idle during
## trading (when the preview is hidden). Physical-key positions, so it's keyboard-layout independent.
func _process(delta: float) -> void:
	if trading_mode:
		return
	if _preview_model == null or not is_instance_valid(_preview_model):
		return
	var turn: float = 0.0
	if Input.is_physical_key_pressed(KEY_Q):
		turn += 1.0
	if Input.is_physical_key_pressed(KEY_E):
		turn -= 1.0
	if turn != 0.0:
		_preview_model.rotate_y(turn * PREVIEW_ROTATE_SPEED * delta)


func _on_back_pressed() -> void:
	_handle_back()


func _handle_back() -> void:
	if trading_mode:
		close_trading()
		return
	if back_callback.is_valid():
		back_callback.call()
	else:
		GameLayerMgr.pop_layer()


# ---------------------------------------------------------------------------
# Trading mode
# ---------------------------------------------------------------------------

## Trade currency + weapon-shop mode, decided per-open. A WEAPON shop (the dock blacksmith / fletcher —
## any shop whose items carry a "weapon_offer" payload) buys forged weapons with CREDITS and is buy-only;
## an ordinary shopkeeper trade uses gold and allows selling. Lets the one trading UI serve both.
var _trade_currency: String = "gold"
var _weapon_shop: bool = false


func open_trading(shop_id: String, shop_name: String, shop_items: Array) -> void:
	trading_mode = true
	_active_shop_id = shop_id
	_active_shop_name = shop_name
	_active_shop_items = shop_items
	_selected_player_item = {}
	_selected_shop_item = {}
	_weapon_shop = false
	for it: Dictionary in shop_items:
		if it.has("weapon_offer"):
			_weapon_shop = true
			break
	_trade_currency = "credits" if _weapon_shop else "gold"
	_shop_stock_tracker.clear()
	for item: Dictionary in _active_shop_items:
		if item.get("stock_remaining", -1) != -1:
			_shop_stock_tracker[item.id] = item.stock_remaining
	_switch_to_trading_layout()
	_populate_shop_panel()
	_populate_player_sell_panel()
	_update_gold_displays()
	_update_button_states()


func close_trading() -> void:
	trading_mode = false
	_weapon_shop = false
	_trade_currency = "gold"
	_active_shop_id = ""
	_active_shop_name = ""
	_active_shop_items.clear()
	_selected_player_item = {}
	_selected_shop_item = {}
	_shop_stock_tracker.clear()
	_switch_to_solo_layout()


func _switch_to_trading_layout() -> void:
	_solo_content.get_parent().visible = false  # margin container
	_trading_content.visible = true
	_trade_header.text = "TRADING WITH %s" % _active_shop_name.to_upper()
	_trade_price_label.text = "---"


func _switch_to_solo_layout() -> void:
	_trading_content.visible = false
	_solo_content.get_parent().visible = true  # margin container
	_refresh_list()


func _refresh_trading() -> void:
	_populate_shop_panel()
	_populate_player_sell_panel()


func _populate_shop_panel() -> void:
	var in_stock: Array[Dictionary] = []
	for item: Dictionary in _active_shop_items:
		if _get_stock_remaining(item.get("id", "")) == 0:
			continue
		in_stock.append(item)
	_shop_rows_data = in_stock
	_shop_pool.populate(in_stock.size(), _update_shop_row)
	# Re-hide detail area if the selected item sold out of the list.
	if not _selected_shop_item.is_empty():
		var sel_id: String = _selected_shop_item.get("id", "")
		var still_exists: bool = in_stock.any(func(it: Dictionary) -> bool:
			return it.get("id", "") == sel_id)
		if not still_exists:
			_shop_trade_list.get_meta("detail_panel").visible = false


func _populate_player_sell_panel() -> void:
	var sellable: Array[Dictionary] = []
	# Weapon vendors are buy-only — there's no sell-back of forged gear for credits.
	if not _weapon_shop:
		for item: Dictionary in InventoryManager.get_all_items():
			if item.category == ItemDatabase.Category.QUEST_ITEM:
				continue
			var sell_value: int = ShopData.get_buy_price(_active_shop_id, item.get("id", ""))
			if sell_value <= 0:
				continue
			item["trade_price"] = sell_value
			sellable.append(item)
	_sell_rows_data = sellable
	_sell_pool.populate(sellable.size(), _update_sell_row)


## Builds one blank pooled trade row (both trade lists share the layout: rarity bar + name +
## two info columns; is_shop picks the column widths/colors \u2014 stock+price vs qty+sell value).
## Nodes created and signals connected exactly ONCE per pooled row; the _update_*_row
## re-binds read per-row identity from the &"trade_item" metadata.
func _make_trade_row(is_shop: bool) -> Control:
	var row: PanelContainer = PanelContainer.new()
	row.custom_minimum_size = Vector2(0, 96)
	row.add_theme_stylebox_override("panel", _row_bg_normal)

	var hbox: HBoxContainer = HBoxContainer.new()
	hbox.add_theme_constant_override("separation", 8)
	row.add_child(hbox)

	var rarity_bar: ColorRect = ColorRect.new()
	rarity_bar.custom_minimum_size = Vector2(9, 0)
	rarity_bar.size_flags_vertical = Control.SIZE_EXPAND_FILL
	hbox.add_child(rarity_bar)

	var name_lbl: Label = Label.new()
	UITextStandard.attach(name_lbl, UITextStandard.Role.TITLE, {"keep_color": true, "context": CG_TEXT_CONTEXT})
	name_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hbox.add_child(name_lbl)

	# Shop rows: stock count. Sell rows: owned quantity.
	var a_lbl: Label = Label.new()
	UITextStandard.attach(a_lbl, UITextStandard.Role.SUBTITLE, {"keep_color": true, "context": CG_TEXT_CONTEXT})
	a_lbl.add_theme_color_override("font_color", Color(0.6, 0.6, 0.6) if is_shop else Color(0.7, 0.7, 0.7))
	a_lbl.custom_minimum_size = Vector2(210 if is_shop else 96, 0)
	hbox.add_child(a_lbl)

	# Shop rows: buy price. Sell rows: sell value.
	var b_lbl: Label = Label.new()
	UITextStandard.attach(b_lbl, UITextStandard.Role.SUBTITLE, {"keep_color": true, "context": CG_TEXT_CONTEXT})
	b_lbl.add_theme_color_override("font_color", Color(0.9, 0.8, 0.3) if is_shop else Color(0.85, 0.72, 0.2))
	b_lbl.custom_minimum_size = Vector2(120 if is_shop else 210, 0)
	b_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	hbox.add_child(b_lbl)

	row.set_meta(&"refs", {&"rarity": rarity_bar, &"name": name_lbl, &"a": a_lbl, &"b": b_lbl})
	row.gui_input.connect(_on_trade_row_input.bind(row, is_shop))
	return row


## Re-binds one pooled row to the shop item at `index` in _shop_rows_data.
func _update_shop_row(row: Control, index: int) -> void:
	var item: Dictionary = _shop_rows_data[index]
	var item_id: String = item.get("id", "")
	var rarity_color: Color = ItemDatabase.get_rarity_color(item.get("rarity", 0))
	var refs: Dictionary = row.get_meta(&"refs")
	row.set_meta("item_id", item_id)
	row.set_meta(&"trade_item", item)
	(refs[&"rarity"] as ColorRect).color = rarity_color
	var name_lbl: Label = refs[&"name"]
	name_lbl.text = item.get("name", "???")
	name_lbl.add_theme_color_override("font_color", rarity_color)
	var remaining: int = _get_stock_remaining(item_id)
	(refs[&"a"] as Label).text = "Stock: %s" % ("\u221E" if remaining == -1 else str(remaining))
	(refs[&"b"] as Label).text = "%d%s" % [item.get("sell_price", 0), _currency_suffix()]
	_apply_trade_row_style(row, item_id == _selected_shop_item.get("id", ""), true)


## Re-binds one pooled row to the sellable item at `index` in _sell_rows_data.
func _update_sell_row(row: Control, index: int) -> void:
	var item: Dictionary = _sell_rows_data[index]
	var item_id: String = item.get("id", "")
	var rarity_color: Color = ItemDatabase.get_rarity_color(item.get("rarity", 0))
	var refs: Dictionary = row.get_meta(&"refs")
	row.set_meta("item_id", item_id)
	row.set_meta(&"trade_item", item)
	(refs[&"rarity"] as ColorRect).color = rarity_color
	var name_lbl: Label = refs[&"name"]
	name_lbl.text = item.get("name", "???")
	name_lbl.add_theme_color_override("font_color", rarity_color)
	var qty: int = item.get("quantity", 1)
	(refs[&"a"] as Label).text = "x%d" % qty if qty > 1 else ""
	(refs[&"b"] as Label).text = "Sell: %dg" % item.get("trade_price", 0)
	_apply_trade_row_style(row, item_id == _selected_player_item.get("id", ""), false)


## The pooled trade rows' one-time click handler; the item a row currently represents
## travels in its &"trade_item" metadata (re-set on every bind).
func _on_trade_row_input(event: InputEvent, row: PanelContainer, is_shop: bool) -> void:
	if not (event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT):
		return
	var item: Dictionary = row.get_meta(&"trade_item", {})
	if item.is_empty():
		return
	if is_shop:
		_on_shop_item_selected(item, row)
	else:
		_on_player_item_selected(item, row)


# ---------------------------------------------------------------------------
# Styling helpers
# ---------------------------------------------------------------------------

func _style_filter_button(btn: Button, active: bool) -> void:
	var style: StyleBoxFlat = StyleBoxFlat.new()
	if active:
		style.bg_color = Color(0.2, 0.25, 0.35, 0.9)
		style.border_color = Color(0.4, 0.5, 0.7, 0.9)
	else:
		style.bg_color = Color(0.12, 0.12, 0.16, 0.7)
		style.border_color = Color(0.3, 0.3, 0.35, 0.5)
	style.set_border_width_all(1)
	style.set_corner_radius_all(4)
	style.content_margin_left = 8
	style.content_margin_right = 8
	style.content_margin_top = 4
	style.content_margin_bottom = 4
	btn.add_theme_stylebox_override("normal", style)

	var hover: StyleBoxFlat = style.duplicate()
	hover.bg_color = style.bg_color.lightened(0.1)
	hover.border_color = style.border_color.lightened(0.15)
	btn.add_theme_stylebox_override("hover", hover)
	btn.add_theme_stylebox_override("focus", hover)

	btn.add_theme_color_override("font_color",
		CyberDeckThemeMgr.get_color(&"primary") if active else CyberDeckThemeMgr.get_color(&"dim"))


func _style_sort_button(btn: Button) -> void:
	var style: StyleBoxFlat = StyleBoxFlat.new()
	style.bg_color = Color(0.1, 0.1, 0.13, 0.5)
	style.border_color = Color(0.25, 0.25, 0.3, 0.4)
	style.set_border_width_all(1)
	style.set_corner_radius_all(3)
	style.content_margin_left = 6
	style.content_margin_right = 6
	style.content_margin_top = 2
	style.content_margin_bottom = 2
	btn.add_theme_stylebox_override("normal", style)

	var hover: StyleBoxFlat = style.duplicate()
	hover.bg_color = Color(0.15, 0.15, 0.2, 0.7)
	btn.add_theme_stylebox_override("hover", hover)
	btn.add_theme_stylebox_override("focus", hover)

	btn.add_theme_color_override("font_color", Color(0.6, 0.6, 0.65))
	btn.add_theme_color_override("font_hover_color", Color(0.85, 0.85, 0.9))


# ---------------------------------------------------------------------------
# Trading — row styling
# ---------------------------------------------------------------------------

func _apply_trade_row_style(row: PanelContainer, selected: bool, is_shop: bool) -> void:
	# Shared stylebox instances (built once in _ready) — a reference swap, not an allocation.
	if not selected:
		row.add_theme_stylebox_override("panel", _row_bg_normal)
	else:
		row.add_theme_stylebox_override("panel", _row_bg_shop_selected if is_shop else _row_bg_sell_selected)


# ---------------------------------------------------------------------------
# Trading — selection handlers
# ---------------------------------------------------------------------------

func _on_shop_item_selected(item: Dictionary, row: PanelContainer) -> void:
	# Reset all shop row styles then highlight the clicked one
	for child: Node in _shop_trade_list.get_children():
		if child is PanelContainer:
			_apply_trade_row_style(child, false, true)
	_apply_trade_row_style(row, true, true)
	_selected_shop_item = item
	_update_shop_detail_area(item)
	_update_button_states()


func _on_player_item_selected(item: Dictionary, row: PanelContainer) -> void:
	for child: Node in _player_trade_list.get_children():
		if child is PanelContainer:
			_apply_trade_row_style(child, false, false)
	_apply_trade_row_style(row, true, false)
	_selected_player_item = item
	_update_player_detail_area(item)
	_update_button_states()


func _update_shop_detail_area(item: Dictionary) -> void:
	var detail_panel: Node = _shop_trade_list.get_meta("detail_panel")
	if item.is_empty():
		detail_panel.visible = false
		return
	var item_id: String = item.get("id", "")
	var remaining: int = _get_stock_remaining(item_id)
	var stock_str: String = "\u221E" if remaining == -1 else str(remaining)
	_shop_detail_name.text = item.get("name", "???")
	_shop_detail_info.text = "Price: %d%s  |  Stock: %s" % [item.get("sell_price", 0), _currency_suffix(), stock_str]
	detail_panel.visible = true


func _update_player_detail_area(item: Dictionary) -> void:
	var detail_panel: Node = _player_trade_list.get_meta("detail_panel")
	if item.is_empty():
		detail_panel.visible = false
		return
	_player_detail_name.text = item.get("name", "???")
	_player_detail_info.text = "Sell value: %dg" % item.get("trade_price", 0)
	detail_panel.visible = true


func _reselect_shop_item(item_id: String) -> void:
	for item: Dictionary in _active_shop_items:
		if item.get("id", "") == item_id:
			_selected_shop_item = item
			_update_shop_detail_area(item)
			return


func _reselect_player_item(item_id: String) -> void:
	var items: Array[Dictionary] = InventoryManager.get_all_items()
	for item: Dictionary in items:
		if item.get("id", "") == item_id:
			var sell_value: int = ShopData.get_buy_price(_active_shop_id, item_id)
			item["trade_price"] = sell_value
			_selected_player_item = item
			_update_player_detail_area(item)
			return


# ---------------------------------------------------------------------------
# Trading — buy / sell logic
# ---------------------------------------------------------------------------

func _on_buy_pressed() -> void:
	if _selected_shop_item.is_empty():
		return

	var item_id: String = _selected_shop_item.get("id", "")
	var price: int = _selected_shop_item.get("sell_price", 0)
	# Cheat: speech100 — every vendor item is free (skip the balance check + the spend).
	var free: bool = CheatState.free_shopping

	if not free and _currency_balance() < price:
		_show_trade_message("Not enough %s!" % _currency_word())
		return

	var remaining: int = _get_stock_remaining(item_id)
	if remaining == 0:
		_show_trade_message("Sold out!")
		return

	if not free and not _spend_currency(price):
		_show_trade_message("Purchase failed.")
		return
	var weapon_offer: Dictionary = _selected_shop_item.get("weapon_offer", {})
	if weapon_offer.is_empty():
		# A plain row grants one item, or a whole `bundle_qty` stack (e.g. an ammo bundle) per purchase.
		InventoryManager.add_item(item_id, maxi(1, int(_selected_shop_item.get("bundle_qty", 1))))
	else:
		_grant_weapon_offer(weapon_offer)

	if remaining > 0:
		_shop_stock_tracker[item_id] = remaining - 1

	_populate_shop_panel()
	_populate_player_sell_panel()
	_update_gold_displays()
	_show_trade_message("Bought %s!" % _selected_shop_item.get("name", "item"))

	if _get_stock_remaining(item_id) != 0:
		_reselect_shop_item(item_id)
	else:
		_selected_shop_item = {}
		_shop_trade_list.get_meta("detail_panel").visible = false

	_update_button_states()


func _on_sell_pressed() -> void:
	if _selected_player_item.is_empty():
		return

	var item_id: String = _selected_player_item.get("id", "")
	var price: int = ShopData.get_buy_price(_active_shop_id, item_id)

	if price <= 0:
		_show_trade_message("Can't sell that!")
		return

	if not InventoryManager.has_item(item_id):
		return

	InventoryManager.remove_item(item_id, 1)
	InventoryManager.add_item("gold_coin", price)

	_populate_shop_panel()
	_populate_player_sell_panel()
	_update_gold_displays()
	_show_trade_message("Sold %s for %dg!" % [_selected_player_item.get("name", "item"), price])

	if InventoryManager.has_item(item_id):
		_reselect_player_item(item_id)
	else:
		_selected_player_item = {}
		_player_trade_list.get_meta("detail_panel").visible = false

	_update_button_states()


func _get_stock_remaining(item_id: String) -> int:
	if item_id in _shop_stock_tracker:
		return _shop_stock_tracker[item_id]
	return -1  # infinite


# ---------------------------------------------------------------------------
# Trading — currency (gold for shopkeepers, credits for weapon vendors)
# ---------------------------------------------------------------------------

## The single-letter price suffix shown in the rows ("g" gold / "c" credits).
func _currency_suffix() -> String:
	return "c" if _trade_currency == "credits" else "g"

func _currency_word() -> String:
	return "credits" if _trade_currency == "credits" else "gold"

func _currency_balance() -> int:
	return CurrencyMgr.get_credits() if _trade_currency == "credits" else InventoryManager.get_gold()

func _spend_currency(amount: int) -> bool:
	if _trade_currency == "credits":
		return CurrencyMgr.spend_credits(amount, "Inventory purchase", "ff27")
	return InventoryManager.spend_gold(amount)


## Grants a bought weapon offer: an authored blueprint by id, else a forged component build. Hands over a
## starter ammo stack for ranged weapons so they can actually be fired right after purchase.
func _grant_weapon_offer(offer: Dictionary) -> void:
	var bp_id: String = str(offer.get("blueprint_id", ""))
	if bp_id != "":
		BlacksmithManager.grant_blueprint(StringName(bp_id))
	else:
		BlacksmithManager.grant(StringName(offer.get("weapon_type", &"single_blade")),
			offer.get("components", {}), str(offer.get("name", "")))
	var ammo_id: String = str(offer.get("ammo_id", ""))
	var ammo_qty: int = int(offer.get("ammo_qty", 0))
	if ammo_id != "" and ammo_qty > 0:
		InventoryManager.add_item(ammo_id, ammo_qty)


# ---------------------------------------------------------------------------
# Trading — gold display, button states, trade message
# ---------------------------------------------------------------------------

func _update_gold_displays() -> void:
	if _trade_currency == "credits":
		_player_gold_label.text = "Credits: %d" % CurrencyMgr.get_credits()
	else:
		_player_gold_label.text = "Gold: %d" % InventoryManager.get_gold()
	_shop_gold_label.text = "SHOP"


func _update_button_states() -> void:
	_buy_btn.disabled = _selected_shop_item.is_empty()
	_sell_btn.disabled = _selected_player_item.is_empty()


func _disable_buy_button() -> void:
	_buy_btn.disabled = true


func _disable_sell_button() -> void:
	_sell_btn.disabled = true


func _show_trade_message(text: String) -> void:
	_trade_msg_label.text = text
	_trade_msg_label.visible = true
	_trade_msg_label.modulate.a = 1.0

	if _trade_msg_tween and _trade_msg_tween.is_running():
		_trade_msg_tween.kill()
	_trade_msg_tween = create_tween()
	_trade_msg_tween.tween_interval(1.5)
	_trade_msg_tween.tween_property(_trade_msg_label, "modulate:a", 0.0, 0.5)
	_trade_msg_tween.tween_callback(func() -> void: _trade_msg_label.visible = false)
