## EIResearchTemplate — the generic, faction-agnostic DEFAULT research tree for Empire Icon.
##
## A single shared template the rest of the layer uses two ways:
##   1. Runtime fallback — any faction with no authored research of its own inherits an independent COPY
##      of this tree at load (EILibrary._load_faction_defs), so the in-match research popup, the AI's
##      research loop, and the level-up gate are never empty.
##   2. New-faction seed — the Research Tree Editor's "New Faction" button copies this tree (via the
##      editable "Default Template" faction) as a starting point for a freshly created faction.
##
## The nodes are CUSTOM EIResearchItems (no card dependency), so they work for ANY faction regardless of
## its card pool. They carry modest per-tier buffs on the Command Center (economy / survivability /
## all-unit) and Barracks (combat), plus three building tech trees with linear L1→L2→L3→L4 prerequisite
## chains: the Docks (ship speed / fishing hold / ship HP / fishing+garrison capacity), the Camp (road
## auras / deposit bonus / cart carry), and the Farm (food-per-cycle tiers / faster cycle). Deliberately
## authored WITHOUT UNLOCK_GOD_ABILITY nodes, so a faction on the template keeps the legacy per-civ-tier
## god-ability reveal instead of flipping to research-gated.
##
## Edit it live in the Research Tree Editor (pick the "Default Template" faction) and Save to Core to
## persist it as empire_icon/data/factions/template.tres; once saved, that authored copy overrides this
## code default (EILibrary.faction_def(EILibrary.TEMPLATE_FACTION)).
class_name EIResearchTemplate
extends RefCounted


