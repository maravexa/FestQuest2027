## CurrencyMgr — manages Doubloons (stored as copper int) and Credits.
## Doubloons are the FestQuest 2D currency; Credits are the FF27 currency.
extends Node

signal doubloons_changed(new_amount: int)
signal credits_changed(new_amount: int)

## Standalone persistence file. Currency totals are written here immediately on
## every change so they survive game restarts independent of save slots — mirroring
## how DeckMgr persists decks and the Card Editor persists custom cards to user://.
## SaveManager still serializes currency into save slots via serialize()/deserialize().
const CURRENCY_PATH := "user://currency.json"

var _doubloons: int = 0  # stored in copper units
var _credits: int = 0

func _ready() -> void:
	_load_from_disk()

# ---------------------------------------------------------------------------
# Doubloons
# ---------------------------------------------------------------------------

func add_doubloons(copper_amount: int) -> void:
	_doubloons += copper_amount
	_save_to_disk()
	doubloons_changed.emit(_doubloons)

## Attempts to spend copper_amount doubloons. Returns false if insufficient.
func spend_doubloons(copper_amount: int) -> bool:
	if _doubloons < copper_amount:
		return false
	_doubloons -= copper_amount
	_save_to_disk()
	doubloons_changed.emit(_doubloons)
	return true

## Returns raw copper total.
func get_doubloons_raw() -> int:
	return _doubloons

## Returns a display-friendly breakdown: {gold: int, silver: int, copper: int}.
func get_doubloons_display() -> Dictionary:
	var remaining: int = _doubloons
	var gold: int = int(remaining / float(Constants.GOLD))
	remaining -= gold * Constants.GOLD
	var silver: int = int(remaining / float(Constants.SILVER))
	remaining -= silver * Constants.SILVER
	return {"gold": gold, "silver": silver, "copper": remaining}

# ---------------------------------------------------------------------------
# Credits
# ---------------------------------------------------------------------------

func add_credits(amount: int) -> void:
	_credits += amount
	_save_to_disk()
	credits_changed.emit(_credits)

## Attempts to spend credits. Returns false if insufficient.
func spend_credits(amount: int) -> bool:
	if _credits < amount:
		return false
	_credits -= amount
	_save_to_disk()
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
	_save_to_disk()
	doubloons_changed.emit(_doubloons)
	credits_changed.emit(_credits)

# ---------------------------------------------------------------------------
# Standalone disk persistence (independent of save slots)
# ---------------------------------------------------------------------------

func _save_to_disk() -> void:
	var file: FileAccess = FileAccess.open(CURRENCY_PATH, FileAccess.WRITE)
	if file == null:
		push_warning("CurrencyMgr: cannot write currency to '%s'" % CURRENCY_PATH)
		return
	file.store_string(JSON.stringify(serialize(), "\t"))
	file.close()

func _load_from_disk() -> void:
	if not FileAccess.file_exists(CURRENCY_PATH):
		return
	var file: FileAccess = FileAccess.open(CURRENCY_PATH, FileAccess.READ)
	if file == null:
		push_warning("CurrencyMgr: cannot read currency from '%s'" % CURRENCY_PATH)
		return
	var text: String = file.get_as_text()
	file.close()
	var parsed: Variant = JSON.parse_string(text)
	if parsed is Dictionary:
		_doubloons = int((parsed as Dictionary).get("doubloons", 0))
		_credits = int((parsed as Dictionary).get("credits", 0))
