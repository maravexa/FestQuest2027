## BlacksmithManager (autoload) — the player-facing weapon economy: FORGE a weapon from owned components
## and DISASSEMBLE existing gear back into components. Owns the player-forged WeaponBlueprints (registered
## into WeaponBlueprintRegistry so they equip + render like core weapons) and persists them via
## FF27SaveManager.
##
## Components are ordinary inventory items (ItemDatabase resolves their name/category from
## WeaponComponentRegistry): disassembly ADDS them, forging CONSUMES them. The forged weapon is itself an
## inventory item (its blueprint id) that equips through EquipmentData → PlayerAvatar → WeaponAssembler.
##
## No class_name: the autoload registration provides the global `BlacksmithManager`.
extends Node

## Emitted after a successful forge / disassemble so UIs can refresh.
signal weapon_forged(weapon_id: String)
signal gear_disassembled(item_id: String)

## Player-forged blueprints (also registered into WeaponBlueprintRegistry at runtime).
var _forged: Array[WeaponBlueprint] = []
## Monotonic id counter so each distinct forged weapon gets a stable, save-safe id.
var _next_index: int = 0


# ── Forge ────────────────────────────────────────────────────────────────────────────────────────

## True when `weapon_type` is valid, every REQUIRED class has a chosen component, and the player owns
## each chosen component. (Optional classes may be absent.)
func can_forge(weapon_type: StringName, components: Dictionary) -> bool:
	var t: Dictionary = BlacksmithDatabase.template(weapon_type)
	if t.is_empty():
		return false
	for cls: StringName in t["classes"]["required"]:
		var cid: String = str(components.get(String(cls), ""))
		if cid == "":
			return false
	for cls: Variant in components:
		var cid: String = str(components[cls])
		if cid != "" and InventoryManager.get_quantity(cid) <= 0:
			return false
	return true


## Forges a weapon from `components` ({ class -> component_id }): consumes the components and grants the
## assembled weapon (its blueprint id) to the inventory. Returns the new weapon's item id, or "" on
## failure (invalid type / missing component). Re-forging the same recipe reuses the existing blueprint id.
func forge(weapon_type: StringName, components: Dictionary) -> String:
	if not can_forge(weapon_type, components):
		return ""
	# Consume the chosen components.
	for cls: Variant in components:
		var cid: String = str(components[cls])
		if cid != "":
			InventoryManager.remove_item(cid, 1)
	# Reuse an identical blueprint if one was already forged, else mint a new one.
	var bp: WeaponBlueprint = _find_matching(weapon_type, components)
	if bp == null:
		bp = _make_blueprint(weapon_type, components)
		_forged.append(bp)
		WeaponBlueprintRegistry.register_runtime(bp)
	var item_id: String = _grant_item_for(bp)
	weapon_forged.emit(item_id)
	return item_id


## Grants a fully-specified weapon (e.g. BOUGHT from a vendor) WITHOUT consuming components: mints (or
## reuses) its blueprint, registers + persists it like a forged weapon, and adds it to the inventory.
## `display_name` overrides the derived name (vendor weapons carry flavour names). Returns the weapon's
## item id, or "" for an invalid weapon type.
func grant(weapon_type: StringName, components: Dictionary, display_name: String = "") -> String:
	if BlacksmithDatabase.template(weapon_type).is_empty():
		return ""
	var clean: Dictionary = _clean_components(components)
	var bp: WeaponBlueprint = _find_matching(weapon_type, clean)
	if bp == null:
		bp = _make_blueprint(weapon_type, clean)
		if display_name.strip_edges() != "":
			bp.display_name = display_name
		_forged.append(bp)
		WeaponBlueprintRegistry.register_runtime(bp)
	var item_id: String = _grant_item_for(bp)
	weapon_forged.emit(item_id)
	return item_id


## Grants an instance of an ALREADY-REGISTERED blueprint — an authored .tres weapon a vendor sells
## (e.g. bp_bow_gull) — WITHOUT consuming components. Returns the inventory item id (a fresh per-instance
## id for a ranged family so its loaded ammo is independent, else the shared blueprint id), or "" when
## `bp_id` isn't a known blueprint. The authored blueprint stays the shared TYPE (name/model/stats).
func grant_blueprint(bp_id: StringName) -> String:
	var bp: WeaponBlueprint = WeaponBlueprintRegistry.get_blueprint(bp_id)
	if bp == null:
		return ""
	var item_id: String = _grant_item_for(bp)
	weapon_forged.emit(item_id)
	return item_id


## Grants ONE assembled weapon `bp` to the inventory and returns its inventory item id. For a RANGED family
## (and RANGED_ENABLED) each grant mints a fresh per-INSTANCE id (so two identical guns hold independent
## loaded ammo — ranged spec decision #1); the blueprint stays the shared TYPE. Every other weapon stacks by
## blueprint id exactly as before (flag-off ranged weapons fall here too → inert stackable melee clubs).
func _grant_item_for(bp: WeaponBlueprint) -> String:
	if RangedConstants.RANGED_ENABLED and RangedConstants.is_ranged_family(bp.weapon_type):
		var iid: StringName = RangedStateStore.create_instance(bp.id)
		InventoryManager.add_item(String(iid), 1)
		return String(iid)
	InventoryManager.add_item(String(bp.id), 1)
	return String(bp.id)


