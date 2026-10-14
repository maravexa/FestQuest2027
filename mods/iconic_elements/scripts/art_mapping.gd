extends RefCounted
## Bundled Original artwork is selected independently of card identity, costs and rules.

# Original resource names are not always their element names (for example, Wind
# Pillar generates Air and Emerald Pillar generates Life). Codes therefore keep
# bundled illustrations bound to their exact Original card families.
const RESOURCE_ART_BY_CODE := {
	1002: "ie_quantum_pillar.png",
	3033: "ie_relic_upgraded.png",
	1100: "ie_amethyst_pillar.png", 1150: "ie_entropy_pendulum.png",
	1200: "ie_bone_pillar.png", 1250: "ie_death_pendulum.png",
	1300: "ie_gravity_pillar.png", 1350: "ie_gravity_pendulum.png",
	1400: "ie_stone_pillar.png", 1450: "ie_earth_pendulum.png",
	1500: "ie_life_pillar.png", 1550: "ie_life_pendulum.png",
	1600: "ie_burning_pillar.png", 1650: "ie_fire_pendulum.png",
	1700: "ie_water_pillar.png", 1750: "ie_water_pendulum.png",
	1800: "ie_light_pillar.png", 1850: "ie_light_pendulum.png",
	1900: "ie_air_pillar.png", 1950: "ie_air_pendulum.png",
	2000: "ie_time_pillar.png", 2050: "ie_time_pendulum.png",
	2150: "ie_darkness_pendulum.png",
	2200: "ie_aether_pillar.png", 2250: "ie_aether_pendulum.png",
	3002: "ie_quantum_tower.png",
	3100: "ie_amethyst_tower.png", 3200: "ie_bone_tower.png",
	3300: "ie_gravity_tower.png", 3400: "ie_stone_tower.png",
	3500: "ie_life_tower.png", 3600: "ie_burning_tower.png",
	3700: "ie_water_tower.png", 3800: "ie_light_tower.png",
	3900: "ie_air_tower.png", 4000: "ie_time_tower.png",
	3607: "ie_fahrenheit_elite.png", 3613: "ie_ash_elite.png",
	3614: "ie_seraph_upgraded.png",
	3907: "ie_elite_queen.png",
	1909: "ie_owls_eye.png", 3909: "ie_eagles_eye.png",
	3910: "ie_unstable_gas_elite.png", 3911: "ie_shockwave_elite.png",
	3912: "ie_wings_upgraded.png", 3913: "ie_sky_blitz_upgraded.png",
	3205: "ie_skull_buckler.png", 3211: "ie_bone_wall_elite.png",
	3212: "ie_aflatoxin_elite.png", 3214: "ie_deathstalker_upgraded.png",
	2107: "ie_vampire_stiletto.png", 4107: "ie_vampire_dagger.png",
	2110: "ie_liquid_shadow.png", 4110: "ie_liquid_shadow_elite.png",
	2111: "ie_gargoyle.png", 4111: "ie_gargoyle_elite.png",
	2112: "ie_voodoo_doll.png", 4112: "ie_voodoo_doll_upgraded.png",
	2113: "ie_nightmare.png", 4113: "ie_nightmare_upgraded.png",
	2114: "ie_cloak.png", 4114: "ie_cloak_upgraded.png",
	2120: "ie_black_nymph.png", 4120: "ie_dark_nymph.png",
	2130: "ie_shard_of_void.png", 4130: "ie_shard_of_void_upgraded.png",
	1130: "ie_shard_of_serendipity.png", 3130: "ie_shard_of_serendipity_upgraded.png",
	1230: "ie_shard_of_sacrifice.png", 3230: "ie_shard_of_sacrifice_upgraded.png",
	1330: "ie_shard_of_focus.png", 3330: "ie_shard_of_focus_upgraded.png",
	1430: "ie_shard_of_integrity.png", 3430: "ie_shard_of_integrity_upgraded.png",
	1530: "ie_shard_of_gratitude.png", 3530: "ie_shard_of_gratitude_upgraded.png",
	1630: "ie_shard_of_bravery.png", 3630: "ie_shard_of_bravery_upgraded.png",
	1730: "ie_shard_of_patience.png", 3730: "ie_shard_of_patience_upgraded.png",
	1830: "ie_shard_of_divinity.png", 3830: "ie_shard_of_divinity_upgraded.png",
	1930: "ie_shard_of_freedom.png", 3930: "ie_shard_of_freedom_upgraded.png",
	2030: "ie_shard_of_readiness.png", 4030: "ie_shard_of_readiness_upgraded.png",
	2230: "ie_shard_of_wisdom.png", 4230: "ie_shard_of_wisdom_upgraded.png",
	1220: "ie_grey_nymph.png", 3220: "ie_death_nymph.png",
	1520: "ie_green_nymph.png", 3520: "ie_life_nymph.png",
	1620: "ie_red_nymph.png", 3620: "ie_fire_nymph.png",
	1920: "ie_blue_nymph.png", 3920: "ie_air_nymph.png",
	2220: "ie_turquoise_nymph.png", 4220: "ie_aether_nymph.png",
	4209: "ie_quintessence_elite.png", 4213: "ie_psion_upgraded.png",
	3820: "ie_light_nymph_upgraded.png", 4020: "ie_golden_nymph_upgraded.png",
	# Same-name Entropy/Death families need code-specific base and upgraded illustrations.
	1109: "ie_discord.png", 3109: "ie_discord_upgraded.png",
	1112: "ie_butterfly_effect.png", 3112: "ie_butterfly_effect_elite.png",
	1113: "ie_pandemonium.png", 3113: "ie_pandemonium_upgraded.png",
	1115: "ie_singularity.png", 3115: "ie_singularity_upgraded.png",
	1210: "ie_arsenic.png", 3210: "ie_arsenic_elite.png",
	1215: "ie_soul_catcher.png", 3215: "ie_soul_catcher_upgraded.png",
	# Same-name Gravity upgrades and a supplied compact filename also require exact codes.
	1305: "ie_gravity_shield.png", 3305: "ie_gravity_shield_elite.png",
	1308: "ie_titan.png", 3308: "ie_titan_elite.png",
	1310: "ie_graviton_fireeater.png", 3310: "ie_graviton_firemaster.png",
	1311: "ie_black_hole.png", 3311: "ie_black_hole_elite.png",
	1312: "ie_chimera.png", 3312: "ie_chimera_upgraded.png",
	1315: "ie_graviton_salvager.png", 3315: "ie_graviton_salvager_elite.png",
	# Same-name Earth upgrades need code-specific supplied illustrations.
	1407: "ie_pulverizer.png", 3407: "ie_pulverizer_elite.png",
	1413: "ie_basilisk_blood.png", 3413: "ie_basilisk_blood_elite.png",
	# Supplied Life filenames preserve their source naming while exact codes bind aliases, spelling
	# differences and the distinct upgraded Mitosis illustration to the intended Original cards.
	1510: "ie_empathic_bonds.png", 3510: "ie_feral_bonds.png",
	3511: "ie_epinepherine.png", 3513: "ie_mitosis_upgraded.png",
	# Apostrophe-free asset names preserve supplied art for punctuated card names.
	1101: "ie_maxwells_demon.png", 3101: "ie_maxwells_demon_elite.png",
	1114: "ie_schrodingers_cat.png", 3114: "ie_schrodingers_cat_upgraded.png",
	1712: "ie_nymphs_tears.png", 3712: "ie_nymphs_tears_upgraded.png",
	# Supplied Water spelling and same-name upgrades require exact card codes.
	1701: "ie_chrysoara.png", 3701: "ie_physalia.png",
	1706: "ie_purify.png", 3706: "ie_purify_elite.png",
	1713: "ie_flooding.png", 3713: "ie_inundation.png",
	1714: "ie_steam_machine.png", 3714: "ie_steam_machine_upgraded.png",
	# Time mappings preserve supplied accent-free filenames and distinct same-name upgrades.
	2001: "ie_deja_vu.png", 4001: "ie_elite_deja_vu.png",
	2002: "ie_fate_egg.png", 4002: "ie_fate_egg_elite.png",
	2008: "ie_eternity.png", 4008: "ie_elite_eternity.png",
	2009: "ie_sundial.png", 4009: "ie_sundial_elite.png",
	2011: "ie_precognition.png", 4011: "ie_precognition_upgraded.png",
	2012: "ie_pharaoh.png", 4012: "ie_pharaoh_elite.png",
	2013: "ie_dune_scorpion.png", 4013: "ie_dune_scorpion_upgraded.png",
	2014: "ie_ghost_of_the_past.png", 4014: "ie_ghost_of_the_past_upgraded.png",
	# Same-name Aether upgrades use their distinct supplied illustrations.
	2210: "ie_fractal.png", 4210: "ie_fractal_elite.png",
	2211: "ie_mindgate.png", 4211: "ie_mindgate_upgraded.png",
	2212: "ie_silence.png", 4212: "ie_silence_upgraded.png",
	2214: "ie_phase_salvager.png", 4214: "ie_phase_salvager_upgraded.png",
	# Light mappings preserve the supplied compact filename and distinct same-name upgrades.
	1809: "ie_morningstar.png", 3809: "ie_morning_glory.png",
	1812: "ie_hope.png", 3812: "ie_hope_upgraded.png",
	1813: "ie_crusader.png", 3813: "ie_crusader_upgraded.png",
	1814: "ie_sanctuary.png", 3814: "ie_sanctuary_upgraded.png",
	4200: "ie_aether_tower.png",
}
const RESOURCE_ART_DIRECTORY := "res://mods/iconic_elements/assets/card_art/"

