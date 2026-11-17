extends RefCounted
## Authoritative local human-PLAY checkpoint, not spectator replay or coroutine serialization.
## Call only after the synchronous player action returns (normally a deferred UI refresh).
## Opponent turns retain the preceding human checkpoint; restoring cancels pending UI selections.
## No resources/scripts/paths from the save are loaded. Definitions must match the installed catalogue.
const VERSION := 3
const EVENT_SCHEMA := 1
const EVENT_TIME_INDEX := 1
const EVENT_DATA_INDEX := 16
const EVENT_INTEGER_INDICES := [0, 1, 3, 4, 8, 12, 14, 15]
const MAX_CARDS := 8192
const MAX_VALUES := 250000
const MANAGER_FIELDS := ["match_state", "current_turn", "is_player_turn", "player_goes_first", "last_end_cause", "current_phase", "_state_revision", "additional_draws_pending", "season_filter", "active_spawn_points", "spawn_point_banks", "spawn_points_received_total", "active_specials_played", "paid_draws_this_turn", "pending_sp_penalty", "sp_bonus_effects", "ai_action_delay", "_waiting_for_player_combat", "_current_combat_creature", "_last_death_positions", "record_combat_events", "turn_time_limit", "_turn_time_left", "_turn_timing_active"]
const BOARD_FIELDS := ["environments", "_defeated_side", "_is_display_board", "player_front_row", "player_back_row", "player_hand", "player_graveyard", "player_deck", "player_hp", "player_max_hp", "player_shield", "opponent_front_row", "opponent_back_row", "opponent_hand", "opponent_graveyard", "opponent_deck", "opponent_hp", "opponent_max_hp", "opponent_shield", "_revealed_enemy_top", "max_hand_size", "deckout_damage", "spawn_points_per_turn", "icons_targetable_while_spawning", "minions_targetable_while_spawning", "attack_shield_regen_rate", "defense_shield_regen_rate", "recruit_savings_remaining", "turn_spawn_cost_reductions", "turn_spawn_cost_reduction_scopes", "turn_spawn_cost_reduction_effects", "board_auras", "_next_board_aura_id", "element_attack_bonus", "element_chance_bonus", "_auras_dirty", "compute_display_projections"]
const CARD_FIELDS := ["net_order_ready", "environment_protected", "storm_regen_tax", "current_hp", "max_hp", "current_attack", "current_defense", "current_speed", "current_shield", "base_shield", "creature_state", "stance", "turns_until_active", "targetable_while_spawning", "is_stolen", "owner_is_player", "controller_is_player", "board_row", "slain_counted", "element_stacks", "colorshift_last_hit_element", "mesmerized_by", "lure_element_override", "equipped_weapon", "equipped_shield_gear", "equipped_armor", "equipped_amulet", "equipped_consumable", "gear_equipped_this_turn", "consumable_used_this_turn", "consumable_turns_remaining", "combat_turns_remaining", "_combat_turns_set", "turns_on_board", "dodge_buff_active", "dodge_buff_chance", "dodge_buff_turns", "dodge_buff_source", "dodge_buff_source_kind", "damage_resist_buff_active", "damage_resist_buff_pct", "damage_resist_buff_turns", "damage_resist_buff_source", "damage_resist_buff_source_kind", "temp_keywords", "buffs", "board_aura_effects", "is_stunned", "stun_source", "stun_source_kind", "frozen_source", "frozen_source_kind", "feast_heal_amount", "feast_heal_turns", "feast_heal_source", "feast_heal_source_kind", "damage_over_time_effects", "_living_type_overridden", "current_living_type", "is_frozen", "lost_turn_count", "bonus_attack", "bonus_shield", "bonus_attack_source", "bonus_attack_source_kind", "bonus_shield_source", "bonus_shield_source_kind", "overshield", "overshield_source", "overshield_source_kind", "overheal", "multiply_banked", "overheal_source", "overheal_source_kind", "_cached_aura_bonuses", "_cached_aura_keywords", "_cached_aura_abilities", "_has_friendly_allies", "heal_suppression_remaining", "projected_upkeep_heal", "projected_upkeep_shield", "projected_upkeep_shield_blocked", "spellweave_active", "net_id", "net_display", "net_attack", "net_shield", "net_speed", "net_can_attack", "net_can_surface", "net_spawn_cost", "_committed_turn_total", "disable_gear_choice", "_printed_kw_cache"]
const STATS_FIELDS := ["player_damage_dealt", "opponent_damage_dealt", "player_creatures_spawned", "opponent_creatures_spawned", "player_specials_used", "opponent_specials_used", "total_turns", "player_damage_by_element", "opponent_damage_by_element", "enemy_slain_by_rarity", "enemy_slain_by_class", "ally_slain_by_rarity", "ally_slain_by_class", "elements_inflicted", "elements_taken", "enemy_resurrected_by_rarity", "enemy_resurrected_by_class", "ally_resurrected_by_rarity", "ally_resurrected_by_class", "player_healing", "opponent_healing", "player_damage_resisted", "opponent_damage_resisted", "gear_equipped_by_subclass", "opponent_gear_equipped_by_subclass", "player_face_damage_dealt", "opponent_face_damage_dealt", "player_deckout_damage_taken", "opponent_deckout_damage_taken", "player_sp_spent", "opponent_sp_spent", "player_sp_banked_at_turn_end", "opponent_sp_banked_at_turn_end", "player_turn_ends_recorded", "opponent_turn_ends_recorded", "player_paid_draws", "opponent_paid_draws", "end_causes", "first_move_outcomes", "dodges_self", "dodges_enemy", "stuns_self", "stuns_enemy", "steals_self", "steals_enemy", "gear_destroyed_self", "gear_destroyed_enemy", "player_board_timeline", "opponent_board_timeline"]
const ABILITY_FIELDS := ["ability_name", "description", "keyword", "damage_modifier", "shield_modifier", "speed_modifier", "health_modifier", "overheals", "attack_type", "element", "elemental_chance", "use_proc_standard", "elemental_chance_bonus", "elemental_stack_immunity", "stack_count", "elemental_resistances", "damage_pattern", "area_radius", "sweep_distance", "sweep_decay", "fan_width", "projectile_shape", "vfx_scale", "beam_flow", "beam_flow_velocity", "beam_core_visible", "beam_orbit_pattern", "beam_density", "tracer_particle_id", "impact_particle_id", "sound_effect_id", "keyword_value", "cast_sound_id", "spawn_sound_id"]
const DEFINITION_FIELDS := ["id", "card_name", "season", "rarity", "card_class", "subclass", "faction", "living_type", "hp", "attack", "defense", "speed", "keywords", "companion_partner_ids", "attack_ability", "defense_ability", "passive_ability", "gear_ability", "special_ability", "unlock_source", "creature_tag", "doubloon_cost", "spawn_point_cost", "special_target_type", "splash_radius", "splash_decay", "model_shape", "model_character_id", "flavor_text", "original_csv_id"]
const PERSONALITY_FIELDS := ["personality_id", "mode", "difficulty_tier", "ai_features", "is_split_personality", "secondary_mode", "flip_trigger"]
const CONDITION_FIELDS := ["condition_label", "condition_type", "threshold", "target"]
const EVENT_FIELDS := ["seq", "t_ms", "kind", "turn", "phase", "actor", "actor_id", "actor_sq", "actor_side", "target", "target_id", "target_sq", "target_side", "keyword", "amount", "element", "data"]

