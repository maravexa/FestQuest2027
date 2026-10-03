## Authored TD commanders and weighted blends of the faction's three TCG Minion pillars.
## These are enemy wave rosters, not the player's four-Icon/four-Special loadouts.
extends RefCounted

const PILLARS: Dictionary = {
	"ra": ["s26/exotic/redfang_armada/gnashing_fangs", "s26/exotic/redfang_armada/blood_frenzy", "s26/exotic/redfang_armada/redfang_raiders"],
	"il": ["imperial_legion_fury_of_the_empress", "imperial_legion_blades_for_hire", "imperial_legion_legion_bulwark"],
	"mg": ["mages_guild_elemental_storm", "mages_guild_arcane_academy", "mages_guild_alchemical_chaos"],
	"bc": ["bards_college_bardic_flames", "bards_college_magical_music", "bards_college_showstoppers"],
	"gg": ["gourmet_guild_scrumptious_sizzle", "gourmet_guild_iron_chef", "gourmet_guild_foragers_table"],
	"sl": ["shadow_legion_dark_shadows", "shadow_legion_black_sails", "shadow_legion_death_and_taxes"],
	"tf": ["trashfighters_trashfighters_fury", "trashfighters_feral_pack", "trashfighters_wild_growth"],
}
# Commander: [deck name, pillar percentages in the order above, tactical identity].
const DECKS: Dictionary = {
	"s26_ra_blood_empress_rachel": ["Gnashing Fangs", [100, 0, 0], "The Empress leads Redfang Initiates and Corsairs."],
	"s26_ra_blood_capt_cameron": ["Blood Frenzy", [0, 100, 0], "Ravagers and Veinseekers hunt under Cameron's command."],
	"s26_ra_blood_admiral_daniel": ["Redfang Raiders", [0, 0, 100], "Boarding Lancers and Redfang Lancers form the Admiral's landing force."],
	"s26_ra_blacksmith_rio": ["Forged for Boarding", [20, 0, 80], "Rio equips a lancer vanguard with a small Fang escort."],
	"s26_ra_blood_capt_cyd": ["Crimson Privateers", [0, 70, 30], "Ravagers lead Cyd's raids with lancers securing the prize."],
	"s26_ra_blood_capt_cam": ["Bloodwake Ambush", [35, 65, 0], "Cam's blood hunters stalk behind Corsair scouts."],
	"s26_ra_blood_capt_jen": ["Scarlet Broadside", [0, 40, 60], "Jen screens her boarding crews with Veinseekers."],
	"s26_ra_lucy_fang": ["Empress's Vanguard", [75, 0, 25], "Lucy leads the Fang retinue with a lancer escort."],
	"s26_ra_gemini_fang": ["Twin Fang Pincer", [60, 40, 0], "Gemini's Corsairs split the line for a pursuing blood pack."],
	"s26_ra_zoe_fang": ["Silent Bloodhunt", [50, 20, 30], "Zoe blends Fang scouts, blood hunters and boarding crews."],
	"il_empress_rachel": ["Slayers", [100, 0, 0], "Pure Slayer pillar: Vampire Hunters and Vampire Slayers."],
	"il_blademaster_rio": ["Mercenaries", [0, 100, 0], "Pure Mercenary pillar: Sellswords and Huntresses."],
	"il_royal_general_daniel": ["Legion Bulwark", [0, 0, 100], "Pure Legion pillar: formation troops and Royal Guards."],
	"il_royal_captain_tony": ["Golden Vanguard", [20, 0, 80], "Legion formations escort a small Slayer contingent."],
	"il_fairy_princess_crissi": ["Blessed Retinue", [40, 0, 60], "Royal defenders shelter a stronger Slayer detachment."],
	"il_mercenary_charlie": ["Hired Shieldwall", [0, 75, 25], "Mercenary duelists backed by a Legion reserve."],
	"il_beast_tamer_jason": ["Royal Hunt", [35, 65, 0], "Huntresses lead a mixed mercenary and Slayer pursuit."],
	"il_appa_goldfang": ["Goldfang Pursuit", [20, 80, 0], "A mercenary-heavy hunting pack with Slayer support."],
	"il_gem_and_zozo": ["Twin Hunters", [80, 20, 0], "The Empress's Slayers hire a small flanking force."],
	"il_lucy_furr": ["Siege Companions", [65, 0, 35], "Slayer-led assaults supported by royal formations."],
	"il_imperial_trebuchet": ["Siege Train", [0, 35, 65], "Legion escorts and hired ranged troops protect the siege engine."],
	"mg_fire_mage_mik": ["Elemental Storm", [100, 0, 0], "Pure Fire pillar: Flame Mages and Flame Elementals."],
	"mg_ice_mage_ram": ["Arcane Academy", [0, 100, 0], "Pure Frost pillar: Frost Mages and Frost Elementals."],
	"mg_arch_mage_mara": ["Alchemical Chaos", [0, 0, 100], "Pure Storm pillar: Storm Mages and Storm Elementals."],
	"mg_alchemist_cadence": ["Volatile Reagents", [35, 0, 65], "Storm reagents backed by volatile Fire creatures."],
	"mg_alchemist_alicia": ["Cool Remedies", [0, 65, 35], "A Frost-heavy expedition supported by Storm apprentices."],
	"mg_conjurer_michael": ["Elemental Conclave", [35, 35, 30], "A near-even gathering of all three elemental schools."],
	"mg_enchanter_luke": ["Runic Conductors", [0, 40, 60], "Storm-led constructs of magic with Frost protection."],
	"mg_heal_mage_misha": ["Restoration Circle", [15, 70, 15], "A Frost core with small Fire and Storm escorts."],
	"mg_spellweaver_jess": ["Spellwoven Tempest", [45, 10, 45], "Paired Fire and Storm pressure threaded with Frost."],
	"mg_luna_starpaw": ["Starfire Fetch", [65, 35, 0], "A Fire-led familiar patrol tempered by Frost."],
	"mg_stormy_darkcloud": ["Thundercloud Familiar", [10, 15, 75], "Storm swarms with a light mixed elemental screen."],
	"bc_firedancer_angie": ["Bardic Flames", [100, 0, 0], "Pure Fire pillar: Firebreathers and Firedancers."],
	"bc_minstrel_libby": ["Magical Music", [0, 100, 0], "Pure Music pillar: Common Bards and Skydancers."],
	"bc_harlequin_jo": ["Showstoppers", [0, 0, 100], "Pure Showstopper pillar: Jesters and Flowdancers."],
	"bc_dj_ghot": ["Midnight Mainstage", [15, 60, 25], "A music-led mainstage with flame and flow support."],
	"bc_dj_trebor": ["Amplified Inferno", [65, 35, 0], "Fire performers backed by a musical chorus."],
	"bc_firedancer_michelena": ["Flaming Encore", [75, 0, 25], "Fire-heavy acts interrupted by showstopper tricks."],
	"bc_flowdancer_alexis": ["Mesmeric Duet", [0, 30, 70], "Flow performers and a smaller musical accompaniment."],
	"bc_flowdancer_natalie": ["Ember Hoops", [35, 0, 65], "Showstoppers weave through a substantial fire troupe."],
	"bc_minstrel_austin": ["Marching Chorus", [25, 75, 0], "A musical procession with a fiery vanguard."],
	"bc_skydancer_janelle": ["Silken Symphony", [0, 60, 40], "Music and flow acts share the aerial stage."],
	"bc_skydancer_rachel": ["Luminous Procession", [40, 40, 20], "Fire and music lead with a small flow finale."],
	"bc_skydancer_ruby": ["Crimson Revue", [50, 15, 35], "Fire-led acrobatics mixed with a trickster troupe."],
	"gg_grilldaddy_seth": ["Scrumptious Sizzle", [100, 0, 0], "Pure Grill pillar: Griller Apprentices and Pit Bosses."],
	"gg_chef_julia": ["Iron Chef", [0, 100, 0], "Pure Kitchen pillar: Line Cooks and Sous Chefs."],
	"gg_forager_jerren": ["Forager's Table", [0, 0, 100], "Pure Forager pillar: Gourmet Foragers and Barkeeps."],
	"gg_grilldaddy_keen": ["Wildfire Cookout", [75, 0, 25], "Grill crews cook alongside a small foraging team."],
	"gg_chef_ram": ["Flash-Frozen Flambe", [45, 55, 0], "Kitchen crews and grillers share a hot-and-cold service."],
	"gg_chef_liz": ["Harvest Kitchen", [0, 70, 30], "Kitchen formations supplied by a forager reserve."],
	"gg_chef_morel": ["Spiced Expedition", [30, 20, 50], "Foragers bring a mixed kitchen and grill escort."],
	"gg_baker_julie": ["Sweet Hospitality", [0, 35, 65], "Foragers and Barkeeps host a supporting kitchen staff."],
	"gg_baker_elle": ["Frozen Confections", [15, 65, 20], "A kitchen-heavy service with small grill and forager teams."],
	"gg_cheese_artisan_natalie": ["Aged Reserves", [0, 50, 50], "Equal kitchen and foraging teams form a durable procession."],
	"sl_assassin_elite_jenna": ["Dark Shadows", [100, 0, 0], "Pure Shadow pillar: Shadow Assassins and Minor Vampires."],
	"sl_pirate_frankie": ["Black Sails", [0, 100, 0], "Pure Pirate pillar: Pirate Grunts and Corsairs."],
	"sl_bonehunter_squatch": ["Death and Taxes", [0, 0, 100], "Pure Bone pillar: Skeleton Warriors and Giant Skeletons."],
	"sl_assassin_elite_zia": ["Grave Ambush", [75, 0, 25], "Shadow assassins screened by skeletal troops."],
	"sl_bandit_chris": ["Smuggler's Cover", [35, 65, 0], "Pirate crews bring a shadowy ranged escort."],
	"sl_bandit_morel": ["Grave Robbers", [40, 0, 60], "Skeleton-led raids with hidden Shadow support."],
	"sl_bandit_neal": ["Cutthroat Landing", [60, 40, 0], "Shadow-led strikes with a smaller boarding crew."],
	"sl_beast_tamer_sky": ["Night Hunt", [60, 10, 30], "A Shadow hunting party followed by bones and a small pirate band."],
	"sl_gray_fox_cadi": ["Stolen Passage", [25, 50, 25], "Pirate smugglers recruit equal Shadow and Bone escorts."],
	"sl_luna_bloodhound": ["Blood Moon Pack", [85, 15, 0], "A mostly Shadow pack with a small pirate pursuit."],
	"sl_mushroom_spirit_taylor": ["Rotting Armada", [0, 30, 70], "Skeletal swarms march beside a decaying pirate crew."],
	"sl_pirate_hudson": ["Haunted Boarding Party", [0, 75, 25], "Pirate-led boarding troops with skeleton reinforcements."],
	"tf_recycler_angie": ["Trashfighters' Fury", [100, 0, 0], "Pure Scrap pillar: Scraphoppers and Armored Wolves."],
	"tf_beast_herder_arty": ["Feral Pack", [0, 100, 0], "Pure Feral pillar: Rotborn Possums and Mama Trash Cats."],
	"tf_oak_witch_hannah": ["Wild Growth", [0, 0, 100], "Pure Growth pillar: Trashcat Litters and Deer Herds."],
	"tf_chef_ironhide": ["Scrapyard Supper", [70, 30, 0], "Scrap-armored troops backed by foraging feral beasts."],
	"tf_earth_witch_kat": ["Stonebound Herd", [30, 0, 70], "Growing herds with a scrap-armored vanguard."],
	"tf_ranger_matt": ["Wildland Patrol", [0, 40, 60], "Growth-led patrols share the trail with feral packs."],
	"tf_recycler_crow": ["Spiked Menagerie", [60, 40, 0], "A Scrap-led menagerie of scavengers and feral beasts."],
	"tf_recycler_julia": ["Reclaimed Grove", [55, 0, 45], "Scrap constructs escort the growing wild herd."],
	"tf_sliding_christian": ["Rolling Stampede", [20, 15, 65], "Growth-heavy charges backed by two smaller scavenger groups."],
	"tf_slippin_cyd": ["Feral Momentum", [15, 55, 30], "A Feral-led rush with growing herds and a scrap screen."],
	"tf_wild_beast_crispy": ["Armored Bloodhunt", [35, 65, 0], "Feral hunters reinforce their pack with Scrap armor."],
}
static var _minions: Dictionary = {}

