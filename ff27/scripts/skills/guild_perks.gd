## GuildPerks — the authored FF25 "Younger Scrolls" 6 guild skill-tree content (layout + perks).
##
## The FF25 counterpart to VampiratePerks: one bespoke node table per guild (its own themed silhouette +
## real perks), consumed by SkillTreeLibrary._build_authored_tree(). Same table shape as VampiratePerks —
##   { tier, col, prereqs:[indices], name, desc, cost, effects:[SkillEffectDef] }.
## Effects aggregate through the shared SkillEffects autoload; most FF25 channels are already wired, plus a
## few new ones added for the guilds (DAMAGE_TAKEN/BLOCK_MITIGATION armor, HEALTH_REGEN, MAX_STAMINA,
## DETECTION stealth, POISON). Layout rules (so SkillTreeCanvas renders unchanged): tiers 0..≤5, cols 0..≤5,
## every non-root node lists ≥1 lower-tier prerequisite, the graph stays connected. Magnitudes are
## first-pass tuning values (see docs/games/festquest-overworld/skills.md).
class_name GuildPerks
extends RefCounted

# --- shorthand effect constructors (Channel lives on the SkillEffectDef leaf class) ---

static func _m(channel: int, frac: float) -> SkillEffectDef:
	return SkillEffectDef.new(channel, SkillEffectDef.Op.MULT, frac)


static func _a(channel: int, amount: float) -> SkillEffectDef:
	return SkillEffectDef.new(channel, SkillEffectDef.Op.ADD, amount)


static func _flag(channel: int) -> SkillEffectDef:
	return SkillEffectDef.new(channel, SkillEffectDef.Op.ADD, 1.0)


static func _n(tier: int, col: int, prereqs: Array, p_name: String, desc: String,
		cost: int, effects: Array) -> Dictionary:
	return {"tier": tier, "col": col, "prereqs": prereqs, "name": p_name,
		"desc": desc, "cost": cost, "effects": effects}


## The node table for a guild tree id, or an empty array if the id isn't a known guild.
static func perks_for(tree_id: StringName) -> Array:
	match tree_id:
		&"ff25_might": return _might()
		&"ff25_magic": return _magic()
		&"ff25_life": return _life()
		&"ff25_heart": return _heart()
		&"ff25_sustain": return _sustain()
		&"ff25_shadow": return _shadow()
	return []


