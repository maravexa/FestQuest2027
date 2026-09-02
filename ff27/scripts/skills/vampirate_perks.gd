## VampiratePerks — the authored FF26 "7 deadly sins" skill-tree content (layout + perks).
##
## Unlike the FF25/FF27 stub trees (which share SkillTreeLibrary.CANONICAL_LAYOUT and carry no effects),
## each Vampirate sin has its OWN bespoke node graph (a themed silhouette) and real gameplay perks. This
## module is pure data: one node table per sin, each entry fully specifying a node —
##   { tier, col, prereqs:[indices into this table], name, desc, cost, effects:[SkillEffectDef] }.
## SkillTreeLibrary._build_authored_tree() turns a table into SkillNodeDefs (index = on-screen node number,
## as the renderer numbers them). SkillEffects aggregates the effects of whatever the player has unlocked.
##
## Layout rules honoured by every table (so SkillTreeCanvas renders them unchanged): tiers 0..≤5 (0 =
## bottom, unlocked first), columns 0..≤5, every non-root node lists ≥1 lower-tier prerequisite, the graph
## stays connected. Magnitudes are first-pass tuning values (see docs/games/festquest-overworld/skills.md).
class_name VampiratePerks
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


## The node table for a Vampirate tree id, or an empty array if the id isn't a known sin.
static func perks_for(tree_id: StringName) -> Array:
	match tree_id:
		&"ff26_wrath": return _wrath()
		&"ff26_pride": return _pride()
		&"ff26_lust": return _lust()
		&"ff26_envy": return _envy()
		&"ff26_gluttony": return _gluttony()
		&"ff26_sloth": return _sloth()
		&"ff26_greed": return _greed()
	return []


# ---------------------------------------------------------------------------
# 🩸 Wrath — Redfang Armada. Arrowhead: aggression funnels up to a lone killing-blow apex.
# ---------------------------------------------------------------------------
static func _wrath() -> Array:
	return [
		_n(0, 2, [], "First Blood", "+8% melee damage.", 1, [_m(SkillEffectDef.Channel.MELEE_DAMAGE, 0.08)]),
		_n(1, 1, [0], "Quick Hands", "Attacks recover 12% faster.", 1, [_m(SkillEffectDef.Channel.ATTACK_SPEED, -0.12)]),
		_n(1, 3, [0], "Heavy Swings", "+0.3 to your charged-attack multiplier.", 1, [_a(SkillEffectDef.Channel.CHARGED_MULT, 0.3)]),
		_n(2, 0, [1], "Fleet of Foot", "+8% move speed.", 1, [_m(SkillEffectDef.Channel.MOVE_SPEED, 0.08)]),
		_n(2, 2, [1, 2], "Bloodlust", "+12% melee damage.", 1, [_m(SkillEffectDef.Channel.MELEE_DAMAGE, 0.12)]),
		_n(2, 4, [2], "Cheap Shots", "Melee attacks cost 25% less stamina.", 1, [_m(SkillEffectDef.Channel.ATTACK_STAMINA, -0.25)]),
		_n(3, 1, [3, 4], "Sprinter's Fury", "+15% sprint speed, −20% sprint stamina drain.", 1,
			[_m(SkillEffectDef.Channel.SPRINT_POWER, 0.15), _m(SkillEffectDef.Channel.SPRINT_STAMINA, -0.20)]),
		_n(3, 3, [4, 5], "Executioner", "+0.4 to your combo-finisher multiplier.", 1, [_a(SkillEffectDef.Channel.FINISHER_MULT, 0.4)]),
		_n(4, 0, [6], "Reckless Charge", "+12% move speed and wider melee reach.", 1,
			[_m(SkillEffectDef.Channel.MOVE_SPEED, 0.12), _m(SkillEffectDef.Channel.HIT_RADIUS, 0.15)]),
		_n(4, 2, [6, 7], "Whirlwind", "+15% move speed and a much wider hit radius.", 2,
			[_m(SkillEffectDef.Channel.MOVE_SPEED, 0.15), _m(SkillEffectDef.Channel.HIT_RADIUS, 0.25)]),
		_n(4, 4, [7], "Berserker", "+30% melee damage while below half health.", 2, [_m(SkillEffectDef.Channel.LOW_HP_DAMAGE, 0.30)]),
		_n(5, 2, [9], "Rampage", "+20% melee damage.", 2, [_m(SkillEffectDef.Channel.MELEE_DAMAGE, 0.20)]),
	]


