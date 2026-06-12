## LootPopup — toast notifications for item pickups. Shows in the overworld HUD
## top-right. Listens to InventoryManager.item_added; the stack/animation
## behavior lives in the shared ToastNotifier base.
class_name LootPopup
extends ToastNotifier


func _ready() -> void:
	super()
	InventoryManager.item_added.connect(_on_item_added)


func _on_item_added(item_id: String, quantity: int, _new_total: int) -> void:
	var item: Dictionary = ItemDatabase.get_item(item_id)
	if item.is_empty():
		return
	var accent: Color = ItemDatabase.get_rarity_color(item.get("rarity", 0))
	show_toast(ToastNotifier.make_panel(item.get("name", "???"), accent, "x%d" % quantity))
