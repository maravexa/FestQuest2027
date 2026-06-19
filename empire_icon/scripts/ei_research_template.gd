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
## its card pool, and they carry modest per-tier buffs on the Command Center (economy / survivability /
## all-unit) and Barracks (combat). Deliberately authored WITHOUT UNLOCK_GOD_ABILITY nodes, so a faction
## on the template keeps the legacy per-civ-tier god-ability reveal instead of flipping to research-gated.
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