# ---------------------------------------------------------------------------
# ⚔️ Might — Imperial Legion. Fortress: a broad base rising to crenellated capstones. Damage + armor (never
# speed). The LEFT column (nodes 3→6→10) is the progressive dual-wield proficiency chain: I unlocks a 1H
# weapon in the off-hand, II single-wielding a 2H weapon in the main hand, III single-wielding a 2H weapon
# in the off hand (each gated behind the previous by its prerequisite).
# ---------------------------------------------------------------------------
static func _might() -> Array:
	return [
		_n(0, 2, [], "Legionnaire", "+8% melee damage.", 1, [_m(SkillEffectDef.Channel.MELEE_DAMAGE, 0.08)]),
		_n(1, 1, [0], "Toughness", "Take 8% less damage.", 1, [_m(SkillEffectDef.Channel.DAMAGE_TAKEN, -0.08)]),
		_n(1, 3, [0], "Strong Arm", "+0.3 to your charged-attack multiplier.", 1, [_a(SkillEffectDef.Channel.CHARGED_MULT, 0.3)]),
		_n(2, 0, [1], "Dual Wield I", "Wield a one-handed weapon in your off-hand; +10% melee damage.", 1,
			[_flag(SkillEffectDef.Channel.DUAL_WIELD), _m(SkillEffectDef.Channel.MELEE_DAMAGE, 0.10)]),
		_n(2, 2, [1, 2], "Discipline", "Melee attacks cost 20% less stamina.", 1, [_m(SkillEffectDef.Channel.ATTACK_STAMINA, -0.20)]),
		_n(2, 4, [2], "Iron Skin", "Take 10% less damage.", 1, [_m(SkillEffectDef.Channel.DAMAGE_TAKEN, -0.10)]),
		_n(3, 0, [3], "Dual Wield II", "Single-wield a two-handed weapon in your main hand; +10% melee damage.", 2,
			[_flag(SkillEffectDef.Channel.DUAL_WIELD_2H_MAIN), _m(SkillEffectDef.Channel.MELEE_DAMAGE, 0.10)]),
		_n(3, 1, [3, 4], "Shield Training", "Take 25% less damage while guarding.", 1, [_m(SkillEffectDef.Channel.BLOCK_MITIGATION, -0.25)]),
		_n(3, 2, [4], "Bulwark", "Take 15% less damage.", 1, [_m(SkillEffectDef.Channel.DAMAGE_TAKEN, -0.15)]),
		_n(3, 4, [5], "Executioner's Might", "+0.4 to your combo-finisher multiplier.", 1, [_a(SkillEffectDef.Channel.FINISHER_MULT, 0.4)]),
		_n(4, 0, [6], "Dual Wield III", "Single-wield a two-handed weapon in your off-hand; +10% melee damage.", 2,
			[_flag(SkillEffectDef.Channel.DUAL_WIELD_2H_OFF), _m(SkillEffectDef.Channel.MELEE_DAMAGE, 0.10)]),
		_n(4, 1, [7], "Heavy Blows", "+12% melee damage.", 1, [_m(SkillEffectDef.Channel.MELEE_DAMAGE, 0.12)]),
		_n(4, 2, [8], "Juggernaut", "Take 25% less damage, +20 max health.", 2,
			[_m(SkillEffectDef.Channel.DAMAGE_TAKEN, -0.25), _a(SkillEffectDef.Channel.MAX_HEALTH, 20)]),
		_n(4, 4, [9], "Legion's Wrath", "+20% melee damage.", 2, [_m(SkillEffectDef.Channel.MELEE_DAMAGE, 0.20)]),
	]


# ---------------------------------------------------------------------------
# 🔷 Magic — Mages Guild. Arcane spire: tall + symmetric, tapering to a single peak. Pure magic (+ a
# small ward for "magic resistance", which folds into the general damage-reduction channel).
# ---------------------------------------------------------------------------
static func _magic() -> Array:
	return [
		_n(0, 2, [], "Apprentice", "+15 max magic.", 1, [_a(SkillEffectDef.Channel.MAX_MAGIC, 15)]),
		_n(1, 1, [0], "Conservation", "Spells cost 15% less magic.", 1, [_m(SkillEffectDef.Channel.MAGIC_COST, -0.15)]),
		_n(1, 3, [0], "Attunement", "+40% magic regeneration.", 1, [_m(SkillEffectDef.Channel.MAGIC_REGEN, 0.40)]),
		_n(2, 0, [1], "Quickcast", "Spells charge 20% faster.", 1, [_m(SkillEffectDef.Channel.SPELL_CHARGE, -0.20)]),
		_n(2, 2, [1, 2], "Adept", "+25 max magic.", 1, [_a(SkillEffectDef.Channel.MAX_MAGIC, 25)]),
		_n(2, 4, [2], "Ward", "Take 10% less damage (magical wards).", 1, [_m(SkillEffectDef.Channel.DAMAGE_TAKEN, -0.10)]),
		_n(3, 1, [3, 4], "Spellpower", "+25% staff bolt damage.", 1, [_m(SkillEffectDef.Channel.SPELL_DAMAGE, 0.25)]),
		_n(3, 2, [4], "Rapid Cast", "20% shorter cast cooldown.", 1, [_m(SkillEffectDef.Channel.SPELL_COOLDOWN, -0.20)]),
		_n(3, 3, [4, 5], "Meditation", "+50% magic regeneration.", 1, [_m(SkillEffectDef.Channel.MAGIC_REGEN, 0.50)]),
		_n(4, 1, [6, 7], "Archmagus", "Spells cost 30% less and deal +25% damage.", 2,
			[_m(SkillEffectDef.Channel.MAGIC_COST, -0.30), _m(SkillEffectDef.Channel.SPELL_DAMAGE, 0.25)]),
		_n(4, 3, [7, 8], "Grand Reserve", "+45 max magic.", 2, [_a(SkillEffectDef.Channel.MAX_MAGIC, 45)]),
		_n(5, 2, [9, 10], "Arcane Dominion", "Fully-charged bolts pierce and deal +25% damage.", 2,
			[_flag(SkillEffectDef.Channel.SPELL_PIERCE), _m(SkillEffectDef.Channel.SPELL_DAMAGE, 0.25)]),
	]