# ---------------------------------------------------------------------------
# 🔵 Pride — Crescent Academy. Academic pyramid: symmetric pillars rising to a shared crown.
# ---------------------------------------------------------------------------
static func _pride() -> Array:
	return [
		_n(0, 2, [], "Arcane Aptitude", "+15 max magic.", 1, [_a(SkillEffectDef.Channel.MAX_MAGIC, 15)]),
		_n(1, 1, [0], "Efficient Casting", "Staff casts cost 20% less magic.", 1, [_m(SkillEffectDef.Channel.MAGIC_COST, -0.20)]),
		_n(1, 3, [0], "Focused Mind", "+50% magic regeneration.", 1, [_m(SkillEffectDef.Channel.MAGIC_REGEN, 0.50)]),
		_n(2, 0, [1], "Quick Study", "Spells charge 25% faster.", 1, [_m(SkillEffectDef.Channel.SPELL_CHARGE, -0.25)]),
		_n(2, 2, [1, 2], "Scholar's Insight", "+25 max magic.", 1, [_a(SkillEffectDef.Channel.MAX_MAGIC, 25)]),
		_n(2, 4, [2], "Rapid Incantation", "20% shorter cast cooldown.", 1, [_m(SkillEffectDef.Channel.SPELL_COOLDOWN, -0.20)]),
		_n(3, 0, [3], "Spellpower", "+30% staff bolt damage.", 1, [_m(SkillEffectDef.Channel.SPELL_DAMAGE, 0.30)]),
		_n(3, 2, [4], "Overload", "+2 ScriptForge RAM budget (larger compiled scripts).", 1, [_a(SkillEffectDef.Channel.RAM_BUDGET, 2)]),
		_n(3, 4, [5], "Meditation", "+50% magic regeneration (regen while moving).", 1, [_m(SkillEffectDef.Channel.MAGIC_REGEN, 0.50)]),
		_n(4, 1, [6, 7], "Archmage", "Spells cost 30% less and deal +20% damage.", 2,
			[_m(SkillEffectDef.Channel.MAGIC_COST, -0.30), _m(SkillEffectDef.Channel.SPELL_DAMAGE, 0.20)]),
		_n(4, 3, [7, 8], "Grand Design", "+40 max magic.", 2, [_a(SkillEffectDef.Channel.MAX_MAGIC, 40)]),
		_n(5, 2, [9, 10], "Dominion", "Fully-charged bolts pierce and deal +25% damage.", 2,
			[_flag(SkillEffectDef.Channel.SPELL_PIERCE), _m(SkillEffectDef.Channel.SPELL_DAMAGE, 0.25)]),
	]


