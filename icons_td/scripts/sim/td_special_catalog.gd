## TD adaptations retain shared card identities and verified numeric profiles.
## Spatial targeting, seconds, base defenses and utility substitutions belong to TD.
class_name TDSpecialCatalog
extends RefCounted

const SharedEffects = preload("res://icons_tcg/scripts/effects/special_effect_catalog.gd")
const SMALL: float = 0.6
const MEDIUM: float = 1.5
const LARGE: float = 2.5
const BUFF_SECONDS: float = 5.0
const KINDS: Dictionary = {
	&"s26_ra_special_boarding_hook": "damage", &"s26_ra_special_chainball_cannon": "damage",
	&"s26_ra_special_drain_the_prize": "damage", &"s26_ra_special_broadside_barrage": "damage",
	&"s26_ra_special_crimson_tithe": "damage", &"s26_ra_special_crimson_wrath": "damage",
	&"s26_ra_special_blood_empress_reserve": "economy", &"s26_ra_special_feeding_frenzy": "buff",
	&"il_special_arrow_volley": "damage", &"il_special_bombard": "damage",
	&"il_special_fire_bomb": "damage", &"il_special_siege_volley": "damage",
	&"bc_special_fire_dance": "damage", &"bc_special_pyrotechnics": "damage",
	&"bc_special_ring_toss": "damage", &"gg_special_kitchen_fire": "damage",
	&"gg_special_spice_bomb": "damage", &"mg_special_ball_lightning": "damage",
	&"mg_special_blizzard": "damage", &"mg_special_firestorm": "damage",
	&"mg_special_thunderstorm": "damage", &"sl_special_assassinate": "damage",
	&"sl_special_blight_spores": "damage", &"tf_special_forest_stampede": "damage",
	&"tf_special_rusted_chains": "damage",
	&"bc_special_lullaby": "control", &"bc_special_tangled_silks": "control",
	&"bc_special_showstopper": "control", &"gg_special_food_coma": "control",
	&"bc_special_encore": "buff", &"bc_special_war_drums": "buff",
	&"il_special_rally_the_banner": "buff", &"mg_special_magic_surge": "buff",
	&"sl_special_eclipse": "buff", &"tf_special_feral_rage": "buff",
	&"tf_special_horn_of_fury": "buff", &"tf_special_overgrowth": "buff",
	&"il_special_fortify": "defense", &"il_special_shield_wall": "defense",
	&"mg_special_arcane_barrier": "defense", &"gg_special_liquid_courage": "defense",
	&"sl_special_fog_of_war": "defense", &"gg_special_iron_chef": "defense",
	&"gg_special_royal_feast": "heal", &"gg_special_soothing_broth": "heal",
	&"tf_special_natures_mending": "heal", &"gg_special_feast_of_champions": "feast",
	&"il_special_conscription": "economy", &"sl_special_blood_ritual": "ritual",
	&"tf_special_noxmist": "noxmist", &"mg_special_recall": "recall",
	&"mg_special_mass_dispel": "dispel", &"sl_special_steal": "steal",
	&"sl_special_grave_robbing": "grave", &"sl_special_necromancy": "necro",
	&"tf_special_regrowth": "regrowth",
}

static var _mod_profiles: Dictionary = {}
static var _mod_owners: Dictionary = {}

## Data-only effect adapters; gameplay interprets only the supported bounded profile fields.
static func register_profile(card: CardDefinition, profile: Dictionary, mod_id: StringName) -> bool:
	if card == null or card.season != Constants.Season.MOD or card.card_class != Constants.CardClass.SPECIAL 			or mod_id == &"" or not str(card.id).begins_with("mod_%s_" % mod_id) or not profile_errors(profile).is_empty(): return false
	_mod_profiles[card.id] = profile.duplicate(true)
	_mod_owners[card.id] = mod_id
	return true

static func unregister_mod(mod_id: StringName) -> void:
	for id: Variant in _mod_owners.keys():
		if _mod_owners[id] == mod_id:
			_mod_owners.erase(id)
			_mod_profiles.erase(id)

