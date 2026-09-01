## CombatEvent — one structured, engine-side record of a single combat occurrence.
##
## Built by CombatEventRecorder from the TCGMatchManager's signals so a headless / modding
## context can consume the combat log as DATA (actor / target / keyword / amount / element)
## instead of re-parsing the UI's rendered display strings. It is never rendered directly —
## the UI keeps building its own human-readable lines; this is the machine-readable mirror.
##
## Positions use the TCGNotation square standard ("e2", "b4"; see tcg_notation.gd): captured at
## record time, because a square is only knowable while the creature still stands on it.
class_name CombatEvent
extends RefCounted

var seq: int = 0                   ## 0-based position in this match's event stream
var t_ms: int = 0                  ## milliseconds since match setup (wall clock, pause-agnostic)
var kind: StringName = &""        ## e.g. &"attack", &"kill", &"element_stack", &"bloodlust", &"loot"
var turn: int = 0                  ## game-turn number when the event fired
var phase: int = 0                 ## Constants.TurnPhase at fire time
var actor: String = ""             ## source creature display name ("" if none)
var actor_id: StringName = &""     ## source card id ("" if none)
var actor_sq: String = ""          ## source's square in TCGNotation ("" when off-board / none)
var actor_side: int = -1           ## 1 = P1 (engine `true` side), 0 = P2, -1 = n/a
var target: String = ""            ## affected creature display name ("" if none)
var target_id: StringName = &""    ## affected card id ("" if none)
var target_sq: String = ""         ## target's square in TCGNotation ("" when off-board / none)
var target_side: int = -1          ## 1 = P1, 0 = P2, -1 = n/a
var keyword: StringName = &""      ## the keyword that drove the event, if any
var amount: int = 0                ## primary magnitude (damage, heal, stacks, …)
var element: int = -1              ## Constants.ElementType, or -1 if not element-typed
var data: Dictionary = {}          ## full overflow payload (the raw signal result dict, etc.)

## Flat, Variant-safe snapshot for headless / mod consumption or logging to disk.
func to_dict() -> Dictionary:
	return {
		"seq": seq, "t_ms": t_ms,
		"kind": kind, "turn": turn, "phase": phase,
		"actor": actor, "actor_id": actor_id, "actor_sq": actor_sq, "actor_side": actor_side,
		"target": target, "target_id": target_id, "target_sq": target_sq, "target_side": target_side,
		"keyword": keyword, "amount": amount, "element": element,
		"data": data,
	}

func _to_string() -> String:
	var actor_ref: String = actor if actor_sq.is_empty() else "%s %s" % [actor, actor_sq]
	var target_ref: String = target if target_sq.is_empty() else "%s %s" % [target, target_sq]
	var arrow: String = (" -> " + target_ref) if target_ref != "" else ""
	var mag: String = (" (%d)" % amount) if amount != 0 else ""
	return "[%02d:%d] %s %s%s%s" % [turn, phase, String(kind), actor_ref, arrow, mag]
