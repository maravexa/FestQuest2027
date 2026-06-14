## EIAIController — drives a rival faction: gather → grow → research → level up → attack.
##
## Deliberately simple but complete: on a think tick it keeps villagers gathering, trains more
## villagers/fighters within budget, researches the current tech tier, buys level-ups, and once it
## has an army sends it at the player's command center. Personality (Constants.AIPersonalityMode)
## nudges the army threshold and economy/military balance.
class_name EIAIController
extends RefCounted

const THINK_INTERVAL: float = 2.0

var state: EIFactionState = null
var world = null
var personality: int = Constants.AIPersonalityMode.ATTRITION

var _think_cd: float = 0.0
var _attacking: bool = false

## Target villager headcount before pouring resources into military.
var _target_villagers: int = 8


func setup(faction_state: EIFactionState, world_ref, ai_personality: int) -> void:
	state = faction_state
	world = world_ref
	personality = ai_personality
	match personality:
		Constants.AIPersonalityMode.ALL_IN:
			_target_villagers = 5
		Constants.AIPersonalityMode.DEFENSIVE, Constants.AIPersonalityMode.CONTROL:
			_target_villagers = 10
		_:
			_target_villagers = 8


func tick(delta: float) -> void:
	if state == null or world == null:
		return
	_think_cd -= delta
	if _think_cd > 0.0:
		return
	_think_cd = THINK_INTERVAL
	_manage_economy()
	_manage_research()
	_manage_military()


func _manage_economy() -> void:
	var villagers: Array = world.get_units_by_role(state.faction, EIUnit.Role.VILLAGER)
	# Keep villagers busy, spread across resource types so the economy isn't all wood (trees are
	# everywhere now; stone/metal are clustered). ~1/4 seek metal, ~1/4 stone, the rest anything.
	var i: int = 0
	for u in villagers:
		if u.state == EIUnit.State.IDLE:
			var pref: int = _gather_pref(i)
			var node = world.nearest_resource_node(u.global_position, pref)
			if node == null and pref >= 0:
				node = world.nearest_resource_node(u.global_position, -1)
			if node != null:
				u.command_gather(node)
		i += 1
	# Train more villagers until the target headcount.
	if villagers.size() < _target_villagers:
		state.try_spawn_villager()


func _gather_pref(index: int) -> int:
	match index % 4:
		0:
			return EILibrary.ResourceKind.METAL
		1:
			return EILibrary.ResourceKind.STONE
		_:
			return -1  # any (mostly wood/food)


func _manage_research() -> void:
	# Research the cheapest un-researched node in the current tier, then buy the level-up.
	for card in state.civ.gear_for_tier(state.civ.current_tier):
		if not state.civ.is_researched(card.id):
			if state.try_research(card):
				return
	state.try_start_level_up()


func _manage_military() -> void:
	var fighters: Array = world.get_combat_units(state.faction)
	# Build army once the economy is rolling — fighters come from the barracks now.
	var villagers: Array = world.get_units_by_role(state.faction, EIUnit.Role.VILLAGER)
	var barracks = world.find_barracks(state.faction)
	if barracks != null and villagers.size() >= _target_villagers - 2:
		# Upgrade the barracks when affordable to unlock its stronger Odd minions.
		if barracks.can_upgrade():
			state.try_upgrade_building(barracks)
		var roster: Array = state.barracks_units()
		if not roster.is_empty():
			var idx: int = clampi(barracks.level - 1, 0, roster.size() - 1)  # highest unlocked unit
			state.try_summon_fighter(roster[idx], barracks)

	var attack_threshold: int = 6
	if personality == Constants.AIPersonalityMode.ALL_IN:
		attack_threshold = 3
	elif personality == Constants.AIPersonalityMode.DEFENSIVE:
		attack_threshold = 9

	if fighters.size() >= attack_threshold:
		_attacking = true
	elif fighters.size() <= 1:
		_attacking = false

	if _attacking:
		var target = world.enemy_hq(state.faction)
		var target_pos: Vector3 = world.enemy_hq_pos(state.faction)
		for u in fighters:
			if u.state == EIUnit.State.IDLE or u.combat_target == null:
				if target != null and is_instance_valid(target):
					u.command_attack(target)
				else:
					u.command_move(target_pos)