const RULES_SOURCES := ["res://icons_tcg/scripts/persistence/tcg_tournament_progress.gd","res://icons_tcg/scripts/persistence/tcg_recovery_compatibility.gd","res://icons_tcg/scripts/tutorial/tutorial_levels.gd","res://icons_tcg/scripts/tutorial/tutorial_scenarios.gd","res://icons_tcg/scripts/tutorial/tutorial_director.gd","res://icons_tcg/scripts/tournament_run.gd","res://icons_tcg/scripts/persistence/tcg_tournament_snapshot_codec.gd","res://icons_tcg/scripts/battle/attacker_capabilities.gd","res://shared/util/game_currency.gd","res://shared/util/profile_json.gd","res://autoloads/03_card_collection_manager.gd","res://autoloads/04_currency_manager.gd","res://autoloads/stats_manager.gd","res://icons_tcg/scripts/persistence/tcg_campaign_rewards.gd","res://icons_tcg/ui/slot_machine_controller.gd","res://autoloads/card_skin_manager.gd","res://icons_tcg/scripts/persistence/tcg_match_settlement.gd","res://icons_tcg/scripts/persistence/tcg_postmatch_batch.gd","res://icons_tcg/scripts/persistence/tcg_session_coordinator.gd","res://icons_tcg/scripts/persistence/tcg_command_journal.gd","res://autoloads/constants/constants.gd","res://autoloads/constants/core_enums.gd","res://autoloads/constants/overworld_constants.gd","res://autoloads/constants/script_constants.gd","res://autoloads/constants/stock_market_constants.gd","res://autoloads/constants/tcg_constants.gd","res://autoloads/constants/tower_defense_constants.gd","res://icons_tcg/scripts/ai/ai_burrow_planner.gd","res://icons_tcg/scripts/ai/ai_controller.gd","res://icons_tcg/scripts/ai/ai_evaluator.gd","res://icons_tcg/scripts/ai/ai_features.gd","res://icons_tcg/scripts/ai/ai_mulligan.gd","res://icons_tcg/scripts/ai/ai_opponent_estimator.gd","res://icons_tcg/scripts/ai/ai_personality_fsm.gd","res://icons_tcg/scripts/ai/ai_play_scorer.gd","res://icons_tcg/scripts/ai/ai_threat_model.gd","res://icons_tcg/scripts/effects/active_effect_collector.gd","res://icons_tcg/scripts/effects/area_geometry.gd","res://icons_tcg/scripts/effects/attack_outcome.gd","res://icons_tcg/scripts/effects/attack_preview.gd","res://icons_tcg/scripts/effects/aura_calculator.gd","res://icons_tcg/scripts/effects/authored_creature_actions.gd","res://icons_tcg/scripts/effects/damage_pipeline.gd","res://icons_tcg/scripts/effects/effect_elements.gd","res://icons_tcg/scripts/effects/effect_momentum.gd","res://icons_tcg/scripts/effects/effect_source.gd","res://icons_tcg/scripts/effects/graveyard_resolver.gd","res://icons_tcg/scripts/effects/potion_effect.gd","res://icons_tcg/scripts/effects/special_effect_catalog.gd","res://icons_tcg/scripts/effects/special_resolver.gd","res://icons_tcg/scripts/match/combat_event.gd","res://icons_tcg/scripts/match/combat_event_recorder.gd","res://icons_tcg/scripts/match/match_replay_recorder.gd","res://icons_tcg/scripts/match/tcg_match_stats.gd","res://icons_tcg/scripts/match/tcg_notation.gd","res://icons_tcg/scripts/match/tcg_play_validation.gd","res://icons_tcg/scripts/match/tcg_upkeep_resolver.gd","res://icons_tcg/scripts/persistence/tcg_match_snapshot_codec.gd","res://icons_tcg/scripts/tcg_board_state.gd","res://icons_tcg/scripts/tcg_card_instance.gd","res://icons_tcg/scripts/tcg_match_manager.gd","res://shared/combat/card_stat_profile.gd","res://shared/combat/icon_unit_profile.gd","res://shared/combat/icon_unit_visual.gd","res://shared/types/ai_personality.gd","res://shared/types/ai_personality_profile.gd","res://shared/types/ammo_definition.gd","res://shared/types/ammo_registry.gd","res://shared/types/board_condition.gd","res://shared/types/body_region.gd","res://shared/types/bracket_progress.gd","res://shared/types/card_ability.gd","res://shared/types/card_definition.gd","res://shared/types/card_roster_rules.gd","res://shared/types/casual_opponent.gd","res://shared/types/character_def.gd","res://shared/types/character_registry.gd","res://shared/types/cosmetic_item.gd","res://shared/types/cutscene/cutscene_beat.gd","res://shared/types/cutscene/cutscene_definition.gd","res://shared/types/damage_packet.gd","res://shared/types/deck_definition.gd","res://shared/types/deck_template.gd","res://shared/types/dialogue/dialogue_line.gd","res://shared/types/icon_challenge.gd","res://shared/types/outfit_definition.gd","res://shared/types/outfit_registry.gd","res://shared/types/particle_color_mappings.gd","res://shared/types/particle_preset.gd","res://shared/types/ship_blueprint.gd","res://shared/types/ship_hull.gd","res://shared/types/ship_part.gd","res://shared/types/ship_registry.gd","res://shared/types/shop_listing.gd","res://shared/types/tcg_match_rules.gd","res://shared/types/tournament_bracket.gd","res://shared/types/ui_text_style.gd","res://shared/types/ui_theme.gd","res://shared/types/weapon_blueprint.gd","res://shared/types/weapon_blueprint_registry.gd","res://shared/types/weapon_component.gd","res://shared/types/weapon_component_registry.gd","res://shared/progression/core_reward_policy.gd","res://shared/progression/core_campaign_rewards.gd","res://shared/ui/reel_timing.gd"]
static var _rules_identity := ""