# ---------------------------------------------------------------------------
# 💗 Lust — Painted Sirens. Twin-tail/heart: a Commerce tail (col 0) + a Siren tail (col 4) with a
# central charm spine (col 2) that rises to the Siren Song crown.
# ---------------------------------------------------------------------------
static func _lust() -> Array:
	return [
		_n(0, 2, [], "Silver Tongue", "Sell items for +10%.", 1, [_m(SkillEffectDef.Channel.SHOP_SELL, 0.10)]),
		_n(1, 0, [0], "Haggler", "Buy from shops for 8% less.", 1, [_m(SkillEffectDef.Channel.SHOP_BUY, -0.08)]),
		_n(1, 4, [0], "Siren's Grace", "+25% swim speed.", 1, [_m(SkillEffectDef.Channel.SWIM_SPEED, 0.25)]),
		_n(2, 0, [1], "Charmer", "Sell items for +15%.", 1, [_m(SkillEffectDef.Channel.SHOP_SELL, 0.15)]),
		_n(2, 2, [1, 2], "Alluring Presence", "Buy 10% cheaper and sell for +10%.", 1,
			[_m(SkillEffectDef.Channel.SHOP_BUY, -0.10), _m(SkillEffectDef.Channel.SHOP_SELL, 0.10)]),
		_n(2, 4, [2], "Mermaid's Lungs", "You no longer take drowning damage underwater.", 1, [_flag(SkillEffectDef.Channel.WATERBREATH)]),
		_n(3, 0, [3], "Master Merchant", "Buy from shops for 15% less.", 1, [_m(SkillEffectDef.Channel.SHOP_BUY, -0.15)]),
		_n(3, 2, [4], "Enthrall", "Briefly pacify a nearby enemy with a siren's charm.", 1, [_flag(SkillEffectDef.Channel.CHARM)]),
		_n(3, 4, [5], "Tidecaller", "+20% swim speed (and faster sailing).", 1, [_m(SkillEffectDef.Channel.SWIM_SPEED, 0.20)]),
		_n(4, 0, [6], "Heartbreaker", "Sell for +25% and buy 10% cheaper.", 2,
			[_m(SkillEffectDef.Channel.SHOP_SELL, 0.25), _m(SkillEffectDef.Channel.SHOP_BUY, -0.10)]),
		_n(4, 4, [8], "Depths Denizen", "Swim nearly as fast as you run; breathe underwater.", 2,
			[_m(SkillEffectDef.Channel.SWIM_SPEED, 0.60), _flag(SkillEffectDef.Channel.WATERBREATH)]),
		_n(5, 2, [7], "Siren Song", "Charm every nearby enemy at once — they won't attack.", 2, [_flag(SkillEffectDef.Channel.CHARM)]),
	]


# ---------------------------------------------------------------------------
# 💚 Envy — Scraphaulers. Salvage web: the bushiest tree, heavy cross-prereqs, fanning to four
# yield/craft capstones (13 nodes).
# ---------------------------------------------------------------------------
static func _envy() -> Array:
	return [
		_n(0, 2, [], "Scavenger", "+25% harvested resource yield.", 1, [_m(SkillEffectDef.Channel.HARVEST_YIELD, 0.25)]),
		_n(1, 1, [0], "Thrifty", "Crafting costs 10% fewer materials.", 1, [_m(SkillEffectDef.Channel.CRAFT_COST, -0.10)]),
		_n(1, 3, [0], "Salvager", "Dismantling gear returns some of its materials.", 1, [_flag(SkillEffectDef.Channel.SALVAGE)]),
		_n(2, 0, [1], "Resourceful", "Cooking and crafting cost 10% less.", 1, [_m(SkillEffectDef.Channel.CRAFT_COST, -0.10)]),
		_n(2, 2, [1, 2], "Efficient Recycling", "+1 output per craft.", 1, [_a(SkillEffectDef.Channel.CRAFT_OUTPUT, 1)]),
		_n(2, 4, [2], "Gleaner", "+50% harvested resource yield.", 1, [_m(SkillEffectDef.Channel.HARVEST_YIELD, 0.50)]),
		_n(3, 0, [3, 4], "Master Crafter", "Crafting costs 25% fewer materials.", 1, [_m(SkillEffectDef.Channel.CRAFT_COST, -0.25)]),
		_n(3, 2, [4], "Cornucopia", "+50% resource pickups from the world and loot.", 1, [_m(SkillEffectDef.Channel.RESOURCE_YIELD, 0.50)]),
		_n(3, 4, [4, 5], "Ore Sense", "+35% ore and stone harvest yield.", 1, [_m(SkillEffectDef.Channel.HARVEST_YIELD, 0.35)]),
		_n(4, 0, [6], "Alchemical Reclaimer", "Crafting costs 50% fewer materials.", 2, [_m(SkillEffectDef.Channel.CRAFT_COST, -0.50)]),
		_n(4, 1, [6, 7], "Overflow", "+1 free output on every craft.", 2, [_a(SkillEffectDef.Channel.CRAFT_OUTPUT, 1)]),
		_n(4, 3, [7, 8], "Hoarder's Eye", "All resource pickups doubled.", 2, [_m(SkillEffectDef.Channel.RESOURCE_YIELD, 1.0)]),
		_n(4, 4, [8], "Ore Baron", "Harvested resource yield doubled.", 2, [_m(SkillEffectDef.Channel.HARVEST_YIELD, 1.0)]),
	]


