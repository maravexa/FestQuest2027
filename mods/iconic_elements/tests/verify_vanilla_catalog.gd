extends Node
const Catalog = preload("res://mods/iconic_elements/scripts/catalog.gd")
const Backend = preload("res://mods/iconic_elements/scripts/backend.gd")
const Menu = preload("res://mods/iconic_elements/scripts/menu.gd")
const ArtMapping = preload("res://mods/iconic_elements/scripts/art_mapping.gd")
const ProfileGuard = preload("res://mods/iconic_elements/tests/test_profile_guard.gd")
var checks := 0
var failures := 0

func check(condition: bool, label: String) -> void:
	checks += 1
	if not condition:
		failures += 1
		push_error("Original catalogue: " + label)

func _ready() -> void:
	if not ProfileGuard.require_isolated("Original catalogue verification"):
		AudioMgr.request_quit(2)
		return
	run.call_deferred()

func run() -> void:
	get_node("/root/ProfileMgr").create_profile("Original Catalogue Verification", "res://icons_tcg/data/test/test_player_deck.tres")
	var catalog := Catalog.new()
	var canonical: Dictionary = catalog.original_definitions()
	check(canonical.size() == 478 and catalog.mode == "original" and not catalog.read_only, "all Original cards are active with separate mod customization")
	var raw := FileAccess.get_file_as_string("res://mods/iconic_elements/data/vanilla/cards.csv")
	var raw_lines := raw.strip_edges().split("\n")
	check(raw_lines.size() == 478, "478 pinned raw source lines retained")
	var upgraded := 0
	var maximum_cost := 0
	for line: String in raw_lines:
		var fields := line.split("|")
		var id := "etg_v_%d" % int(fields[0])
		var card: Dictionary = canonical.get(id, {})
		check(not card.is_empty() and card.raw == line and card.name == fields[1] and card.skills_raw == fields[8] and card.status_raw == fields[9], "raw card identity and multi-trigger data preserved: " + id)
		if card.is_empty():
			continue
		upgraded += int(card.upgraded)
		maximum_cost = maxi(maximum_cost, int(card.cost))
		check(card.code is int and card.element is int and card.cost is int and card.cost_element is int and card.attack is int and card.hp is int, "card numeric fields normalized: " + id)
	check(upgraded == 239 and maximum_cost == 15, "all 239 upgrades and full printed cost range")
	check(canonical.etg_v_1115.attack == -1 and canonical.etg_v_3115.attack == -7, "negative original attacks preserved")
	check(canonical.etg_v_1811.cost == 2 and canonical.etg_v_1811.cost_element == 0, "Chroma cost independent of card element")
	check(canonical.etg_v_3002.skills.size() == 2 and canonical.etg_v_3002.skills[1].event == "ownplay", "multiple event triggers retained")
	check(canonical.etg_v_3002.flags.has("pillar"), "resource flag retained")
	# Independent 1.327 literal expectations, not equality against another catalogue.
	for id: String in ["etg_v_1320", "etg_v_3320"]:
		check(canonical[id].cost == 9 and canonical[id].cost_element == 3, "1.327 Gravity Nymph costs nine Gravity: " + id)
		check(canonical[id].raw.split("|")[5] == "8", "pinned import remains historical source data: " + id)
	check(canonical.etg_v_1420.cost == 8 and canonical.etg_v_3420.cost == 8, "Nymph overlay does not change other elements")
	var first: String = canonical.keys()[0]
	canonical[first].cost = 999
	check(catalog.original_definitions()[first].cost != 999, "original definitions returned as independent copies")
	var sources: Array = CardDatabase.get_all_cards()
	var source_before: Dictionary = {}
	for source: CardDefinition in sources:
		source_before[str(source.id)] = [source.card_name, source.attack, source.hp, source.season, source.attack_ability]
	catalog.rebuild(sources)
	check(catalog.cards.size() == 478, "art attachment retains exactly the Original card set")
	for id: String in ["etg_v_1320", "etg_v_3320"]:
		check(catalog.cards[id].cost == 9, "rebuild retains corrected Nymph cost: " + id)
		catalog.customizations[id] = {"cost": 5}
	catalog.rebuild(sources)
	for id: String in ["etg_v_1320", "etg_v_3320"]:
		check(catalog.cards[id].cost == 5 and catalog.original_definitions()[id].cost == 9, "custom Nymph cost stays detached from corrected default: " + id)
	catalog.customizations.clear()
	catalog.rebuild(sources)
	for id: String in ["etg_v_1320", "etg_v_3320"]:
		check(catalog.cards[id].cost == 9, "clearing customization restores corrected Nymph cost: " + id)

	for id: String in catalog.cards:
		var card: Dictionary = catalog.cards[id]
		var path := str(card.get("bundled_art_path", ""))
		check(path.is_empty() or (path.begins_with(ArtMapping.RESOURCE_ART_DIRECTORY) and ResourceLoader.exists(path)), "bundled art stays in the Iconic Elements asset pack: " + id)
	sources.reverse()
	catalog.rebuild(sources)
	for id: String in catalog.cards:
		check(catalog.source_art_id(id) == id, "art identity remains an Original card ID: " + id)
	check(catalog.cards.etg_v_2101.bundled_art_path.ends_with("ie_black_dragon.png") and catalog.cards.etg_v_4109.bundled_art_path.ends_with("ie_vampire.png"), "Darkness cards use bundled custom illustrations")
	check(catalog.cards.etg_v_3905.bundled_art_path == catalog.cards.etg_v_1905.bundled_art_path, "upgraded cards without distinct art inherit their base-card illustration")
	var shard_art: Dictionary = {
		1130: "serendipity", 1230: "sacrifice", 1330: "focus", 1430: "integrity",
		1530: "gratitude", 1630: "bravery", 1730: "patience", 1830: "divinity",
		1930: "freedom", 2030: "readiness", 2230: "wisdom",
	}
	check(shard_art.keys().all(func(base_code: int) -> bool:
		var slug: String = shard_art[base_code]
		return str(catalog.cards["etg_v_%d" % base_code].bundled_art_path).ends_with(
			"ie_shard_of_%s.png" % slug) \
			and str(catalog.cards["etg_v_%d" % (base_code + 2000)].bundled_art_path).ends_with(
				"ie_shard_of_%s_upgraded.png" % slug)),
		"all supplied base and upgraded shard illustrations remain distinct")
	check(catalog.cards.etg_v_1415.bundled_art_path.ends_with("ie_shard_golem.png")
		and catalog.cards.etg_v_3415.bundled_art_path.ends_with("ie_shard_golem.png"),
		"both generated Shard Golem forms use the supplied illustration")
	check(catalog.cards.etg_v_4020.bundled_art_path.ends_with("ie_golden_nymph_upgraded.png"),
		"upgraded Golden Nymph uses the supplied replacement illustration")
	check(catalog.cards.etg_v_4209.bundled_art_path.ends_with("ie_quintessence_elite.png")
		and catalog.cards.etg_v_4213.bundled_art_path.ends_with("ie_psion_upgraded.png"),
		"same-name Aether upgrades use their distinct supplied illustrations")
	var light_art: Dictionary = {
		1801: "photon", 3801: "ray_of_light",
		1803: "pegasus", 3803: "elite_pegasus",
		1804: "holy_light", 3804: "holy_flash",
		1805: "solar_shield", 3805: "solar_buckler",
		1806: "guardian_angel", 3806: "archangel",
		1807: "blessing", 3807: "improved_blessing",
		1808: "reflective_shield", 3808: "mirror_shield",
		1809: "morningstar", 3809: "morning_glory",
		1810: "miracle", 3810: "improved_miracle",
		1811: "luciferin", 3811: "luciferase",
		1812: "hope", 3812: "hope_upgraded",
		1813: "crusader", 3813: "crusader_upgraded",
		1814: "sanctuary", 3814: "sanctuary_upgraded",
	}
	for code: int in light_art:
		var light_path := ArtMapping.RESOURCE_ART_DIRECTORY + "ie_%s.png" % light_art[code]
		check(str(catalog.cards["etg_v_%d" % code].get("bundled_art_path", "")) == light_path,
			"supplied Light illustration attaches to its exact Original card: " + str(code))
	var illustrated_cards := 0
	for id: String in catalog.cards:
		var illustrated_card: Dictionary = catalog.cards[id]
		if str(illustrated_card.name).begins_with("Mark of "):
			continue
		illustrated_cards += 1
		var illustration_path := str(illustrated_card.get("bundled_art_path", ""))
		check(illustration_path.begins_with(ArtMapping.RESOURCE_ART_DIRECTORY)
			and load(illustration_path) is Texture2D,
			"every non-Mark card loads bundled artwork: " + id)
	check(illustrated_cards == 454, "complete artwork coverage excludes only the 24 Mark cards")
	var aether_art: Dictionary = {
		2203: "parallel_universe", 4203: "twin_universe",
		2204: "immortal", 4204: "elite_immortal",
		2205: "dimensional_shield", 4205: "phase_shield",
		2210: "fractal", 4210: "fractal_elite",
		2211: "mindgate", 4211: "mindgate_upgraded",
		2212: "silence", 4212: "silence_upgraded",
		2214: "phase_salvager", 4214: "phase_salvager_upgraded",
	}
	for code: int in aether_art:
		var aether_path := ArtMapping.RESOURCE_ART_DIRECTORY + "ie_%s.png" % aether_art[code]
		check(str(catalog.cards["etg_v_%d" % code].get("bundled_art_path", "")) == aether_path,
			"supplied Aether illustration attaches to its exact Original card: " + str(code))
		check(load(aether_path) is Texture2D, "supplied Aether illustration loads as a texture: " + str(code))
	var entropy_death_art: Dictionary = {
		1109: "discord", 3109: "discord_upgraded",
		1112: "butterfly_effect", 3112: "butterfly_effect_elite",
		1113: "pandemonium", 3113: "pandemonium_upgraded",
		1115: "singularity", 3115: "singularity_upgraded",
		1210: "arsenic", 3210: "arsenic_elite",
		1215: "soul_catcher", 3215: "soul_catcher_upgraded",
	}
	check(entropy_death_art.keys().all(func(code: int) -> bool:
		return str(catalog.cards["etg_v_%d" % code].bundled_art_path).ends_with(
			"ie_%s.png" % entropy_death_art[code])),
		"same-name Entropy and Death families use distinct supplied illustrations")
	var gravity_art: Dictionary = {
		1301: "sapphire_charger", 3301: "elite_charger",
		1302: "armagio", 3302: "elite_armagio",
		1303: "graviton_mercenary", 3303: "graviton_guard",
		1305: "gravity_shield", 3305: "gravity_shield_elite",
		1306: "momentum", 3306: "unstoppable",
		1307: "otyugh", 3307: "elite_otyugh",
		1308: "titan", 3308: "titan_elite",
		1309: "gravity_pull", 3309: "gravity_force",
		1310: "graviton_fireeater", 3310: "graviton_firemaster",
		1311: "black_hole", 3311: "black_hole_elite",
		1312: "chimera", 3312: "chimera_upgraded",
		1313: "catapult", 3313: "trebuchet",
		1314: "acceleration", 3314: "overdrive",
		1315: "graviton_salvager", 3315: "graviton_salvager_elite",
	}
	check(gravity_art.keys().all(func(code: int) -> bool:
		return str(catalog.cards["etg_v_%d" % code].bundled_art_path).ends_with(
			"ie_%s.png" % gravity_art[code])),
		"all supplied Gravity illustrations attach to their exact Original cards")
	var earth_art: Dictionary = {
		1401: "antlion", 3401: "elite_antlion",
		1402: "hematite_golem", 3402: "steel_golem",
		1404: "titanium_shield", 3404: "diamond_shield",
		1405: "plate_armor", 3405: "heavy_armor",
		1406: "gnome_rider", 3406: "gnome_gemfinder",
		1407: "pulverizer", 3407: "pulverizer_elite",
		1408: "graboid", 3408: "elite_graboid",
		1409: "shrieker", 3409: "elite_shrieker",
		1410: "enchant_artifact", 3410: "protect_artifact",
		1411: "earthquake", 3411: "quicksand",
		1412: "stone_skin", 3412: "granite_skin",
		1413: "basilisk_blood", 3413: "basilisk_blood_elite",
		1414: "iridium_warden", 3414: "vanadium_warden",
	}
	check(earth_art.keys().all(func(code: int) -> bool:
		return str(catalog.cards["etg_v_%d" % code].bundled_art_path).ends_with(
			"ie_%s.png" % earth_art[code])),
		"all supplied Earth illustrations attach to their exact Original cards")
	var life_art: Dictionary = {
		1502: "horned_frog", 3502: "giant_frog",
		1503: "rustler",
		1504: "cockatrice", 3504: "elite_cockatrice",
		1505: "forest_spirit", 3505: "forest_spectre",
		1506: "heal", 3506: "improved_heal",
		1507: "thorn_carapace", 3507: "spine_carapace",
		1508: "emerald_shield", 3508: "jade_shield",
		1509: "druidic_staff", 3509: "jade_staff",
		1510: "empathic_bonds", 3510: "feral_bonds",
		1511: "adrenaline", 3511: "epinepherine",
		1512: "forest_scorpion", 3512: "scorpion",
		1513: "mitosis", 3513: "mitosis_upgraded",
	}
	check(life_art.keys().all(func(code: int) -> bool:
		return str(catalog.cards["etg_v_%d" % code].bundled_art_path).ends_with(
			"ie_%s.png" % life_art[code])),
		"all supplied Life illustrations attach to their exact Original cards")
	check(catalog.cards.etg_v_3205.bundled_art_path.ends_with("ie_skull_buckler.png")
		and catalog.cards.etg_v_3211.bundled_art_path.ends_with("ie_bone_wall_elite.png")
		and catalog.cards.etg_v_3212.bundled_art_path.ends_with("ie_aflatoxin_elite.png")
		and catalog.cards.etg_v_3214.bundled_art_path.ends_with("ie_deathstalker_upgraded.png"),
		"same-name Death upgrades use their distinct supplied illustrations")
	var fire_art: Dictionary = {
		1601: "ash_eater", 3601: "brimstone_eater",
		1603: "fire_spirit", 3603: "fire_spectre",
		1604: "fire_bolt", 3604: "fire_lance",
		1605: "fire_shield", 3605: "fire_buckler",
		1606: "deflagration", 3606: "explosion",
		1607: "fahrenheit", 3607: "fahrenheit_elite",
		1608: "rain_of_fire", 3608: "fire_storm",
		1609: "immolation", 3609: "cremation",
		1610: "lava_golem", 3610: "lava_destroyer",
		1611: "rage_potion", 3611: "rage_elixir",
		1612: "phoenix", 3612: "minor_phoenix",
		1613: "ash", 3613: "ash_elite",
		1614: "seraph", 3614: "seraph_upgraded",
	}
	check(fire_art.keys().all(func(code: int) -> bool:
		return str(catalog.cards["etg_v_%d" % code].bundled_art_path).ends_with(
			"ie_%s.png" % fire_art[code])),
		"all supplied Fire illustrations attach to their exact Original cards")
	var water_art: Dictionary = {
		1701: "chrysoara", 3701: "physalia",
		1702: "blue_crawler", 3702: "abyss_crawler",
		1703: "freeze", 3703: "congeal",
		1704: "ice_bolt", 3704: "ice_lance",
		1705: "ice_shield", 3705: "permafrost_shield",
		1706: "purify", 3706: "purify_elite",
		1707: "arctic_squid", 3707: "arctic_octopus",
		1708: "trident", 3708: "poseidon",
		1710: "toadfish", 3710: "puffer_fish",
		1711: "mind_flayer", 3711: "ulitharid",
		1713: "flooding", 3713: "inundation",
		1714: "steam_machine", 3714: "steam_machine_upgraded",
		1715: "dry_spell", 3715: "dessication",
	}
	for code: int in water_art:
		var water_path := ArtMapping.RESOURCE_ART_DIRECTORY + "ie_%s.png" % water_art[code]
		check(str(catalog.cards["etg_v_%d" % code].get("bundled_art_path", "")) == water_path,
			"supplied Water illustration attaches to its exact Original card: " + str(code))
		check(load(water_path) is Texture2D, "supplied Water illustration loads as a texture: " + str(code))
	var time_art: Dictionary = {
		2001: "deja_vu", 4001: "elite_deja_vu",
		2002: "fate_egg", 4002: "fate_egg_elite",
		2003: "procrastination", 4003: "turtle_shield",
		2004: "reverse_time", 4004: "rewind",
		2005: "golden_hourglass", 4005: "electrum_hourglass",
		2007: "anubis", 4007: "elite_anubis",
		2008: "eternity", 4008: "elite_eternity",
		2009: "sundial", 4009: "sundial_elite",
		2010: "scarab", 4010: "elite_scarab",
		2011: "precognition", 4011: "precognition_upgraded",
		2012: "pharaoh", 4012: "pharaoh_elite",
		2013: "dune_scorpion", 4013: "dune_scorpion_upgraded",
		2014: "ghost_of_the_past", 4014: "ghost_of_the_past_upgraded",
	}
	for code: int in time_art:
		var time_path := ArtMapping.RESOURCE_ART_DIRECTORY + "ie_%s.png" % time_art[code]
		check(str(catalog.cards["etg_v_%d" % code].get("bundled_art_path", "")) == time_path,
			"supplied Time illustration attaches to its exact Original card: " + str(code))
		check(load(time_path) is Texture2D, "supplied Time illustration loads as a texture: " + str(code))
	var air_art: Dictionary = {
		1902: "wyrm", 3902: "elite_wyrm",
		1904: "fog_shield", 3904: "improved_fog",
		1906: "flying_weapon", 3906: "animate_weapon",
		1907: "firefly_queen", 3907: "elite_queen",
		1908: "firefly", 3908: "elite_firefly",
		1909: "owls_eye", 3909: "eagles_eye",
		1910: "unstable_gas", 3910: "unstable_gas_elite",
		1911: "shockwave", 3911: "shockwave_elite",
		1912: "wings", 3912: "wings_upgraded",
		1913: "sky_blitz", 3913: "sky_blitz_upgraded",
	}
	check(air_art.keys().all(func(code: int) -> bool:
		return str(catalog.cards["etg_v_%d" % code].bundled_art_path).ends_with(
			"ie_%s.png" % air_art[code])),
		"all supplied Air illustrations attach to their exact Original cards")
	for source: CardDefinition in sources:
		check(source_before[str(source.id)] == [source.card_name, source.attack, source.hp, source.season, source.attack_ability], "core definition untouched: " + str(source.id))
	var override_path := "user://vanilla_override_fixture.json"
	var file := FileAccess.open(override_path, FileAccess.WRITE)
	file.store_string('{"version":1,"cards":{"etg_v_1115":{"attack":99,"element":6}}}')
	file.close()
	check(catalog.load_overrides(override_path) and catalog.overrides.is_empty() and catalog.cards.etg_v_1115.attack == -1, "old conversion overrides inactive")
	check(catalog.save_overrides(override_path) == ERR_UNAVAILABLE and not catalog.valid_override({"cost": 1}), "legacy conversion override API stays inactive")
	check(FileAccess.get_file_as_string(override_path).contains('"attack":99'), "dormant override file untouched")
	check(catalog.deck_definitions().size() == 66 and catalog.deck_definitions("ai2").size() == 12 and catalog.deck_definitions("ai3").size() == 13 and catalog.deck_definitions("fg").size() == 29, "complete original named and starter deck inventory")
	for mark: int in range(1, 13):
		var starter: Dictionary = catalog.starter_definition(mark)
		check(starter.valid and starter.mark == mark and starter.cards.size() == 40 and starter.mark is int, "authentic forty-card starter " + str(mark))
		for id: String in starter.cards:
			check(catalog.original_supported_id(id), "starter contains only Original IDs")
	var missing: Dictionary = catalog.deck_definition("etg_deck_fg_0")
	check(missing.name == "Akebono" and not missing.valid and missing.missing_codes == [3042] and missing.cards.count("etg_v_3042") == 2, "pinned Akebono missing card preserved and unavailable")
	for level_id: int in [0, 1, 2, 3, 6]:
		for seed_value: int in range(12):
			var foe: Dictionary = catalog.opponent_definition(level_id, 6, seed_value)
			check(not foe.is_empty() and foe.valid and foe.id != missing.id and foe.mark is int, "authentic available opponent for level " + str(level_id))
	var hecate: Dictionary = catalog.deck_definition("etg_deck_fg_13")
	check(hecate.codes.count(4100) == 9 and hecate.codes.count(4106) == 1 and hecate.codes.count(4113) == 3 and hecate.codes.size() == 33, "Hecate wiki correction preserves half-deck size")
	var pinned: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(Catalog.DATA_PATH))
	var source_hecate: Dictionary = pinned.decks.filter(func(deck: Dictionary) -> bool: return deck.name == "Hecate")[0]
	check(source_hecate.codes.count(4100.0) == 10 and source_hecate.codes.count(4106.0) == 2 and source_hecate.codes.count(4113.0) == 1, "Hecate imported provenance remains untouched")
	var random_foe: Dictionary = catalog.opponent_definition(0, 6, 125)
	check(random_foe == catalog.opponent_definition(0, 1, 125) and random_foe.cards.size() == 40 and random_foe.cards.count("etg_v_1002") == 16, "seeded random training ignores player mark and retains playable resources")
	check(random_foe.cards != catalog.opponent_definition(0, 6, 126).cards, "early opponents are generated rather than fixed starter decks")
	var levels: Array[Dictionary] = catalog.level_definitions()
	check(levels[0].rarity == "Trainer" and levels[1].rarity == "Random"
		and levels[2].rarity == "Normal" and levels[3].rarity == "Elder"
		and levels[4].rarity == "Half-Blood" and levels[6].rarity == "False God",
		"campaign tier taglines use the requested progression names")
	var level_foe: Dictionary = catalog.opponent_definition(2, 6, 125)
	var false_god: Dictionary = catalog.opponent_definition(6, 6, 125)
	check(level_foe.level.opponent_name == "Level 2" and level_foe.level.deck_name == level_foe.name
		and false_god.level.opponent_name == false_god.name and false_god.level.deck_name == false_god.name,
		"challenge captions use the level except for named False Gods while retaining full deck names")
	check(levels[2].hp == 100 and levels[3].hp == 100 and levels[4].hp == 150 and levels[4].mark_power == 3 and levels[4].draw_power == 2 and levels[6].hp == 200 and levels[6].mark_power == 3, "original AI difficulty settings")
	check(levels[0].hp == 50 and levels[4].deck_power == 1 and levels[4].low_hand_draw and levels[6].deck_power == 2, "Halfblood stays 64 cards with conditional draws; False God retains doubled deck")
	check(not levels[5].available and catalog.opponent_definition(5, 6).is_empty(), "Top 50 has no fabricated substitute")
	var native := Backend.new()
	if native.is_available():
		var response: Dictionary = native.request({"cmd": "catalog"})
		check(response.get("ok", false) and response.get("count", 0) == 478, "native canonical card count")
		for card: Dictionary in response.get("cards", []):
			var imported: Dictionary = catalog.cards["etg_v_%d" % int(card.code)]
			var values_match: bool = imported.description == card.description
			for key: String in ["name", "kind", "element", "rarity", "attack", "hp", "cost", "cost_element", "cast_cost", "cast_element", "upgraded", "token"]:
				values_match = values_match and imported[key] == card[key]
			var source_flags: Array = imported.flags.duplicate()
			var native_flags: Array = card.flags.duplicate()
			source_flags.sort()
			native_flags.sort()
			check(values_match and source_flags == native_flags, "native printed fields, flags and descriptions agree: " + str(card.code))
		var generated: Dictionary = catalog.opponent_definition(4, 6, 928)
		check(not generated.is_empty() and generated.cards.size() == 64 and generated.group == "ai4", "exact native AI4 generator deck")
		check(generated == catalog.opponent_definition(4, 1, 928), "Halfblood does not depend on player mark")
		var pairs: Dictionary = {}
		for seed_value in 2048:
			var halfblood: Dictionary = catalog.opponent_definition(4, 6, seed_value)
			pairs[halfblood.name] = true
		check(pairs.size() == 144, "Halfblood seeded selection reaches all 144 ordered element pairs, including mono")
	else:
		check(catalog.opponent_definition(4, 6, 928).is_empty() and catalog.error.contains("engine"), "missing native engine has actionable error and no generated substitute")
	var collection := preload("res://mods/iconic_elements/scripts/collection_service.gd").new()
	collection.configure(catalog)
	check(collection.choose_starter(6) == OK, "menu fixture chooses the Fire starter")
	var menu := Menu.new()
	add_child(menu)
	await get_tree().process_frame
	check(menu.selected_mark == 6 and menu.selected_deck == catalog.starter_deck(6), "menu starts with the owned authentic Fire starter")
	check(menu.level_buttons.size() == 6, "Top 50 is omitted from the challenger board")
	var selected: String = menu.selected_deck_id
	var selected_mark: int = menu.selected_mark
	menu._open_editor()
	var library_deadline: int = Time.get_ticks_msec() + 15000
	while Time.get_ticks_msec() < library_deadline and menu._overlay != null and not bool(menu._overlay.get_meta("menu_ready", false)):
		await get_tree().process_frame
	check(menu._overlay != null and bool(menu._overlay.get_meta("menu_ready", false)), "shared library reaches its actual interactive readiness boundary")
	check(menu._overlay.get_script() == preload("res://mods/iconic_elements/scripts/collection_view.gd") and menu._overlay._shell != null, "card library reuses the shared responsive Deck/Shop shell")
	var owned_id: String = str(collection.active_deck().cards[0])
	if menu._overlay._detail != null:
		menu._overlay._select_card(owned_id)
	check(menu._overlay.selected_id == owned_id and menu._overlay._detail != null, "library inspects an owned Original card in the shared detail component")
	menu._close_overlay()
	await get_tree().process_frame
	check(menu.selected_deck_id == selected and menu.selected_mark == selected_mark and menu._profile_bar.visible and menu._menu.visible, "closing library preserves named deck and usable menu")
	menu.queue_free()
	await get_tree().process_frame
	print("ICONIC ELEMENTS ORIGINAL CATALOGUE: %s (%d checks; %d failures)" % ["PASS" if failures == 0 else "FAIL", checks, failures])
	AudioMgr.request_quit(1 if failures else 0)
