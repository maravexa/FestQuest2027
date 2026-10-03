## Shared numeric descriptions for Special resolution, previews, AI, and timed auras.
## Bespoke targeting and effect order remain in SpecialResolver. Card resources own
## attack element/type and the explicitly authored numeric fields resolved by profile().
extends RefCounted

const ASSASSINATE_DAMAGE: int = 7

const ECONOMY: Dictionary = {
	&"il_special_conscription": {"ally_sp_bonus": 1, "economy_turns": 3},
}

const PROFILES: Dictionary = {
	&"tf_special_rusted_chains": {"damage": 1, "element": Constants.ElementType.PHYSICAL},
	&"il_special_arrow_volley": {"damage": 3, "element": Constants.ElementType.PHYSICAL},
	&"bc_special_fire_dance": {"damage": 3, "stacks": 1, "element": Constants.ElementType.FIRE},
	&"tf_special_forest_stampede": {"damage": 3, "element": Constants.ElementType.PHYSICAL,
		"force_attack_stance": true},
	&"bc_special_pyrotechnics": {"damage": 5, "stacks": 1, "element": Constants.ElementType.FIRE, "splash_full_radius": 1},
	&"sl_special_blight_spores": {"damage": 1, "stacks": 1, "stack_element": Constants.ElementType.POISON},
	&"tf_special_noxmist": {"enemy_damage_over_time": 1, "element": Constants.ElementType.POISON,
		"ally_buffs": [{"stat": "dodge", "amount": 30, "is_percent": true}],
		"repeat_count": 2, "turns": 2},
	&"gg_special_kitchen_fire": {"damage": 2, "element": Constants.ElementType.FIRE, "stacks": 2},
	&"gg_special_spice_bomb": {"damage": 5, "element": Constants.ElementType.FIRE,
		"stacks": 1, "splash_falloff": [5, 3, 1]},
	&"il_special_siege_volley": {"damage": 6, "element": Constants.ElementType.PHYSICAL,
		"splash_falloff": [6, 4, 2]},
	&"mg_special_blizzard": {"damage": 2, "element": Constants.ElementType.FROST, "stacks": 2},
	&"mg_special_firestorm": {"damage": 2, "element": Constants.ElementType.FIRE, "stacks": 2},
	&"mg_special_thunderstorm": {"damage": 2, "element": Constants.ElementType.STORM, "stacks": 2},
	&"il_special_bombard": {"damage": 8, "element": Constants.ElementType.PHYSICAL},
	&"il_special_fire_bomb": {"damage": 3, "stacks": 3, "element": Constants.ElementType.FIRE},
	&"sl_special_assassinate": {"damage": ASSASSINATE_DAMAGE, "element": Constants.ElementType.PHYSICAL, "true_damage": true},
	&"mg_special_ball_lightning": {"damage": 5, "element": Constants.ElementType.STORM,
		"stacks": 1, "splash_falloff": [5, 3, 1]},
	&"bc_special_ring_toss": {"damage": 3, "stun_turns": 1, "splash_damage": 3, "element": Constants.ElementType.PHYSICAL},
	&"tf_special_natures_mending": {"cleanse_overheal": true},
	&"gg_special_soothing_broth": {"heal": 3},
	&"gg_special_royal_feast": {"heal_to_full": true},
	&"il_special_fortify": {"buffs": [{"stat": "resist", "amount": 50, "is_percent": true}], "turns": 3},
	&"il_special_rally_the_banner": {"buffs": [{"stat": "attack", "amount": 2}, {"stat": "defense", "amount": 2}], "turns": 2},
	&"il_special_shield_wall": {"buffs": [{"stat": "defense", "amount": 2}], "turns": 2},
	&"mg_special_arcane_barrier": {"buffs": [{"stat": "resist", "amount": 50, "is_percent": true}], "turns": 2},
	&"mg_special_magic_surge": {"buffs": [{"stat": "attack", "amount": 2}],
		"spell_attackers_only": true, "turns": 2},
	&"bc_special_encore": {"buffs": [{"stat": "speed", "amount": 1}], "turns": 1},
	&"bc_special_war_drums": {"ally_sp_bonus": 1, "economy_turns": 2, "buffs": [{"stat": "attack", "amount": 1}, {"stat": "defense", "amount": 1}, {"stat": "hp", "amount": 1}], "turns": 2},
	&"sl_special_fog_of_war": {"buffs": [{"stat": "dodge", "amount": 50, "is_percent": true}], "turns": 2},
	&"sl_special_eclipse": {"buffs": [{"stat": "attack", "amount": 2}, {"stat": "defense", "amount": 2}], "shadow_or_undead_only": true, "both_sides": true, "turns": 1},
	&"tf_special_feral_rage": {"buffs": [{"stat": "speed", "amount": 2}], "turns": 1},
	&"tf_special_horn_of_fury": {"buffs": [{"stat": "speed", "amount": 1}], "turns": 2},
	&"tf_special_overgrowth": {"ally_sp_bonus": 1, "economy_turns": 3, "buffs": [{"stat": "hp", "amount": 1}, {"stat": "speed", "amount": 1}], "turns": 3},
	&"gg_special_liquid_courage": {"buffs": [{"stat": "resist", "amount": 50, "is_percent": true}], "turns": 2},
	&"gg_special_iron_chef": {"buffs": [{"stat": "hp", "amount": 2}, {"stat": "defense", "amount": 1}], "turns": 3},
	&"gg_special_feast_of_champions": {"heal": 3, "both_sides": true,
		"heal_harms_undead": true, "repeat_count": 3, "enemy_stun_turns": 3, "turns": 3},
	&"s26_ra_special_broadside_barrage": {"damage": 3, "element": Constants.ElementType.PHYSICAL},
	&"s26_ra_special_crimson_wrath": {"damage": 3, "element": Constants.ElementType.SANGUINE, "stacks": 1, "stack_chance": 150},
	&"s26_ra_special_chainball_cannon": {"damage": 6, "element": Constants.ElementType.SHRED, "stacks": 2, "splash_stacks": 1},
	&"s26_ra_special_boarding_hook": {"damage": 3, "element": Constants.ElementType.PHYSICAL},
	&"s26_ra_special_feeding_frenzy": {"buffs": [{"stat": "attack", "amount": 1}], "lifesteal_multiplier": 2, "turns": 1},
	&"s26_ra_special_crimson_tithe": {"damage": 2, "element": Constants.ElementType.SANGUINE, "ally_overheal": 1},
	&"s26_ra_special_drain_the_prize": {"damage": 7, "element": Constants.ElementType.SANGUINE},
	&"s26_ca_special_final_exam": {"damage": 3, "element": Constants.ElementType.FIRE},
	&"s26_ca_special_transfusion": {"heal": 4},
	&"s26_ca_special_matriculation": {"buffs": [{"stat": "attack", "amount": 1}], "turns": 1},
	&"s26_ca_special_accelerated_curriculum": {"buffs": [{"stat": "speed", "amount": 1}], "turns": 1},
	&"s26_ca_special_clockwork_bulwark": {"buffs": [{"stat": "defense", "amount": 2}], "turns": 1},
	&"s26_ca_special_tenure": {"buffs": [{"stat": "attack", "amount": 2}, {"stat": "hp", "amount": 2}], "turns": 0},
	&"s26_ca_special_headmistress_decree": {"buffs": [{"stat": "attack", "amount": 2}, {"stat": "defense", "amount": 2}, {"stat": "speed", "amount": 1}], "turns": 2},
	&"s26_sh_special_rust_bath": {"damage": 2, "element": Constants.ElementType.POISON, "stacks": 1},
	&"s26_sh_special_torch_through": {"damage": 5, "element": Constants.ElementType.SHRED, "stacks": 2},
	&"s26_sh_special_demolition_order": {"damage": 3, "element": Constants.ElementType.SHRED},
	&"s26_sh_special_foam_blanket": {"buffs": [{"stat": "resist", "amount": 50, "is_percent": true}], "turns": 1},
	&"s26_sh_special_dry_dock": {"buffs": [{"stat": "defense", "amount": 2}], "turns": 2},
	&"s26_mf_special_fire_set_finale": {"damage": 4, "element": Constants.ElementType.FIRE},
	&"s26_mf_special_heckle": {"damage": 2, "element": Constants.ElementType.HEX, "stacks": 2},
	&"s26_mf_special_feedback_wall": {"damage": 2, "element": Constants.ElementType.HEX, "stacks": 1},
	&"s26_mf_special_hammock_nap": {"heal": 3},
	&"s26_mf_special_limelight_flare": {"buffs": [{"stat": "attack", "amount": 2}], "turns": 1},
	&"s26_mf_special_drift_away": {"buffs": [{"stat": "dodge", "amount": 70, "is_percent": true}], "turns": 1},
	&"s26_gg_special_galley_fire": {"damage": 3, "element": Constants.ElementType.FIRE, "stacks": 2},
	&"s26_gg_special_raiding_party": {"damage": 4, "element": Constants.ElementType.FIRE},
	&"s26_gg_special_flambe": {"damage": 4, "element": Constants.ElementType.FIRE, "stacks": 2},
	&"s26_gg_special_hearty_broth": {"heal": 3},
	&"s26_gg_special_second_helping": {"heal": 4},
	&"s26_gg_special_grand_feast": {"heal_to_full": true,
		"buffs": [{"stat": "hp", "amount": 1}, {"stat": "attack", "amount": 1},
			{"stat": "defense", "amount": 1}, {"stat": "speed", "amount": 1}], "turns": 1},
	&"s26_gg_special_spiced_rations": {"buffs": [{"stat": "attack", "amount": 2}], "turns": 2},
	&"s26_gg_special_mise_en_place": {"buffs": [{"stat": "attack", "amount": 1}, {"stat": "defense", "amount": 2}], "turns": 2},
	&"s26_ps_special_sirens_verse": {"damage": 3, "element": Constants.ElementType.MAGIC},
	&"s26_ps_special_crashing_wave": {"damage": 4, "element": Constants.ElementType.FROST, "stacks": 1},
	&"s26_ps_special_chorus_of_the_deep": {"damage": 4, "element": Constants.ElementType.STORM, "stacks": 1},
	&"s26_ps_special_red_tide": {"damage": 4, "element": Constants.ElementType.SANGUINE},
	&"s26_ps_special_tidal_mend": {"heal": 3},
	&"s26_ps_special_inked_empowerment": {"buffs": [{"stat": "attack", "amount": 2}], "turns": 2},
	&"s26_ps_special_hannahs_aria": {"buffs": [{"stat": "attack", "amount": 2}, {"stat": "defense", "amount": 2}, {"stat": "speed", "amount": 1}], "turns": 2},
	&"s26_bb_special_cutlass_volley": {"damage": 3, "element": Constants.ElementType.PHYSICAL},
	&"s26_bb_special_marked_for_death": {"damage": 4, "element": Constants.ElementType.PHYSICAL, "true_damage": true},
	&"s26_bb_special_dead_mans_chest": {"damage": 2, "element": Constants.ElementType.HEX, "stacks": 1},
	&"s26_bb_special_no_quarter": {"buffs": [{"stat": "attack", "amount": 2}, {"stat": "speed", "amount": 1}], "turns": 2},
	&"s26_bb_special_smoke_and_mirrors": {"buffs": [{"stat": "dodge", "amount": 70, "is_percent": true}], "turns": 1},
}


## A detached description: callers cannot mutate the shared catalog through it.
static func profile(card: CardDefinition) -> Dictionary:
	if card == null:
		return {}
	var result: Dictionary = (PROFILES.get(card.id, ECONOMY.get(card.id, {})) as Dictionary).duplicate(true)
	var ability: CardAbility = card.get_special_ability()
	if ability != null and card.id == &"tf_special_rusted_chains":
		result["damage"] = maxi(0, ability.damage_modifier)
	return result


static func splash_falloff(profile_data: Dictionary) -> Array[int]:
	var values: Array[int] = []
	values.assign(profile_data.get("splash_falloff", []))
	return values
