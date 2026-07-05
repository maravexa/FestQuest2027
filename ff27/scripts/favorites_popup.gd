## FavoritesPopup — the left-side quick-access panel toggled with Q in the overworld.
##
## A TABBED quick-access list into the inventory, so the player can equip a freshly-picked-up weapon or
## eat a snack without opening the full CyberGIRL inventory. Four tabs, cycled with TAB:
##   • Favorites   — the player's STARRED items (the original default view)
##   • Weapons     — every owned WEAPON-category item
##   • Gear        — every owned ARMOR-category item (worn armour / shields / amulets / quivers)
##   • Consumables — owned CONSUMABLE + FOOD + HERB items (the "use it up" stacks)
## Clicking a row emits `item_activated`; the OverworldHUD equips gear/weapons or eats food, then closes.
## Only items the player still owns are listed. Built in code, no scene.
##
## Driven by OverworldHUD: shown/hidden from the player's favorites_open() state, its active tab mirrored
## from the player's favorites_tab() (TAB cycles it), refreshed on InventoryManager.favorites_changed.
class_name FavoritesPopup
extends PanelContainer

## Emitted when a row is clicked — the HUD equips the item (or eats it), then closes the popup.
signal item_activated(item_id: String)

const PANEL_WIDTH: float = 260.0

## The tabs, in cycle order. TAB advances through them (wrapping); Favorites is the default on open.
enum Tab { FAVORITES, WEAPONS, GEAR, CONSUMABLES }
const TAB_COUNT: int = 4
const TAB_NAMES: Array[String] = ["Favorites", "Weapons", "Gear", "Consumables"]

var _tab: int = Tab.FAVORITES

var _tab_labels: Array[Label] = []
var _list: VBoxContainer = null
var _empty_label: Label = null


func _ready() -> void:
	custom_minimum_size = Vector2(PANEL_WIDTH, 0)
	mouse_filter = Control.MOUSE_FILTER_STOP

	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.05, 0.05, 0.08, 0.88)
	sb.set_corner_radius_all(6)
	sb.set_border_width_all(1)
	sb.border_color = Color(0.9, 0.85, 0.3, 0.5)   # faint gold edge
	sb.set_content_margin_all(10)
	add_theme_stylebox_override("panel", sb)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 4)
	add_child(box)

	# Tab header: the four tab names in a row, the active one lit gold. TAB cycles them.
	var tab_row := HBoxContainer.new()
	tab_row.add_theme_constant_override("separation", 8)
	box.add_child(tab_row)
	for i in range(TAB_COUNT):
		var tl := Label.new()
		tl.text = TAB_NAMES[i]
		tl.add_theme_font_size_override("font_size", 13)
		tab_row.add_child(tl)
		_tab_labels.append(tl)

	var hint := Label.new()
	hint.text = "TAB ▸ switch tab"
	hint.add_theme_font_size_override("font_size", 10)
	hint.add_theme_color_override("font_color", Color(0.6, 0.62, 0.68))
	box.add_child(hint)

	box.add_child(HSeparator.new())

	_list = VBoxContainer.new()
	_list.add_theme_constant_override("separation", 2)
	box.add_child(_list)

	_empty_label = Label.new()
	_empty_label.add_theme_font_size_override("font_size", 12)
	_empty_label.add_theme_color_override("font_color", Color(0.7, 0.7, 0.7))
	box.add_child(_empty_label)

	_highlight_tabs()


## Switches to `tab` (clamped into range) and rebuilds the rows. Called by the HUD when the player
## opens the popup or presses TAB to cycle.
func set_tab(tab: int) -> void:
	_tab = clampi(tab, 0, TAB_COUNT - 1)
	_highlight_tabs()
	refresh()


## Lights the active tab's label gold; dims the rest.
func _highlight_tabs() -> void:
	for i in range(_tab_labels.size()):
		var lit: bool = i == _tab
		_tab_labels[i].add_theme_color_override("font_color",
			Color(0.95, 0.88, 0.4) if lit else Color(0.55, 0.57, 0.62))


## Rebuilds the rows from the active tab's item set (owned items only). An equipped item is marked ●,
## and stacks show their quantity.
func refresh() -> void:
	if _list == null:
		return
	for c: Node in _list.get_children():
		c.queue_free()
	var shown: int = 0
	for id: String in _ids_for_tab():
		if not InventoryManager.has_item(id):
			continue
		var item: Dictionary = ItemDatabase.get_item(id)
		if item.is_empty():
			continue
		var equipped: bool = EquipmentData.is_equipment(id) and EquipmentMgr.is_equipped(id)
		var qty: int = InventoryManager.get_quantity(id)
		var label: String = ("● " if equipped else "  ") + str(item.get("name", id))
		if qty > 1:
			label += "  x%d" % qty
		var btn := Button.new()
		btn.text = label
		btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
		btn.focus_mode = Control.FOCUS_NONE
		btn.add_theme_font_size_override("font_size", 15)
		var item_id: String = id
		btn.pressed.connect(func() -> void: item_activated.emit(item_id))
		_list.add_child(btn)
		shown += 1
	_empty_label.text = _empty_text_for_tab()
	_empty_label.visible = shown == 0


## The owned item ids that populate the active tab, in a stable display order.
func _ids_for_tab() -> Array[String]:
	var ids: Array[String] = []
	match _tab:
		Tab.FAVORITES:
			for id: String in InventoryManager.get_favorites():
				ids.append(id)
		Tab.WEAPONS:
			_append_category_ids(ids, ItemDatabase.Category.WEAPON)
		Tab.GEAR:
			_append_category_ids(ids, ItemDatabase.Category.ARMOR)
		Tab.CONSUMABLES:
			# The "use it up" stacks: generic consumables plus the edible food + herbs (eaten from here).
			_append_category_ids(ids, ItemDatabase.Category.CONSUMABLE)
			_append_category_ids(ids, ItemDatabase.Category.FOOD)
			_append_category_ids(ids, ItemDatabase.Category.HERB)
	return ids


## Appends the ids of every owned item in `category` (name-sorted, via InventoryManager's owned filter).
func _append_category_ids(into: Array[String], category: int) -> void:
	for item: Dictionary in InventoryManager.get_items_filtered(category):
		into.append(str(item.get("id", "")))


func _empty_text_for_tab() -> String:
	match _tab:
		Tab.FAVORITES:
			return "No favorites yet.\nStar items in the inventory (★)."
		Tab.WEAPONS:
			return "No weapons in your pack."
		Tab.GEAR:
			return "No gear in your pack."
		Tab.CONSUMABLES:
			return "No consumables in your pack."
	return ""