var _error := ""
var _cards: Array[TCGCardInstance] = []
var _ids: Dictionary = {}
var _values := 0
var _definition_fingerprints: Dictionary = {}

func _reset() -> void:
	_error = ""
	_cards.clear()
	_ids.clear()
	_values = 0
	_definition_fingerprints.clear()

func _fail(message: String) -> Variant:
	if _error.is_empty(): _error = message
	return null

func snapshot(manager: TCGMatchManager) -> Dictionary:
	return _snapshot(manager, false)

## Frozen authoritative result for a pending settlement; never a resumable simulation.
func snapshot_terminal(manager: TCGMatchManager) -> Dictionary:
	return _snapshot(manager, true)

func snapshot_tutorial(manager: TCGMatchManager, level_id: String, terminal: bool = false) -> Dictionary:
	return _snapshot(manager, terminal, level_id)

func _snapshot(manager: TCGMatchManager, terminal: bool, tutorial_id: String = "") -> Dictionary:
	_reset()
	if not _supported(manager, terminal, tutorial_id): return {"ok": false, "error": _error}
	if rules_identity().is_empty(): return {"ok": false, "error": "Unable to fingerprint the installed rules implementation."}
	var payload := {
		"version": VERSION, "event_schema": EVENT_SCHEMA, "checkpoint_kind": "terminal" if terminal else "human_play", "build": str(Constants.BUILD_VERSION),
		"engine": Engine.get_version_info().string, "rules_identity": rules_identity(),
		"manager": _fields(manager, MANAGER_FIELDS),
		"board": _fields(manager.board_state, BOARD_FIELDS),
		"rules": _encode(manager.rules.to_dict()),
		"stats": _fields(manager.stats, STATS_FIELDS),
		"rng": _rng(manager.board_state.match_rng),
		"ai": {"personality": _fields(manager.ai_controller.personality, PERSONALITY_FIELDS),
			"mode": _encode(manager.ai_controller.current_mode),
			"turns_since_flip": _encode(manager.ai_controller.turns_since_flip),
			"features": _fields(manager.ai_controller.features, Array(AIFeatures.FEATURE_NAMES)),
			"observed": _encode(manager.ai_controller.opponent_estimator.observed_cards),
			"rng": _rng(manager.ai_controller.rng)},
		"events": [], "cards": [],
	}
	if not tutorial_id.is_empty():
		payload.tutorial = {"id": tutorial_id, "scripted": manager.scripted_opponent_deck, "max_spawns": manager.ai_max_spawns_per_turn}
	if manager.event_recorder != null:
		for event: CombatEvent in manager.event_recorder.events:
			payload.events.append(_event_row(event))
	var cursor := 0
	while cursor < _cards.size() and _error.is_empty():
		var card := _cards[cursor]
		if card.net_display:
			_fail("Display-only cards cannot be resumed.")
			break
		var definition := card.definition
		var installed: CardDefinition = CardDatabase.get_card(definition.id) if definition != null else null
		if installed == null or _definition(definition) != _definition(installed):
			_fail("A card definition is missing or differs from the installed catalogue.")
			break
		var fields := _fields(card, CARD_FIELDS)
		# UI capability queries warm this lazy cache without changing game state. Serialize its
		# exact definition/gear-derived value, never whether a presentation happened to query it.
		fields._printed_kw_cache = _encode([card._build_printed_kw_set(Constants.Stance.ATTACK), card._build_printed_kw_set(Constants.Stance.DEFENSE)])
		payload.cards.append({"definition": str(definition.id), "fingerprint": _definition(definition), "fields": fields})
		cursor += 1
	_validate_graph(manager, terminal)
	if not _error.is_empty(): return {"ok": false, "error": _error}
	return {"ok": true, "state": payload}