## Build a fresh generic research tree (new resource instances each call, so callers can mutate freely).
static func build() -> Array[EIResearchItem]:
	var items: Array[EIResearchItem] = []
	# Command Center — economy / survivability / all-unit buffs across the four civ tiers (levels 1..4).
	items.append(_node(&"tmpl_cc_l1_pop", &"command_center", 1, "Field Rations",
		"More mouths to feed — raise the population cap.",
		EIResearchEffect.EffectType.POP_CAP, 5.0))
	items.append(_node(&"tmpl_cc_l1_gather", &"command_center", 1, "Foraging Tools",
		"Sharper tools speed up every harvest.",
		EIResearchEffect.EffectType.GATHER_RATE, 0.5))
	items.append(_node(&"tmpl_cc_l2_hp", &"command_center", 2, "Hardened Hides",
		"Tougher hides — more HP on every unit.",
		EIResearchEffect.EffectType.MAX_HP, 15.0))
	items.append(_node(&"tmpl_cc_l2_carry", &"command_center", 2, "Pack Mules",
		"Carry more resources per trip.",
		EIResearchEffect.EffectType.CARRY_CAPACITY, 5.0))
	items.append(_node(&"tmpl_cc_l3_atk", &"command_center", 3, "Honed Edges",
		"Better weapons — more attack for every unit.",
		EIResearchEffect.EffectType.ATTACK_DAMAGE, 5.0))
	items.append(_node(&"tmpl_cc_l3_move", &"command_center", 3, "Forced March",
		"Drill the ranks to move faster.",
		EIResearchEffect.EffectType.MOVE_SPEED, 1.0))
	items.append(_node(&"tmpl_cc_l4_def", &"command_center", 4, "Veteran Drill",
		"Hardened veterans — more armor on every unit.",
		EIResearchEffect.EffectType.DEFENSE, 3.0))
	items.append(_node(&"tmpl_cc_l4_build", &"command_center", 4, "Master Engineers",
		"Skilled engineers build and repair faster.",
		EIResearchEffect.EffectType.BUILD_SPEED, 1.0))
	# Barracks — combat buffs gated by the barracks' three levels.
	items.append(_node(&"tmpl_bar_l1_melee", &"barracks", 1, "Sharpened Blades",
		"Melee fighters hit harder.",
		EIResearchEffect.EffectType.MELEE_DAMAGE, 4.0))
	items.append(_node(&"tmpl_bar_l2_ranged", &"barracks", 2, "Marksmanship",
		"Ranged fighters hit harder.",
		EIResearchEffect.EffectType.RANGED_DAMAGE, 4.0))
	items.append(_node(&"tmpl_bar_l3_atk", &"barracks", 3, "Siege Training",
		"All fighters deal more damage.",
		EIResearchEffect.EffectType.ATTACK_DAMAGE, 6.0))

	# Docks — ship upgrades, scoped to the three dock ships (the dock spans levels 1..4). A linear
	# L1→L2→L3→L4 prerequisite chain (each node requires the one above), all in column 0 so they read as
	# a single vertical line in the tech-tree canvas.
	var ships: Array = EILibrary.SHIP_IDS
	items.append(_item(&"tmpl_dock_l1_sails", &"dock", 1, 0, "Improved Sails",
		"Lighter rigging — ships move 10% faster.",
		[_eff_mul(EIResearchEffect.EffectType.MOVE_SPEED, 1.10, EIResearchEffect.TargetScope.SPECIFIC_UNITS, ships)],
		[]))
	items.append(_item(&"tmpl_dock_l2_nets", &"dock", 2, 0, "Cargo Nets",
		"Wider nets — fishing boats hold +5 more food.",
		[_eff_add(EIResearchEffect.EffectType.FISH_CAPACITY, 5.0, EIResearchEffect.TargetScope.SPECIFIC_UNITS, ships)],
		[&"tmpl_dock_l1_sails"]))
	items.append(_item(&"tmpl_dock_l3_frame", &"dock", 3, 0, "Strong Frame",
		"Reinforced hulls — ships gain 15% more HP.",
		[_eff_mul(EIResearchEffect.EffectType.MAX_HP, 1.15, EIResearchEffect.TargetScope.SPECIFIC_UNITS, ships)],
		[&"tmpl_dock_l2_nets"]))
	items.append(_item(&"tmpl_dock_l4_deck", &"dock", 4, 0, "Storage Deck",
		"Extra decking — +5 fishing capacity and +5 garrison capacity.",
		[_eff_add(EIResearchEffect.EffectType.FISH_CAPACITY, 5.0, EIResearchEffect.TargetScope.SPECIFIC_UNITS, ships),
		 _eff_add(EIResearchEffect.EffectType.GARRISON_CAPACITY, 5.0, EIResearchEffect.TargetScope.SPECIFIC_UNITS, ships)],
		[&"tmpl_dock_l3_frame"]))

	# Camp — drop-off road auras + processing (the camp spans levels 1..4). The two Roads tiers REPLACE
	# each other (the aura grants the higher % — see EIFactionState._recompute_research_aggregates).
	items.append(_item(&"tmpl_camp_l1_dirt", &"camp", 1, 0, "Dirt Roads",
		"Beaten paths — the camp aura grants friendly units inside +5% move speed.",
		[_eff_add(EIResearchEffect.EffectType.AURA_MOVE_SPEED, 0.05)],
		[]))
	items.append(_item(&"tmpl_camp_l2_cobble", &"camp", 2, 0, "Cobblestone Roads",
		"Paved roads — the camp aura grants friendly units inside +10% move speed.",
		[_eff_add(EIResearchEffect.EffectType.AURA_MOVE_SPEED, 0.10)],
		[&"tmpl_camp_l1_dirt"]))
	items.append(_item(&"tmpl_camp_l3_proc", &"camp", 3, 0, "Efficient Processing",
		"Tighter logistics — every deposited resource stack gains +1.",
		[_eff_add(EIResearchEffect.EffectType.DEPOSIT_BONUS, 1.0)],
		[&"tmpl_camp_l2_cobble"]))
	items.append(_item(&"tmpl_camp_l4_carts", &"camp", 4, 0, "Carts",
		"Handcarts — units gathering inside the aura carry double the resources.",
		[_eff_mul(EIResearchEffect.EffectType.AURA_CARRY_MULT, 2.0)],
		[&"tmpl_camp_l3_proc"]))

	# Farm — food yield + cycle speed (the farm spans levels 1..4). The three food tiers REPLACE each
	# other (the harvest gains the highest completed bonus, not their sum).
	items.append(_item(&"tmpl_farm_l1_scarecrow", &"farm", 1, 0, "Scarecrows",
		"Fewer pests — +10 food on each harvest cycle.",
		[_eff_add(EIResearchEffect.EffectType.FARM_FOOD_BONUS, 10.0)],
		[]))
	items.append(_item(&"tmpl_farm_l2_fertilizer", &"farm", 2, 0, "Fertilizer",
		"Richer soil — +30 food on each harvest cycle.",
		[_eff_add(EIResearchEffect.EffectType.FARM_FOOD_BONUS, 30.0)],
		[&"tmpl_farm_l1_scarecrow"]))
	items.append(_item(&"tmpl_farm_l3_cellar", &"farm", 3, 0, "Root Cellar",
		"Better storage — +60 food on each harvest cycle.",
		[_eff_add(EIResearchEffect.EffectType.FARM_FOOD_BONUS, 60.0)],
		[&"tmpl_farm_l2_fertilizer"]))
	items.append(_item(&"tmpl_farm_l4_planting", &"farm", 4, 0, "Guild Planting",
		"Coordinated planting — harvest cycles take 20% less time.",
		[_eff_mul(EIResearchEffect.EffectType.FARM_CYCLE_SPEED, 0.80)],
		[&"tmpl_farm_l3_cellar"]))
	return items


