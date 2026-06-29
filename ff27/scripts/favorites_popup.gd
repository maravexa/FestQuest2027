## FavoritesPopup — the left-side quick-equip panel toggled with Q in the overworld.
##
## Lists the player's FAVORITED inventory items (starred in the CyberGIRL inventory) as clickable rows;
## clicking one emits `item_activated`, which the OverworldHUD turns into an equip + a close. Only items
## the player still owns are shown (a favorite of a sold/used item is skipped). Built in code, no scene.
##
## Driven by OverworldHUD: shown/hidden from the player's favorites_open() state, refreshed on
## InventoryManager.favorites_changed (and each time it is shown).
class_name FavoritesPopup
extends PanelContainer

## Emitted when a favorite row is clicked — the HUD equips the item and closes the popup.
signal item_activated(item_id: String)

const PANEL_WIDTH: float = 240.0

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

	var title := Label.new()
	title.text = "★ Favorites"
	title.add_theme_font_size_override("font_size", 18)
	title.add_theme_color_override("font_color", Color(0.95, 0.88, 0.4))
	box.add_child(title)

	_list = VBoxContainer.new()
	_list.add_theme_constant_override("separation", 2)
	box.add_child(_list)

	_empty_label = Label.new()
	_empty_label.text = "No favorites yet.\nStar items in the inventory (★)."
	_empty_label.add_theme_font_size_override("font_size", 12)
	_empty_label.add_theme_color_override("font_color", Color(0.7, 0.7, 0.7))
	box.add_child(_empty_label)


## Rebuilds the rows from the current favorites list (owned items only). An equipped item is marked.
func refresh() -> void:
	if _list == null:
		return
	for c: Node in _list.get_children():
		c.queue_free()
	var shown: int = 0
	for id: String in InventoryManager.get_favorites():
		if not InventoryManager.has_item(id):
			continue
		var item: Dictionary = ItemDatabase.get_item(id)
		if item.is_empty():
			continue
		var equipped: bool = EquipmentData.is_equipment(id) and EquipmentMgr.is_equipped(id)
		var btn := Button.new()
		btn.text = ("● " if equipped else "  ") + str(item.get("name", id))
		btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
		btn.focus_mode = Control.FOCUS_NONE
		btn.add_theme_font_size_override("font_size", 15)
		var item_id: String = id
		btn.pressed.connect(func() -> void: item_activated.emit(item_id))
		_list.add_child(btn)
		shown += 1
	_empty_label.visible = shown == 0