static func normalized_name(value: String) -> String:
	var result := ""
	for character: String in value.to_lower():
		if character in "abcdefghijklmnopqrstuvwxyz0123456789":
			result += character
	return result

static func asset_name(value: String) -> String:
	var result := ""
	var previous_separator := false
	for character: String in value.to_lower():
		if character in "abcdefghijklmnopqrstuvwxyz0123456789":
			result += character
			previous_separator = false
		elif not previous_separator:
			result += "_"
			previous_separator = true
	return result.strip_edges().trim_prefix("_").trim_suffix("_")

static func compatible(kind: String, source: CardDefinition) -> bool:
	match kind:
		"creature": return source.card_class in [Constants.CardClass.ICON, Constants.CardClass.MINION]
		"spell": return source.card_class == Constants.CardClass.SPECIAL
		"weapon": return source.card_class == Constants.CardClass.GEAR and source.subclass.to_lower() in ["weapon", "sword"]
		"shield": return source.card_class == Constants.CardClass.GEAR and source.subclass.to_lower() == "shield"
		"permanent": return source.card_class == Constants.CardClass.SPECIAL or object_gear(source)
		"pillar": return object_gear(source)
	return false

static func object_gear(source: CardDefinition) -> bool:
	return source.card_class == Constants.CardClass.GEAR and source.subclass.to_lower() in ["amulet", "armor", "potion"]

