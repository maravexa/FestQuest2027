## CombatEventRecorder — subscribes to a TCGMatchManager's signals and turns each combat
## occurrence into a structured CombatEvent (see combat_event.gd). The result is a queryable,
## UI-free event stream for mod debugging, the match-history summary, and replay playback;
## it never mutates the match.
##
## Attach with setup(match_manager). Read the accumulated `events`, pull `to_dicts()` for a
## Variant-safe snapshot, or connect to `combat_event` for a live structured feed. The existing
## UI combat log is unchanged — this is an additive, parallel data sink fed off the same signals.
##
## Each event is stamped with a sequence number, milliseconds since setup, both parties' sides
## and their TCGNotation squares — captured at record time, because a square is only knowable
## while the creature still stands on it (kills read the manager's get_death_position capture).
class_name CombatEventRecorder
extends RefCounted

## Live structured feed — one emission per recorded event.
signal combat_event(event: CombatEvent)

## Every event recorded this match, in order.
var events: Array[CombatEvent] = []

var _mm: TCGMatchManager = null
## Time.get_ticks_msec() at setup — the zero point of every event's t_ms.
var _t0_ms: int = 0

## Connects to every combat-relevant signal on the match manager. Pure-UI signals
## (player_*, _ai_play_planned, player_play_phase_started) are skipped.
func setup(mm: TCGMatchManager) -> void:
	_mm = mm
	_t0_ms = Time.get_ticks_msec()
	mm.phase_changed.connect(_on_phase_changed)
	mm.turn_started.connect(_on_turn_started)
	mm.match_started.connect(_on_match_started)
	mm.match_ended.connect(_on_match_ended)
	mm.coin_flip_resolved.connect(_on_coin_flip_resolved)
	mm.creature_spawned.connect(_on_creature_spawned)
	mm.creature_state_changed.connect(_on_creature_state_changed)
	mm.creature_stance_changed.connect(_on_creature_stance_changed)
	mm.creature_killed.connect(_on_creature_killed)
	mm.creature_stunned.connect(_on_creature_stunned)
	mm.creature_frozen.connect(_on_creature_frozen)
	mm.creature_status_cleared.connect(_on_creature_status_cleared)
	mm.attack_resolved.connect(_on_attack_resolved)
	mm.splash_resolved.connect(_on_splash_resolved)
	mm.splash_heal_resolved.connect(_on_splash_heal_resolved)
	mm.parry_resolved.connect(_on_parry_resolved)
	mm.momentum_chain.connect(_on_momentum_chain)
	mm.element_stack_applied.connect(_on_element_stack_applied)
	mm.shield_reset.connect(_on_shield_reset)
	mm.gear_equipped.connect(_on_gear_equipped)
	mm.consumable_expired.connect(_on_consumable_expired)
	mm.consumable_healed.connect(_on_consumable_healed)
	mm.special_played.connect(_on_special_played)
	mm.conjure_resolved.connect(_on_conjure_resolved)
	mm.recycle_resolved.connect(_on_recycle_resolved)
	mm.direct_damage_dealt.connect(_on_direct_damage_dealt)
	mm.burn_tick.connect(_on_burn_tick)
	mm.poison_tick.connect(_on_poison_tick)
	mm.storm_tick.connect(_on_storm_tick)
	mm.environment_pulse.connect(_on_environment_pulse)
	mm.forward_order_started.connect(_on_forward_order_started)
	mm.sanguine_drain.connect(_on_sanguine_drain)
	mm.deckout_damage.connect(_on_deckout_damage)
	mm.despawn_applied.connect(_on_despawn_applied)
	mm.cards_drawn.connect(_on_cards_drawn)
	mm.upkeep_resolved.connect(_on_upkeep_resolved)
	mm.take_root_banked.connect(_on_take_root_banked)
	mm.turn_time_expired.connect(_on_turn_time_expired)
	mm.bloodlust_triggered.connect(_on_bloodlust_triggered)
	mm.soul_trap_triggered.connect(_on_soul_trap_triggered)
	mm.overshield_on_kill_triggered.connect(_on_overshield_on_kill_triggered)
	mm.bonehunter_triggered.connect(_on_bonehunter_triggered)
	mm.soul_reaper_triggered.connect(_on_soul_reaper_triggered)
	mm.gear_looted.connect(_on_gear_looted)
	mm.gear_disabled.connect(_on_gear_disabled)
	mm.gear_pickpocketed.connect(_on_gear_pickpocketed)
	mm.scraphunter_triggered.connect(_on_scraphunter_triggered)
	mm.feral_vengeance_triggered.connect(_on_feral_vengeance_triggered)
	mm.stun_keyword_triggered.connect(_on_stun_keyword_triggered)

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