# ---------------------------------------------------------------------------
# 🟢 Life — Trashfighters. Branching river: movement / attack speed / health / stamina / regen.
# ---------------------------------------------------------------------------
static func _life() -> Array:
	return [
		_n(0, 2, [], "Fleetfoot", "+8% move speed.", 1, [_m(SkillEffectDef.Channel.MOVE_SPEED, 0.08)]),
		_n(1, 1, [0], "Endurance", "+20 max stamina.", 1, [_a(SkillEffectDef.Channel.MAX_STAMINA, 20)]),
		_n(1, 3, [0], "Second Wind", "+30% stamina regeneration.", 1, [_m(SkillEffectDef.Channel.STAMINA_REGEN, 0.30)]),
		_n(2, 0, [1], "Quick Strikes", "Attacks recover 10% faster.", 1, [_m(SkillEffectDef.Channel.ATTACK_SPEED, -0.10)]),
		_n(2, 2, [1, 2], "Recovery", "+1 health per second.", 1, [_a(SkillEffectDef.Channel.HEALTH_REGEN, 1.0)]),
		_n(2, 4, [2], "Sprinter", "+15% sprint speed, −15% sprint stamina drain.", 1,
			[_m(SkillEffectDef.Channel.SPRINT_POWER, 0.15), _m(SkillEffectDef.Channel.SPRINT_STAMINA, -0.15)]),
		_n(3, 1, [3], "Runner's High", "+10% move speed.", 1, [_m(SkillEffectDef.Channel.MOVE_SPEED, 0.10)]),
		_n(3, 2, [4], "Marathoner", "+30 max stamina.", 1, [_a(SkillEffectDef.Channel.MAX_STAMINA, 30)]),
		_n(3, 4, [5], "Regeneration", "+2 health per second.", 1, [_a(SkillEffectDef.Channel.HEALTH_REGEN, 2.0)]),
		_n(4, 0, [6], "Fleet", "+15% move speed and 15% faster attack recovery.", 2,
			[_m(SkillEffectDef.Channel.MOVE_SPEED, 0.15), _m(SkillEffectDef.Channel.ATTACK_SPEED, -0.15)]),
		_n(4, 2, [7], "Iron Lungs", "+40 max stamina and +50% stamina regen.", 2,
			[_a(SkillEffectDef.Channel.MAX_STAMINA, 40), _m(SkillEffectDef.Channel.STAMINA_REGEN, 0.50)]),
		_n(4, 4, [8], "Lifebloom", "+3 health per second and +20 max health.", 2,
			[_a(SkillEffectDef.Channel.HEALTH_REGEN, 3.0), _a(SkillEffectDef.Channel.MAX_HEALTH, 20)]),
	]