func _supported(manager: TCGMatchManager, terminal: bool = false, tutorial_id: String = "", restoring: bool = false) -> bool:
	if manager == null or manager.board_state == null or manager.rules == null or manager.ai_controller == null or manager.ai_controller.personality == null:
		_fail("The match has not initialized.")
	elif manager._direct_volley_active:
		_fail("A committed direct volley has not completed.")
	elif terminal and manager.match_state not in [TCGMatchManager.MatchState.VICTORY, TCGMatchManager.MatchState.DEFEAT]:
		_fail("A terminal checkpoint requires a completed match result.")
	elif not terminal and (manager.match_state != TCGMatchManager.MatchState.IN_PROGRESS or manager.current_phase != Constants.TurnPhase.PLAY or not manager.is_player_turn or not manager._waiting_for_player_combat):
		_fail("Checkpoints require a completed action in the human PLAY turn.")
	elif manager.remote_opponent or manager.remote_player_one or manager.player_ai != null or manager.board_state._is_display_board:
		_fail("Only an authoritative local human-versus-AI match can resume.")
	elif not tutorial_id.is_empty():
		var level := TutorialLevels.get_level(tutorial_id)
		if level.is_empty() or not manager.scripted_opponent_deck or manager.ai_max_spawns_per_turn != int(level.get("ai_max_spawns_per_turn", -1)) or manager.ai_turn_chunk_size != 0:
			_fail("Tutorial authored configuration differs.")
		elif not restoring:
			var owner: Object = manager.action_gate.get_object() if manager.action_gate.is_valid() else null
			if not owner is TutorialDirector or manager.action_gate.get_method() != &"_gate_held" or owner._mm != manager or str(owner._lesson.get("id", "")) != tutorial_id:
				_fail("Tutorial recovery requires its authored director gate.")
	elif manager.action_gate.is_valid() or manager.scripted_opponent_deck or manager.ai_max_spawns_per_turn != -1 or manager.ai_turn_chunk_size != 0:
		_fail("Tutorial and simulator checkpoints are unsupported.")
	return _error.is_empty()