## TCGNotation square for a live board creature, falling back to the manager's death-position
## capture (a kill event fires once the card is already in the graveyard).
func _square_of(c: Variant) -> String:
	var inst: TCGCardInstance = c as TCGCardInstance
	if inst == null or _mm == null or _mm.board_state == null:
		return ""
	var sq: String = TCGNotation.square_of(_mm.board_state, inst)
	if not sq.is_empty():
		return sq
	var death_pos: Dictionary = _mm.get_death_position(inst)
	if death_pos.is_empty():
		return ""
	return TCGNotation.square_for(bool(death_pos.get("is_player", inst.controller_is_player)),
		death_pos.get("row", Constants.BoardRow.FRONT), int(death_pos.get("slot", -1)))

func _side_of(c: Variant) -> int:
	var inst: TCGCardInstance = c as TCGCardInstance
	if inst == null:
		return -1
	return 1 if inst.controller_is_player else 0

## Builds a CombatEvent, stamps seq / elapsed ms / turn / phase / sides / squares, records it,
## and emits the live feed. Handlers call this once per occurrence.
func _record(kind: StringName, actor: Variant, target: Variant, keyword: StringName, amount: int, element: int, data: Dictionary) -> void:
	var ev: CombatEvent = CombatEvent.new()
	ev.seq = events.size()
	ev.t_ms = Time.get_ticks_msec() - _t0_ms
	ev.kind = kind
	ev.actor = _name_of(actor)
	ev.actor_id = _id_of(actor)
	ev.actor_sq = _square_of(actor)
	ev.actor_side = _side_of(actor)
	ev.target = _name_of(target)
	ev.target_id = _id_of(target)
	ev.target_sq = _square_of(target)
	ev.target_side = _side_of(target)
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

func _on_coin_flip_resolved(player_goes_first: bool) -> void:
	_record(&"coin_flip", null, null, &"", 0, -1, {"player_goes_first": player_goes_first})

func _on_turn_time_expired(is_player: bool) -> void:
	_record(&"turn_timeout", null, null, &"", 0, -1, {"is_player": is_player})

# --- Creature lifecycle ---

func _on_creature_spawned(card: TCGCardInstance, row: Constants.BoardRow, slot: int) -> void:
	_record(&"spawn", card, null, &"", 0, -1, {"row": int(row), "slot": slot})

func _on_creature_state_changed(card: TCGCardInstance, new_state: Constants.CreatureState) -> void:
	_record(&"state_change", card, null, &"", int(new_state), -1, {})

func _on_creature_stance_changed(card: TCGCardInstance, new_stance: Constants.Stance) -> void:
	_record(&"stance_change", card, null, &"", int(new_stance), -1, {})

func _on_creature_killed(card: TCGCardInstance) -> void:
	_record(&"kill", null, card, &"", 0, -1, {})

func _on_creature_stunned(card: TCGCardInstance) -> void:
	_record(&"stun", null, card, &"STUN", 0, -1, {})

func _on_creature_frozen(card: TCGCardInstance) -> void:
	_record(&"freeze", null, card, &"", 0, -1, {})

func _on_creature_status_cleared(card: TCGCardInstance, stun_cleared: bool, freeze_cleared: bool) -> void:
	_record(&"status_cleared", null, card, &"", 0, -1,
		{"stun": stun_cleared, "freeze": freeze_cleared})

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

func _on_consumable_expired(creature: TCGCardInstance, consumable: TCGCardInstance) -> void:
	_record(&"potion_expired", creature, null, &"", 0, -1,
		{"potion": _name_of(consumable), "potion_id": _id_of(consumable)})

func _on_consumable_healed(creature: TCGCardInstance, healed: int, damaged: int) -> void:
	_record(&"potion_tick", creature, null, &"", healed if healed > 0 else -damaged, -1,
		{"healed": healed, "damaged": damaged})

func _on_special_played(card: TCGCardInstance, result: Dictionary) -> void:
	_record(&"special", card, null, &"", 0, -1, {"result": result})

func _on_conjure_resolved(attacker: TCGCardInstance, result: Dictionary) -> void:
	_record(&"conjure", attacker, null, &"RAISE_DEAD", 0, -1, {"result": result})

func _on_recycle_resolved(attacker: TCGCardInstance, result: Dictionary) -> void:
	_record(&"recycle", attacker, null, &"RECYCLE", 0, -1, {"result": result})

func _on_direct_damage_dealt(attacker: TCGCardInstance, target_is_player: bool, damage: int, element: Constants.ElementType) -> void:
	_record(&"direct_damage", attacker, null, &"", damage, int(element), {"target_is_player": target_is_player})

# --- Draw / upkeep / end-phase ticks ---

func _on_cards_drawn(is_player: bool, count: int, deck_remaining: int) -> void:
	_record(&"draw", null, null, &"", count, -1, {"is_player": is_player, "deck_remaining": deck_remaining})

