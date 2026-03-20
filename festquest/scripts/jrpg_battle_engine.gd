## JRPGBattleEngine — turn-based Pokemon-style battle engine for FestQuest.
## Party levels up only on boss defeat (no XP grinding).
## Uses HealResolver.resolve_heal() for ALL heal/repair effects (invariant #1).
class_name JRPGBattleEngine
extends Node

# ---------------------------------------------------------------------------
# Signals
# ---------------------------------------------------------------------------

signal battle_started
signal turn_started(actor_type: String, actor_index: int)
signal player_action_needed(member_index: int, abilities: Array[JRPGAbility])
signal action_resolved(result: Dictionary)
signal battle_ended(result: String, encounter_data: Dictionary)

# ---------------------------------------------------------------------------
# Enums
# ---------------------------------------------------------------------------

enum BattleState { STARTING, PLAYER_TURN, ENEMY_TURN, VICTORY, DEFEAT }

# ---------------------------------------------------------------------------
# State
# ---------------------------------------------------------------------------

var party: Array[JRPGPartyMember] = []
var enemies: Array[Dictionary] = []
var turn_order: Array[Dictionary] = []
var is_boss_battle: bool = false
var battle_state: BattleState = BattleState.STARTING
var _encounter_data: Dictionary = {}
var _current_turn: int = 0

## Temporary stat modifiers: keyed by "{actor_type}_{index}_{stat}" → {amount: int, turns: int}
var _stat_modifiers: Dictionary = {}

# ---------------------------------------------------------------------------
# Battle setup
# ---------------------------------------------------------------------------

## Starts a battle with the given party and enemy data.
func start_battle(party_members: Array[JRPGPartyMember], enemy_data: Array[Dictionary], is_boss: bool = false) -> void:
	party = party_members
	is_boss_battle = is_boss
	battle_state = BattleState.STARTING
	_stat_modifiers.clear()
	_current_turn = 0

	# Build enemy list with max_hp tracking
	enemies.clear()
	for e: Dictionary in enemy_data:
		var enemy: Dictionary = e.duplicate()
		enemy["max_hp"] = enemy.get("hp", 50)
		if not enemy.has("abilities"):
			enemy["abilities"] = []
		if not enemy.has("living_type"):
			enemy["living_type"] = int(Constants.LivingType.LIVING)
		enemies.append(enemy)

	# Store encounter metadata for loot resolution
	_encounter_data = {
		"is_boss": is_boss,
		"creature_tags": [],
		"enemy_count": enemies.size(),
	}
	for e: Dictionary in enemies:
		var tag: StringName = e.get("creature_tag", &"")
		if tag != &"" and tag not in _encounter_data["creature_tags"]:
			_encounter_data["creature_tags"].append(tag)

	_compute_turn_order()
	battle_state = BattleState.STARTING
	battle_started.emit()
	_advance_turn()


func _compute_turn_order() -> void:
	turn_order.clear()
	var actors: Array[Dictionary] = []

	for i: int in range(party.size()):
		if party[i].is_alive():
			var spd: int = party[i].current_speed + _get_modifier("party", i, "speed")
			actors.append({"actor_type": "party", "index": i, "speed": spd})

	for i: int in range(enemies.size()):
		if enemies[i].get("hp", 0) > 0:
			var spd: int = int(enemies[i].get("speed", 5)) + _get_modifier("enemy", i, "speed")
			actors.append({"actor_type": "enemy", "index": i, "speed": spd})

	actors.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return a["speed"] > b["speed"]
	)
	turn_order = actors

# ---------------------------------------------------------------------------
# Turn progression
# ---------------------------------------------------------------------------

func _advance_turn() -> void:
	if battle_state == BattleState.VICTORY or battle_state == BattleState.DEFEAT:
		return

	# Check end conditions
	if _all_enemies_dead():
		end_battle("victory")
		return
	if _all_party_dead():
		end_battle("defeat")
		return

	# Find next alive actor
	var found_alive: bool = false
	for _attempt: int in range(turn_order.size()):
		if _current_turn >= turn_order.size():
			# New round — recompute turn order, tick modifiers
			_tick_modifiers()
			_compute_turn_order()
			_current_turn = 0
			if turn_order.is_empty():
				end_battle("defeat")
				return

		var candidate: Dictionary = turn_order[_current_turn]
		if _is_actor_alive(candidate):
			found_alive = true
			break
		_current_turn += 1

	if not found_alive:
		end_battle("defeat")
		return

	var actor: Dictionary = turn_order[_current_turn]
	if actor["actor_type"] == "party":
		battle_state = BattleState.PLAYER_TURN
		var member: JRPGPartyMember = party[actor["index"]]
		var usable: Array[JRPGAbility] = _get_usable_abilities(member)
		turn_started.emit("party", actor["index"])
		player_action_needed.emit(actor["index"], usable)
	else:
		battle_state = BattleState.ENEMY_TURN
		turn_started.emit("enemy", actor["index"])
		_execute_enemy_ai(actor["index"])


