## CombatEventRecorder — subscribes to a TCGMatchManager's signals and turns each combat
## occurrence into a structured CombatEvent (see combat_event.gd). The result is a queryable,
## UI-free event stream for mod debugging and headless replay; it never mutates the match.
##
## Attach with setup(match_manager). Read the accumulated `events`, pull `to_dicts()` for a
## Variant-safe snapshot, or connect to `combat_event` for a live structured feed. The existing
## UI combat log is unchanged — this is an additive, parallel data sink fed off the same signals.
class_name CombatEventRecorder
extends RefCounted

## Live structured feed — one emission per recorded event.
signal combat_event(event: CombatEvent)

## Every event recorded this match, in order.
var events: Array[CombatEvent] = []

var _mm: TCGMatchManager = null

## Connects to every combat-relevant signal on the match manager. Pure-UI signals
## (player_*, _ai_play_planned, coin_flip_resolved, player_play_phase_started) are skipped.
func setup(mm: TCGMatchManager) -> void:
	_mm = mm
	mm.phase_changed.connect(_on_phase_changed)
	mm.turn_started.connect(_on_turn_started)
	mm.match_started.connect(_on_match_started)
	mm.match_ended.connect(_on_match_ended)
	mm.creature_spawned.connect(_on_creature_spawned)
	mm.creature_state_changed.connect(_on_creature_state_changed)
	mm.creature_killed.connect(_on_creature_killed)
	mm.creature_stunned.connect(_on_creature_stunned)
	mm.creature_frozen.connect(_on_creature_frozen)
	mm.attack_resolved.connect(_on_attack_resolved)
	mm.splash_resolved.connect(_on_splash_resolved)
	mm.splash_heal_resolved.connect(_on_splash_heal_resolved)
	mm.parry_resolved.connect(_on_parry_resolved)
	mm.momentum_chain.connect(_on_momentum_chain)
	mm.element_stack_applied.connect(_on_element_stack_applied)
	mm.shield_reset.connect(_on_shield_reset)
	mm.gear_equipped.connect(_on_gear_equipped)
	mm.special_played.connect(_on_special_played)
	mm.conjure_resolved.connect(_on_conjure_resolved)
	mm.recycle_resolved.connect(_on_recycle_resolved)
	mm.direct_damage_dealt.connect(_on_direct_damage_dealt)
	mm.burn_tick.connect(_on_burn_tick)
	mm.poison_tick.connect(_on_poison_tick)
	mm.storm_tick.connect(_on_storm_tick)
	mm.sanguine_drain.connect(_on_sanguine_drain)
	mm.deckout_damage.connect(_on_deckout_damage)
	mm.bloodlust_triggered.connect(_on_bloodlust_triggered)
	mm.bonehunter_triggered.connect(_on_bonehunter_triggered)
	mm.soul_reaper_triggered.connect(_on_soul_reaper_triggered)
	mm.gear_looted.connect(_on_gear_looted)

## Variant-safe snapshot of the whole stream (e.g. to write to disk or hand to a mod).
func to_dicts() -> Array:
	var out: Array = []
	for ev: CombatEvent in events:
		out.append(ev.to_dict())
	return out

func clear() -> void:
	events.clear()

# ---------------------------------------------------------------------------
# Internals
# ---------------------------------------------------------------------------

func _name_of(c: Variant) -> String:
	var inst: TCGCardInstance = c as TCGCardInstance
	if inst != null and inst.definition != null:
		return inst.definition.card_name
	return ""

func _id_of(c: Variant) -> StringName:
	var inst: TCGCardInstance = c as TCGCardInstance
	if inst != null and inst.definition != null:
		return inst.definition.id
	return &""

## Builds a CombatEvent, stamps the current turn/phase from the match manager, records it, and
## emits the live feed. Returns nothing — handlers call this once per occurrence.
func _record(kind: StringName, actor: Variant, target: Variant, keyword: StringName, amount: int, element: int, data: Dictionary) -> void:
	var ev: CombatEvent = CombatEvent.new()
	ev.kind = kind
	ev.actor = _name_of(actor)
	ev.actor_id = _id_of(actor)
	ev.target = _name_of(target)
	ev.target_id = _id_of(target)
	ev.keyword = keyword
	ev.amount = amount
	ev.element = element
	ev.data = data
	if _mm != null:
		ev.turn = _mm.current_turn
		ev.phase = int(_mm.current_phase)
	events.append(ev)
	combat_event.emit(ev)

# --- Turn / match flow ---

func _on_phase_changed(phase: Constants.TurnPhase) -> void:
	_record(&"phase_change", null, null, &"", 0, -1, {"phase": int(phase)})

func _on_turn_started(turn_num: int, is_player: bool) -> void:
	_record(&"turn_start", null, null, &"", turn_num, -1, {"is_player": is_player})

func _on_match_started() -> void:
	_record(&"match_start", null, null, &"", 0, -1, {})

func _on_match_ended(result: String) -> void:
	_record(&"match_end", null, null, &"", 0, -1, {"result": result})

# --- Creature lifecycle ---

func _on_creature_spawned(card: TCGCardInstance, row: Constants.BoardRow, slot: int) -> void:
	_record(&"spawn", card, null, &"", 0, -1, {"row": int(row), "slot": slot})

func _on_creature_state_changed(card: TCGCardInstance, new_state: Constants.CreatureState) -> void:
	_record(&"state_change", card, null, &"", int(new_state), -1, {})

func _on_creature_killed(card: TCGCardInstance) -> void:
	_record(&"kill", null, card, &"", 0, -1, {})

