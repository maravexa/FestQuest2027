## EIResearchEffect — one tunable faction buff inside an EIResearchItem (Empire Icon research tree).
##
## Authored in the Research Tree Editor and saved into the faction's .tres (a sub-resource of an
## EIResearchItem, itself a sub-resource of EIFactionDef). Each effect names WHAT it changes
## (effect_type), HOW (operation + magnitude), an optional element / keyword parameter, and WHICH
## friendly units it applies to (target_scope + card ids / rarity).
##
## Applied at runtime by EIUnit.apply_research_buffs() (stat channels: attack via ATTACK/MELEE/RANGED/
## SPELL/ELEMENT damage, MAX_HP, DEFENSE→armor, MOVE_SPEED, ATTACK_RANGE, CARRY_CAPACITY, GATHER_RATE,
## BUILD_SPEED) and by EIFactionState (POP_CAP, faction-wide). ELEMENT_RESIST / VISION_RANGE /
## ATTACK_SPEED / GRANT_KEYWORD are stored + scoped but their combat consumption is a follow-up (a unit
## has no element-resist / vision / attack-speed / keyword hook yet). See docs/games/empire-icon/README.md.
class_name EIResearchEffect
extends Resource

## What a researched effect changes on the affected units / faction.
enum EffectType {
	ATTACK_DAMAGE = 0,   ## flat/scaled attack for the targeted units
	MELEE_DAMAGE = 1,    ## attack, melee attackers only
	RANGED_DAMAGE = 2,   ## attack, ranged attackers only
	SPELL_DAMAGE = 3,    ## attack, spell attackers only
	MAX_HP = 4,          ## maximum HP
	DEFENSE = 5,         ## damage reduction / armor
	MOVE_SPEED = 6,      ## world move speed
	ATTACK_RANGE = 7,    ## attack reach
	ATTACK_SPEED = 8,    ## attacks per second
	CARRY_CAPACITY = 9,  ## resource carry weight per worker
	GATHER_RATE = 10,    ## harvest units/sec per worker
	ELEMENT_DAMAGE = 11, ## damage of a specific element (uses `element`)
	ELEMENT_RESIST = 12, ## resistance to a specific element (uses `element`)
	GRANT_KEYWORD = 13,  ## grant a combat keyword (uses `keyword`)
	VISION_RANGE = 14,   ## sight radius
	POP_CAP = 15,        ## faction population cap (faction-wide; ignores scope)
	BUILD_SPEED = 16,    ## construction/repair labour rate
	UNLOCK_GOD_ABILITY = 17, ## research-gate a god ability — unlocks the slot sourced from this item's
	                         ## SPECIAL card (item.source_card_id). Faction-wide, no magnitude/scope.
	FISH_CAPACITY = 18,  ## fishing hold size of a fishing ship (per-unit; scope to the dock ships)
	GARRISON_CAPACITY = 19, ## how many units a ship may garrison (per-unit; scope to the dock ships)
	DEPOSIT_BONUS = 20,  ## +N to every deposited resource stack (faction-wide; ignores scope)
	FARM_FOOD_BONUS = 21, ## +N food added to each farm harvest cycle (faction-wide; ignores scope)
	FARM_CYCLE_SPEED = 22, ## scale the farm harvest interval (faction-wide; ×<1 = a faster cycle)
	AURA_MOVE_SPEED = 23, ## a camp's aura grants move speed to friendly units inside it (faction-wide,
	                      ## applied positionally — only while a unit stands in a friendly camp/CC aura)
	AURA_CARRY_MULT = 24, ## a camp's aura scales carry capacity for friendly units inside it (faction-wide,
	                      ## positional — only while gathering inside a friendly camp/CC aura)
}

## How the magnitude is combined with the base value.
enum Operation {
	ADD = 0,       ## base + magnitude (e.g. "+5 carry weight")
	MULTIPLY = 1,  ## base × magnitude (e.g. "storm damage ×2 = doubled")
}

## Which friendly units the effect applies to.
enum TargetScope {
	ALL_UNITS = 0,       ## every friendly unit of the faction
	SPECIFIC_UNITS = 1,  ## only units summoned from `target_card_ids`
	BY_RARITY = 2,       ## only units of `target_rarity` (villager/fighter/hero tier)
}

@export var effect_type: int = EffectType.ATTACK_DAMAGE
@export var operation: int = Operation.ADD
@export var magnitude: float = 1.0
## Element parameter for ELEMENT_DAMAGE / ELEMENT_RESIST (Constants.ElementType). Ignored otherwise.
@export var element: int = Constants.ElementType.PHYSICAL
## Keyword parameter for GRANT_KEYWORD (a Constants.KEYWORDS id). Ignored otherwise.
@export var keyword: StringName = &""
## Which friendly units this effect applies to.
@export var target_scope: int = TargetScope.ALL_UNITS
## SPECIFIC_UNITS: the unit card ids that receive the buff.
@export var target_card_ids: Array[StringName] = []
## BY_RARITY: the Constants.Rarity tier that receives the buff.
@export var target_rarity: int = Constants.Rarity.COMMON

# ---------------------------------------------------------------------------
# Static display tables (shared by the editor so its dropdowns stay in sync)
# ---------------------------------------------------------------------------

