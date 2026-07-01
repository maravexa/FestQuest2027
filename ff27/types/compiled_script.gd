## CompiledScript — the output of the Script Forge and the item equipped in the Script Slot
## (formerly the Hack Slot; compiled scripts replaced the old pre-made HackDefinition hacks).
##
## A script is firmware (1-3, one per device type) + an ordered list of function slots. The
## first slot is the free BASE function; each later slot is joined by an AND or OR operator
## and may carry a NOT (negate) flag. The snippet ids that built the script are recorded so a
## decompile (ScriptForge.decompile) can hand every snippet back for reuse.
##
## Built at runtime by ScriptForge (never authored as a .tres), so it serializes through
## to_dict() / from_dict() rather than Godot's resource saver.
class_name CompiledScript
extends Resource

@export var script_id: StringName = &""
@export var script_name: String = ""
## Firmware snippet ids (1-3, unique firmware_type).
@export var firmware: Array[StringName] = []
## Ordered function slots. Each entry: {"function_id": String, "join": String, "negate": bool}
## join ∈ {"BASE", "AND", "OR"}; the first slot is always "BASE".
@export var slots: Array = []
## Operator snippet ids consumed to grant the slots / negations above (for decompile return).
@export var operators: Array[StringName] = []
## Total RAM computed at compile time.
@export var total_ram: int = 0
## Display rarity = the highest rarity among all component snippets.
@export var display_rarity: Constants.Rarity = Constants.Rarity.COMMON


## All snippet ids consumed to build this script — firmware + operators + every slot's
## function. ScriptForge.decompile returns exactly these.
func consumed_snippets() -> Array[StringName]:
	var out: Array[StringName] = []
	for f: StringName in firmware:
		out.append(f)
	for op: StringName in operators:
		out.append(op)
	for slot: Dictionary in slots:
		out.append(StringName(slot.get("function_id", &"")))
	return out


func to_dict() -> Dictionary:
	var fw: Array = []
	for f: StringName in firmware:
		fw.append(String(f))
	var ops: Array = []
	for op: StringName in operators:
		ops.append(String(op))
	var slot_data: Array = []
	for slot: Dictionary in slots:
		slot_data.append({
			"function_id": String(slot.get("function_id", &"")),
			"join": String(slot.get("join", "AND")),
			"negate": bool(slot.get("negate", false)),
		})
	return {
		"script_id": String(script_id),
		"script_name": script_name,
		"firmware": fw,
		"slots": slot_data,
		"operators": ops,
		"total_ram": total_ram,
		"display_rarity": int(display_rarity),
	}


static func from_dict(data: Dictionary) -> CompiledScript:
	var s: CompiledScript = CompiledScript.new()
	s.script_id = StringName(data.get("script_id", ""))
	s.script_name = String(data.get("script_name", ""))
	var fw: Array[StringName] = []
	for f: String in data.get("firmware", []):
		fw.append(StringName(f))
	s.firmware = fw
	var ops: Array[StringName] = []
	for op: String in data.get("operators", []):
		ops.append(StringName(op))
	s.operators = ops
	var slot_data: Array = []
	for slot: Dictionary in data.get("slots", []):
		slot_data.append({
			"function_id": String(slot.get("function_id", "")),
			"join": String(slot.get("join", "AND")),
			"negate": bool(slot.get("negate", false)),
		})
	s.slots = slot_data
	s.total_ram = int(data.get("total_ram", 0))
	s.display_rarity = int(data.get("display_rarity", 0)) as Constants.Rarity
	return s
