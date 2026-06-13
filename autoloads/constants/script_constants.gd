## script_constants.gd — constants for the Scripts crafting system (Script Forge).
## Imported by the Constants facade autoload. Never import directly; access through
## Constants.RAM_BUDGET_BY_RARITY / Constants.OPERATOR_SLOTS_BY_RARITY.
extends RefCounted

const _Core = preload("res://autoloads/constants/core_enums.gd")

## Per-device RAM budget enforced at compile time, keyed by the script's highest firmware
## rarity (the most capable firmware sets the device class). A script may not compile if its
## total RAM exceeds this. Numbers derived from the design's worked examples
## (self_cleanse = 13 RAM on exotic firmware); tune here.
const RAM_BUDGET_BY_RARITY: Dictionary = {
	_Core.Rarity.COMMON: 4,
	_Core.Rarity.ODD:    6,
	_Core.Rarity.RARE:   9,
	_Core.Rarity.EXOTIC: 13,
}

## How many extra function slots (AND / OR) or negations (NOT) one operator snippet grants,
## by its rarity: COMMON = 1, ODD = 2, RARE = 3, EXOTIC = 4. An operator may only cover
## functions whose rarity is ≤ the operator's own rarity (common operator → common functions
## only; exotic operator → any rarity).
const OPERATOR_SLOTS_BY_RARITY: Dictionary = {
	_Core.Rarity.COMMON: 1,
	_Core.Rarity.ODD:    2,
	_Core.Rarity.RARE:   3,
	_Core.Rarity.EXOTIC: 4,
}
