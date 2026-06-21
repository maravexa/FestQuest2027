## StationMenu — the shared UI for the Crafting Station and Cooking Station.
##
## One Control, two modes ("craft" / "cook"), built in code and hosted on a
## PROCESS_MODE_ALWAYS CanvasLayer over the (paused) overworld — same chrome as the pause
## menu. Lists the known recipes, shows each recipe's ingredient checklist (have / need),
## and commits the craft/cook behind a one-second progress bar.
##
## Cooking mode adds a herb slot: a recipe may be cooked plain (flat health) or infused
## with one herb the player holds (health + the herb's effect). The managers
## (CraftingManager / CookingManager) own validation and inventory mutation; this is pure
## presentation.
class_name StationMenu
extends Control

signal closed

const CRAFT_TIME: float = 1.0
const NONE_HERB: String = ""

## "craft" or "cook".
var _mode: String = "craft"
var _selected_recipe: StringName = &""

## When true the menu is embedded inside another host (the CyberGIRL crafting hub) rather than
## shown as a standalone full-screen overworld overlay: the dimming catcher and Close button are
## hidden, ui_cancel is left for the host to handle, and the panel fills the host area.
var _embedded: bool = false

# Progress state (driven in _process so it runs while the game tree is paused).
var _busy: bool = false
var _elapsed: float = 0.0

# Nodes
var _title: Label = null
var _recipe_list: VBoxContainer = null
var _detail_name: Label = null
var _ingredients_box: VBoxContainer = null
var _herb_row: HBoxContainer = null
var _herb_option: OptionButton = null
var _yield_label: Label = null
var _status_label: Label = null
var _progress: ProgressBar = null
var _action_button: Button = null
var _recipe_buttons: Array[Button] = []

# Layout nodes kept for embedded-mode reconfiguration.
var _catcher: ColorRect = null
var _center: CenterContainer = null
var _panel: PanelContainer = null
var _close_button: Button = null


func _init() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	process_mode = Node.PROCESS_MODE_ALWAYS
	_build_ui()
	visible = false


func _build_ui() -> void:
	_catcher = ColorRect.new()
	_catcher.color = Color(0, 0, 0, 0.55)
	_catcher.set_anchors_preset(Control.PRESET_FULL_RECT)
	_catcher.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_catcher)

	_center = CenterContainer.new()
	_center.set_anchors_preset(Control.PRESET_FULL_RECT)
	_center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_center)

	var panel := PanelContainer.new()
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	panel.custom_minimum_size = Vector2(660, 460)
	MenuStyle.apply_popup_panel(panel)
	_center.add_child(panel)
	_panel = panel

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 12)
	panel.add_child(vbox)

	_title = Label.new()
	_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_title.add_theme_font_size_override("font_size", 26)
	_title.add_theme_color_override("font_color", MenuStyle.POPUP_BORDER_GOLD)
	vbox.add_child(_title)

	# Main area: recipe list (left) | recipe detail (right).
	var main := HBoxContainer.new()
	main.add_theme_constant_override("separation", 16)
	main.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vbox.add_child(main)

	var list_scroll := ScrollContainer.new()
	list_scroll.custom_minimum_size = Vector2(240, 300)
	list_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	list_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	main.add_child(list_scroll)

	_recipe_list = VBoxContainer.new()
	_recipe_list.add_theme_constant_override("separation", 6)
	_recipe_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list_scroll.add_child(_recipe_list)

	var detail := VBoxContainer.new()
	detail.add_theme_constant_override("separation", 10)
	detail.custom_minimum_size = Vector2(360, 0)
	detail.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	main.add_child(detail)

	_detail_name = Label.new()
	_detail_name.add_theme_font_size_override("font_size", 20)
	_detail_name.text = "Select a recipe"
	detail.add_child(_detail_name)

	var ingredients_header := Label.new()
	ingredients_header.text = "Ingredients"
	ingredients_header.add_theme_font_size_override("font_size", 14)
	ingredients_header.add_theme_color_override("font_color", Color(0.7, 0.7, 0.75))
	detail.add_child(ingredients_header)

	_ingredients_box = VBoxContainer.new()
	_ingredients_box.add_theme_constant_override("separation", 4)
	detail.add_child(_ingredients_box)

	# Herb slot (cooking mode only).
	_herb_row = HBoxContainer.new()
	_herb_row.add_theme_constant_override("separation", 8)
	var herb_label := Label.new()
	herb_label.text = "Herb:"
	herb_label.add_theme_font_size_override("font_size", 14)
	_herb_row.add_child(herb_label)
	_herb_option = ThemedDropdown.new()
	_herb_option.custom_minimum_size = Vector2(220, 0)
	_herb_option.item_selected.connect(func(_i: int) -> void: _refresh_detail())
	_herb_row.add_child(_herb_option)
	detail.add_child(_herb_row)

	_yield_label = Label.new()
	_yield_label.add_theme_font_size_override("font_size", 14)
	_yield_label.add_theme_color_override("font_color", Color(0.6, 0.85, 0.6))
	detail.add_child(_yield_label)

	_status_label = Label.new()
	_status_label.add_theme_font_size_override("font_size", 14)
	_status_label.add_theme_color_override("font_color", MenuStyle.POPUP_BORDER_GOLD)
	detail.add_child(_status_label)

	# Progress bar (hidden until a craft is running).
	_progress = ProgressBar.new()
	_progress.min_value = 0.0
	_progress.max_value = 1.0
	_progress.value = 0.0
	_progress.show_percentage = false
	_progress.custom_minimum_size = Vector2(0, 18)
	_progress.visible = false
	vbox.add_child(_progress)

	# Bottom buttons.
	var buttons := HBoxContainer.new()
	buttons.add_theme_constant_override("separation", 12)
	buttons.alignment = BoxContainer.ALIGNMENT_CENTER
	vbox.add_child(buttons)

	_action_button = Button.new()
	MenuStyle.style_menu_button(_action_button, 18, 200, 46)
	_action_button.pressed.connect(_on_action)
	buttons.add_child(_action_button)

	_close_button = Button.new()
	_close_button.text = "Close"
	MenuStyle.style_menu_button(_close_button, 18, 200, 46)
	MenuStyle.style_back_button(_close_button)
	_close_button.pressed.connect(_close)
	buttons.add_child(_close_button)


