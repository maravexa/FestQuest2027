## InventoryManager — autoload that tracks the player's inventory.
## Provides add/remove/query API and signals for UI updates.
extends Node

signal item_added(item_id: String, quantity: int, new_total: int)
signal item_removed(item_id: String, quantity: int, new_total: int)
signal inventory_changed()
## Emitted when the favorited-items list changes (a star toggled), so the inventory panel's stars and
## the overworld favorites quick-equip popup refresh.
signal favorites_changed()
## Emitted cross-class from shopkeeper_interactable.gd; the analyzer can't see that.
@warning_ignore("unused_signal")
signal open_trade_requested(shop_id: String, shop_name: String, shop_items: Array)

var _inventory: Dictionary = {}
## Favorited item ids, in the order they were starred — drives the Q quick-equip popup. Persisted by
## FF27SaveManager (its own "favorites" save key, since _save_inventory only round-trips the counts).
var _favorites: Array[String] = []
## Built-item cache: item_id -> the merged ItemDatabase dict with a live "quantity" field.
## ItemDatabase.get_item duplicates its record on every call, so get_all_items() used to
## re-allocate a dict per owned item on every UI refresh — with 100+ items the inventory
## panel paid that on each filter/sort/inventory_changed. Item defs are static, so each dict
## is built once and its quantity patched in place. Consumers treat the dicts as read-mostly
## and shared across calls (the trading panel stamps a transient "trade_price" on them —
## harmless, it is recomputed on every trade-panel populate).
var _item_cache: Dictionary = {}


func _ready() -> void:
	add_item("gold_coin", 50)
	add_item("health_potion", 3)
	# Starter wearable equipment, so the new gear can be equipped and previewed out of the box.
	for gear_id: String in EquipmentData.all_ids():
		add_item(gear_id, 1)


func add_item(item_id: String, quantity: int = 1) -> bool:
	var item_def: Dictionary = ItemDatabase.get_item(item_id)
	if item_def.is_empty():
		return false

	var current: int = _inventory.get(item_id, 0)
	var max_stack: int = item_def.get("max_stack", 99)
	var new_total: int = mini(current + quantity, max_stack)

	if new_total == current:
		return false

	_inventory[item_id] = new_total
	item_added.emit(item_id, new_total - current, new_total)
	inventory_changed.emit()
	return true


func remove_item(item_id: String, quantity: int = 1) -> bool:
	var current: int = _inventory.get(item_id, 0)
	if current < quantity:
		return false

	var new_total: int = current - quantity
	if new_total <= 0:
		_inventory.erase(item_id)
		new_total = 0
	else:
		_inventory[item_id] = new_total

	item_removed.emit(item_id, quantity, new_total)
	inventory_changed.emit()
	return true


func has_item(item_id: String, quantity: int = 1) -> bool:
	return _inventory.get(item_id, 0) >= quantity


func get_quantity(item_id: String) -> int:
	return _inventory.get(item_id, 0)


func get_all_items() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for item_id: String in _inventory:
		if _inventory[item_id] <= 0:
			continue
		var item: Dictionary = _item_cache.get(item_id, {})
		if item.is_empty():
			item = ItemDatabase.get_item(item_id)
			if item.is_empty():
				continue
			_item_cache[item_id] = item
		item["quantity"] = _inventory[item_id]
		result.append(item)
	return result


func get_items_filtered(category: int = -1, sort_by: String = "name", ascending: bool = true) -> Array[Dictionary]:
	var items: Array[Dictionary] = get_all_items()

	if category >= 0:
		items = items.filter(func(item: Dictionary) -> bool: return item.category == category)

	match sort_by:
		"name":
			items.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
				return a.name.to_lower() < b.name.to_lower() if ascending else a.name.to_lower() > b.name.to_lower()
			)
		"rarity":
			items.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
				return a.rarity < b.rarity if ascending else a.rarity > b.rarity
			)
		"value":
			items.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
				return a.value < b.value if ascending else a.value > b.value
			)
		"category":
			items.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
				return a.category < b.category if ascending else a.category > b.category
			)
		"quantity":
			items.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
				return a.quantity < b.quantity if ascending else a.quantity > b.quantity
			)

	return items


func get_gold() -> int:
	return get_quantity("gold_coin")


func spend_gold(amount: int) -> bool:
	return remove_item("gold_coin", amount)


func clear_inventory() -> void:
	_inventory.clear()
	_favorites.clear()
	inventory_changed.emit()
	favorites_changed.emit()


# ── Favorites (quick-equip) ──────────────────────────────────────────────────────────────────────

## True when `item_id` is starred as a favorite.
func is_favorite(item_id: String) -> bool:
	return _favorites.has(item_id)


## Stars / unstars `item_id`, returning the new state. Idempotent per state; signals on a real change.
func toggle_favorite(item_id: String) -> bool:
	if _favorites.has(item_id):
		_favorites.erase(item_id)
		favorites_changed.emit()
		return false
	_favorites.append(item_id)
	favorites_changed.emit()
	return true


## The favorited item ids in starred order (copy — safe to keep/iterate).
func get_favorites() -> Array[String]:
	return _favorites.duplicate()


## Replaces the favorites list (used by the save loader). Non-string / blank entries are dropped.
func set_favorites(ids: Array) -> void:
	_favorites.clear()
	for id: Variant in ids:
		var s: String = str(id)
		if s != "" and not _favorites.has(s):
			_favorites.append(s)
	favorites_changed.emit()


func get_save_data() -> Dictionary:
	return {"inventory": _inventory.duplicate()}


func load_save_data(data: Dictionary) -> void:
	clear_inventory()
	_inventory = data.get("inventory", {}).duplicate()
	inventory_changed.emit()


func serialize() -> Dictionary:
	return get_save_data()


func deserialize(data: Dictionary) -> void:
	load_save_data(data)
