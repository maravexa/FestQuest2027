## SkillEffectDef — one gameplay modifier granted by unlocking a skill-tree node.
##
## A lightweight runtime data holder (not a .tres), mirroring the shape of EIResearchEffect (Empire
## Icon): it names WHAT it changes (`channel`, a SkillEffectDef.Channel), HOW (`op` — add or multiply),
## and by HOW MUCH (`magnitude`). A node can carry several. The SkillEffects autoload aggregates every
## unlocked node's effects into per-channel totals; consuming systems pull those totals at point of use.
##
## Magnitude conventions (so authoring reads intuitively):
##   MULT  — a FRACTION added to a ×1.0 base, e.g. 0.08 == "+8%" (SkillEffects sums these: get_mult = 1+Σ).
##   ADD   — a flat amount added to a base, e.g. 20 == "+20 max health" (SkillEffects sums these).
##   Flags — a presence-only perk (double jump, charm): op = ADD, magnitude = 1; consumers read has_flag().
class_name SkillEffectDef
extends RefCounted

## How the magnitude combines with the base value on its channel.
enum Op {
	ADD = 0,   ## totals sum; consumer adds the total to its base (or reads has_flag() for a flag)
	MULT = 1,  ## totals sum as fractions; consumer multiplies its base by (1 + total)
}

## What a perk changes. Defined here (on the dependency-free leaf) rather than on the SkillEffects autoload
## so authoring data (VampiratePerks) and consumers can reference SkillEffectDef.Channel.X without a cyclic
## class dependency. SkillEffects aggregates by these ids; consumers read the subset they wire (unwired
## channels still aggregate harmlessly — their consumption is a scheduled follow-up).
enum Channel {
	# — Melee / offense (Wrath) —
	MELEE_DAMAGE = 0,   ## × melee damage dealt
	ATTACK_SPEED = 1,   ## × attack windup+recovery time (magnitude < 0 = faster)
	ATTACK_STAMINA = 2, ## × melee stamina cost (magnitude < 0 = cheaper)
	CHARGED_MULT = 3,   ## + to the charged-attack damage multiplier
	FINISHER_MULT = 4,  ## + to the sword combo-finisher multiplier
	HIT_RADIUS = 5,     ## × melee hit radius / reach
	LOW_HP_DAMAGE = 6,  ## × extra melee damage while below half health (Berserker)
	# — Movement (Wrath / Sloth) —
	MOVE_SPEED = 7,     ## × move speed (walk + everything derived from it)
	SPRINT_POWER = 8,   ## × sprint multiplier
	SPRINT_STAMINA = 9, ## × sprint stamina drain (magnitude < 0 = cheaper)
	JUMP_HEIGHT = 10,   ## × jump velocity
	DOUBLE_JUMP = 11,   ## flag: grants an extra mid-air jump
	ROLL_COST = 12,     ## × dodge-roll stamina cost (magnitude < 0 = cheaper)
	ROLL_IFRAMES = 13,  ## flag: dodge-roll grants brief invulnerability
	FALL_DAMAGE = 14,   ## × fall damage / descent speed (magnitude < 0 = softer)
	STAMINA_REGEN = 15, ## × passive stamina regen
	RESTED_BONUS = 16,  ## flag: standing still grants a rested buff
	# — Magic (Pride) —
	MAX_MAGIC = 17,     ## + flat max magic
	MAGIC_COST = 18,    ## × spell magic cost (magnitude < 0 = cheaper)
	MAGIC_REGEN = 19,   ## × passive magic regen
	SPELL_CHARGE = 20,  ## × spell charge time (magnitude < 0 = faster)
	SPELL_COOLDOWN = 21,## × fire cooldown (magnitude < 0 = faster)
	SPELL_DAMAGE = 22,  ## × staff bolt damage
	SPELL_PIERCE = 23,  ## flag: charged bolt pierces
	RAM_BUDGET = 24,    ## + ScriptForge RAM budget (bigger compiled scripts)
	# — Vitals / consumables (Gluttony) —
	MAX_HEALTH = 25,    ## + flat max health
	FOOD_HEAL = 26,     ## × health restored by eating food
	HERB_POTENCY = 27,  ## × herb-effect potency
	HERB_DURATION = 28, ## × herb-effect duration
	HARVEST_YIELD = 29, ## × harvested resource / ingredient yield
	WELL_FED = 30,      ## flag: eating grants a short regen buff
	CONSUMABLE_NOCD = 31, ## flag: consumables usable with no cooldown
	# — Economy / siren (Lust) —
	SHOP_BUY = 32,      ## × price the player PAYS at shops (magnitude < 0 = cheaper)
	SHOP_SELL = 33,     ## × price the player RECEIVES selling (magnitude > 0 = more)
	SWIM_SPEED = 34,    ## × swim speed
	CHARM = 35,         ## flag: siren charm / pacify enemies
	WATERBREATH = 36,   ## flag: no drowning / breathe underwater
	# — Crafting / salvage (Envy) —
	CRAFT_COST = 37,    ## × crafting/cooking input cost (magnitude < 0 = cheaper)
	CRAFT_OUTPUT = 38,  ## + flat crafting output quantity
	RESOURCE_YIELD = 39,## × resource pickups (world/loot materials)
	SALVAGE = 40,       ## flag: dismantling returns materials
	# — Loot / greed (Greed) —
	GOLD_FIND = 41,     ## × gold/credits gained from loot sources
	LOOT_QUANTITY = 42, ## × item loot from loot sources
	LOOT_EXTRA_ROLL = 43, ## + extra loot rolls per container
	DATASHARD_RARITY = 44,## + datashard rarity-tier bump
	CREDIT_REWARD = 45, ## × combat/quest credit rewards
	MERC_COIN = 46,     ## flag: defeated enemies drop coin
	# — FF25 guild additions (appended; never renumber the above so existing saves/enums are stable) —
	MAX_STAMINA = 47,     ## + flat max stamina (Life)
	HEALTH_REGEN = 48,    ## + passive health regen, HP/sec (Life / Sustain)
	DAMAGE_TAKEN = 49,    ## × incoming damage (magnitude < 0 = armor / less damage) (Might / Sustain / Magic ward)
	BLOCK_MITIGATION = 50,## × incoming damage while guarding only (magnitude < 0 = shield reduction) (Might)
	DETECTION = 51,       ## × enemy detection range against the player (magnitude < 0 = stealthier) (Shadow)
	POISON = 52,          ## flag: melee attacks apply a poison DoT (Shadow)
	# — Might dual-wield proficiency (progressive; each perk's node depends on the previous) —
	DUAL_WIELD = 53,          ## flag: may equip a 1-handed weapon in the off-hand (Dual Wield I)
	DUAL_WIELD_2H_MAIN = 54,  ## flag: may single-wield a two-handed weapon in the MAIN hand (Dual Wield II)
	DUAL_WIELD_2H_OFF = 55,   ## flag: may single-wield a two-handed weapon in the OFF hand (Dual Wield III)
}

## The SkillEffectDef.Channel this effect feeds. Stored as int for flexibility; the values are the enum's.
var channel: int = 0
var op: int = Op.MULT
var magnitude: float = 0.0


func _init(p_channel: int = 0, p_op: int = Op.MULT, p_magnitude: float = 0.0) -> void:
	channel = p_channel
	op = p_op
	magnitude = p_magnitude