func _on_creature_stunned(card: TCGCardInstance) -> void:
	_record(&"stun", null, card, &"STUN", 0, -1, {})

func _on_creature_frozen(card: TCGCardInstance) -> void:
	_record(&"freeze", null, card, &"", 0, -1, {})

# --- Attack / damage ---

func _on_attack_resolved(attacker: TCGCardInstance, target: TCGCardInstance, result: Dictionary) -> void:
	var kind: StringName = &"attack"
	var amount: int = int(result.get("total_damage", int(result.get("hp_lost", 0)) + int(result.get("shield_absorbed", 0))))
	if result.get("dodged", false):
		kind = &"dodge"
		amount = 0
	elif result.get("cleansed", false):
		kind = &"cleanse"
	elif result.has("research_buff"):
		kind = &"research"
	elif int(result.get("healed", 0)) > 0 or result.get("is_heal", false):
		kind = &"heal"
		amount = int(result.get("healed", result.get("heal", 0)))
	_record(kind, attacker, target, result.get("keyword", &""), amount, int(result.get("element", -1)), result)

func _on_splash_resolved(attacker: TCGCardInstance, primary_target: TCGCardInstance, splash_target: TCGCardInstance, result: Dictionary) -> void:
	_record(&"splash", attacker, splash_target, &"SPLASH", int(result.get("total_damage", 0)), int(result.get("element", -1)), {"primary_id": _id_of(primary_target), "result": result})

func _on_splash_heal_resolved(attacker: TCGCardInstance, primary_target: TCGCardInstance, splash_target: TCGCardInstance, healed: int) -> void:
	_record(&"splash_heal", attacker, splash_target, &"SPLASH", healed, -1, {"primary_id": _id_of(primary_target)})

func _on_parry_resolved(defender: TCGCardInstance, attacker: TCGCardInstance, damage: int, element: Constants.ElementType) -> void:
	_record(&"parry", defender, attacker, &"PARRY", damage, int(element), {})

func _on_momentum_chain(attacker: TCGCardInstance, killed_target: TCGCardInstance, killed_pos: Dictionary, chain_results: Array) -> void:
	_record(&"momentum", attacker, killed_target, &"MOMENTUM", 0, -1, {"killed_pos": killed_pos, "chain_count": chain_results.size()})

func _on_element_stack_applied(target: TCGCardInstance, element: Constants.ElementType, new_count: int) -> void:
	_record(&"element_stack", null, target, &"", new_count, int(element), {})

# --- Board / gear / specials ---

func _on_shield_reset(card: TCGCardInstance, shield_value: int) -> void:
	_record(&"shield_reset", null, card, &"", shield_value, -1, {})

func _on_gear_equipped(creature: TCGCardInstance, gear: TCGCardInstance) -> void:
	_record(&"equip", creature, null, &"", 0, -1, {"gear": _name_of(gear), "gear_id": _id_of(gear)})

func _on_special_played(card: TCGCardInstance, result: Dictionary) -> void:
	_record(&"special", card, null, &"", 0, -1, {"result": result})

func _on_conjure_resolved(attacker: TCGCardInstance, result: Dictionary) -> void:
	_record(&"conjure", attacker, null, &"GRAVE_ROB", 0, -1, {"result": result})

func _on_recycle_resolved(attacker: TCGCardInstance, result: Dictionary) -> void:
	_record(&"recycle", attacker, null, &"RECYCLE", 0, -1, {"result": result})

func _on_direct_damage_dealt(attacker: TCGCardInstance, target_is_player: bool, damage: int, element: Constants.ElementType) -> void:
	_record(&"direct_damage", attacker, null, &"", damage, int(element), {"target_is_player": target_is_player})

# --- End-phase ticks ---

func _on_burn_tick(creature: TCGCardInstance, stacks: int, result: Dictionary) -> void:
	_record(&"burn", null, creature, &"", stacks, int(Constants.ElementType.FIRE), {"result": result})

func _on_poison_tick(creature: TCGCardInstance, stacks: int, result: Dictionary) -> void:
	_record(&"poison", null, creature, &"", stacks, int(Constants.ElementType.POISON), {"result": result})

func _on_storm_tick(creature: TCGCardInstance, stacks: int, result: Dictionary) -> void:
	_record(&"storm", null, creature, &"", stacks, int(Constants.ElementType.STORM), {"result": result})

func _on_sanguine_drain(creature: TCGCardInstance, stacks: int) -> void:
	_record(&"sanguine", null, creature, &"", stacks, int(Constants.ElementType.SANGUINE), {})

func _on_deckout_damage(is_player: bool, damage: int) -> void:
	_record(&"deckout", null, null, &"", damage, -1, {"is_player": is_player})

# --- Previously-silent stat mutations (new signals) ---

func _on_bloodlust_triggered(creature: TCGCardInstance) -> void:
	_record(&"bloodlust", creature, null, &"BLOODLUST", 1, -1, {})

func _on_bonehunter_triggered(creature: TCGCardInstance) -> void:
	_record(&"bonehunter", creature, null, &"BONEHUNTER", 1, -1, {})

func _on_soul_reaper_triggered(creature: TCGCardInstance, healed: int) -> void:
	_record(&"soul_reaper", creature, null, &"SOUL_REAPER", healed, -1, {})

func _on_gear_looted(attacker: TCGCardInstance, victim: TCGCardInstance, gear: TCGCardInstance) -> void:
	_record(&"loot", attacker, victim, &"LOOT", 0, -1, {"gear": _name_of(gear), "gear_id": _id_of(gear)})
