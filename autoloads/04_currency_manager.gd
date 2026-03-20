## CurrencyMgr — manages Doubloons (stored as copper int) and Credits.
## Doubloons are the FestQuest 2D currency; Credits are the FF27 currency.
extends Node

signal doubloons_changed(new_amount: int)
signal credits_changed(new_amount: int)

var _doubloons: int = 0  # stored in copper units
var _credits: int = 0

# ---------------------------------------------------------------------------
# Doubloons
# ---------------------------------------------------------------------------

func add_doubloons(copper_amount: int) -> void:
	_doubloons += copper_amount
	doubloons_changed.emit(_doubloons)

## Attempts to spend copper_amount doubloons. Returns false if insufficient.
func spend_doubloons(copper_amount: int) -> bool:
	if _doubloons < copper_amount:
		return false
	_doubloons -= copper_amount
	doubloons_changed.emit(_doubloons)
	return true

## Returns raw copper total.
func get_doubloons_raw() -> int:
	return _doubloons

## Returns a display-friendly breakdown: {gold: int, silver: int, copper: int}.
@warning_ignore("integer_division")
func get_doubloons_display() -> Dictionary:
	var remaining: int = _doubloons
	var gold: int = remaining / Constants.GOLD
	remaining -= gold * Constants.GOLD
	var silver: int = remaining / Constants.SILVER
	remaining -= silver * Constants.SILVER
	return {"gold": gold, "silver": silver, "copper": remaining}

# ---------------------------------------------------------------------------
# Credits
# ---------------------------------------------------------------------------

func add_credits(amount: int) -> void:
	_credits += amount
	credits_changed.emit(_credits)

## Attempts to spend credits. Returns false if insufficient.
func spend_credits(amount: int) -> bool:
	if _credits < amount:
		return false
	_credits -= amount
	credits_changed.emit(_credits)
	return true

func get_credits() -> int:
	return _credits

# ---------------------------------------------------------------------------
# Serialization helpers (called by SaveManager)
# ---------------------------------------------------------------------------

func serialize() -> Dictionary:
	return {"doubloons": _doubloons, "credits": _credits}

func deserialize(data: Dictionary) -> void:
	_doubloons = data.get("doubloons", 0)
	_credits = data.get("credits", 0)
	doubloons_changed.emit(_doubloons)
	credits_changed.emit(_credits)