# ---------------------------------------------------------------------------
# 🍖 Gluttony — Gilded Galley. Bottom-heavy chalice: a broad well-fed base (four roots) tapering to
# rich capstones (13 nodes, fewest tiers).
# ---------------------------------------------------------------------------
static func _gluttony() -> Array:
	return [
		_n(0, 0, [], "Forager", "+30% herb and ingredient harvest yield.", 1, [_m(SkillEffectDef.Channel.HARVEST_YIELD, 0.30)]),
		_n(0, 1, [], "Hearty", "+20 max health.", 1, [_a(SkillEffectDef.Channel.MAX_HEALTH, 20)]),
		_n(0, 3, [], "Gourmand", "Food heals +25%.", 1, [_m(SkillEffectDef.Channel.FOOD_HEAL, 0.25)]),
		_n(0, 4, [], "Iron Stomach", "+30 max health.", 1, [_a(SkillEffectDef.Channel.MAX_HEALTH, 30)]),
		_n(1, 0, [0], "Well Fed", "Eating grants a short health-regen buff.", 1, [_flag(SkillEffectDef.Channel.WELL_FED)]),
		_n(1, 1, [1], "Herbalist", "Herb effects last 50% longer.", 1, [_m(SkillEffectDef.Channel.HERB_DURATION, 0.50)]),
		_n(1, 3, [2], "Feast", "Food heals +50%.", 1, [_m(SkillEffectDef.Channel.FOOD_HEAL, 0.50)]),
		_n(1, 4, [3], "Overindulge", "Herb effects are 50% stronger.", 1, [_m(SkillEffectDef.Channel.HERB_POTENCY, 0.50)]),
		_n(2, 1, [4, 5], "Bottomless", "Consumables can be used with no cooldown.", 1, [_flag(SkillEffectDef.Channel.CONSUMABLE_NOCD)]),
		_n(2, 2, [5, 6], "Colossus", "+50 max health.", 2, [_a(SkillEffectDef.Channel.MAX_HEALTH, 50)]),
		_n(2, 4, [6, 7], "Gluttonous Might", "While Well Fed, +10% melee damage.", 2,
			[_flag(SkillEffectDef.Channel.WELL_FED), _m(SkillEffectDef.Channel.MELEE_DAMAGE, 0.10)]),
		_n(3, 1, [8, 9], "Endless Banquet", "Cooking uses 30% fewer ingredients.", 2, [_m(SkillEffectDef.Channel.CRAFT_COST, -0.30)]),
		_n(3, 3, [9, 10], "Sated Titan", "+60 max health.", 2, [_a(SkillEffectDef.Channel.MAX_HEALTH, 60)]),
	]