func _is_actor_alive(actor: Dictionary) -> bool:
	if actor["actor_type"] == "party":
		return party[actor["index"]].is_alive()
	return enemies[actor["index"]].get("hp", 0) > 0


func _get_usable_abilities(member: JRPGPartyMember) -> Array[JRPGAbility]:
	var result: Array[JRPGAbility] = []
	for ability: JRPGAbility in member.abilities:
		if ability.mp_cost <= member.current_mp:
			result.append(ability)
	return result

# ---------------------------------------------------------------------------
# Action execution (called by UI for player, by AI for enemies)
# ---------------------------------------------------------------------------

## Executes an action for the current turn actor.
## action: {type: "attack"|"ability", ability: JRPGAbility, target_indices: Array[int]}
func execute_action(actor: Dictionary, action: Dictionary) -> Dictionary:
	var result: Dictionary = {"result": "", "damage_dealt": 0, "targets_affected": []}

	var action_type: String = action.get("type", "attack")
	var target_indices: Array = action.get("target_indices", [])

	if action_type == "attack":
		result = _execute_basic_attack(actor, target_indices)
	elif action_type == "ability":
		var ability: JRPGAbility = action.get("ability")
		if ability != null:
			result = _execute_ability(actor, ability, target_indices)

	action_resolved.emit(result)

	_current_turn += 1
	_advance_turn()
	return result


## Called by the UI when the player selects an action.
func submit_player_action(action: Dictionary) -> void:
	if battle_state != BattleState.PLAYER_TURN:
		push_warning("JRPGBattleEngine: submit_player_action called outside PLAYER_TURN")
		return
	var actor: Dictionary = turn_order[_current_turn]
	execute_action(actor, action)

# ---------------------------------------------------------------------------
# Basic attack
# ---------------------------------------------------------------------------

func _execute_basic_attack(actor: Dictionary, target_indices: Array) -> Dictionary:
	var atk: int = _get_actor_attack(actor)
	var total_damage: int = 0
	var affected: Array = []

	for idx: int in target_indices:
		var dmg: int = _apply_damage_to_target(actor, atk, idx)
		total_damage += dmg
		affected.append(idx)

	var actor_name: String = _get_actor_name(actor)
	return {"result": "%s attacks!" % actor_name, "damage_dealt": total_damage, "targets_affected": affected}

# ---------------------------------------------------------------------------
# Ability execution
# ---------------------------------------------------------------------------

func _execute_ability(actor: Dictionary, ability: JRPGAbility, target_indices: Array) -> Dictionary:
	# Deduct MP if party member
	if actor["actor_type"] == "party":
		var member: JRPGPartyMember = party[actor["index"]]
		member.current_mp = maxi(0, member.current_mp - ability.mp_cost)

	var total_effect: int = 0
	var affected: Array = []
	var result_text: String = "%s uses %s!" % [_get_actor_name(actor), ability.ability_name]

	# Determine actual targets from target_type
	var resolved_targets: Array = _resolve_targets(actor, ability, target_indices)

	match ability.damage_type:
		Constants.DamageType.PHYSICAL:
			for target: Dictionary in resolved_targets:
				var atk: int = _get_actor_attack(actor)
				var power: int = ability.base_power + int(atk / 2.0)
				var dmg: int = _apply_damage_to_target(actor, power, target["index"], target["side"])
				total_effect += dmg
				affected.append(target["index"])

		Constants.DamageType.MAGICAL:
			for target: Dictionary in resolved_targets:
				var power: int = ability.base_power + int(_get_actor_attack(actor) / 3.0)
				var dmg: int = _apply_damage_to_target(actor, power, target["index"], target["side"])
				total_effect += dmg
				affected.append(target["index"])

		Constants.DamageType.HEAL:
			for target: Dictionary in resolved_targets:
				var healed: int = _apply_heal(ability.base_power, target["index"], target["side"], false)
				total_effect += healed
				affected.append(target["index"])

		Constants.DamageType.REPAIR:
			for target: Dictionary in resolved_targets:
				var repaired: int = _apply_heal(ability.base_power, target["index"], target["side"], true)
				total_effect += repaired
				affected.append(target["index"])

		Constants.DamageType.BUFF:
			for target: Dictionary in resolved_targets:
				_apply_buff(ability, target["index"], target["side"], 1)
				affected.append(target["index"])
			total_effect = ability.base_power

		Constants.DamageType.DEBUFF:
			for target: Dictionary in resolved_targets:
				_apply_buff(ability, target["index"], target["side"], -1)
				affected.append(target["index"])
			total_effect = ability.base_power

	return {"result": result_text, "damage_dealt": total_effect, "targets_affected": affected}