static func assign(cards: Dictionary, _sources: Array) -> void:
	# Iconic Elements owns its illustrations. Never fall back to the core TCG
	# catalogue: an Original card with no bundled file intentionally uses its
	# element-colour fallback instead of borrowing an Icons/Minions illustration.
	for id: String in cards:
		var card: Dictionary = cards[id]
		var path := _direct_art_path(card)
		if not path.is_empty():
			card["bundled_art_path"] = path
	# An upgraded card that has no distinct supplied image inherits its base
	# card's bundled art. This remains within the mod pack and preserves the
	# flat element fallback only for card families with no illustration at all.
	for id: String in cards:
		var card: Dictionary = cards[id]
		if not bool(card.get("upgraded", false)) or card.has("bundled_art_path"):
			continue
		var base: Dictionary = cards.get("etg_v_%d" % (int(card.get("code", 0)) - 2000), {})
		var base_path := str(base.get("bundled_art_path", ""))
		if not base_path.is_empty():
			card["bundled_art_path"] = base_path

static func _direct_art_path(card: Dictionary) -> String:
	# Pendulums retain the same illustration on their upgraded form; towers have
	# their own supplied files and therefore resolve their code directly first.
	var art_file := str(RESOURCE_ART_BY_CODE.get(int(card.get("code", 0)), RESOURCE_ART_BY_CODE.get(int(card.get("code", 0)) - 2000, "")))
	if not art_file.is_empty():
		return RESOURCE_ART_DIRECTORY + art_file
	var path := RESOURCE_ART_DIRECTORY + "ie_%s.png" % asset_name(str(card.get("name", "")))
	# Exported products retain the imported texture resource while the source PNG
	# is remapped inside the PCK/APK. ResourceLoader follows that remap;
	# FileAccess.file_exists() does not, which made convention-named art vanish.
	return path if ResourceLoader.exists(path) else ""
