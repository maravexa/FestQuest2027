## IAModeRegistry — maps a mode id (and the menu's mode index) to a fresh IAGameMode instance.
##
## The single place "which modes exist" lives, so the setup dropdown, the map editor's default-mode
## picker, and IAWorld all agree. Mode ids are StringNames; the display order matches the menu's
## IAMainController.MODES list so an index from the dropdown resolves to the right mode.
class_name IAModeRegistry
extends RefCounted

const DEATHMATCH: StringName = &"deathmatch"
const CTF: StringName = &"ctf"
const CONTROL: StringName = &"control"
static var _providers: Dictionary = {}


## Every mode id, in display order (matches IAMainController.MODES).
static func mode_ids() -> Array[StringName]:
	var ids: Array[StringName] = [DEATHMATCH, CTF, CONTROL]
	for id: StringName in _providers: ids.append(id)
	return ids


## The human-readable label for a mode id.
static func display_name(mode_id: StringName) -> String:
	if _providers.has(mode_id): return _providers[mode_id].label
	match mode_id:
		DEATHMATCH:
			return "Deathmatch"
		CTF:
			return "Capture the Flag (Prototype)"
		CONTROL:
			return "Control (Prototype)"
		_:
			return "Deathmatch"


## The mode id at the given menu/dropdown index (clamped), defaulting to Deathmatch.
static func mode_id_at(index: int) -> StringName:
	var ids: Array[StringName] = mode_ids()
	if ids.is_empty():
		return DEATHMATCH
	return ids[clampi(index, 0, ids.size() - 1)]


## The menu/dropdown index for a mode id (0 = Deathmatch when unknown).
static func index_of(mode_id: StringName) -> int:
	var idx: int = mode_ids().find(mode_id)
	return idx if idx >= 0 else 0


## A fresh IAGameMode instance for the given id (defaults to Deathmatch for an unknown id).
static func make(mode_id: StringName) -> IAGameMode:
	if _providers.has(mode_id):
		var mode: Variant = _providers[mode_id].factory.call()
		return mode if mode is IAGameMode else IAModeDeathmatch.new()
	match mode_id:
		CTF:
			return IAModeCTF.new()
		CONTROL:
			return IAModeControl.new()
		_:
			return IAModeDeathmatch.new()


## Reviewed executable adapters only; data packs cannot provide callable factories.
static func register_mode(id: StringName, label: String, factory: Callable, mod_id: StringName = &"") -> bool:
	if id == &"" or id in [DEATHMATCH, CTF, CONTROL] or label.strip_edges().is_empty() or not factory.is_valid(): return false
	var probe: Variant = factory.call()
	if not probe is IAGameMode: return false
	_providers[id] = {"label": label, "factory": factory, "owner": mod_id}
	return true

static func unregister_mod(mod_id: StringName) -> void:
	for id: StringName in _providers.keys():
		if _providers[id].owner == mod_id: _providers.erase(id)