## Resolves target list from ability target_type and the provided target_indices.
func _resolve_targets(actor: Dictionary, ability: JRPGAbility, target_indices: Array) -> Array:
	var targets: Array = []
	var actor_side: String = actor["actor_type"]
	var ally_side: String = actor_side
	var enemy_side: String = "enemy" if actor_side == "party" else "party"

	match ability.target_type:
		Constants.TargetType.SINGLE_ENEMY:
			if target_indices.size() > 0:
				targets.append({"index": target_indices[0], "side": enemy_side})

		Constants.TargetType.ALL_ENEMIES:
			var count: int = enemies.size() if enemy_side == "enemy" else party.size()
			for i: int in range(count):
				if _is_side_actor_alive(enemy_side, i):
					targets.append({"index": i, "side": enemy_side})

		Constants.TargetType.SINGLE_ALLY:
			if target_indices.size() > 0:
				targets.append({"index": target_indices[0], "side": ally_side})

		Constants.TargetType.ALL_ALLIES:
			var count: int = party.size() if ally_side == "party" else enemies.size()
			for i: int in range(count):
				if _is_side_actor_alive(ally_side, i):
					targets.append({"index": i, "side": ally_side})

		Constants.TargetType.SELF:
			targets.append({"index": actor["index"], "side": actor_side})

	return targets


func _is_side_actor_alive(side: String, index: int) -> bool:
	if side == "party":
		return index < party.size() and party[index].is_alive()
	return index < enemies.size() and enemies[index].get("hp", 0) > 0

# ---------------------------------------------------------------------------
# Damage / Heal application
# ---------------------------------------------------------------------------

func _apply_damage_to_target(attacker: Dictionary, power: int, target_idx: int, target_side: String = "") -> int:
	# Default target side: opposite of attacker
	if target_side == "":
		target_side = "enemy" if attacker["actor_type"] == "party" else "party"

	if target_side == "party":
		if target_idx < 0 or target_idx >= party.size():
			return 0
		return party[target_idx].take_damage(power)
	else:
		if target_idx < 0 or target_idx >= enemies.size():
			return 0
		var defense: int = int(enemies[target_idx].get("defense", 0)) + _get_modifier("enemy", target_idx, "defense")
		var reduced: int = maxi(1, power - int(defense / 4.0))
		enemies[target_idx]["hp"] = maxi(0, int(enemies[target_idx].get("hp", 0)) - reduced)
		return reduced


## Applies heal/repair using HealResolver. Returns effective amount (positive = healed, negative = damaged).
func _apply_heal(base_power: int, target_idx: int, target_side: String, is_repair: bool) -> int:
	var target_type: Constants.LivingType
	if target_side == "party":
		if target_idx < 0 or target_idx >= party.size():
			return 0
		target_type = party[target_idx].living_type
	else:
		if target_idx < 0 or target_idx >= enemies.size():
			return 0
		target_type = enemies[target_idx].get("living_type", 0) as Constants.LivingType

	var amount: int = HealResolver.resolve_heal(base_power, target_type, is_repair)

	if amount > 0:
		# Healing
		if target_side == "party":
			party[target_idx].current_hp = mini(party[target_idx].max_hp, party[target_idx].current_hp + amount)
		else:
			var max_hp: int = int(enemies[target_idx].get("max_hp", enemies[target_idx].get("hp", 50)))
			enemies[target_idx]["hp"] = mini(max_hp, int(enemies[target_idx].get("hp", 0)) + amount)
	elif amount < 0:
		# Heal on Undead damages them
		if target_side == "party":
			party[target_idx].current_hp = maxi(0, party[target_idx].current_hp + amount)
		else:
			enemies[target_idx]["hp"] = maxi(0, int(enemies[target_idx].get("hp", 0)) + amount)

	return amount

# ---------------------------------------------------------------------------
# Buff / Debuff
# ---------------------------------------------------------------------------