func restore(payload: Dictionary) -> Dictionary:
	_reset()
	if payload.get("version") != VERSION or payload.get("build") != str(Constants.BUILD_VERSION) or payload.get("engine") != Engine.get_version_info().string or payload.get("rules_identity") != rules_identity() or rules_identity().is_empty():
		return {"ok": false, "error": "Checkpoint version, rules implementation or Godot engine differs."}
	if not (payload.get("event_schema") is int or payload.get("event_schema") is float) or payload.event_schema != EVENT_SCHEMA:
		return {"ok": false, "error": "Unsupported event row schema."}
	if payload.get("checkpoint_kind") not in ["human_play", "terminal"]:
		return {"ok": false, "error": "Unsupported checkpoint kind."}
	var terminal: bool = payload.checkpoint_kind == "terminal"
	var tutorial_id := ""
	if payload.has("tutorial"):
		var tutorial: Variant = payload.tutorial
		if not tutorial is Dictionary or tutorial.size() != 3 or not tutorial.get("id") is String or tutorial.get("scripted") != true or not (tutorial.get("max_spawns") is int or tutorial.get("max_spawns") is float):
			return {"ok": false, "error": "Malformed tutorial configuration."}
		tutorial_id = tutorial.id
		var level := TutorialLevels.get_level(tutorial_id)
		if level.is_empty() or tutorial.max_spawns != int(level.get("ai_max_spawns_per_turn", -1)):
			return {"ok": false, "error": "Tutorial configuration differs from installed lesson."}
	var rows: Variant = payload.get("cards")
	if not rows is Array or rows.is_empty() or rows.size() > MAX_CARDS:
		return {"ok": false, "error": "Invalid checkpoint card table."}
	# Resolve every definition before allocating the manager. No arbitrary resource loading.
	for row: Variant in rows:
		if not row is Dictionary or not row.get("definition") is String or not row.get("fingerprint") is String:
			return {"ok": false, "error": "Malformed card definition reference."}
		var definition: CardDefinition = CardDatabase.get_card(StringName(row.definition))
		if definition == null or _definition(definition) != row.fingerprint:
			return {"ok": false, "error": "A required card definition has changed or is unavailable."}
		var card := TCGCardInstance.new()
		card.definition = definition
		_cards.append(card)
	var manager := TCGMatchManager.new()
	manager.board_state = TCGBoardState.new()
	manager.rules = TCGMatchRules.new()
	for index in rows.size():
		_apply_fields(_cards[index], rows[index].get("fields"), CARD_FIELDS)
		_cards[index].match_rng = manager.board_state.match_rng
	_apply_fields(manager, payload.get("manager"), MANAGER_FIELDS)
	_apply_fields(manager.board_state, payload.get("board"), BOARD_FIELDS)
	_apply_fields(manager.stats, payload.get("stats"), STATS_FIELDS)
	var rules: Variant = _decode(payload.get("rules"))
	if rules is Dictionary and rules.size() == manager.rules.to_dict().size():
		# Validate field types before invoking the existing pure rules constructor.
		for key: String in manager.rules.to_dict():
			if not rules.has(key) or typeof(rules[key]) != typeof(manager.rules.to_dict()[key]): _fail("Malformed match rules.")
		if _error.is_empty():
			manager.rules = TCGMatchRules.from_dict(rules)
			if manager.rules.to_dict() != rules: _fail("Invalid match rules values.")
	else: _fail("Malformed match rules.")
	_restore_rng(manager.board_state.match_rng, payload.get("rng"))
	var ai: Variant = payload.get("ai")
	if not ai is Dictionary:
		_fail("Missing AI state.")
	else:
		manager.ai_controller.personality = AIPersonality.new()
		_apply_fields(manager.ai_controller.personality, ai.get("personality"), PERSONALITY_FIELDS)
		manager.ai_controller.board_state = manager.board_state
		_apply_value(manager.ai_controller, "current_mode", _decode(ai.get("mode")))
		_apply_value(manager.ai_controller, "turns_since_flip", _decode(ai.get("turns_since_flip")))
		_apply_fields(manager.ai_controller.features, ai.get("features"), Array(AIFeatures.FEATURE_NAMES))
		_apply_value(manager.ai_controller.opponent_estimator, "observed_cards", _decode(ai.get("observed")))
		_restore_rng(manager.ai_controller.rng, ai.get("rng"))
	var events: Variant = payload.get("events")
	var decoded_events: Array[CombatEvent] = []
	if not events is Array or events.size() > 100000:
		_fail("Invalid event history.")
	else:
		for row: Variant in events:
			var event := _restore_event_row(row)
			if event.seq != decoded_events.size(): _fail("Invalid event sequence.")
			decoded_events.append(event)
	for card: TCGCardInstance in _cards:
		var expected_cache := [card._build_printed_kw_set(Constants.Stance.ATTACK), card._build_printed_kw_set(Constants.Stance.DEFENSE)]
		if card._printed_kw_cache != expected_cache: _fail("Printed keyword cache disagrees with definition and gear.")
	_validate_graph(manager, terminal)
	if not tutorial_id.is_empty():
		manager.scripted_opponent_deck = true
		manager.ai_max_spawns_per_turn = int(payload.tutorial.max_spawns)
	_supported(manager, terminal, tutorial_id, true)
	if not _error.is_empty():
		manager.free()
		return {"ok": false, "error": _error}
	# No gameplay signals, shuffles, draws, or rewards occur while rehydrating.
	manager.board_state.invalidate_creature_cache()
	if manager.record_combat_events:
		manager.event_recorder = CombatEventRecorder.new()
		manager.event_recorder.setup(manager)
		manager.event_recorder.events = decoded_events
		if not decoded_events.is_empty(): manager.event_recorder._t0_ms -= decoded_events.back().t_ms
	return {"ok": true, "manager": manager, "terminal": terminal, "tutorial_id": tutorial_id}

## Recovery-only compact rows. Public CombatEvent/recorder APIs remain unchanged. Integer
## fields are canonical decimal strings so every signed64 value survives JSON exactly.
## Every scalar and data dictionary is rebuilt on each capture; no history prefix is cached.
func _event_row(event: CombatEvent) -> Array:
	_values += 16
	return [str(event.seq), str(event.t_ms), str(event.kind), str(event.turn), str(event.phase), event.actor, str(event.actor_id), event.actor_sq, str(event.actor_side), event.target, str(event.target_id), event.target_sq, str(event.target_side), str(event.keyword), str(event.amount), str(event.element), _encode(event.data)]

func _restore_event_row(row: Variant) -> CombatEvent:
	var event := CombatEvent.new()
	_values += 16
	if not row is Array or row.size() != EVENT_FIELDS.size():
		_fail("Malformed event row width.")
		return event
	for index in EVENT_DATA_INDEX:
		if not row[index] is String:
			_fail("Malformed event scalar type.")
			return event
	for index: int in EVENT_INTEGER_INDICES:
		if not _integer_string(row[index]):
			_fail("Malformed exact event integer.")
			return event
	event.seq = int(row[0])
	event.t_ms = int(row[1])
	event.kind = StringName(row[2])
	event.turn = int(row[3])
	event.phase = int(row[4])
	event.actor = row[5]
	event.actor_id = StringName(row[6])
	event.actor_sq = row[7]
	event.actor_side = int(row[8])
	event.target = row[9]
	event.target_id = StringName(row[10])
	event.target_sq = row[11]
	event.target_side = int(row[12])
	event.keyword = StringName(row[13])
	event.amount = int(row[14])
	event.element = int(row[15])
	var data: Variant = _decode(row[EVENT_DATA_INDEX])
	if not data is Dictionary: _fail("Malformed event overflow data.")
	else: event.data = data
	return event

