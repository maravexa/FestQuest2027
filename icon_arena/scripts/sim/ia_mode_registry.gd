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


## Every mode id, in display order (matches IAMainController.MODES).
static func mode_ids() -> Array[StringName]:
	return [DEATHMATCH, CTF, CONTROL]


## The human-readable label for a mode id.
static func display_name(mode_id: StringName) -> String:
	match mode_id:
		DEATHMATCH:
			return "Deathmatch"
		CTF:
			return "Capture the Flag"
		CONTROL:
			return "Control"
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
	match mode_id:
		CTF:
			return IAModeCTF.new()
		CONTROL:
			return IAModeControl.new()
		_:
			return IAModeDeathmatch.new()