# ---------------------------------------------------------------------------
# 💜 Heart — Bards College. Lyre: a Commerce tail (col 0) + an Agility tail (col 4) with a central spine
# that crowns as Showstopper. Utility / charisma + agility (dodge).
# ---------------------------------------------------------------------------
static func _heart() -> Array:
	return [
		_n(0, 2, [], "Silver Tongue", "Sell items for +10%.", 1, [_m(SkillEffectDef.Channel.SHOP_SELL, 0.10)]),
		_n(1, 0, [0], "Haggler", "Buy from shops for 8% less.", 1, [_m(SkillEffectDef.Channel.SHOP_BUY, -0.08)]),
		_n(1, 4, [0], "Nimble", "Dodge rolls cost 25% less stamina.", 1, [_m(SkillEffectDef.Channel.ROLL_COST, -0.25)]),
		_n(2, 0, [1], "Charmer", "Sell items for +15%.", 1, [_m(SkillEffectDef.Channel.SHOP_SELL, 0.15)]),
		_n(2, 1, [1], "Bargainer", "Buy from shops for 12% less.", 1, [_m(SkillEffectDef.Channel.SHOP_BUY, -0.12)]),
		_n(2, 4, [2], "Acrobatics", "+12% jump height.", 1, [_m(SkillEffectDef.Channel.JUMP_HEIGHT, 0.12)]),
		_n(2, 3, [2], "Evasion", "Dodge rolls grant brief invulnerability.", 1, [_flag(SkillEffectDef.Channel.ROLL_IFRAMES)]),
		_n(3, 0, [3, 4], "Master Merchant", "Buy from shops for 15% less.", 1, [_m(SkillEffectDef.Channel.SHOP_BUY, -0.15)]),
		_n(3, 4, [5, 6], "Fleet Dodge", "Dodge rolls cost 25% less stamina.", 1, [_m(SkillEffectDef.Channel.ROLL_COST, -0.25)]),
		_n(4, 0, [7], "Heartbreaker", "Sell for +25% and buy 10% cheaper.", 2,
			[_m(SkillEffectDef.Channel.SHOP_SELL, 0.25), _m(SkillEffectDef.Channel.SHOP_BUY, -0.10)]),
		_n(4, 4, [8], "Untouchable", "Dodge i-frames and +10% move speed.", 2,
			[_flag(SkillEffectDef.Channel.ROLL_IFRAMES), _m(SkillEffectDef.Channel.MOVE_SPEED, 0.10)]),
		_n(4, 2, [7, 8], "Showstopper", "Sell for +20% and buy 15% cheaper.", 2,
			[_m(SkillEffectDef.Channel.SHOP_SELL, 0.20), _m(SkillEffectDef.Channel.SHOP_BUY, -0.15)]),
	]


# ---------------------------------------------------------------------------
# 🟠 Sustain — Gourmet Guild. Bottom-heavy chalice (four roots): max health, resistances, HP regen,
# ingredient harvest, cooking. The S25 counterpart to FF26's Gluttony (13 nodes).
# ---------------------------------------------------------------------------
static func _sustain() -> Array:
	return [
		_n(0, 0, [], "Forager", "+30% harvested ingredient yield.", 1, [_m(SkillEffectDef.Channel.HARVEST_YIELD, 0.30)]),
		_n(0, 1, [], "Hearty", "+25 max health.", 1, [_a(SkillEffectDef.Channel.MAX_HEALTH, 25)]),
		_n(0, 3, [], "Gourmand", "Food heals +25%.", 1, [_m(SkillEffectDef.Channel.FOOD_HEAL, 0.25)]),
		_n(0, 4, [], "Constitution", "+30 max health.", 1, [_a(SkillEffectDef.Channel.MAX_HEALTH, 30)]),
		_n(1, 0, [0], "Well Fed", "Eating grants a short health-regen buff.", 1, [_flag(SkillEffectDef.Channel.WELL_FED)]),
		_n(1, 1, [1], "Herbalist", "Herb effects last 50% longer.", 1, [_m(SkillEffectDef.Channel.HERB_DURATION, 0.50)]),
		_n(1, 3, [2], "Feast", "Food heals +50%.", 1, [_m(SkillEffectDef.Channel.FOOD_HEAL, 0.50)]),
		_n(1, 4, [3], "Thick Skin", "Take 12% less damage.", 1, [_m(SkillEffectDef.Channel.DAMAGE_TAKEN, -0.12)]),
		_n(2, 1, [4, 5], "Recovery", "+2 health per second.", 1, [_a(SkillEffectDef.Channel.HEALTH_REGEN, 2.0)]),
		_n(2, 2, [5, 6], "Ironhide", "Take 15% less damage.", 1, [_m(SkillEffectDef.Channel.DAMAGE_TAKEN, -0.15)]),
		_n(2, 4, [6, 7], "Colossus", "+50 max health.", 2, [_a(SkillEffectDef.Channel.MAX_HEALTH, 50)]),
		_n(3, 1, [8, 9], "Master Chef", "Cooking uses 30% fewer ingredients; food heals +25%.", 2,
			[_m(SkillEffectDef.Channel.CRAFT_COST, -0.30), _m(SkillEffectDef.Channel.FOOD_HEAL, 0.25)]),
		_n(3, 3, [9, 10], "Regenerator", "+3 health per second and take 10% less damage.", 2,
			[_a(SkillEffectDef.Channel.HEALTH_REGEN, 3.0), _m(SkillEffectDef.Channel.DAMAGE_TAKEN, -0.10)]),
	]