## Reconfigures the menu to live inside another container (the CyberGIRL crafting hub) instead of
## as a standalone full-screen overworld overlay: hides the dimming catcher and the Close button,
## stops it consuming ui_cancel (the host owns Back), and lets the panel fill the host area rather
## than float centred at a fixed size. Call once, after the node is in the tree.
func set_embedded(value: bool) -> void:
	if _embedded == value:
		return
	_embedded = value
	if _catcher != null:
		_catcher.visible = not value
	if _close_button != null:
		_close_button.visible = not value
	if value and _panel != null and _center != null and _panel.get_parent() == _center:
		_center.visible = false
		_center.remove_child(_panel)
		add_child(_panel)
		_panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		_panel.custom_minimum_size = Vector2.ZERO


## Opens the menu in the given mode ("craft" or "cook") and shows the current recipes.
func open(mode: String) -> void:
	_mode = mode
	_selected_recipe = &""
	_busy = false
	_elapsed = 0.0
	_progress.visible = false
	_status_label.text = ""
	_title.text = "Cooking Station" if mode == "cook" else "Crafting Station"
	_action_button.text = "Cook" if mode == "cook" else "Craft"
	_herb_row.visible = mode == "cook"
	visible = true
	_refresh_recipe_list()
	_refresh_detail()


func _refresh_recipe_list() -> void:
	for btn: Button in _recipe_buttons:
		btn.queue_free()
	_recipe_buttons.clear()

	var ids: Array[StringName] = CookingManager.get_known_recipes() if _mode == "cook" else CraftingManager.get_known_recipes()
	for id: StringName in ids:
		var recipe: Dictionary = _recipe_data(id)
		var btn := Button.new()
		btn.text = String(recipe.get("display_name", String(id)))
		MenuStyle.style_menu_button(btn, 15, 220, 38)
		btn.pressed.connect(_select_recipe.bind(id))
		_recipe_list.add_child(btn)
		_recipe_buttons.append(btn)

	if ids.is_empty():
		var empty := Label.new()
		empty.text = "No recipes known yet."
		empty.add_theme_color_override("font_color", Color(0.6, 0.6, 0.6))
		_recipe_list.add_child(empty)


func _select_recipe(recipe_id: StringName) -> void:
	if _busy:
		return
	_selected_recipe = recipe_id
	_status_label.text = ""
	_refresh_detail()


func _recipe_data(recipe_id: StringName) -> Dictionary:
	return RecipeDatabase.get_cooking_recipe(recipe_id) if _mode == "cook" else RecipeDatabase.get_crafting_recipe(recipe_id)