static func _node(id: StringName, building_id: StringName, level: int, item_name: String,
		desc: String, effect_type: int, magnitude: float) -> EIResearchItem:
	var it := EIResearchItem.new()
	it.id = id
	it.building_id = building_id
	it.building_level = level
	it.display_name = item_name
	it.description = desc
	it.source = EIResearchItem.Source.CUSTOM
	var effs: Array[EIResearchEffect] = [_eff(effect_type, magnitude)]
	it.effects = effs
	return it


static func _eff(effect_type: int, magnitude: float) -> EIResearchEffect:
	var e := EIResearchEffect.new()
	e.effect_type = effect_type
	e.operation = EIResearchEffect.Operation.ADD
	e.magnitude = magnitude
	e.target_scope = EIResearchEffect.TargetScope.ALL_UNITS
	return e


## Flexible item builder for the building trees: an explicit column, a list of effects, and a list of
## prerequisite ids (the linear dependency chain). `effects` / `prereqs` are plain Arrays so callers can
## pass literals; they're copied into the typed fields here.
static func _item(id: StringName, building_id: StringName, level: int, column: int, item_name: String,
		desc: String, effects: Array, prereqs: Array) -> EIResearchItem:
	var it := EIResearchItem.new()
	it.id = id
	it.building_id = building_id
	it.building_level = level
	it.column = column
	it.display_name = item_name
	it.description = desc
	it.source = EIResearchItem.Source.CUSTOM
	var effs: Array[EIResearchEffect] = []
	for e in effects:
		effs.append(e)
	it.effects = effs
	var pres: Array[StringName] = []
	for p in prereqs:
		pres.append(p)
	it.prerequisites = pres
	return it


## An ADD-operation research effect (base + amount), optionally scoped (defaults to all units).
static func _eff_add(effect_type: int, amount: float,
		scope: int = EIResearchEffect.TargetScope.ALL_UNITS, card_ids: Array = []) -> EIResearchEffect:
	return _make_eff(effect_type, EIResearchEffect.Operation.ADD, amount, scope, card_ids)


## A MULTIPLY-operation research effect (base × factor), optionally scoped (defaults to all units).
static func _eff_mul(effect_type: int, factor: float,
		scope: int = EIResearchEffect.TargetScope.ALL_UNITS, card_ids: Array = []) -> EIResearchEffect:
	return _make_eff(effect_type, EIResearchEffect.Operation.MULTIPLY, factor, scope, card_ids)


static func _make_eff(effect_type: int, op: int, magnitude: float, scope: int, card_ids: Array) -> EIResearchEffect:
	var e := EIResearchEffect.new()
	e.effect_type = effect_type
	e.operation = op
	e.magnitude = magnitude
	e.target_scope = scope
	var ids: Array[StringName] = []
	for c in card_ids:
		ids.append(c)
	e.target_card_ids = ids
	return e