static func profile_errors(profile: Dictionary) -> Array[String]:
	var out: Array[String] = []
	var allowed := ["kind", "damage", "radius_cells", "cooldown_seconds", "element", "attack_type", "heal", "stun", "stun_chance", "seconds", "collection_bonus", "collection_seconds", "buffs", "stacks", "stack_chance", "true_damage"]
	for key: Variant in profile:
		if key not in allowed: out.append("Unsupported TD profile field: " + str(key))
	if profile.get("kind", "") not in ["damage", "control", "heal", "economy", "buff", "defense"]: out.append("Unsupported TD effect kind")
	var bounds := {"damage": [0, 9999], "radius_cells": [0.1, 8], "cooldown_seconds": [0.1, 3600], "element": [0, Constants.ElementType.size() - 1], "attack_type": [0, Constants.AttackType.size() - 1], "heal": [0, 9999], "stun": [0, 60], "stun_chance": [0, 1], "seconds": [0.1, 120], "collection_bonus": [0, 10], "collection_seconds": [0.1, 120], "stacks": [0, 16], "stack_chance": [0, 100]}
	for key: String in bounds:
		if profile.has(key) and not preload("res://shared/util/mod_content_validation.gd").number(profile[key], bounds[key][0], bounds[key][1], key in ["damage", "element", "attack_type", "heal", "stacks", "stack_chance"]): out.append("Invalid TD profile " + key)
	if profile.has("true_damage") and not profile.true_damage is bool: out.append("true_damage must be boolean")
	var buffs: Variant = profile.get("buffs", [])
	if not buffs is Array or buffs.size() > 8: out.append("At most eight buff entries are supported")
	else:
		for buff: Variant in buffs:
			if not buff is Dictionary or buff.size() != 2 or buff.get("stat", "") not in ["attack", "speed", "hp", "defense", "resist", "dodge"] or not preload("res://shared/util/mod_content_validation.gd").number(buff.get("amount"), 0, 1000, true): out.append("Invalid TD buff entry")
	if not out.is_empty(): return out
	if profile.get("kind") == "damage" and int(profile.get("damage", 0)) <= 0 and int(profile.get("stacks", 0)) <= 0: out.append("Damage needs a positive damage or stack payload")
	if profile.get("kind") == "control" and float(profile.get("stun", 0)) <= 0: out.append("Control needs a positive stun payload")
	if profile.get("kind") == "heal" and float(profile.get("heal", 3)) <= 0: out.append("Heal needs a positive payload")
	if profile.get("kind") == "defense" and buffs is Array:
		for buff: Dictionary in buffs:
			if buff.stat not in ["hp", "defense", "resist", "dodge"]: out.append("Defense accepts only base defense buffs")
	if profile.get("kind") in ["buff", "defense"] and buffs is Array and buffs.is_empty(): out.append("Buff/defense needs a buff payload")
	return out

static func support_error(card: CardDefinition) -> String:
	if card == null: return "Card is unavailable."
	if card.card_class != Constants.CardClass.SPECIAL: return "This is not a Special."
	if card.season == Constants.Season.MOD and not _mod_profiles.has(card.id): return "This mod Special needs a supported td_specials.json effect profile."
	return "" if supports(card) else "This Special is outside TD's supported shipped catalogue."

static func supports(card: CardDefinition) -> bool:
	return card != null and (card.season == Constants.Season.MOD and _mod_profiles.has(card.id) or card.season in [Constants.Season.S25, Constants.Season.S26] and KINDS.has(card.id)) \
		and card.card_class == Constants.CardClass.SPECIAL

static func describe(card: CardDefinition) -> Dictionary:
	if not supports(card):
		return {}
	if card.season == Constants.Season.MOD:
		var profile: Dictionary = {"radius_cells": LARGE, "cooldown_seconds": 20.0, "element": Constants.ElementType.PHYSICAL,
			"attack_type": Constants.AttackType.SPELL, "seconds": BUFF_SECONDS, "collection_bonus": 0.25, "collection_seconds": 15.0, "heal": 3}
		profile.merge(_mod_profiles[card.id].duplicate(true), true)
		profile.description = _description(card, profile) + " Reusable after %.0fs; unlock once with Essence." % float(profile.cooldown_seconds)
		return profile
	var out: Dictionary = SharedEffects.profile(card)
	out.kind = KINDS[card.id]
	out.radius_cells = LARGE
	if card.splash_radius > 0:
		out.radius_cells = MEDIUM
	elif card.special_target_type in [Constants.SpecialTarget.SINGLE_ENEMY, Constants.SpecialTarget.SINGLE_ALLY, Constants.SpecialTarget.SINGLE_ANY]:
		out.radius_cells = SMALL
	out.cooldown_seconds = float(Constants.TD_SPECIAL_COOLDOWN_SECONDS.get(card.rarity, 20.0))
	out.seconds = float(out.get("turns", 1)) * BUFF_SECONDS
	out.element = int(out.get("element", card.get_special_ability().element))
	out.attack_type = int(card.get_special_ability().attack_type)
	out.collection_bonus = 0.25
	out.collection_seconds = 15.0
	match card.id:
		&"s26_ra_special_boarding_hook":
			out.stun = BUFF_SECONDS
			out.stun_chance = 0.5
		&"s26_ra_special_blood_empress_reserve":
			out.collection_bonus = 0.75
			out.collection_seconds = BUFF_SECONDS
		&"s26_ra_special_drain_the_prize": out.turn_undead = true
		&"bc_special_lullaby": out.stun = 3.0
		&"bc_special_tangled_silks", &"gg_special_food_coma", &"tf_special_rusted_chains": out.stun = 2.0
		&"bc_special_showstopper", &"bc_special_ring_toss", &"sl_special_steal": out.stun = 1.0
		&"sl_special_blight_spores":
			# Its authored text promises stacks, not the TCG resolver's extra damage.
			out.damage = 0
			out.stacks = 1
			out.element = Constants.ElementType.POISON
			out.bounty_bonus = true
		&"mg_special_blizzard", &"mg_special_firestorm", &"mg_special_thunderstorm":
			out.elemental_surge = true
		&"mg_special_recall", &"sl_special_blood_ritual": out.radius_cells = SMALL
	out.description = _description(card, out) + " Reusable after %.0fs; unlock once with Essence." % float(out.cooldown_seconds)
	return out