# ---------------------------------------------------------------------------
# 💜 Sloth — Motley Flotilla. Meandering vine: a tall, thin zig-zag that never commits to a line,
# with a couple of idle offshoots (11 nodes).
# ---------------------------------------------------------------------------
static func _sloth() -> Array:
	return [
		_n(0, 2, [], "Light Step", "+15% jump height.", 1, [_m(SkillEffectDef.Channel.JUMP_HEIGHT, 0.15)]),
		_n(1, 1, [0], "Second Wind", "+30% stamina regeneration.", 1, [_m(SkillEffectDef.Channel.STAMINA_REGEN, 0.30)]),
		_n(2, 2, [1], "Tumbler", "Dodge rolls cost 30% less stamina.", 1, [_m(SkillEffectDef.Channel.ROLL_COST, -0.30)]),
		_n(2, 3, [1], "Rested", "Standing still briefly grants a rested buff.", 1, [_flag(SkillEffectDef.Channel.RESTED_BONUS)]),
		_n(3, 1, [2], "Acrobat", "Gain a second, mid-air jump.", 1, [_flag(SkillEffectDef.Channel.DOUBLE_JUMP)]),
		_n(3, 3, [3], "Featherfall", "Take 50% less fall damage.", 1, [_m(SkillEffectDef.Channel.FALL_DAMAGE, -0.50)]),
		_n(4, 2, [4, 5], "Lazy River", "+30% stamina regen, even while moving.", 1, [_m(SkillEffectDef.Channel.STAMINA_REGEN, 0.30)]),
		_n(4, 1, [4], "Aerialist", "Improved air control and an extra air jump.", 1, [_flag(SkillEffectDef.Channel.DOUBLE_JUMP)]),
		_n(5, 2, [6], "Slippery", "Dodge rolls grant brief invulnerability.", 1, [_flag(SkillEffectDef.Channel.ROLL_IFRAMES)]),
		_n(5, 3, [6], "Well-Rested Master", "The rested buff is far stronger and lingers.", 2, [_flag(SkillEffectDef.Channel.RESTED_BONUS)]),
		_n(5, 1, [7], "Nonchalant", "Cancel almost any action into a roll.", 2, [_flag(SkillEffectDef.Channel.ROLL_IFRAMES)]),
	]


# ---------------------------------------------------------------------------
# 🖤 Greed — Black Banner. Treasure pile: a wide base of loot openers all funneling up into a single
# golden Midas apex (12 nodes).
# ---------------------------------------------------------------------------
static func _greed() -> Array:
	return [
		_n(0, 0, [], "Coin Sense", "+15% gold from all sources.", 1, [_m(SkillEffectDef.Channel.GOLD_FIND, 0.15)]),
		_n(0, 2, [], "Looter", "+1 item from loot containers.", 1, [_a(SkillEffectDef.Channel.LOOT_EXTRA_ROLL, 1)]),
		_n(0, 4, [], "Bounty Hunter", "+20% combat and quest credit rewards.", 1, [_m(SkillEffectDef.Channel.CREDIT_REWARD, 0.20)]),
		_n(1, 1, [0, 1], "Pickpocket", "+25% item loot from loot sources.", 1, [_m(SkillEffectDef.Channel.LOOT_QUANTITY, 0.25)]),
		_n(1, 2, [1], "Greed Is Good", "+25% gold from all sources.", 1, [_m(SkillEffectDef.Channel.GOLD_FIND, 0.25)]),
		_n(1, 3, [1, 2], "Decryptor's Cut", "Datashards roll one rarity tier higher.", 1, [_a(SkillEffectDef.Channel.DATASHARD_RARITY, 1)]),
		_n(2, 1, [3], "Treasure Hunter", "+1 loot roll per container.", 1, [_a(SkillEffectDef.Channel.LOOT_EXTRA_ROLL, 1)]),
		_n(2, 2, [4], "Mercenary", "Defeated enemies drop coin.", 1, [_flag(SkillEffectDef.Channel.MERC_COIN)]),
		_n(2, 3, [5], "Fortune", "Better odds of rare and exotic datashard rolls.", 1, [_a(SkillEffectDef.Channel.DATASHARD_RARITY, 1)]),
		_n(3, 1, [6, 7], "Plunderer", "Double the item loot from all loot sources.", 2, [_m(SkillEffectDef.Channel.LOOT_QUANTITY, 1.0)]),
		_n(3, 3, [7, 8], "Kingpin", "The best datashard rolls; a guaranteed rare per container.", 2,
			[_a(SkillEffectDef.Channel.DATASHARD_RARITY, 1)]),
		_n(4, 2, [9, 10], "Midas Touch", "+75% gold from all sources.", 2, [_m(SkillEffectDef.Channel.GOLD_FIND, 0.75)]),
	]
