## JRPGPartyMember — one of the 5 static party members in FestQuest.
## One per guild: Imperial Legion, Mages Guild, Trashfighters, Bards College, Gourmet Guild.
## Levels up only on boss defeat. All party members share the same level.
class_name JRPGPartyMember
extends Resource

@export_group("Identity")
@export var member_id: StringName = &""
@export var member_name: String = ""
@export var guild: Constants.GuildFaction = Constants.GuildFaction.IMPERIAL_LEGION
@export var living_type: Constants.LivingType = Constants.LivingType.LIVING

@export_group("Base Stats")
@export var base_hp: int = 100
@export var base_mp: int = 50
@export var base_attack: int = 10
@export var base_defense: int = 10
@export var base_speed: int = 10

@export_group("Art")
@export var sprite_overworld: SpriteFrames = null
@export var sprite_battle: Texture2D = null

# Runtime state (not exported — computed from base + level bonuses)
var max_hp: int = 0
var max_mp: int = 0
var current_hp: int = 0
var current_mp: int = 0
var current_attack: int = 0
var current_defense: int = 0
var current_speed: int = 0
var abilities: Array[JRPGAbility] = []
var level: int = 1


## Initializes runtime stats from base + all LevelDefinitions up to lvl.
func initialize_at_level(lvl: int, level_defs: Array[LevelDefinition]) -> void:
	level = lvl
	max_hp = base_hp
	max_mp = base_mp
	current_attack = base_attack
	current_defense = base_defense
	current_speed = base_speed
	abilities.clear()

	for def: LevelDefinition in level_defs:
		if def.member_id != member_id:
			continue
		if def.level > lvl:
			continue
		var boosts: Dictionary = def.stat_boosts
		max_hp += int(boosts.get("hp", 0))
		max_mp += int(boosts.get("mp", 0))
		current_attack += int(boosts.get("attack", 0))
		current_defense += int(boosts.get("defense", 0))
		current_speed += int(boosts.get("speed", 0))
		if def.new_ability != null:
			abilities.append(def.new_ability)

	current_hp = max_hp
	current_mp = max_mp


## Applies a single level-up definition. Increments level, adds stat boosts and ability.
func apply_level_up(level_def: LevelDefinition) -> void:
	level = level_def.level
	var boosts: Dictionary = level_def.stat_boosts
	max_hp += int(boosts.get("hp", 0))
	max_mp += int(boosts.get("mp", 0))
	current_attack += int(boosts.get("attack", 0))
	current_defense += int(boosts.get("defense", 0))
	current_speed += int(boosts.get("speed", 0))
	current_hp = max_hp
	current_mp = max_mp
	if level_def.new_ability != null:
		abilities.append(level_def.new_ability)


## Restores HP and MP to current maximums. Used between zones.
func heal_full() -> void:
	current_hp = max_hp
	current_mp = max_mp


## Returns true if the member still has HP remaining.
func is_alive() -> bool:
	return current_hp > 0


## Applies damage after defense reduction. Returns actual damage dealt.
func take_damage(amount: int) -> int:
	var reduced: int = maxi(1, amount - int(current_defense / 4.0))
	current_hp = maxi(0, current_hp - reduced)
	return reduced