static func ids(season: int = Constants.Season.S25) -> Array[StringName]:
	var out: Array[StringName] = []
	for id: String in DECKS:
		var card: CardDefinition = CardDatabase.get_card(StringName(id))
		if card != null and card.card_class == Constants.CardClass.ICON and card.season == season and BuildProfile.ships_season(season): out.append(card.id)
	return out

static func describe(id: StringName) -> Dictionary:
	if not DECKS.has(str(id)): return {}
	var leader: CardDefinition = CardDatabase.get_card(id)
	if leader == null: return {}
	var entry: Array = DECKS[str(id)]
	var prefix: String = "ra" if str(id).begins_with("s26_ra_") else str(id).get_slice("_", 0)
	var weights: Dictionary = {}
	for index: int in 3:
		var weight: int = int(entry[1][index])
		if weight <= 0: continue
		for minion: StringName in _pillar_minions(PILLARS[prefix][index]):
			weights[minion] = int(weights.get(minion, 0)) + weight
	return {"id": id, "name": entry[0], "description": entry[2], "leader_id": id,
		"faction": leader.faction, "pillar_weights": entry[1].duplicate(), "minion_weights": weights}

static func _pillar_minions(pillar: String) -> Array[StringName]:
	if _minions.has(pillar): return _minions[pillar]
	var ids_in_pillar: Array[StringName] = []
	# Exotic decks contain both the Common and Odd Minions defining each pure pillar.
	var deck: DeckDefinition = load(pillar_path(pillar)) as DeckDefinition
	if deck != null:
		for id: StringName in deck.card_ids:
			var card: CardDefinition = CardDatabase.get_card(id)
			if card != null and card.card_class == Constants.CardClass.MINION and id not in ids_in_pillar: ids_in_pillar.append(id)
	_minions[pillar] = ids_in_pillar
	return ids_in_pillar