func _on_upkeep_resolved(creature: TCGCardInstance, keyword: StringName, healed: int, damaged: int, overheal: int) -> void:
	_record(&"upkeep", null, creature, keyword, healed if healed > 0 else -damaged, -1,
		{"healed": healed, "damaged": damaged, "overheal": overheal})

func _on_take_root_banked(creature: TCGCardInstance, amount: int) -> void:
	_record(&"take_root", creature, null, &"OVERHEAL_PER_UNSPENT_TURN", amount, -1, {})

func _on_burn_tick(creature: TCGCardInstance, stacks: int, result: Dictionary) -> void:
	_record(&"burn", null, creature, &"", stacks, int(Constants.ElementType.FIRE), {"result": result})

func _on_poison_tick(creature: TCGCardInstance, stacks: int, result: Dictionary) -> void:
	_record(&"poison", null, creature, &"", stacks, int(Constants.ElementType.POISON), {"result": result})

func _on_storm_tick(creature: TCGCardInstance, stacks: int, result: Dictionary) -> void:
	var clean: Dictionary = result.duplicate()
	clean.erase("arc_source")
	clean.erase("arc_target")
	_record(&"storm", result.get("arc_source"), creature, &"", stacks, int(Constants.ElementType.STORM), {"result": clean})

func _on_sanguine_drain(creature: TCGCardInstance, stacks: int) -> void:
	_record(&"sanguine", null, creature, &"", stacks, int(Constants.ElementType.SANGUINE), {})

func _on_deckout_damage(is_player: bool, damage: int) -> void:
	_record(&"deckout", null, null, &"", damage, -1, {"is_player": is_player})

func _on_despawn_applied(is_player: bool, amount: int, remaining: int) -> void:
	_record(&"despawn", null, null, &"SP_DRAIN", amount, -1, {"is_player": is_player, "remaining": remaining})

# --- Previously-silent stat mutations (new signals) ---

func _on_overshield_on_kill_triggered(creature: TCGCardInstance, amount: int) -> void:
	_record(&"overshield_on_kill", creature, null, &"OVERSHIELD_ON_KILL", amount, -1, {})

func _on_bloodlust_triggered(creature: TCGCardInstance) -> void:
	_record(&"bloodlust", creature, null, &"BLOODLUST", creature.get_keyword_count(&"BLOODLUST"), -1, {})

func _on_soul_trap_triggered(creature: TCGCardInstance, spawn_points: int) -> void:
	_record(&"soul_trap", creature, null, &"SOUL_TRAP", spawn_points, -1, {})

func _on_bonehunter_triggered(creature: TCGCardInstance) -> void:
	_record(&"bonehunter", creature, null, &"OVERSHIELD_ON_DEATH", 1, -1, {})

func _on_soul_reaper_triggered(creature: TCGCardInstance, healed: int) -> void:
	_record(&"soul_reaper", creature, null, &"HEAL_ON_KILL", healed, -1, {})

func _on_gear_looted(attacker: TCGCardInstance, victim: TCGCardInstance, gear: TCGCardInstance) -> void:
	_record(&"loot", attacker, victim, &"LOOT", 0, -1, {"gear": _name_of(gear), "gear_id": _id_of(gear)})

func _on_gear_disabled(attacker: TCGCardInstance, victim: TCGCardInstance, gear: TCGCardInstance) -> void:
	_record(&"disable", attacker, victim, &"DISABLE_GEAR", 0, -1, {"gear": _name_of(gear), "gear_id": _id_of(gear)})

func _on_gear_pickpocketed(thief: TCGCardInstance, victim: TCGCardInstance, gear: TCGCardInstance) -> void:
	_record(&"pickpocket", thief, victim, &"PICKPOCKET", 0, -1, {"gear": _name_of(gear), "gear_id": _id_of(gear)})

func _on_scraphunter_triggered(creature: TCGCardInstance) -> void:
	_record(&"scraphunter", creature, null, &"OVERSHIELD_ON_GEAR_BREAK", 1, -1, {})

func _on_feral_vengeance_triggered(creature: TCGCardInstance) -> void:
	_record(&"feral_vengeance", creature, null, &"FERAL_VENGEANCE", 1, -1, {})

func _on_stun_keyword_triggered(attacker: TCGCardInstance, target: TCGCardInstance) -> void:
	_record(&"keyword_stun", attacker, target, &"STUN", 1, -1, {})

func _on_environment_pulse(_side: bool, effect: Dictionary, results: Dictionary) -> void:
	for hit: Dictionary in results.get("targets_hit", []):
		_record(&"special", null, hit.get("creature"), StringName(effect.id), int(hit.get("damage", 0)), int(effect.element), {"environment": str(effect.name), "upkeep": true, "result": hit.get("result", {})})

func _on_forward_order_started(source: TCGCardInstance, kind: StringName, participants: int) -> void:
	_record(&"forward_order", source, null, &"", participants, -1, {"order_kind": str(kind)})