## Disassembles one `item_id` from the inventory into its component items (BlacksmithDatabase.DISASSEMBLY).
## Returns false when the item isn't disassemblable or isn't owned.
func disassemble(item_id: String) -> bool:
	if not BlacksmithDatabase.can_disassemble(item_id):
		return false
	if not InventoryManager.remove_item(item_id, 1):
		return false
	for cid: Variant in BlacksmithDatabase.components_from(item_id):
		InventoryManager.add_item(String(cid), 1)
	gear_disassembled.emit(item_id)
	return true


# ── Blueprint construction ─────────────────────────────────────────────────────────────────────────

func _make_blueprint(weapon_type: StringName, components: Dictionary) -> WeaponBlueprint:
	var t: Dictionary = BlacksmithDatabase.template(weapon_type)
	var bp := WeaponBlueprint.new()
	_next_index += 1
	bp.id = StringName("bp_forged_%d" % _next_index)
	bp.weapon_type = weapon_type
	bp.slot = int(t.get("slot", 0))
	bp.attach = t.get("attach", &"RightHand")
	bp.model_height = float(t.get("model_height", 0.8))
	bp.model_pos = BlacksmithDatabase.HELD_GRIP_NUDGE   # grip-to-hand alignment (shared with the editor)
	bp.components = _clean_components(components)
	bp.display_name = _derive_name(weapon_type, bp.components)
	return bp


## A display name from the striker variety, e.g. "Gold Sword" / "Iron Axe". Falls back to the type name.
func _derive_name(weapon_type: StringName, components: Dictionary) -> String:
	for key: StringName in [&"blade", &"head", &"bow"]:
		var cid: String = str(components.get(String(key), ""))
		if cid == "":
			continue
		var comp: WeaponComponent = WeaponComponentRegistry.get_component(StringName(cid))
		if comp != null:
			# Strip the part word so "Gold Blade" → "Gold", then append the weapon type.
			var lead: String = comp.display_name.split(" ")[0]
			return "%s %s" % [lead, String(weapon_type).capitalize()]
	return "Forged %s" % String(weapon_type).capitalize()


## Drops empty (None) optional classes from a components dict.
func _clean_components(components: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	for cls: Variant in components:
		var cid: String = str(components[cls])
		if cid != "":
			out[String(cls)] = cid
	return out


## An already-forged blueprint with the same type + exact components, or null.
func _find_matching(weapon_type: StringName, components: Dictionary) -> WeaponBlueprint:
	var want: Dictionary = _clean_components(components)
	for bp: WeaponBlueprint in _forged:
		if bp.weapon_type != weapon_type:
			continue
		if bp.components.size() != want.size():
			continue
		var same: bool = true
		for k: Variant in want:
			if str(bp.components.get(k, "")) != str(want[k]):
				same = false
				break
		if same:
			return bp
	return null


# ── Persistence (FF27SaveManager) ──────────────────────────────────────────────────────────────────

func serialize() -> Dictionary:
	var arr: Array = []
	for bp: WeaponBlueprint in _forged:
		arr.append(_bp_to_dict(bp))
	return {"forged": arr, "next_index": _next_index}


func deserialize(data: Dictionary) -> void:
	_forged.clear()
	_next_index = int(data.get("next_index", 0))
	for d: Variant in data.get("forged", []):
		if not (d is Dictionary):
			continue
		var bp: WeaponBlueprint = _bp_from_dict(d)
		if bp != null:
			_forged.append(bp)
			WeaponBlueprintRegistry.register_runtime(bp)


func _bp_to_dict(bp: WeaponBlueprint) -> Dictionary:
	return {
		"id": String(bp.id),
		"display_name": bp.display_name,
		"weapon_type": String(bp.weapon_type),
		"slot": bp.slot,
		"attach": String(bp.attach),
		"model_height": bp.model_height,
		"model_pos": [bp.model_pos.x, bp.model_pos.y, bp.model_pos.z],
		"components": bp.components.duplicate(true),
	}


func _bp_from_dict(d: Dictionary) -> WeaponBlueprint:
	var bp := WeaponBlueprint.new()
	bp.id = StringName(str(d.get("id", "")))
	if bp.id == &"":
		return null
	bp.display_name = str(d.get("display_name", ""))
	bp.weapon_type = StringName(str(d.get("weapon_type", "")))
	bp.slot = int(d.get("slot", 0))
	bp.attach = StringName(str(d.get("attach", "RightHand")))
	bp.model_height = float(d.get("model_height", 0.8))
	# Older saves predate model_pos — default them to the shared held-grip nudge so restored weapons
	# line up in the hand exactly like freshly forged ones.
	var mp: Variant = d.get("model_pos", null)
	if mp is Array and (mp as Array).size() >= 3:
		bp.model_pos = Vector3(float(mp[0]), float(mp[1]), float(mp[2]))
	else:
		bp.model_pos = BlacksmithDatabase.HELD_GRIP_NUDGE
	var comps: Variant = d.get("components", {})
	if comps is Dictionary:
		bp.components = (comps as Dictionary).duplicate(true)
	return bp