func _apply_buff(ability: JRPGAbility, target_idx: int, target_side: String, direction: int) -> void:
	var stat: String = _infer_buff_stat(ability)
	var key: String = "%s_%d_%s" % [target_side, target_idx, stat]
	var mod_amount: int = ability.base_power * direction
	_stat_modifiers[key] = {"amount": mod_amount, "turns": 3}


## Infers which stat to modify from the ability's context.
func _infer_buff_stat(ability: JRPGAbility) -> String:
	var name_lower: String = ability.ability_name.to_lower()
	if "defense" in name_lower or "wall" in name_lower or "iron" in name_lower:
		return "defense"
	if "speed" in name_lower or "lullaby" in name_lower or "slow" in name_lower:
		return "speed"
	return "attack"


func _get_modifier(side: String, index: int, stat: String) -> int:
	var key: String = "%s_%d_%s" % [side, index, stat]
	if _stat_modifiers.has(key):
		return int(_stat_modifiers[key]["amount"])
	return 0


func _tick_modifiers() -> void:
	var to_remove: Array = []
	for key: String in _stat_modifiers.keys():
		_stat_modifiers[key]["turns"] -= 1
		if _stat_modifiers[key]["turns"] <= 0:
			to_remove.append(key)
	for key: String in to_remove:
		_stat_modifiers.erase(key)

# ---------------------------------------------------------------------------
# Actor helpers
# ---------------------------------------------------------------------------

func _get_actor_attack(actor: Dictionary) -> int:
	if actor["actor_type"] == "party":
		return party[actor["index"]].current_attack + _get_modifier("party", actor["index"], "attack")
	return int(enemies[actor["index"]].get("attack", 10)) + _get_modifier("enemy", actor["index"], "attack")


func _get_actor_name(actor: Dictionary) -> String:
	if actor["actor_type"] == "party":
		return party[actor["index"]].member_name
	return str(enemies[actor["index"]].get("display_name", "Enemy"))

# ---------------------------------------------------------------------------
# Enemy AI
# ---------------------------------------------------------------------------

func _execute_enemy_ai(enemy_index: int) -> void:
	var enemy: Dictionary = enemies[enemy_index]
	var actor: Dictionary = {"actor_type": "enemy", "index": enemy_index}

	# Boss AI: cycle abilities, target intelligently
	if enemy.get("is_boss", false):
		_execute_boss_ai(actor, enemy)
		return

	# Basic enemy AI
	var abilities_list: Array = enemy.get("abilities", [])
	var usable_abilities: Array = []
	for ab: JRPGAbility in abilities_list:
		if _should_enemy_use_ability(enemy, ab):
			usable_abilities.append(ab)

	# 30% chance to use an ability if available
	if usable_abilities.size() > 0 and randf() < 0.3:
		var ab: JRPGAbility = usable_abilities[randi() % usable_abilities.size()]
		var targets: Array[int] = _pick_enemy_targets_for_ability(enemy, ab)
		execute_action(actor, {"type": "ability", "ability": ab, "target_indices": targets})
		return

	# Basic attack: 70% random alive party member, 30% lowest HP
	var alive_indices: Array[int] = _get_alive_party_indices()
	if alive_indices.is_empty():
		_current_turn += 1
		_advance_turn()
		return

	var target_idx: int
	if randf() < 0.7:
		target_idx = alive_indices[randi() % alive_indices.size()]
	else:
		target_idx = _get_lowest_hp_party_index(alive_indices)

	execute_action(actor, {"type": "attack", "target_indices": [target_idx]})


func _execute_boss_ai(actor: Dictionary, enemy: Dictionary) -> void:
	var abilities_list: Array = enemy.get("abilities", [])
	var usable: Array = []
	for ab: JRPGAbility in abilities_list:
		if _should_enemy_use_ability(enemy, ab):
			usable.append(ab)

	if usable.size() > 0:
		# Cycle through abilities
		var cycle_idx: int = int(enemy.get("_ability_cycle", 0))
		var ab: JRPGAbility = usable[cycle_idx % usable.size()]
		enemy["_ability_cycle"] = cycle_idx + 1
		var targets: Array[int] = _pick_boss_targets(ab)
		execute_action(actor, {"type": "ability", "ability": ab, "target_indices": targets})
		return

	# Fallback: attack healer first, then lowest HP
	var alive_indices: Array[int] = _get_alive_party_indices()
	if alive_indices.is_empty():
		_current_turn += 1
		_advance_turn()
		return

	var target_idx: int = _get_priority_target(alive_indices)
	execute_action(actor, {"type": "attack", "target_indices": [target_idx]})