const TYPE_NAMES: Dictionary = {
	EffectType.ATTACK_DAMAGE: "Attack damage",
	EffectType.MELEE_DAMAGE: "Melee damage",
	EffectType.RANGED_DAMAGE: "Ranged damage",
	EffectType.SPELL_DAMAGE: "Spell damage",
	EffectType.MAX_HP: "Max HP",
	EffectType.DEFENSE: "Defense / armor",
	EffectType.MOVE_SPEED: "Move speed",
	EffectType.ATTACK_RANGE: "Attack range",
	EffectType.ATTACK_SPEED: "Attack speed",
	EffectType.CARRY_CAPACITY: "Carry weight",
	EffectType.GATHER_RATE: "Gather rate",
	EffectType.ELEMENT_DAMAGE: "Element damage",
	EffectType.ELEMENT_RESIST: "Element resistance",
	EffectType.GRANT_KEYWORD: "Grant keyword",
	EffectType.VISION_RANGE: "Vision range",
	EffectType.POP_CAP: "Population cap",
	EffectType.BUILD_SPEED: "Build speed",
	EffectType.UNLOCK_GOD_ABILITY: "Unlock god ability",
	EffectType.FISH_CAPACITY: "Fishing capacity",
	EffectType.GARRISON_CAPACITY: "Garrison capacity",
	EffectType.DEPOSIT_BONUS: "Deposit bonus",
	EffectType.FARM_FOOD_BONUS: "Farm food / cycle",
	EffectType.FARM_CYCLE_SPEED: "Farm cycle speed",
	EffectType.AURA_MOVE_SPEED: "Aura move speed",
	EffectType.AURA_CARRY_MULT: "Aura carry capacity",
}

const OP_NAMES: Dictionary = {
	Operation.ADD: "Add (+)",
	Operation.MULTIPLY: "Multiply (×)",
}

const SCOPE_NAMES: Dictionary = {
	TargetScope.ALL_UNITS: "All units",
	TargetScope.SPECIFIC_UNITS: "Specific units",
	TargetScope.BY_RARITY: "By unit tier",
}


## True when this effect type needs an element parameter (the element dropdown is shown).
static func type_needs_element(t: int) -> bool:
	return t == EffectType.ELEMENT_DAMAGE or t == EffectType.ELEMENT_RESIST


## True when this effect type needs a keyword parameter (the keyword dropdown is shown).
static func type_needs_keyword(t: int) -> bool:
	return t == EffectType.GRANT_KEYWORD


## True when this effect type is faction-wide (POP_CAP / UNLOCK_GOD_ABILITY, the deposit / farm aggregates,
## and the camp aura buffs) and ignores the per-unit target scope. The aura buffs are faction-wide in the
## sense that scope doesn't pick units — they apply positionally to whoever stands in a friendly aura.
static func type_is_faction_wide(t: int) -> bool:
	return t == EffectType.POP_CAP or t == EffectType.UNLOCK_GOD_ABILITY \
		or t == EffectType.DEPOSIT_BONUS or t == EffectType.FARM_FOOD_BONUS \
		or t == EffectType.FARM_CYCLE_SPEED or t == EffectType.AURA_MOVE_SPEED \
		or t == EffectType.AURA_CARRY_MULT


## True when this effect type carries an Add/Multiply magnitude. Presence-only effects (a keyword grant,
## a god-ability unlock) have none, so the editor hides the operation + amount fields for them.
static func type_has_magnitude(t: int) -> bool:
	return t != EffectType.GRANT_KEYWORD and t != EffectType.UNLOCK_GOD_ABILITY


## A short human-readable line for the research item summary, e.g. "Storm damage ×2 (all units)".
func describe() -> String:
	var label: String = String(TYPE_NAMES.get(effect_type, "Effect"))
	if effect_type == EffectType.UNLOCK_GOD_ABILITY:
		return "Unlock god ability"
	if EIResearchEffect.type_needs_element(effect_type):
		label = "%s %s" % [_element_name(element), "damage" if effect_type == EffectType.ELEMENT_DAMAGE else "resist"]
	elif effect_type == EffectType.GRANT_KEYWORD:
		return "Grant %s%s" % [String(keyword) if keyword != &"" else "(keyword)", _scope_suffix()]
	var amount: String
	if operation == Operation.MULTIPLY:
		amount = "×%s" % _trim_num(magnitude)
	else:
		amount = "+%s" % _trim_num(magnitude)
	return "%s %s%s" % [label, amount, _scope_suffix()]


func _scope_suffix() -> String:
	if EIResearchEffect.type_is_faction_wide(effect_type):
		return " (faction)"
	match target_scope:
		TargetScope.SPECIFIC_UNITS:
			return " (%d unit%s)" % [target_card_ids.size(), "" if target_card_ids.size() == 1 else "s"]
		TargetScope.BY_RARITY:
			return " (%s)" % _rarity_name(target_rarity)
		_:
			return " (all units)"


func _trim_num(v: float) -> String:
	if absf(v - roundf(v)) < 0.001:
		return str(int(roundf(v)))
	return "%.2f" % v


static func _element_name(e: int) -> String:
	var keys: Array = Constants.ElementType.keys()
	if e >= 0 and e < keys.size():
		return String(keys[e]).capitalize()
	return "Element"


static func _rarity_name(r: int) -> String:
	var keys: Array = Constants.Rarity.keys()
	if r >= 0 and r < keys.size():
		return String(keys[r]).capitalize()
	return "Tier"
