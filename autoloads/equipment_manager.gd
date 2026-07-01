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

## Phase 1J: while a two-handed weapon (slot TWO_HANDED ⟺ hands==2) is held, the offhand/shield slot is
## cleared on equip AND blocked — a shield equip is refused rather than swapping the weapon back off.
## false → pre-1J behaviour (the TWO_HANDED ↔ OFFHAND SLOT_CONFLICTS still mutually-swap as before).
const TWO_HANDED_LOCKS_OFFHAND: bool = true

## Hand slots a shield / off-hand piece occupies — blocked while a 2H weapon is held.
const _OFFHAND_SLOTS: Array[int] = [EquipmentData.Slot.OFFHAND, EquipmentData.Slot.SPELL_LEFT]

## The held-gear hand slots (a weapon/shield/prop can occupy any of these). Used to relax save validation
## so a hand-targeted weapon (e.g. a 1H sword placed in OFFHAND) survives a save/reload — the STORED slot is
## authoritative for these, not the item's intrinsic slot_for.
const _HAND_SLOTS: Array[int] = [EquipmentData.Slot.WEAPON, EquipmentData.Slot.OFFHAND, EquipmentData.Slot.TWO_HANDED]

## slot(int, EquipmentData.Slot) → item_id(String). Only occupied slots are present.
var _equipped: Dictionary = {}
## slot(int) → palette_id(String) — the worn garment's colourway (ClothingPalette). Parallel to _equipped;
## a slot may be equipped with no palette (default look). Handed to PlayerAvatar.apply_loadout.
var _palettes: Dictionary = {}


## Equips `item_id` into its slot, replacing any current occupant. Returns false when the id
## isn't a wearable equipment piece. Re-equipping the same item in the same slot is a no-op.
func equip(item_id: String) -> bool:
	var slot: int = EquipmentData.slot_for(item_id)
	if slot < 0:
		return false
	if _equipped.get(slot, "") == item_id:
		return true
	# Phase 1J: a two-handed weapon (TWO_HANDED slot) is held → block off-hand / shield equips outright,
	# so a shield can't knock the weapon back off (the "lock" half of TWO_HANDED_LOCKS_OFFHAND).
	if TWO_HANDED_LOCKS_OFFHAND and _OFFHAND_SLOTS.has(slot) and _equipped.has(EquipmentData.Slot.TWO_HANDED):
		return false
	# Clear any mutually-exclusive slots (SUIT ↔ top/bottom, TWO_HANDED ↔ weapon/off-hand) before assigning,
	# so the single loadout_changed below covers the whole change.
	for s: int in EquipmentData.conflicting_slots(slot):
		_equipped.erase(s)
	# Phase 1J: equipping a two-handed weapon explicitly clears the off-hand hand slots (the "clear" half).
	if TWO_HANDED_LOCKS_OFFHAND and slot == EquipmentData.Slot.TWO_HANDED:
		for s: int in _OFFHAND_SLOTS:
			_equipped.erase(s)
			_palettes.erase(s)
		push_warning("[WEAPON] equip 2H → offhand locked")
	_equipped[slot] = item_id
	loadout_changed.emit()
	return true


## Equips overworld spell `spell_id` (SpellData) into a hand slot — SPELL_RIGHT or SPELL_LEFT — clearing
## whatever weapon/shield shared that hand (SLOT_CONFLICTS). The OTHER hand's spell is left alone, so a
## spell can be dual-wielded (one per hand). Returns false when the id isn't a spell or the slot isn't a
## hand-spell slot; re-equipping the same spell in the same hand is a no-op.
func equip_spell(slot: int, spell_id: String) -> bool:
	if not SpellData.is_spell(spell_id):
		return false
	if slot != EquipmentData.Slot.SPELL_RIGHT and slot != EquipmentData.Slot.SPELL_LEFT:
		return false
	if _equipped.get(slot, "") == spell_id:
		return true
	for s: int in EquipmentData.conflicting_slots(slot):
		_equipped.erase(s)
		_palettes.erase(s)
	_equipped[slot] = spell_id
	loadout_changed.emit()
	return true


## Equips a HELD WEAPON directly into a chosen hand — WEAPON (main / right) or OFFHAND (off / left) —
## bypassing the item's intrinsic slot so a 1H weapon can go off-hand and a 2H weapon can be single-wielded
## in either hand. Perk-gated (Might dual-wield chain); returns false (nothing changed) when the perk isn't
## unlocked so the UI can surface a toast. Non-weapons keep the plain equip() / equip_spell() paths.
func equip_to_hand(item_id: String, slot: int) -> bool:
	if slot != EquipmentData.Slot.WEAPON and slot != EquipmentData.Slot.OFFHAND:
		return false
	if not EquipmentData.is_weapon(item_id):
		return false
	if _equipped.get(slot, "") == item_id:
		return true
	var hands: int = EquipmentData.weapon_hands_for(item_id)
	# Perk gates. A 1H weapon in the MAIN hand is always allowed (the default). The off-hand and the
	# single-wielded two-hander each require their Might perk flag.
	if slot == EquipmentData.Slot.OFFHAND and hands == 1:
		if not SkillEffects.has_flag(SkillEffectDef.Channel.DUAL_WIELD):
			return false
	elif slot == EquipmentData.Slot.WEAPON and hands == 2:
		if not SkillEffects.has_flag(SkillEffectDef.Channel.DUAL_WIELD_2H_MAIN):
			return false
	elif slot == EquipmentData.Slot.OFFHAND and hands == 2:
		if not SkillEffects.has_flag(SkillEffectDef.Channel.DUAL_WIELD_2H_OFF):
			return false
	# Clear the target hand's conflicts (WEAPON clears TWO_HANDED/SPELL_RIGHT; OFFHAND clears
	# TWO_HANDED/SPELL_LEFT) — but NOT the other hand, so a single-wielded 2H in one hand frees the other.
	for s: int in EquipmentData.conflicting_slots(slot):
		_equipped.erase(s)
		_palettes.erase(s)
	_equipped[slot] = item_id
	_palettes.erase(slot)
	loadout_changed.emit()
	return true


