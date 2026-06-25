## EquipmentMgr — autoload tracking which wearable equipment the overworld player has equipped.
##
## One item per EquipmentData.Slot (e.g. the right hand holds a sword OR a bow, never both).
## Equipping a piece replaces whatever shared its slot. This holds only the equipped state — the
## owned counts live in InventoryManager, the slot/attach metadata in EquipmentData, and the
## meshes in PlayerAvatar. On any change it emits `loadout_changed`; the live player (PlayerController)
## and the CyberGIRL inventory preview both listen and re-skin their avatars from get_equipped().
##
## Visual-only for now: equipping changes what the character wears/holds, not yet any stats. The
## state is serialized into the FF27 save by FF27SaveManager.
extends Node

## Emitted whenever the equipped loadout changes (equip, unequip, clear, or load).
signal loadout_changed()

## slot(int, EquipmentData.Slot) → item_id(String). Only occupied slots are present.
var _equipped: Dictionary = {}


## Equips `item_id` into its slot, replacing any current occupant. Returns false when the id
## isn't a wearable equipment piece. Re-equipping the same item in the same slot is a no-op.
func equip(item_id: String) -> bool:
	var slot: int = EquipmentData.slot_for(item_id)
	if slot < 0:
		return false
	if _equipped.get(slot, "") == item_id:
		return true
	# A SUIT is a full-body garment: equipping one clears the top + bottom; equipping a top/bottom clears
	# the suit. (Done before assigning, so the single loadout_changed below covers the whole change.)
	if slot == EquipmentData.Slot.SUIT:
		for s: int in EquipmentData.SUIT_CONFLICTS:
			_equipped.erase(s)
	elif slot in EquipmentData.SUIT_CONFLICTS:
		_equipped.erase(EquipmentData.Slot.SUIT)
	_equipped[slot] = item_id
	loadout_changed.emit()
	return true


## Clears whatever is equipped in `slot`. No-op (and no signal) when the slot is already empty.
func unequip_slot(slot: int) -> void:
	if _equipped.has(slot):
		_equipped.erase(slot)
		loadout_changed.emit()


## Unequips `item_id` if it is the piece currently occupying its slot.
func unequip_item(item_id: String) -> void:
	var slot: int = EquipmentData.slot_for(item_id)
	if slot >= 0 and _equipped.get(slot, "") == item_id:
		unequip_slot(slot)


## True when `item_id` is the piece currently equipped in its slot.
func is_equipped(item_id: String) -> bool:
	var slot: int = EquipmentData.slot_for(item_id)
	return slot >= 0 and _equipped.get(slot, "") == item_id


## The item_id equipped in `slot`, or "" when the slot is empty.
func equipped_in_slot(slot: int) -> String:
	return _equipped.get(slot, "")


## A copy of the equipped map ({ slot_int: item_id }) — safe to iterate / hand to PlayerAvatar.
func get_equipped() -> Dictionary:
	return _equipped.duplicate()


## Clears the whole loadout (used by new-game). Signals once when something was equipped.
func clear() -> void:
	if not _equipped.is_empty():
		_equipped.clear()
		loadout_changed.emit()


## ---- SAVE / LOAD ----

## JSON-safe snapshot: slot ints are stringified as keys (JSON object keys are strings anyway).
func serialize() -> Dictionary:
	var out: Dictionary = {}
	for slot: Variant in _equipped:
		out[str(slot)] = _equipped[slot]
	return out


## Restores from a serialize() snapshot (string slot keys). Entries whose item_id no longer maps
## to the stored slot are dropped, so stale/renamed equipment can't wedge a slot.
func deserialize(data: Dictionary) -> void:
	_equipped.clear()
	for key: Variant in data:
		var slot: int = int(str(key))
		var item_id: String = str(data[key])
		if EquipmentData.slot_for(item_id) == slot:
			_equipped[slot] = item_id
	loadout_changed.emit()