# ---------------------------------------------------------------------------
# 🖤 Shadow — Shadow Legion. Dagger: fans out then converges to a lone assassin's point. Bag of tricks —
# stealth (enemy detection range), poison, dodge, pickpocket/loot.
# ---------------------------------------------------------------------------
static func _shadow() -> Array:
	return [
		_n(0, 2, [], "Sneak", "Enemies sense you from 20% closer.", 1, [_m(SkillEffectDef.Channel.DETECTION, -0.20)]),
		_n(1, 1, [0], "Light Fingers", "+20% item loot.", 1, [_m(SkillEffectDef.Channel.LOOT_QUANTITY, 0.20)]),
		_n(1, 3, [0], "Nimble", "Dodge rolls cost 25% less stamina.", 1, [_m(SkillEffectDef.Channel.ROLL_COST, -0.25)]),
		_n(2, 0, [1], "Shadowstep", "Enemies sense you from 25% closer.", 1, [_m(SkillEffectDef.Channel.DETECTION, -0.25)]),
		_n(2, 2, [1, 2], "Evasion", "Dodge rolls grant brief invulnerability.", 1, [_flag(SkillEffectDef.Channel.ROLL_IFRAMES)]),
		_n(2, 4, [2], "Cutpurse", "+20% gold.", 1, [_m(SkillEffectDef.Channel.GOLD_FIND, 0.20)]),
		_n(3, 1, [3, 4], "Venom Blade", "Your attacks poison what they hit.", 1, [_flag(SkillEffectDef.Channel.POISON)]),
		_n(3, 3, [4, 5], "Ghost", "Enemies sense you from 30% closer.", 1, [_m(SkillEffectDef.Channel.DETECTION, -0.30)]),
		_n(4, 0, [6], "Plunder", "+30% item loot.", 2, [_m(SkillEffectDef.Channel.LOOT_QUANTITY, 0.30)]),
		_n(4, 2, [6, 7], "Assassin", "Attacks poison and deal +15% melee damage.", 2,
			[_flag(SkillEffectDef.Channel.POISON), _m(SkillEffectDef.Channel.MELEE_DAMAGE, 0.15)]),
		_n(4, 4, [7], "Untouchable", "Dodge i-frames and 25% cheaper rolls.", 2,
			[_flag(SkillEffectDef.Channel.ROLL_IFRAMES), _m(SkillEffectDef.Channel.ROLL_COST, -0.25)]),
		_n(5, 2, [9], "Shadow Master", "Enemies sense you from 40% closer; +25% gold.", 2,
			[_m(SkillEffectDef.Channel.DETECTION, -0.40), _m(SkillEffectDef.Channel.GOLD_FIND, 0.25)]),
	]