func _fields(object: Object, names: Array) -> Dictionary:
	var result := {}
	for name: String in names: result[name] = _encode(object.get(name))
	return result

func _apply_fields(object: Object, data: Variant, names: Array) -> void:
	if not data is Dictionary or data.size() != names.size():
		_fail("Checkpoint field set differs from its schema.")
		return
	for name: String in names:
		if not data.has(name):
			_fail("Missing checkpoint field: " + name)
			continue
		_apply_value(object, name, _decode(data[name]))

func _apply_value(object: Object, name: String, value: Variant) -> void:
	if not _error.is_empty(): return
	var current: Variant = object.get(name)
	if current is Array:
		if not value is Array:
			_fail("Invalid array field: " + name)
			return
		if current.is_typed():
			for item: Variant in value:
				if current.get_typed_builtin() == TYPE_OBJECT:
					if item != null and (not item is Object or item.get_script() != current.get_typed_script()): _fail("Invalid object array: " + name)
				elif typeof(item) != current.get_typed_builtin(): _fail("Invalid typed array: " + name)
		if _error.is_empty(): current.assign(value)
	elif current == null:
		# The only nullable schema fields are card links and the named personality condition.
		if name == "flip_trigger":
			if value != null and not value is BoardCondition: _fail("Invalid AI flip condition.")
		elif value != null and not value is TCGCardInstance: _fail("Invalid card reference: " + name)
		if _error.is_empty(): object.set(name, value)
	elif typeof(current) != typeof(value):
		_fail("Invalid checkpoint type: " + name)
	else:
		object.set(name, value)

func _rng(value: RandomNumberGenerator) -> Dictionary:
	return {"seed": str(value.seed), "state": str(value.state)}

func _restore_rng(value: RandomNumberGenerator, data: Variant) -> void:
	if not data is Dictionary or data.size() != 2 or not _integer_string(data.get("seed")) or not _integer_string(data.get("state")):
		_fail("Invalid random stream.")
		return
	value.seed = int(data.seed)
	value.state = int(data.state)

func _integer_string(value: Variant) -> bool:
	return value is String and value.is_valid_int() and str(int(value)) == value

func _definition(value: CardDefinition) -> String:
	if not _definition_fingerprints.has(value):
		_definition_fingerprints[value] = JSON.stringify(_fields(value, DEFINITION_FIELDS), "", true, true).sha256_text()
	return _definition_fingerprints[value]

func _encode(value: Variant, depth: int = 0) -> Variant:
	_values += 1
	if depth > 64 or _values > MAX_VALUES: return _fail("Checkpoint exceeds structural limits.")
	match typeof(value):
		TYPE_NIL, TYPE_BOOL, TYPE_STRING: return value
		TYPE_INT: return {"i": str(value)}
		TYPE_FLOAT:
			if not is_finite(value): return _fail("Non-finite checkpoint number.")
			return {"f": value}
		TYPE_STRING_NAME: return {"n": str(value)}
		TYPE_PACKED_STRING_ARRAY: return {"p": Array(value)}
		TYPE_ARRAY:
			var result := []
			for item: Variant in value: result.append(_encode(item, depth + 1))
			return {"a": result}
		TYPE_DICTIONARY:
			var result := []
			for key: Variant in value: result.append([_encode(key, depth + 1), _encode(value[key], depth + 1)])
			return {"d": result}
		TYPE_OBJECT:
			if value is TCGCardInstance:
				if not _ids.has(value):
					if _cards.size() >= MAX_CARDS: return _fail("Too many checkpoint cards.")
					_ids[value] = _cards.size()
					_cards.append(value)
				return {"r": _ids[value]}
			if value is CardAbility: return {"ability": _fields(value, ABILITY_FIELDS)}
			if value is BoardCondition: return {"condition": _fields(value, CONDITION_FIELDS)}
	return _fail("Unsupported checkpoint value type: " + type_string(typeof(value)))