static func _description(card: CardDefinition, data: Dictionary) -> String:
	var area: String = "%.1f-cell circle" % float(data.radius_cells)
	match String(data.kind):
		"damage":
			if card.id == &"sl_special_blight_spores":
				return "1 Poison stack; affected creeps grant +25% kill Essence for 5s. " + area
			var text: String = "%d %s damage%s" % [int(data.get("damage", 0)), Constants.ElementType.keys()[int(data.element)], " ignoring shields" if data.get("true_damage", false) else ""]
			if data.has("splash_falloff"): text = "%s %s damage in three radial bands" % ["/".join(data.splash_falloff.map(func(n: Variant) -> String: return str(n))), Constants.ElementType.keys()[int(data.element)]]
			elif card.id == &"bc_special_pyrotechnics": text += "; outer ring takes 2"
			if int(data.get("stacks", 0)) > 0:
				text += "; +%d stacks" % int(data.stacks)
				if data.has("splash_falloff"): text += " (100% core, 50% outer)"
			if data.has("stun"): text += "; %d%% chance to halt for %.1fs" % [int(float(data.get("stun_chance", 1.0)) * 100), float(data.stun)]
			if data.get("turn_undead", false): text += "; surviving creeps become Undead"
			if data.has("ally_overheal"): text += "; enclosed base gains +1 overheal buffer"
			if data.has("splash_stacks"): text += "; nearest creep takes full damage/pips, others take 3 damage and 1 pip"
			if data.has("stack_chance"): text += "; one guaranteed Bleed pip plus 50% chance of a second"
			if data.get("force_attack_stance", false): text += "; surviving creeps switch to ATTACK"
			if data.get("elemental_surge", false): text += "; enclosed towers gain +1 damage and +100% proc for this element for 5s"
			return text + ". " + area
		"control": return "Halt susceptible creeps for %.1fs. %s" % [float(data.stun), area]
		"economy": return "+%d%% earned kill/wave Essence for %.0fs; stacks. Cast around the base." % [int(float(data.collection_bonus) * 100), float(data.collection_seconds)]
		"ritual": return "Sacrifice one tower: +25% collection per HP, capped +100%, for 5s. No sale refund."
		"recall": return "Select a tower, then an empty build cell to relocate it. Keeps XP; no refund."
		"regrowth": return "Restore one sacrificed Icon at its original build cell, keeping XP. " + area
		"necro": return "Consume nearby Common Minion corpses to raise up to 3 Undead support towers for 15s. " + area
		"grave": return "Consume nearby corpses once for 1 Essence each (10 per boss), at most 20 total. " + area
		"steal": return "Halt for 1s; steal 2 Essence per affected creep, capped at 10 total. " + area
		"dispel": return "Remove temporary positive creep effects; innate shield is preserved. " + area
		"feast": return "3 HEAL now and twice more at 1s intervals; Undead take 150% true damage. Halt enemies 3s. Base heals if enclosed. " + area
		"noxmist": return "1 Poison damage now and again in 1s; enclosed base gains 30% leak dodge for 10s. " + area
		"heal":
			if card.id == &"tf_special_natures_mending": return "Grant enclosed base +1 overheal buffer. " + area
			if card.id == &"gg_special_royal_feast": return "Heal enclosed base to full. " + area
			return "Heal enclosed base 3 HP. Base has no elemental stacks to cleanse. " + area
		_: return _buff_description(data) + " Lasts %.1fs. %s" % [float(data.seconds), area]

static func _buff_description(data: Dictionary) -> String:
	var tower: Array[String] = []
	var base: Array[String] = []
	for entry: Dictionary in data.get("buffs", []):
		match String(entry.stat):
			"attack": tower.append("+%d damage" % int(entry.amount))
			"speed": tower.append("+%d speed" % int(entry.amount))
			"hp": base.append("+%d temporary HP buffer" % int(entry.amount))
			"defense": base.append("+%d shield" % int(entry.amount))
			"resist": base.append("%d%% leak resistance" % int(entry.amount))
			"dodge": base.append("%d%% leak dodge" % int(entry.amount))
	var parts: Array[String] = []
	if not tower.is_empty():
		var scope: String = "Enclosed towers"
		if data.get("spell_attackers_only", false): scope = "Enclosed SPELL towers"
		if data.get("shadow_or_undead_only", false): scope = "Enclosed Shadow Legion or Undead towers"
		parts.append(scope + ": " + ", ".join(tower))
	if data.has("lifesteal_multiplier"): parts.append("Enclosed Lifesteal towers restore twice as much base HP per damaging hit")
	if not base.is_empty(): parts.append("Base, if enclosed: " + ", ".join(base))
	if data.get("both_sides", false): parts.append("Also gives qualifying enclosed creeps +2 shield and +2 leak damage")
	if data.has("ally_sp_bonus"): parts.append("+%d%% earned Essence for %.1fs" % [int(data.ally_sp_bonus) *25, float(data.economy_turns) *5.0])
	return "; ".join(parts) + "."