## Repopulates the herb dropdown with "None" plus every herb the player currently holds.
func _refresh_herb_options(allows_herb: bool) -> void:
	_herb_row.visible = _mode == "cook" and allows_herb
	if not _herb_row.visible:
		return
	var previous: String = _selected_herb_id()
	_herb_option.clear()
	_herb_option.add_item("None")
	_herb_option.set_item_metadata(0, NONE_HERB)
	var select_index: int = 0
	for item: Dictionary in InventoryManager.get_all_items():
		if item.get("category", -1) != ItemDatabase.Category.HERB:
			continue
		var idx: int = _herb_option.item_count
		_herb_option.add_item("%s (%d)" % [item.get("name", item.get("id", "")), int(item.get("quantity", 0))])
		_herb_option.set_item_metadata(idx, String(item.get("id", "")))
		if String(item.get("id", "")) == previous:
			select_index = idx
	_herb_option.select(select_index)


func _selected_herb_id() -> String:
	if not _herb_row.visible or _herb_option.item_count == 0:
		return NONE_HERB
	var selected: int = _herb_option.selected
	if selected < 0:
		return NONE_HERB
	return String(_herb_option.get_item_metadata(selected))


func _refresh_detail() -> void:
	for child: Node in _ingredients_box.get_children():
		child.queue_free()

	if _selected_recipe == &"":
		_detail_name.text = "Select a recipe"
		_yield_label.text = ""
		_herb_row.visible = false
		_action_button.disabled = true
		return

	var recipe: Dictionary = _recipe_data(_selected_recipe)
	_detail_name.text = String(recipe.get("display_name", String(_selected_recipe)))

	var inputs: Dictionary = recipe.get("food_inputs", {}) if _mode == "cook" else recipe.get("inputs", {})
	for item_id: String in inputs:
		var need: int = int(inputs[item_id])
		var have: int = InventoryManager.get_quantity(item_id)
		var name_text: String = ItemDatabase.get_item(item_id).get("name", item_id)
		var row := Label.new()
		row.text = "%s   %d / %d" % [name_text, have, need]
		row.add_theme_color_override("font_color", Color(0.85, 0.85, 0.85) if have >= need else Color(0.9, 0.4, 0.4))
		_ingredients_box.add_child(row)

	_refresh_herb_options(bool(recipe.get("allows_herb", false)))
	var herb_id: String = _selected_herb_id()

	# Yield preview + commit eligibility.
	var can: bool = false
	if _mode == "cook":
		var output_id: String = RecipeDatabase.output_meal_id(_selected_recipe, herb_id)
		_yield_label.text = "Yields: %s" % ItemDatabase.get_item(output_id).get("name", output_id)
		can = CookingManager.can_cook(_selected_recipe, herb_id)
	else:
		var out_id: String = String(recipe.get("output", ""))
		var qty: int = int(recipe.get("output_qty", 1))
		_yield_label.text = "Yields: %s ×%d" % [ItemDatabase.get_item(out_id).get("name", out_id), qty]
		can = CraftingManager.can_craft(_selected_recipe)

	_action_button.disabled = _busy or not can


func _on_action() -> void:
	if _busy or _selected_recipe == &"":
		return
	var can: bool = CookingManager.can_cook(_selected_recipe, _selected_herb_id()) if _mode == "cook" else CraftingManager.can_craft(_selected_recipe)
	if not can:
		return
	_busy = true
	_elapsed = 0.0
	_progress.value = 0.0
	_progress.visible = true
	_action_button.disabled = true
	_status_label.text = "Cooking…" if _mode == "cook" else "Crafting…"


func _process(delta: float) -> void:
	if not _busy:
		return
	_elapsed += delta
	_progress.value = clampf(_elapsed / CRAFT_TIME, 0.0, 1.0)
	if _elapsed >= CRAFT_TIME:
		_finish()


func _finish() -> void:
	_busy = false
	_progress.visible = false
	var output_id: String = ""
	if _mode == "cook":
		output_id = CookingManager.cook(_selected_recipe, _selected_herb_id())
	else:
		output_id = CraftingManager.craft_recipe(_selected_recipe)

	if output_id.is_empty():
		_status_label.text = "Missing ingredients."
	else:
		_status_label.text = "Made %s!" % ItemDatabase.get_item(output_id).get("name", output_id)
	_refresh_detail()


func _close() -> void:
	visible = false
	closed.emit()


func _unhandled_input(event: InputEvent) -> void:
	if not visible or _embedded:
		return
	if event.is_action_pressed("ui_cancel"):
		accept_event()
		_close()