func _decode(value: Variant, depth: int = 0) -> Variant:
	_values += 1
	if depth > 64 or _values > MAX_VALUES: return _fail("Checkpoint exceeds structural limits.")
	if value == null or value is bool or value is String: return value
	if not value is Dictionary or value.size() != 1: return _fail("Malformed tagged checkpoint value.")
	if value.has("i"):
		if not _integer_string(value.i): return _fail("Invalid exact integer.")
		return int(value.i)
	if value.has("f"):
		if not (value.f is int or value.f is float) or not is_finite(float(value.f)): return _fail("Invalid float.")
		return float(value.f)
	if value.has("n"):
		if not value.n is String: return _fail("Invalid StringName.")
		return StringName(value.n)
	if value.has("p"):
		if not value.p is Array: return _fail("Invalid string array.")
		for entry: Variant in value.p:
			if not entry is String: return _fail("Invalid string array entry.")
		return PackedStringArray(value.p)
	if value.has("r"):
		if not (value.r is int or value.r is float) or float(value.r) != floor(float(value.r)) or value.r < 0 or value.r >= _cards.size(): return _fail("Dangling card reference.")
		return _cards[int(value.r)]
	if value.has("a"):
		if not value.a is Array: return _fail("Invalid array.")
		var result := []
		for item: Variant in value.a: result.append(_decode(item, depth + 1))
		return result
	if value.has("d"):
		if not value.d is Array: return _fail("Invalid dictionary.")
		var result := {}
		for entry: Variant in value.d:
			if not entry is Array or entry.size() != 2: return _fail("Invalid dictionary entry.")
			var key: Variant = _decode(entry[0], depth + 1)
			if key == null or key is Array or key is Dictionary or result.has(key): return _fail("Invalid or duplicate dictionary key.")
			result[key] = _decode(entry[1], depth + 1)
		return result
	if value.has("ability"):
		var ability := CardAbility.new()
		_apply_fields(ability, value.ability, ABILITY_FIELDS)
		return ability
	if value.has("condition"):
		var condition := BoardCondition.new()
		_apply_fields(condition, value.condition, CONDITION_FIELDS)
		return condition
	return _fail("Unknown checkpoint value tag.")

func _validate_graph(manager: TCGMatchManager, terminal: bool = false) -> void:
	if not _error.is_empty(): return
	var board := manager.board_state
	var occupied := {}
	for prefix: String in ["player_", "opponent_"]:
		for zone: String in ["front_row", "back_row", "hand", "deck", "graveyard"]:
			var cards: Array = board.get(prefix + zone)
			if zone == "front_row" and cards.size() != Constants.FRONT_ROW_SIZE or zone == "back_row" and cards.size() != Constants.BACK_ROW_SIZE:
				_fail("Invalid board row size.")
			for card: Variant in cards:
				if card == null and zone in ["front_row", "back_row"]: continue
				if not card is TCGCardInstance or occupied.has(card):
					_fail("Invalid or multiply placed card.")
					return
				occupied[card] = true
	for card: TCGCardInstance in _cards:
		_validate_card_values(card)
		if card.net_display or card.stance not in [Constants.Stance.ATTACK, Constants.Stance.DEFENSE] or card.creature_state < 0 or card.creature_state >= Constants.CreatureState.size():
			_fail("Invalid runtime card state.")
		for name: String in ["equipped_weapon", "equipped_shield_gear", "equipped_armor", "equipped_amulet", "equipped_consumable"]:
			var gear: TCGCardInstance = card.get(name)
			if gear == null: continue
			if card.definition.card_class == Constants.CardClass.GEAR or gear == card or occupied.has(gear) or gear.definition.card_class != Constants.CardClass.GEAR:
				_fail("Invalid or multiply placed equipment.")
			occupied[gear] = true
	_validate_side_maps(manager)
	if manager.current_turn < 1 or manager.active_spawn_points < 0:
		_fail("Invalid match counters.")
	if terminal:
		var losing_side := 0 if manager.match_state == TCGMatchManager.MatchState.VICTORY else 1
		if board._defeated_side != losing_side or board.get_hp(losing_side == 1) > 0 or manager._turn_timing_active:
			_fail("Terminal outcome contradicts the authoritative board or clock.")
	elif board.player_hp <= 0 or board.opponent_hp <= 0 or board._defeated_side != -1:
		_fail("Invalid active match state.")
	if not is_finite(manager.turn_time_limit) or not is_finite(manager._turn_time_left) or manager.turn_time_limit < 0.0 or manager._turn_time_left < 0.0 or manager._turn_time_left > manager.turn_time_limit:
		_fail("Invalid turn clock.")
	if manager._turn_timing_active and manager.turn_time_limit <= 0.0:
		_fail("An active clock requires a positive limit.")
	for name: String in ["additional_draws_pending", "spawn_point_banks", "spawn_points_received_total", "pending_sp_penalty"]:
		var values: Dictionary = manager.get(name)
		if values.size() != 2 or not values.get(true) is int or not values.get(false) is int or values[true] < 0 or values[false] < 0: _fail("Invalid per-side match counters.")

## Source builds and stripped exports share the build-provenance contract.
static func rules_identity() -> String:
	if _rules_identity.is_empty():
		var implementation := preload("res://shared/persistence/recovery_build_identity.gd").source_identity(RULES_SOURCES)
		_rules_identity = preload("res://icons_tcg/scripts/persistence/tcg_recovery_compatibility.gd").current(implementation)
	return _rules_identity

func _int_map(values: Dictionary, key_type: int, minimum: int = 0) -> void:
	for key: Variant in values:
		if typeof(key) != key_type or not values[key] is int or values[key] < minimum:
			_fail("Invalid counter or keyword map.")

func _record(value: Variant, required: Dictionary) -> void:
	if not value is Dictionary:
		_fail("Invalid effect record.")
		return
	for key: String in required:
		if not value.has(key) or typeof(value[key]) != required[key]: _fail("Malformed effect field: " + key)

func _aura(value: Variant) -> void:
	_record(value, {"id": TYPE_STRING, "effects": TYPE_ARRAY, "ticks_remaining": TYPE_INT,
		"affected_side": TYPE_BOOL, "casting_side": TYPE_BOOL, "filter": TYPE_STRING})
	if not _error.is_empty(): return
	for effect: Variant in value.effects: _record(effect, {"stat": TYPE_STRING, "amount": TYPE_INT})

