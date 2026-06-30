## RangedStateStore (autoload) — the per-INSTANCE ranged-weapon state side table (ranged spec locked
## decision #1: "ammo lives on the weapon instance"). Equipment + inventory store a unique per-instance item
## id for a ranged weapon (minted here, registered as a blueprint alias in WeaponBlueprintRegistry); this
## store maps that instance_id to its blueprint (the TYPE: model/stats/name) and its mutable LOADED state
## (chambered ammo + reload timer). Keyed by the stable instance_id, so a load survives drop→pickup (the
## world item carries the id) and save→load identically.
##
## Serialized by FF27SaveManager AFTER blacksmith (so aliased blueprints exist) and BEFORE equipment (so an
## equipped instance resolves). No class_name — the autoload registration provides the global RangedStateStore.
extends Node

## reload_state values for a RangedState.
const RELOAD_IDLE: int = 0       ## not reloading
const RELOAD_RELOADING: int = 1  ## reload timer counting down (reload_remaining > 0)
const RELOAD_READY: int = 2      ## reload just completed (consumed by the firing controller)

## instance_id(StringName) -> {
##   blueprint_id: String,                       # the TYPE this instance is
##   loaded: Array[{ ammo_id: String, count: int }],  # chambered ammo (a LIST: blunderbuss/junk are mixed)
##   reload_state: int,                          # RELOAD_*
##   reload_remaining: float,                    # seconds left on the active reload
## }
var _instances: Dictionary = {}
## Monotonic counter so each minted instance gets a stable, save-safe id.
var _next_index: int = 0


## Mints a fresh, UNLOADED instance of `blueprint_id` (a ranged weapon TYPE), registers the instance→
## blueprint alias with WeaponBlueprintRegistry (so equip / inventory / assembler / stats resolve it), and
## returns the new instance id. Called by BlacksmithManager on forge / grant.
func create_instance(blueprint_id: StringName) -> StringName:
	_next_index += 1
	var iid: StringName = StringName("wpn_inst_%d" % _next_index)
	_instances[iid] = {
		"blueprint_id": String(blueprint_id),
		"loaded": [],
		"reload_state": RELOAD_IDLE,
		"reload_remaining": 0.0,
	}
	WeaponBlueprintRegistry.register_instance(iid, blueprint_id)
	return iid


## True when `iid` names a known ranged instance.
func is_instance(iid: StringName) -> bool:
	return _instances.has(iid)


## The blueprint (type) id of an instance, or &"" when unknown.
func blueprint_id_for(iid: StringName) -> StringName:
	return StringName(str(_instances.get(iid, {}).get("blueprint_id", "")))


## The mutable state dict for an instance (or {} when unknown). The firing controller (P2-D) mutates
## `loaded` / `reload_state` / `reload_remaining` in place through here.
func state_for(iid: StringName) -> Dictionary:
	return _instances.get(iid, {})


## Total chambered rounds across the loaded list (the blunderbuss may hold a mix).
func loaded_count(iid: StringName) -> int:
	var n: int = 0
	for entry: Dictionary in _instances.get(iid, {}).get("loaded", []):
		n += int(entry.get("count", 0))
	return n


## Forgets an instance (a consumed / destroyed weapon) and drops its blueprint alias.
func destroy_instance(iid: StringName) -> void:
	_instances.erase(iid)
	WeaponBlueprintRegistry.unregister_instance(iid)


func clear() -> void:
	for iid: StringName in _instances:
		WeaponBlueprintRegistry.unregister_instance(iid)
	_instances.clear()
	_next_index = 0


# ── Persistence (FF27SaveManager) ──────────────────────────────────────────────────────────────────

func serialize() -> Dictionary:
	return {"instances": _instances.duplicate(true), "next_index": _next_index}


func deserialize(data: Dictionary) -> void:
	clear()
	_next_index = int(data.get("next_index", 0))
	var saved: Dictionary = data.get("instances", {})
	for iid_str: Variant in saved:
		if not (saved[iid_str] is Dictionary):
			continue
		var iid: StringName = StringName(str(iid_str))
		_instances[iid] = (saved[iid_str] as Dictionary).duplicate(true)
		# Re-register the instance→blueprint alias so equipment / inventory resolve it after load.
		WeaponBlueprintRegistry.register_instance(iid, blueprint_id_for(iid))