## Checks if an enemy should use a heal/repair ability (avoid self-harm for Undead).
func _should_enemy_use_ability(enemy: Dictionary, ability: JRPGAbility) -> bool:
	if ability.damage_type == Constants.DamageType.HEAL:
		# Check if healing would damage this enemy (Undead self-heal)
		var enemy_type: Constants.LivingType = enemy.get("living_type", 0) as Constants.LivingType
		if ability.target_type == Constants.TargetType.SELF:
			var result: int = HealResolver.resolve_heal(ability.base_power, enemy_type, false)
			if result <= 0:
				return false
	if ability.damage_type == Constants.DamageType.REPAIR:
		var enemy_type: Constants.LivingType = enemy.get("living_type", 0) as Constants.LivingType
		if ability.target_type == Constants.TargetType.SELF:
			var result: int = HealResolver.resolve_heal(ability.base_power, enemy_type, true)
			if result <= 0:
				return false
	return true


func _pick_enemy_targets_for_ability(enemy: Dictionary, ability: JRPGAbility) -> Array[int]:
	match ability.target_type:
		Constants.TargetType.SINGLE_ENEMY:
			# For enemies, "enemy" targets = party members
			var alive: Array[int] = _get_alive_party_indices()
			if alive.is_empty():
				return []
			return [alive[randi() % alive.size()]]
		Constants.TargetType.ALL_ENEMIES:
			return _get_alive_party_indices()
		Constants.TargetType.SINGLE_ALLY:
			var alive: Array[int] = _get_alive_enemy_indices()
			if alive.is_empty():
				return []
			return [alive[randi() % alive.size()]]
		Constants.TargetType.ALL_ALLIES:
			return _get_alive_enemy_indices()
		Constants.TargetType.SELF:
			return [enemy.get("index", 0)]
	return []


func _pick_boss_targets(ability: JRPGAbility) -> Array[int]:
	var alive: Array[int] = _get_alive_party_indices()
	if alive.is_empty():
		return []
	match ability.target_type:
		Constants.TargetType.SINGLE_ENEMY:
			return [_get_priority_target(alive)]
		Constants.TargetType.ALL_ENEMIES:
			return alive
		Constants.TargetType.SINGLE_ALLY:
			var enemy_alive: Array[int] = _get_alive_enemy_indices()
			if enemy_alive.is_empty():
				return []
			return [enemy_alive[0]]
		Constants.TargetType.ALL_ALLIES:
			return _get_alive_enemy_indices()
		Constants.TargetType.SELF:
			return []
	return alive


## Boss targets healer (Gourmet guild) first, then lowest HP.
func _get_priority_target(alive_indices: Array[int]) -> int:
	# Try to find healer
	for idx: int in alive_indices:
		if party[idx].guild == Constants.GuildFaction.GOURMET_GUILD:
			return idx
	# Try bard (support)
	for idx: int in alive_indices:
		if party[idx].guild == Constants.GuildFaction.BARDS_COLLEGE:
			return idx
	return _get_lowest_hp_party_index(alive_indices)

# ---------------------------------------------------------------------------
# Party/enemy state queries
# ---------------------------------------------------------------------------

func _get_alive_party_indices() -> Array[int]:
	var result: Array[int] = []
	for i: int in range(party.size()):
		if party[i].is_alive():
			result.append(i)
	return result


func _get_alive_enemy_indices() -> Array[int]:
	var result: Array[int] = []
	for i: int in range(enemies.size()):
		if enemies[i].get("hp", 0) > 0:
			result.append(i)
	return result


func _get_lowest_hp_party_index(alive_indices: Array[int]) -> int:
	var lowest_idx: int = alive_indices[0]
	var lowest_hp: int = party[lowest_idx].current_hp
	for idx: int in alive_indices:
		if party[idx].current_hp < lowest_hp:
			lowest_hp = party[idx].current_hp
			lowest_idx = idx
	return lowest_idx


func _all_enemies_dead() -> bool:
	for e: Dictionary in enemies:
		if e.get("hp", 0) > 0:
			return false
	return true


func _all_party_dead() -> bool:
	for m: JRPGPartyMember in party:
		if m.is_alive():
			return false
	return true

# ---------------------------------------------------------------------------
# Battle end
# ---------------------------------------------------------------------------

func end_battle(result: String) -> void:
	if result == "victory":
		battle_state = BattleState.VICTORY
	else:
		battle_state = BattleState.DEFEAT
	battle_ended.emit(result, _encounter_data)