func _validate_card_values(card: TCGCardInstance) -> void:
	_int_map(card.element_stacks, TYPE_INT)
	_int_map(card.temp_keywords, TYPE_STRING_NAME, -1)
	_int_map(card._cached_aura_bonuses, TYPE_STRING, -2147483648)
	if card._printed_kw_cache.size() != 2: _fail("Invalid stance cache.")
	for cache: Variant in card._printed_kw_cache:
		if cache == null: continue
		if not cache is Dictionary:
			_fail("Invalid printed keyword cache.")
			continue
		for key: Variant in cache:
			if not key is StringName or not cache[key] is bool: _fail("Invalid printed keyword.")
	for effect: Dictionary in card.buffs: _record(effect, {"stat": TYPE_STRING, "amount": TYPE_INT, "turns_remaining": TYPE_INT})
	for effect: Dictionary in card.damage_over_time_effects: _record(effect, {"element": TYPE_INT, "amount": TYPE_INT, "turns_remaining": TYPE_INT, "attack_type": TYPE_INT})
	for effect: Dictionary in card.board_aura_effects: _aura(effect)
	if card.current_living_type < 0 or card.current_living_type >= Constants.LivingType.size() or card.board_row < 0 or card.board_row >= Constants.BoardRow.size(): _fail("Invalid card enum.")

func _validate_side_maps(manager: TCGMatchManager) -> void:
	var board := manager.board_state
	if board.environments.size() != 2:
		_fail("Invalid environment sides.")
	for side: bool in [true, false]:
		var effect: Variant = board.environments.get(side)
		if not effect is Dictionary:
			_fail("Invalid environment record.")
			continue
		if not effect.is_empty():
			_record(effect, {"id": TYPE_STRING, "name": TYPE_STRING, "caster_side": TYPE_BOOL, "turns_remaining": TYPE_INT, "damage": TYPE_INT, "stacks": TYPE_INT, "element": TYPE_INT, "attack_type": TYPE_INT})
			if not _error.is_empty():
				continue
			if effect.id not in ["mg_special_arcane_barrier", "mg_special_blizzard", "mg_special_firestorm", "mg_special_thunderstorm"] or effect.turns_remaining < 1 or effect.turns_remaining > 2 or effect.damage < 0 or effect.stacks < 0 or effect.element < 0 or effect.element >= Constants.ElementType.size() or effect.attack_type < 0 or effect.attack_type >= Constants.AttackType.size():
				_fail("Invalid environment values.")
		for creature: TCGCardInstance in board.get_all_creatures(side):
			if creature.environment_protected != board.side_is_protected(side):
				_fail("Environment protection differs from occupying side.")
	if board.recruit_savings_remaining.size() != 2:
		_fail("Invalid Recruit savings budget.")
	for side: bool in [true, false]:
		var remaining: Variant = board.recruit_savings_remaining.get(side)
		if not remaining is int or remaining < 0 or remaining > 2: _fail("Invalid Recruit savings budget.")
	for field: String in ["turn_spawn_cost_reductions", "element_attack_bonus", "element_chance_bonus"]:
		var by_side: Dictionary = board.get(field)
		if by_side.size() != 2 or not by_side.get(true) is Dictionary or not by_side.get(false) is Dictionary:
			_fail("Invalid per-side counter map.")
			continue
		for side: bool in [true, false]: _int_map(by_side[side], TYPE_INT, -2147483648)
	for field: String in ["turn_spawn_cost_reduction_scopes", "turn_spawn_cost_reduction_effects", "board_auras"]:
		var by_side: Dictionary = board.get(field)
		if by_side.size() != 2 or not by_side.get(true) is Array or not by_side.get(false) is Array:
			_fail("Invalid per-side effect list.")
			continue
		for side: bool in [true, false]:
			for entry: Variant in by_side[side]:
				if field == "board_auras": _aura(entry)
				else: _record(entry, {"amount": TYPE_INT})
	if manager.sp_bonus_effects.size() != 2 or not manager.sp_bonus_effects.get(true) is Array or not manager.sp_bonus_effects.get(false) is Array:
		_fail("Invalid spawn bonus effects.")
	else:
		for side: bool in [true, false]:
			for entry: Variant in manager.sp_bonus_effects[side]: _record(entry, {"source": TYPE_STRING, "amount": TYPE_INT, "turns_remaining": TYPE_INT})
	for side: Variant in board._revealed_enemy_top:
		if not side is bool or (board._revealed_enemy_top[side] != null and not board._revealed_enemy_top[side] is TCGCardInstance): _fail("Invalid private deck reveal.")
	for card: Variant in manager._last_death_positions:
		if not card is TCGCardInstance: _fail("Invalid recorded death identity.")
		_record(manager._last_death_positions[card], {"row": TYPE_INT, "slot": TYPE_INT, "is_player": TYPE_BOOL})
	var personality := manager.ai_controller.personality
	if personality.mode < 0 or personality.mode >= Constants.AIPersonalityMode.size() or personality.secondary_mode < 0 or personality.secondary_mode >= Constants.AIPersonalityMode.size() or personality.difficulty_tier < 1 or personality.difficulty_tier > 4:
		_fail("Invalid AI personality.")