static func apply_to_map(source: TDMapDef, opponent: StringName) -> TDMapDef:
	var data: Dictionary = describe(opponent)
	if data.is_empty(): return null
	var result: TDMapDef = source.duplicate(true)
	result.opponent_id = opponent
	result.creep_faction = int(data.faction)
	return result

## Reward candidates reuse the defeated commander's active pillar decks, including their Specials.
static func spoils_cards(opponent: StringName) -> Array[CardDefinition]:
	var cards: Array[CardDefinition] = []
	var seen: Dictionary = {}
	var leader: CardDefinition = CardDatabase.get_card(opponent)
	if leader == null or not BuildProfile.ships_season(leader.season) or not DECKS.has(str(opponent)): return cards
	var entry: Array = DECKS[str(opponent)]
	var prefix: String = "ra" if str(opponent).begins_with("s26_ra_") else str(opponent).get_slice("_", 0)
	for index: int in 3:
		if int(entry[1][index]) <= 0: continue
		var deck: DeckDefinition = load(pillar_path(PILLARS[prefix][index]))
		for id: StringName in deck.card_ids:
			var card: CardDefinition = CardDatabase.get_card(id)
			if card == null or seen.has(id) or card.season != leader.season: continue
			seen[id] = true
			cards.append(card)
	if not seen.has(opponent): cards.append(leader)
	return cards

static func pillar_path(pillar: String) -> String:
	return "res://shared/data/decks/%s.tres" % (pillar if pillar.begins_with("s26/") else "exotic/" + pillar)