## Clears whatever is equipped in `slot`. No-op (and no signal) when the slot is already empty.
func unequip_slot(slot: int) -> void:
	if _equipped.has(slot):
		_equipped.erase(slot)
		_palettes.erase(slot)
		loadout_changed.emit()


## Sets (or clears, when palette_id is "") the colourway worn in `slot`. No-op when the slot is empty.
func set_palette(slot: int, palette_id: String) -> void:
	if not _equipped.has(slot):
		return
	if palette_id == "":
		if not _palettes.has(slot):
			return
		_palettes.erase(slot)
	elif _palettes.get(slot, "") == palette_id:
		return
	else:
		_palettes[slot] = palette_id
	loadout_changed.emit()


## The palette id worn in `slot`, or "" when none.
func palette_in_slot(slot: int) -> String:
	return _palettes.get(slot, "")


## A copy of the palette map ({ slot_int: palette_id }) — handed to PlayerAvatar.apply_loadout.
func get_palettes() -> Dictionary:
	return _palettes.duplicate()


## Unequips `item_id` from whatever slot it actually occupies (searched — a weapon may be hand-targeted
## into a non-intrinsic slot, so trusting slot_for() would miss it).
func unequip_item(item_id: String) -> void:
	for slot: int in _equipped.keys():
		if _equipped[slot] == item_id:
			unequip_slot(slot)
			return


## True when `item_id` currently occupies ANY equipped slot (searched, for the same hand-targeting reason).
func is_equipped(item_id: String) -> bool:
	for slot: int in _equipped:
		if _equipped[slot] == item_id:
			return true
	return false


## The item_id equipped in `slot`, or "" when the slot is empty.
func equipped_in_slot(slot: int) -> String:
	return _equipped.get(slot, "")


## A copy of the equipped map ({ slot_int: item_id }) — safe to iterate / hand to PlayerAvatar.
func get_equipped() -> Dictionary:
	return _equipped.duplicate()


## Clears the whole loadout (used by new-game). Signals once when something was equipped.
func clear() -> void:
	if not _equipped.is_empty() or not _palettes.is_empty():
		_equipped.clear()
		_palettes.clear()
		loadout_changed.emit()


## ---- SAVE / LOAD ----

## JSON-safe snapshot: { "equipped": {slot: item}, "palettes": {slot: palette} } (slot ints stringified).
func serialize() -> Dictionary:
	var eq: Dictionary = {}
	for slot: Variant in _equipped:
		eq[str(slot)] = _equipped[slot]
	var pal: Dictionary = {}
	for slot: Variant in _palettes:
		pal[str(slot)] = _palettes[slot]
	return {"equipped": eq, "palettes": pal}


## Restores from a serialize() snapshot. Accepts both the new {equipped, palettes} shape and the legacy
## flat {slot: item} map (older saves). Entries whose item_id no longer maps to the stored slot are dropped,
## so stale/renamed equipment can't wedge a slot; a palette is kept only when its slot is still equipped.
func deserialize(data: Dictionary) -> void:
	_equipped.clear()
	_palettes.clear()
	var eq: Dictionary = data.get("equipped", null) if data.has("equipped") else data
	for key: Variant in eq:
		var slot: int = int(str(key))
		var item_id: String = str(eq[key])
		# Hand-spell slots hold a SpellData id (not an EquipmentData piece), so validate them against
		# SpellData. The held-gear HAND slots (WEAPON/OFFHAND/TWO_HANDED) accept any held piece — a weapon
		# may have been hand-targeted into a non-intrinsic slot (1H sword in OFFHAND, single-wielded 2H), so
		# the STORED slot is authoritative; we only require the item still resolves to some hand slot. Every
		# other slot keeps strict validation (drops stale/renamed gear).
		if slot == EquipmentData.Slot.SPELL_RIGHT or slot == EquipmentData.Slot.SPELL_LEFT:
			if SpellData.is_spell(item_id):
				_equipped[slot] = item_id
		elif _HAND_SLOTS.has(slot):
			if _HAND_SLOTS.has(EquipmentData.slot_for(item_id)):
				_equipped[slot] = item_id
		elif EquipmentData.slot_for(item_id) == slot:
			_equipped[slot] = item_id
	for key: Variant in data.get("palettes", {}):
		var slot: int = int(str(key))
		if _equipped.has(slot):
			_palettes[slot] = str(data["palettes"][key])
	loadout_changed.emit()
