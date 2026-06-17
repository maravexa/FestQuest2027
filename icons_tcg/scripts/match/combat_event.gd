## CombatEvent — one structured, engine-side record of a single combat occurrence.
##
## Built by CombatEventRecorder from the TCGMatchManager's signals so a headless / modding
## context can consume the combat log as DATA (actor / target / keyword / amount / element)
## instead of re-parsing the UI's rendered display strings. It is never rendered directly —
## the UI keeps building its own human-readable lines; this is the machine-readable mirror.
class_name CombatEvent
extends RefCounted

var kind: StringName = &""        ## e.g. &"attack", &"kill", &"element_stack", &"bloodlust", &"loot"
var turn: int = 0                  ## game-turn number when the event fired
var phase: int = 0                 ## Constants.TurnPhase at fire time
var actor: String = ""             ## source creature display name ("" if none)
var actor_id: StringName = &""     ## source card id ("" if none)
var target: String = ""            ## affected creature display name ("" if none)
var target_id: StringName = &""    ## affected card id ("" if none)
var keyword: StringName = &""      ## the keyword that drove the event, if any
var amount: int = 0                ## primary magnitude (damage, heal, stacks, …)
var element: int = -1              ## Constants.ElementType, or -1 if not element-typed
var data: Dictionary = {}          ## full overflow payload (the raw signal result dict, etc.)

## Flat, Variant-safe snapshot for headless / mod consumption or logging to disk.
func to_dict() -> Dictionary:
	return {
		"kind": kind, "turn": turn, "phase": phase,
		"actor": actor, "actor_id": actor_id,
		"target": target, "target_id": target_id,
		"keyword": keyword, "amount": amount, "element": element,
		"data": data,
	}

func _to_string() -> String:
	var arrow: String = (" -> " + target) if target != "" else ""
	var mag: String = (" (%d)" % amount) if amount != 0 else ""
	return "[%02d:%d] %s %s%s%s" % [turn, phase, String(kind), actor, arrow, mag]
