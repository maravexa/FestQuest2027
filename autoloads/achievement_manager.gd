## AchievementMgr — shared per-profile achievements, Core milestones and game-owned conditions.
##
## Owns the achievement roster (the single source of truth shared by the Player Profile's
## Achievements tab and the in-game unlock popups) and the set of achievements the active
## profile has unlocked. Conditions are evaluated against StatsMgr (campaign progress,
## damage, elemental effects) and CardCollectionMgr (collection completion) on demand.
##
## Persists to user://profiles/<id>/achievements.json immediately on every change so it
## survives restarts independent of save slots — mirroring StatsMgr / CurrencyMgr.
##
## Registered as an autoload AFTER StatsMgr / CardCollectionMgr so it can resolve them and
## the active profile path in its own _ready().
extends Node
const ProfileJSON = preload("res://shared/util/profile_json.gd")

## Builds an achievement after-image for a currency-coordinated transaction.
## Does not mutate live progress or emit unlock notifications before commit.
func prepare_mod_event(mod_id: String, event: String, profile_id: String) -> Dictionary:
	if not _profile().has_profile() or profile_id != str(_profile().get_profile_id()):
		return {"error": ERR_UNAUTHORIZED}
	var result := ProfileJSON.recover(str(_profile().get_profile_dir()))
	if result != OK:
		return {"error": result}
	var loaded := ProfileJSON.read(str(_profile().get_profile_path(ACHIEVEMENTS_FILE)), {"unlocked": [], "mod_progress": {}})
	if loaded.error != OK:
		return loaded
	var value: Dictionary = loaded.data
	if not _valid_document(value):
		return {"error": ERR_FILE_CORRUPT}
	var matching: Array[Dictionary] = []
	for entry: Dictionary in _mod_roster:
		if str(entry.mod_id) == mod_id and str(entry.event) == event:
			matching.append(entry)
	if not matching.is_empty():
		if not value.has("mod_progress"):
			value.mod_progress = {}
		var key := "mod:%s:%s" % [mod_id, event]
		value.mod_progress[key] = mini(int(value.mod_progress.get(key, 0)) + 1, MAX_MOD_PROGRESS)
		for entry: Dictionary in matching:
			if not str(entry.id) in value.unlocked and int(value.mod_progress[key]) >= int(entry.get("target", 1)):
				value.unlocked.append(str(entry.id))
	return {"error": OK, "data": value}

func _valid_document(value: Dictionary) -> bool:
	if value.has("version") and value.version != 1: return false
	if not value.get("unlocked") is Array or not value.get("mod_progress", {}) is Dictionary:
		return false
	for id: Variant in value.unlocked:
		if not id is String:
			return false
	for key: Variant in value.get("mod_progress", {}):
		var count: Variant = value.mod_progress[key]
		if not key is String or not (count is float or count is int):
			return false
		if not is_finite(float(count)) or count < 0 or count > MAX_MOD_PROGRESS or float(count) != floor(float(count)):
			return false
	return true

func _prepare_mutation() -> bool:
	if not _profile().has_profile():
		return false
	var prepared := prepare_mod_event("", "", str(_profile().get_profile_id()))
	if prepared.error != OK:
		return false
	return _load_from_disk()

func accept_profile_transaction() -> void:
	var previous := _unlocked.duplicate()
	var owner := _document_owner
	if not _load_from_disk(): return
	if owner == _document_owner:
		var newly: Array[Dictionary] = []
		for entry: Dictionary in _scoped_roster():
			if not previous.has(str(entry.id)) and _unlocked.has(str(entry.id)): newly.append(entry)
		_publish_unlocks(newly, _document_owner)
	else: achievements_changed.emit()

## Emitted once per achievement the moment it transitions from locked to unlocked. The
## in-game popup listens for this to slide a notification up from the bottom bar.
signal achievement_unlocked(id: StringName, title: String, description: String)

## Emitted whenever the unlocked set changes (one or more unlocks), so any open screen can
## refresh its locked/unlocked styling.
@warning_ignore("unused_signal")
signal achievements_changed

## Enabled mod definitions changed; consumers must rebuild their game filters too.
signal roster_changed

## Standalone per-profile persistence file name (resolved against the active profile dir).
const ACHIEVEMENTS_FILE: String = "achievements.json"
const MAX_MOD_PROGRESS: int = 2147483647

## Legacy filenames remain metadata for stable IDs; first-party art uses explicit icon_path.
## Original images are preserved as concept art, never selected as runtime achievement art.
const ACHIEVEMENT_ART_DIR: String = "res://assets/concept_art/s25/achievement_concepts/"

## The achievement roster, in display order. Each entry carries a stable StringName `id`
## (the persistence + unlock key), the bold all-caps `title`, and the `description` of how
## to unlock it. The `id` also selects the unlock condition in _is_condition_met(). An optional
## `icon` names the achievement's bespoke photo inside ACHIEVEMENT_ART_DIR (see get_icon_texture);
## entries without one keep the placeholder icon and are not offered as profile pictures.
const ROSTER: Array[Dictionary] = [
	{"id": "icons_101", "title": "Icons 101", "description": "Complete all five Tutorial lessons on the bounty board", "game": "icons_tcg", "icon_path": "res://assets/achievements/runtime/icons_101.webp"},
	{"id": "first_blood", "title": "First Blood", "description": "Win a campaign game in any difficulty", "icon": "achievement_first_blood.png", "game": "icons_tcg", "icon_path": "res://assets/achievements/runtime/first_blood.webp"},
	{"id": "you_cant_win_em_all", "title": "You Can't Win 'Em All", "description": "Lose a campaign match", "icon": "achievement_you_cant_win_em_all.png", "game": "icons_tcg", "icon_path": "res://assets/achievements/runtime/you_cant_win_em_all.webp"},
	{"id": "oddball", "title": "Oddball", "description": "Unlock Season 25 Odd Bounties in Campaign mode", "icon": "achievement_oddball.png", "game": "icons_tcg", "icon_path": "res://assets/achievements/runtime/oddball.webp"},
	{"id": "rare_bird", "title": "Rare Bird", "description": "Unlock Season 25 Rare Bounties in Campaign mode", "icon": "achievement_a_rare_bird.png", "game": "icons_tcg", "icon_path": "res://assets/achievements/runtime/rare_bird.webp"},
	{"id": "born_to_the_purple", "title": "Born to the Purple", "description": "Unlock Season 25 Exotic Bounties in Campaign mode", "icon": "achievement_born_to_the_purple.png", "game": "icons_tcg", "icon_path": "res://assets/achievements/runtime/born_to_the_purple.webp"},
	{"id": "enter_the_arena", "title": "Enter the Arena", "description": "Unlock Season 25 Tournament Bounties in Campaign mode", "icon": "achievement_enter_the_arena.png", "game": "icons_tcg", "icon_path": "res://assets/achievements/runtime/enter_the_arena.webp"},
	{"id": "grand_champion", "title": "Grand Champion", "description": "Win a Season 25 Tournament Bounty in Campaign mode", "icon": "achievement_grand_champion.png", "game": "icons_tcg", "icon_path": "res://assets/achievements/runtime/grand_champion.webp"},
	{"id": "faction_beat_imperial_legion", "title": "Decimator", "description": "Win 10 Campaign matches against the Imperial Legion", "game": "icons_tcg", "icon_path": "res://assets/achievements/runtime/faction_beat_imperial_legion.webp"},
	{"id": "faction_beat_mages_guild", "title": "Disenchanted", "description": "Win 10 Campaign matches against the Mages Guild", "icon": "achievement_disenchanted.png", "game": "icons_tcg", "icon_path": "res://assets/achievements/runtime/faction_beat_mages_guild.webp"},
	{"id": "faction_beat_trashfighters", "title": "Dumpster Diver", "description": "Win 10 Campaign matches against the Trashfighters", "game": "icons_tcg", "icon_path": "res://assets/achievements/runtime/faction_beat_trashfighters.webp"},
	{"id": "faction_beat_bards_college", "title": "Mic Drop", "description": "Win 10 Campaign matches against the Bard's College", "game": "icons_tcg", "icon_path": "res://assets/achievements/runtime/faction_beat_bards_college.webp"},
	{"id": "faction_beat_gourmet_guild", "title": "Served Cold", "description": "Win 10 Campaign matches against the Gourmet Guild", "game": "icons_tcg", "icon_path": "res://assets/achievements/runtime/faction_beat_gourmet_guild.webp"},
	{"id": "faction_beat_shadow_legion", "title": "Darkness, My Old Friend", "description": "Win 10 Campaign matches against the Shadow Legion", "game": "icons_tcg", "icon_path": "res://assets/achievements/runtime/faction_beat_shadow_legion.webp"},
	{"id": "the_100", "title": "The 100", "description": "Win 100 Campaign games in any difficulty", "icon": "achievement_the_100.png", "game": "icons_tcg", "icon_path": "res://assets/achievements/runtime/the_100.webp"},
	{"id": "over_9000", "title": "Over 9000", "description": "Deal 9001 cumulative lifetime damage", "icon": "achievement_over_9000.png", "game": "icons_tcg", "icon_path": "res://assets/achievements/runtime/over_9000.webp"},
	{"id": "the_doctor", "title": "The Doctor", "description": "Heal 1000 HP", "icon": "achievement_the_doctor.png", "game": "icons_tcg", "icon_path": "res://assets/achievements/runtime/the_doctor.webp"},
	{"id": "what_a_stunner", "title": "What a Stunner", "description": "Inflict 100 turns worth of stuns", "icon": "achievement_what_a_stunner.png", "game": "icons_tcg", "icon_path": "res://assets/achievements/runtime/what_a_stunner.webp"},
	{"id": "burnanator", "title": "Burnanator", "description": "Inflict 1000 Burn pips", "icon": "achievement_burnanator.png", "game": "icons_tcg", "icon_path": "res://assets/achievements/runtime/burnanator.webp"},
	{"id": "frosty", "title": "Frosty", "description": "Inflict 1000 Freeze pips", "icon": "achievement_frosty.png", "game": "icons_tcg", "icon_path": "res://assets/achievements/runtime/frosty.webp"},
	{"id": "sparky", "title": "Sparky", "description": "Inflict 1000 Shock pips", "icon": "achievement_sparky.png", "game": "icons_tcg", "icon_path": "res://assets/achievements/runtime/sparky.webp"},
	{"id": "aqua_tofana", "title": "Aqua Tofana", "description": "Inflict 1000 Poison pips", "icon": "achievement_aqua_tofana.png", "game": "icons_tcg", "icon_path": "res://assets/achievements/runtime/aqua_tofana.webp"},
	{"id": "shredder", "title": "Shredder", "description": "Inflict 1000 Shred pips", "icon": "achievement_shredder.png", "game": "icons_tcg", "icon_path": "res://assets/achievements/runtime/shredder.webp"},
	{"id": "bewitched", "title": "Bewitched", "description": "Inflict 1000 Hex pips", "icon": "achievement_bewitched.png", "game": "icons_tcg", "icon_path": "res://assets/achievements/runtime/bewitched.webp"},
	{"id": "team_edward", "title": "Team Edward", "description": "Inflict 1000 Sanguine pips", "game": "icons_tcg", "icon_path": "res://assets/achievements/runtime/team_edward.webp"},
	{"id": "five_finger_discount", "title": "Five Finger Discount", "description": "Steal 100 Gear cards", "icon": "achievement_five_finger_discount.png", "game": "icons_tcg", "icon_path": "res://assets/achievements/runtime/five_finger_discount.webp"},
	{"id": "trash_collector", "title": "Trash Collector", "description": "Destroy 1000 Gear cards", "game": "icons_tcg", "icon_path": "res://assets/achievements/runtime/trash_collector.webp"},
	{"id": "cant_touch_this", "title": "Can't Touch This", "description": "Dodge 100 attacks", "icon": "achievement_cant_touch_this.png", "game": "icons_tcg", "icon_path": "res://assets/achievements/runtime/cant_touch_this.webp"},
	{"id": "resistance_is_worthwhile", "title": "Resistance Is Worthwhile", "description": "Resist 1000 damage", "icon": "achievement_resistance_is_worthwhile.png", "game": "icons_tcg", "icon_path": "res://assets/achievements/runtime/resistance_is_worthwhile.webp"},
	{"id": "bring_out_your_dead", "title": "Bring Out Your Dead", "description": "Resurrect 500 creatures", "icon": "achievement_bring_out_your_dead.png", "game": "icons_tcg", "icon_path": "res://assets/achievements/runtime/bring_out_your_dead.webp"},
	{"id": "cannon_fodder", "title": "Cannon Fodder", "description": "Slay 1000 Minions", "game": "icons_tcg", "icon_path": "res://assets/achievements/runtime/cannon_fodder.webp"},
	{"id": "jango_unchained", "title": "Jango Unchained", "description": "Slay 500 Icons", "icon": "achievement_jango_unchained.png", "game": "icons_tcg", "icon_path": "res://assets/achievements/runtime/jango_unchained.webp"},
	{"id": "potion_master", "title": "Potion Master", "description": "Play 1000 potion cards", "icon": "achievement_potion_master.png", "game": "icons_tcg", "icon_path": "res://assets/achievements/runtime/potion_master.webp"},
	{"id": "amulet_afficianado", "title": "Amulet Afficianado", "description": "Equip 1000 Amulet cards", "icon": "achievement_amulet_afficianado.png", "game": "icons_tcg", "icon_path": "res://assets/achievements/runtime/amulet_afficianado.webp"},
	{"id": "like_a_glove", "title": "Like a Glove", "description": "Equip 1000 Armor cards", "icon": "achievement_like_a_glove.png", "game": "icons_tcg", "icon_path": "res://assets/achievements/runtime/like_a_glove.webp"},
	{"id": "and_my_axe", "title": "And My Axe", "description": "Equip 1000 Weapon cards", "icon": "achievement_and_my_axe.png", "game": "icons_tcg", "icon_path": "res://assets/achievements/runtime/and_my_axe.webp"},
	{"id": "all_power_to_shields", "title": "All Power to Shields", "description": "Equip 1000 Shield cards", "icon": "achievement_all_power_to_shields.png", "game": "icons_tcg", "icon_path": "res://assets/achievements/runtime/all_power_to_shields.webp"},
	{"id": "commoner", "title": "Commoner", "description": "Collect all Season 25 common cards", "icon": "achievement_commoner.png", "game": "core", "icon_path": "res://assets/achievements/runtime/commoner.webp"},
	{"id": "odd_one_out", "title": "Odd One Out", "description": "Collect all Season 25 odd cards", "icon": "achievement_odd_one_out.png", "game": "core", "icon_path": "res://assets/achievements/runtime/odd_one_out.webp"},
	{"id": "cards_rare", "title": "I Like My Cards Rare", "description": "Collect all Season 25 rare cards", "icon": "achievement_i_like_my_cards_rare.png", "game": "core", "icon_path": "res://assets/achievements/runtime/cards_rare.webp"},
	{"id": "collector_exotica", "title": "Collector Exotica", "description": "Collect all Season 25 Exotic cards", "icon": "achievement_collector_exotica.png", "game": "core", "icon_path": "res://assets/achievements/runtime/collector_exotica.webp"},
	{"id": "card_collector", "title": "Card Collector", "description": "Unlock every Season 25 card", "icon": "achievement_card_collector.png", "game": "core", "icon_path": "res://assets/achievements/runtime/card_collector.webp"},
	{"id": "supersized", "title": "Supersized", "description": "Save your first XL Deck", "game": "icons_tcg", "icon_path": "res://assets/achievements/runtime/supersized.webp"},
	{"id": "td_unlock_odd", "title": "Odd Defender", "description": "Unlock Odd Campaign", "game": "icons_td", "icon_path": "res://assets/achievements/runtime/td_unlock_odd.webp"},
	{"id": "td_unlock_rare", "title": "Rare Defender", "description": "Unlock Rare Campaign", "game": "icons_td", "icon_path": "res://assets/achievements/runtime/td_unlock_rare.webp"},
	{"id": "td_unlock_exotic", "title": "Exotic Defender", "description": "Unlock Exotic Campaign", "game": "icons_td", "icon_path": "res://assets/achievements/runtime/td_unlock_exotic.webp"},
	{"id": "td_unlock_endless", "title": "Endless Defender", "description": "Unlock Endless Campaign", "game": "icons_td", "icon_path": "res://assets/achievements/runtime/td_unlock_endless.webp"},
	{"id": "td_nice", "title": "NICE", "description": "Reach wave 69 in Campaign Endless mode", "game": "icons_td", "icon_path": "res://assets/achievements/runtime/td_nice.webp"},
	{"id": "td_tropical_towers", "title": "Tropical Towers", "description": "Unlock Season 26 Campaign", "game": "icons_td", "icon_path": "res://assets/achievements/runtime/td_tropical_towers.webp"},
	{"id": "td_no_specials", "title": "What's the Special?", "description": "Complete a TD Campaign match without unlocking any Specials", "game": "icons_td", "icon_path": "res://assets/achievements/runtime/td_no_specials.webp"},
	{"id": "td_impatient_defender", "title": "Impatient Defender", "description": "Prematurely spawn the next creep wave 100 times in TD Campaign", "game": "icons_td", "icon_path": "res://assets/achievements/runtime/td_impatient_defender.webp"},
	{"id": "td_campaign_win", "title": "Tower Defender", "description": "Win a campaign match in Icons TD", "game": "icons_td", "icon_path": "res://assets/achievements/runtime/td_campaign_win.webp"},
	{"id": "td_three_star_clear", "title": "Unbroken Defense", "description": "Earn three stars in an Icons TD Campaign match", "game": "icons_td", "icon_path": "res://assets/achievements/runtime/td_three_star_clear.webp"},
	{"id": "td_campaign_three_stars", "title": "Complete Defense", "description": "Earn three stars on all four finite Icons TD Campaign maps", "game": "icons_td", "icon_path": "res://assets/achievements/runtime/td_campaign_three_stars.webp"},
	{"id": "td_veteran_tower", "title": "Veteran Tower", "description": "Reach tower level four in an Icons TD Campaign attempt", "game": "icons_td", "icon_path": "res://assets/achievements/runtime/td_veteran_tower.webp"},
	{"id": "td_icon_breaker", "title": "Creep Reaper", "description": "Defeat 100 Icon creeps in Icons TD Campaign attempts", "game": "icons_td", "icon_path": "res://assets/achievements/runtime/td_icon_breaker.webp"},
	{"id": "td_prepared_caster", "title": "Prepared Caster", "description": "Win an Icons TD Campaign match after casting four different Specials", "game": "icons_td", "icon_path": "res://assets/achievements/runtime/td_prepared_caster.webp"},
	{"id": "td_concentrated_fire", "title": "Concentrated Fire", "description": "Defeat five creeps with one Special cast in an Icons TD Campaign attempt", "game": "icons_td", "icon_path": "res://assets/achievements/runtime/td_concentrated_fire.webp"},
	{"id": "empire_campaign_win", "title": "Conqueror", "description": "Win a qualified Skirmish in Empire Icon", "game": "empire_icon", "icon_path": "res://assets/achievements/runtime/empire_campaign_win.webp"},
	{"id": "arena_campaign_win", "title": "First Frag", "description": "Win a qualified Deathmatch in Icon Arena", "game": "icon_arena", "icon_path": "res://assets/achievements/runtime/arena_campaign_win.webp"},
	{"id": "brawl_campaign_win", "title": "Last One Standing", "description": "Win a qualified stock match in Icon Brawl", "game": "icon_brawl", "icon_path": "res://assets/achievements/runtime/brawl_campaign_win.webp"},
	{"id": "core_earn_1000", "title": "Pocket Change", "description": "Earn 1,000 copper in Doubloons from qualified gameplay after earnings tracking begins", "game": "core", "icon_path": "res://assets/achievements/runtime/core_earn_1000.webp"},
	{"id": "core_earn_10000", "title": "Festival Fortune", "description": "Earn 10,000 copper in Doubloons from qualified gameplay after earnings tracking begins", "game": "core", "icon_path": "res://assets/achievements/runtime/core_earn_10000.webp"},
	{"id": "core_earn_100000", "title": "Golden Legacy", "description": "Earn 100,000 copper in Doubloons from qualified gameplay after earnings tracking begins", "game": "core", "icon_path": "res://assets/achievements/runtime/core_earn_100000.webp"},
	{"id": "core_two_games", "title": "Across the Festival", "description": "Win qualified matches in two different mini-games", "game": "core", "icon_path": "res://assets/achievements/runtime/core_two_games.webp", "requires_games": 2},
	{"id": "core_three_games", "title": "Triple Threat", "description": "Win qualified matches in three different mini-games", "game": "core", "icon_path": "res://assets/achievements/runtime/core_three_games.webp", "requires_games": 3},
	{"id": "td_endless_25", "title": "Holding the Line", "description": "Reach wave 25 in qualified Campaign Endless mode", "game": "icons_td", "icon_path": "res://assets/achievements/runtime/td_endless_25.webp"},
	{"id": "td_victories_25", "title": "Citadel Keeper", "description": "Win 25 finite qualified TD Campaign matches", "game": "icons_td", "icon_path": "res://assets/achievements/runtime/td_victories_25.webp"},
	{"id": "empire_victories_5", "title": "Rising Empire", "description": "Win 5 qualified Skirmishes in Empire Icon", "game": "empire_icon", "icon_path": "res://assets/achievements/runtime/empire_victories_5.webp"},
	{"id": "empire_victories_10", "title": "Field Marshal", "description": "Win 10 qualified Skirmishes in Empire Icon", "game": "empire_icon", "icon_path": "res://assets/achievements/runtime/empire_victories_10.webp"},
	{"id": "empire_victories_50", "title": "Imperial Legacy", "description": "Win 50 qualified Skirmishes in Empire Icon", "game": "empire_icon", "icon_path": "res://assets/achievements/runtime/empire_victories_50.webp"},
	{"id": "empire_battles_10", "title": "Battle-Tested", "description": "Finish 10 qualified Skirmishes in Empire Icon", "game": "empire_icon", "icon_path": "res://assets/achievements/runtime/empire_battles_10.webp"},
	{"id": "arena_victories_5", "title": "On a Roll", "description": "Win 5 qualified Deathmatches in Icon Arena", "game": "icon_arena", "icon_path": "res://assets/achievements/runtime/arena_victories_5.webp"},
	{"id": "arena_victories_10", "title": "Arena Veteran", "description": "Win 10 qualified Deathmatches in Icon Arena", "game": "icon_arena", "icon_path": "res://assets/achievements/runtime/arena_victories_10.webp"},
	{"id": "arena_victories_50", "title": "Coliseum Legend", "description": "Win 50 qualified Deathmatches in Icon Arena", "game": "icon_arena", "icon_path": "res://assets/achievements/runtime/arena_victories_50.webp"},
	{"id": "arena_battles_10", "title": "Back in the Fight", "description": "Finish 10 qualified Deathmatches in Icon Arena", "game": "icon_arena", "icon_path": "res://assets/achievements/runtime/arena_battles_10.webp"},
	{"id": "brawl_victories_5", "title": "Rising Contender", "description": "Win 5 qualified stock matches in Icon Brawl", "game": "icon_brawl", "icon_path": "res://assets/achievements/runtime/brawl_victories_5.webp"},
	{"id": "brawl_victories_10", "title": "Ring Veteran", "description": "Win 10 qualified stock matches in Icon Brawl", "game": "icon_brawl", "icon_path": "res://assets/achievements/runtime/brawl_victories_10.webp"},
	{"id": "brawl_victories_50", "title": "Unshakeable", "description": "Win 50 qualified stock matches in Icon Brawl", "game": "icon_brawl", "icon_path": "res://assets/achievements/runtime/brawl_victories_50.webp"},
	{"id": "brawl_battles_10", "title": "Take the Stage", "description": "Finish 10 qualified stock matches in Icon Brawl", "game": "icon_brawl", "icon_path": "res://assets/achievements/runtime/brawl_battles_10.webp"},
]

## Mini-game ids that tag a roster entry's `game` field. The Achievements tab filters by these and
## badges each row with the matching GAME_LABELS name. Icons & Minions (the original roster) is the
## default game for any entry without an explicit `game` field, so those entries stay untouched.
const GAME_CORE: StringName = &"core"
const GAME_ICONS_TCG: StringName = &"icons_tcg"
const GAME_ICONS_TD: StringName = &"icons_td"
const GAME_EMPIRE_ICON: StringName = &"empire_icon"
const GAME_ICON_ARENA: StringName = &"icon_arena"
const GAME_ICON_BRAWL: StringName = &"icon_brawl"

## Display name shown on each mini-game's filter tab and on the per-row badge.
const GAME_LABELS: Dictionary = {
	GAME_CORE: "Core",
	GAME_ICONS_TCG: "Icons & Minions",
	GAME_ICONS_TD: "Icons TD",
	GAME_EMPIRE_ICON: "Empire Icon",
	GAME_ICON_ARENA: "Icon Arena",
	GAME_ICON_BRAWL: "Icon Brawl",
}

## Display order of the mini-game filter tabs (the synthetic "All" tab is prepended by the panel).
const GAME_ORDER: Array[StringName] = [
	GAME_CORE, GAME_ICONS_TCG, GAME_ICONS_TD, GAME_EMPIRE_ICON, GAME_ICON_ARENA, GAME_ICON_BRAWL,
]

## Campaign wins required against a single faction to earn that faction's "FactionBeat" achievement.
## Mirrors ProfileMgr.FACTION_BANNER_WINS so the achievement and the faction banner unlock together.
const FACTION_BEAT_WINS: int = 10

## Tutorial lessons on the Campaign board's Icons 101 page. Mirrors TutorialLevels.LEVELS.size()
## as a literal rather than referencing the class — global class_name identifiers are not reliably
## registered when autoloads compile (see the UIThemeMgr/UITextStandard boot failures), so this
## autoload keeps the count local. If a sixth lesson is ever added, update this AND the roster
## description above.
const TUTORIAL_LEVEL_COUNT: int = 5

## Roster ids that have been RENAMED, mapped old → new. Two things on disk are keyed by an
## achievement id and would silently break on a rename: this profile's unlocked set
## (achievements.json) and a profile picture stored as "achievement:<id>" (ProfileMgr). Both read
## through migrate_id(), so a renamed achievement keeps its unlock and keeps being wearable.
##
## Keep an entry here forever once added — it costs one dictionary lookup and it is the only thing
## standing between a rename and a player losing an achievement they earned.
const LEGACY_IDS: Dictionary = {
	# 0.5.2: "Sabrina" became "Bewitched"; the old Sabrina photo moved to Disenchanted
	# (faction_beat_mages_guild) and Bewitched got new art.
	&"sabrina": &"bewitched",
}

## Unlocked achievement ids, stored as a set: { id_string: true }.
var _document: Dictionary = {}
var _document_owner := ""
var _unlocked: Dictionary = {}
var _mod_roster: Array[Dictionary] = []
var _mod_labels: Dictionary = {}
var _mod_progress: Dictionary = {}

# ---------------------------------------------------------------------------
# Lifecycle
# ---------------------------------------------------------------------------

func _ready() -> void:
	_decks().xl_deck_saved.connect(_on_xl_deck_saved)
	get_node("/root/CurrencyMgr").doubloons_changed.connect(_on_currency_changed)
	if _profile().has_profile():
		_load_from_disk()
	var loader: Node = get_node("/root/ModLoader")
	loader.mods_loaded.connect(_refresh_mod_roster)
	loader.mod_list_changed.connect(_refresh_mod_roster)
	loader.mod_enabled_changed.connect(func(_id: StringName, _enabled: bool) -> void: _refresh_mod_roster())
	_refresh_mod_roster()


func _refresh_mod_roster() -> void:
	_mod_roster.clear()
	_mod_labels.clear()
	for mod: Dictionary in get_node("/root/ModLoader").get_loaded_mods():
		if not bool(mod.get("enabled", false)) or not _mod_is_available(mod):
			continue
		var path: String = str(mod.get("path", "")).path_join("achievements.json")
		if not FileAccess.file_exists(path):
			continue
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
		if not parsed is Array:
			push_warning("AchievementMgr: expected an array in %s" % path)
			continue
		var mod_id: String = str(mod.mod_id)
		var game: StringName = StringName("mod:" + mod_id)
		for raw: Variant in parsed:
			if not raw is Dictionary or not _valid_mod_definition(raw):
				push_warning("AchievementMgr: invalid achievement definition in %s" % path)
				continue
			var id: StringName = StringName("%s:%s" % [game, raw.id])
			if has_achievement(id):
				push_warning("AchievementMgr: duplicate achievement %s" % id)
				continue
			var entry: Dictionary = raw.duplicate(true)
			entry.erase("icon_path")
			entry.merge({"id": id, "game": game, "mod_id": mod_id}, true)
			var icon: String = str(raw.get("icon", ""))
			if not icon.is_empty() and not icon.is_absolute_path() and not ".." in icon.split("/") and not "\\" in icon:
				entry["icon_path"] = str(mod.path).path_join(icon)
			_mod_roster.append(entry)
			_mod_labels[game] = str(mod.name)
	roster_changed.emit()


func _mod_is_available(mod: Dictionary) -> bool:
	var games: Array = mod.get("games", [])
	if games.is_empty():
		return true
	for game: Variant in games:
		var id: StringName = &"icons_tcg" if str(game) == "icons_and_minions" else StringName(str(game))
		if BuildProfile.is_game_available(id):
			return true
	return false


func _valid_mod_definition(raw: Dictionary) -> bool:
	for key: String in ["id", "title", "description", "event"]:
		if not raw.get(key) is String or str(raw[key]).strip_edges().is_empty():
			return false
	for key: String in ["id", "event"]:
		for ch: String in str(raw[key]):
			if not "abcdefghijklmnopqrstuvwxyz0123456789_".contains(ch):
				return false
	var target: Variant = raw.get("target", 1)
	return (target is int or target is float) and is_finite(float(target)) and float(target) >= 1 and float(target) <= MAX_MOD_PROGRESS and float(target) == floor(float(target))


## Call once at the owning gameplay mutation boundary, with its captured profile ID.
## Unknown/disabled events and stale profile callbacks do not modify progress.
func record_mod_event(mod_id: String, event: String, profile_id: String) -> bool:
	if not _mod_roster.any(func(entry: Dictionary) -> bool: return str(entry.mod_id) == mod_id and str(entry.event) == event):
		return false
	var prepared := prepare_mod_event(mod_id, event, profile_id)
	if prepared.error != OK:
		return false
	if ProfileJSON.write(str(_profile().get_profile_path(ACHIEVEMENTS_FILE)), prepared.data) != OK:
		return false
	accept_profile_transaction()
	return true

## XL saves are achievement progress regardless of which UI initiated them. Keeping the trigger
## beside the persisted deck mutation prevents another save surface from bypassing Supersized;
## check_all() is idempotent when the achievement was already earned.
func _on_currency_changed(_amount: int) -> void:
	_check_owner.call_deferred(str(_profile().get_profile_id()))

func _check_owner(owner: String) -> void:
	if owner == str(_profile().get_profile_id()): check_all()

func _on_xl_deck_saved(_deck: DeckDefinition) -> void:
	check_all()

## Reaches the sibling profile-cluster autoloads through the scene tree rather than their
## global autoload identifiers. Those managers form a cyclic dependency cluster whose
## compile-time global identifiers resolve non-deterministically as "Identifier not found"
## (see profile_manager.gd::_sibling for the full rationale). The /root/ lookups resolve at
## runtime — every one of these is registered before this autoload.
func _profile() -> Node:
	return get_node("/root/ProfileMgr")

func _stats() -> Node:
	return get_node("/root/StatsMgr")

func _collection() -> Node:
	return get_node("/root/CardCollectionMgr")

func _card_db() -> Node:
	return get_node("/root/CardDatabase")

## DeckMgr backs the "Supersized" achievement (a saved DeckXL deck). Registered well before this
## autoload, so the /root/ lookup always resolves — same pattern as the managers above.
func _decks() -> Node:
	return get_node("/root/DeckMgr")

# The per-mini-game save managers back the "win a campaign match" achievements. Each is registered
# before this autoload, so the /root/ lookups always resolve (matching the StatsMgr access above).
func _td_save() -> Node:
	return get_node("/root/IconsTDSaveManager")

func _empire_save() -> Node:
	return get_node("/root/EmpireIconSaveManager")

func _arena_save() -> Node:
	return get_node("/root/IconArenaSaveManager")

func _brawl_save() -> Node:
	return get_node("/root/IconBrawlSaveManager")

## Clears unlocked achievements for a freshly created (or deleted) profile and persists the
## empty state. Called by ProfileMgr.
func reset_for_new_profile() -> void:
	_document_owner = str(_profile().get_profile_id()) if _profile().has_profile() else ""
	_document = {"version": 1, "unlocked": [], "mod_progress": {}}
	_unlocked.clear()
	_mod_progress.clear()
	if _save_to_disk(): achievements_changed.emit()

# ---------------------------------------------------------------------------
# Queries (consumed by the Player Profile Achievements tab)
# ---------------------------------------------------------------------------

## The achievement roster, in display order. Copy, safe to iterate.
##
## Scoped to the mini-games this build actually ships (BuildProfile.is_game_available): the
## portable Icons TCG standalone has no Icons TD / Empire Icon / Arena / Brawl to earn their
## achievements in, so listing them would be permanently-locked filler that also skews the
## completion percentage. The stored unlock set is NOT filtered — a save carried between the
## full game and the standalone keeps every unlock it earned.
func get_roster() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for entry: Dictionary in _scoped_roster():
		out.append(entry.duplicate(true))
	return out

## The same scoping WITHOUT the deep copy — entries are the shared ROSTER dictionaries, so callers
## must only read them. For internal iteration and counting, where get_roster()'s copy would be
## pure waste (get_total_count() in particular is called from UI refreshes).
func _scoped_roster() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for entry: Dictionary in ROSTER:
		if (game_for(entry["id"]) == GAME_CORE or BuildProfile.is_game_available(game_for(entry["id"]))) and int(entry.get("requires_games", 0)) <= _available_game_count():
			out.append(entry)
	out.append_array(_mod_roster)
	return out

## True when the achievement with the given id has been unlocked on this profile.
func is_unlocked(id: StringName) -> bool:
	return bool(_unlocked.get(str(migrate_id(id)), false))

## Count of achievements unlocked on this profile. Counted against get_roster() rather than the
## raw unlock set so it stays the numerator of the same fraction get_total_count() denominates:
## a save carried in from the full game can hold unlocks for mini-games the standalone doesn't
## ship, and counting those would report more than 100% complete.
func get_unlocked_count() -> int:
	var count: int = 0
	for entry: Dictionary in _scoped_roster():
		if is_unlocked(entry["id"]):
			count += 1
	return count

## Total number of achievements in the roster — scoped, like get_roster(), to the mini-games
## this build ships.
func get_total_count() -> int:
	return _scoped_roster().size()

## True when an achievement with the given id exists in the roster.
func has_achievement(id: StringName) -> bool:
	return not _roster_entry(migrate_id(id)).is_empty()

## The current roster id for a possibly-renamed one (see LEGACY_IDS). Identity for every id that
## has never been renamed, so it is safe to route any id read off disk through this.
func migrate_id(id: StringName) -> StringName:
	return LEGACY_IDS.get(id, id)

## True when the achievement has a bespoke photo on disk, WITHOUT loading it. The profile-picture
## picker builds its cell list from this and then loads each photo only as its cell scrolls into
## view — asking get_icon_texture() instead would load every badge in the roster to decide which
## ones to offer. Safe for unknown ids (returns false).
func has_icon(id: StringName) -> bool:
	var path: String = _icon_path(id)
	return not path.is_empty() and (ResourceLoader.exists(path) or (path.begins_with("user://") and FileAccess.file_exists(path)))

func _icon_path(id: StringName) -> String:
	var entry: Dictionary = _roster_entry(migrate_id(id))
	if entry.has("mod_id"):
		return str(entry.get("icon_path", ""))
	var runtime := str(entry.get("icon_path", ""))
	if not runtime.is_empty() and ResourceLoader.exists(runtime): return runtime
	var file: String = str(entry.get("icon", ""))
	return ACHIEVEMENT_ART_DIR + file if not file.is_empty() else ""

## The achievement's runtime art, or null when the achievement
## has no authored art. Callers that show achievement rows (the Achievements tab, the unlock popup)
## fall back to AchievementButton's placeholder icon on null; the profile-picture picker only offers
## achievements that return a texture here. Safe for unknown ids (returns null).
func get_icon_texture(id: StringName) -> Texture2D:
	var path: String = _icon_path(id)
	if path.is_empty():
		return null
	if ResourceLoader.exists(path):
		return load(path) as Texture2D
	if path.begins_with("user://") and FileAccess.file_exists(path):
		var image: Image = Image.load_from_file(path)
		if image != null and not image.is_empty():
			return ImageTexture.create_from_image(image)
	return null

## The mini-game an achievement belongs to (one of the GAME_* ids). Entries without an explicit
## `game` field are original Icons & Minions achievements, so they default to GAME_ICONS_TCG.
## Safe for unknown ids (returns GAME_ICONS_TCG).
func game_for(id: StringName) -> StringName:
	return StringName(str(_roster_entry(migrate_id(id)).get("game", GAME_ICONS_TCG)))

## Human-readable label for a mini-game id, used by the Achievements tab's filter tabs and the
## per-row badge. Unknown ids fall back to GAME_ICONS_TCG's label.
func get_game_label(game: StringName) -> String:
	if _mod_labels.has(game):
		return str(_mod_labels[game])
	return str(GAME_LABELS.get(game, GAME_LABELS[GAME_ICONS_TCG]))

## Display order of the mini-game filter tabs, scoped to the games this build ships (so the
## portable Icons TCG standalone reports a single entry and the Achievements tab drops its filter
## bar entirely). Copy, safe to mutate.
func get_game_order() -> Array[StringName]:
	var out: Array[StringName] = []
	for game: StringName in GAME_ORDER:
		if game == GAME_CORE or BuildProfile.is_game_available(game):
			out.append(game)
	for game: StringName in _mod_labels:
		out.append(game)
	return out

## The roster entry with the given id, or an empty dictionary when no such achievement exists.
func _available_game_count() -> int:
	var count := 0
	for game: StringName in GAME_ORDER:
		if game != GAME_CORE and BuildProfile.is_game_available(game): count += 1
	return count

func _qualified_game_wins() -> Array:
	var counts: Array = []
	if BuildProfile.is_game_available(GAME_ICONS_TCG): counts.append(_stats().get_total_campaign_wins())
	if BuildProfile.is_game_available(GAME_ICONS_TD): counts.append(_td_save().get_cleared_count())
	for pair: Array in [[GAME_EMPIRE_ICON, "EmpireIconSaveManager"], [GAME_ICON_ARENA, "IconArenaSaveManager"], [GAME_ICON_BRAWL, "IconBrawlSaveManager"]]:
		var manager := get_node_or_null("/root/" + str(pair[1]))
		if manager != null and BuildProfile.is_game_available(pair[0]): counts.append(manager.get_wins())
	return counts

func _roster_entry(id: StringName) -> Dictionary:
	for entry: Dictionary in _mod_roster:
		if entry["id"] == id:
			return entry
	for entry: Dictionary in ROSTER:
		if entry["id"] == id:
			return entry
	return {}

# ---------------------------------------------------------------------------
# Dev/cheat unlocks (used by the Dev Console's `achieve` command)
# ---------------------------------------------------------------------------

## Force-unlocks the achievement with the given id regardless of whether its condition is met.
## Returns true if it was newly unlocked; false if the id is unknown or it was already unlocked.
## Emits achievement_unlocked (and so an unlock popup) and achievements_changed, and persists, only
## when it newly unlocks.
func force_unlock(id: StringName) -> bool:
	id = migrate_id(id)
	if not _prepare_mutation():
		return false
	var entry: Dictionary = _roster_entry(id)
	if entry.is_empty():
		return false
	if bool(_unlocked.get(str(id), false)):
		return false
	return _commit_unlocks([entry])

## Force-unlocks every still-locked achievement. Returns the number newly unlocked. Emits
## achievement_unlocked for each (so each slides up an unlock popup) and a single achievements_changed,
## persisting once for the whole batch.
func unlock_all() -> int:
	if not _prepare_mutation():
		return 0
	var newly: Array[Dictionary] = []
	# Scoped like check_all(): "unlock everything" means everything this build lists.
	for entry: Dictionary in _scoped_roster():
		if bool(_unlocked.get(str(entry["id"]), false)):
			continue
		newly.append(entry)
	if newly.is_empty():
		return 0
	return newly.size() if _commit_unlocks(newly) else 0

# ---------------------------------------------------------------------------
# Unlock checking
# ---------------------------------------------------------------------------

## Re-evaluates every still-locked achievement's condition and unlocks any that are now met,
## emitting achievement_unlocked for each. Called whenever progress could have advanced:
## loading a gamemode, leaving one after a win/loss, and after buying cards. No-op when no
## profile is active. Persists once for the whole batch.
func check_all() -> void:
	if not _prepare_mutation():
		return
	var newly: Array[Dictionary] = []
	# _scoped_roster(), not ROSTER: a build only checks conditions for the mini-games it ships, so
	# the standalone never evaluates (or pops) an achievement for a game the player cannot reach.
	for entry: Dictionary in _scoped_roster():
		var id: StringName = entry["id"]
		if bool(_unlocked.get(str(id), false)):
			continue
		if _is_condition_met(id):
			newly.append(entry)
	if newly.is_empty():
		return
	_commit_unlocks(newly)

## Evaluates a single achievement's unlock condition against the live stats / collection.
## Every condition is backed by a StatsMgr counter or a CardCollectionMgr query; an unknown id
## falls through to the trailing `return false`.
func _is_condition_met(id: StringName) -> bool:
	var entry: Dictionary = _roster_entry(id)
	if entry.has("mod_id"):
		return int(_mod_progress.get("mod:%s:%s" % [entry.mod_id, entry.event], 0)) >= int(entry.get("target", 1))
	match id:
		&"core_earn_1000", &"core_earn_10000", &"core_earn_100000":
			var target := {"core_earn_1000": 1000, "core_earn_10000": 10000, "core_earn_100000": 100000}
			return get_node("/root/CurrencyMgr").get_gameplay_doubloons() >= int(target[str(id)])
		&"core_two_games", &"core_three_games":
			return _qualified_game_wins().filter(func(wins: int) -> bool: return wins > 0).size() >= (2 if id == &"core_two_games" else 3)
		&"td_endless_25":
			return maxi(_td_save().get_stat("endless_best_wave"), _td_save().get_stat("s26_endless_best_wave")) >= 25
		&"td_victories_25":
			var count := 0
			for value: Variant in _td_save().serialize().get("campaign_wins", {}).values(): count += int(value)
			return count >= 25
		&"icons_101":
			return _stats().get_completed_tutorial_count() >= TUTORIAL_LEVEL_COUNT
		&"oddball":
			return _stats().is_tier_unlocked("odd")
		&"rare_bird":
			return _stats().is_tier_unlocked("rare")
		&"born_to_the_purple":
			return _stats().is_tier_unlocked("exotic")
		&"enter_the_arena":
			return _stats().is_tier_unlocked("tournament")
		&"grand_champion":
			return _stats().get_campaign_wins("tournament") >= 1
		&"first_blood":
			return _stats().get_total_campaign_wins() >= 1
		&"the_100":
			return _stats().get_total_campaign_wins() >= 100
		&"over_9000":
			return _stats().get_total_damage_dealt() >= 9001
		&"card_collector":
			return _all_s25_collected([])
		&"burnanator":
			return _element_inflicted(Constants.ElementType.FIRE) >= 1000
		&"frosty":
			return _element_inflicted(Constants.ElementType.FROST) >= 1000
		&"sparky":
			return _element_inflicted(Constants.ElementType.STORM) >= 1000
		&"aqua_tofana":
			return _element_inflicted(Constants.ElementType.POISON) >= 1000
		&"shredder":
			return _element_inflicted(Constants.ElementType.SHRED) >= 1000
		&"bewitched":
			return _element_inflicted(Constants.ElementType.HEX) >= 1000
		&"the_doctor":
			return _stats().get_total_healing() >= 1000
		&"team_edward":
			return _element_inflicted(Constants.ElementType.SANGUINE) >= 1000
		&"what_a_stunner":
			# stuns_enemy = turns the player kept the opponent's creatures stunned.
			return _stats().get_stuns_enemy() >= 100
		&"five_finger_discount":
			# steals_self = gear steals performed by the player's own creatures.
			return _stats().get_steals_self() >= 100
		&"trash_collector":
			# gear_destroyed_self = pieces the player wrecked out of play: a DISABLE_GEAR, a DISPEL, or
			# gear worn by a creature the player slew. Steals are NOT counted — the card survives.
			return _stats().get_gear_destroyed_self() >= 1000
		&"cant_touch_this":
			# dodges_self = attacks the player's own creatures evaded.
			return _stats().get_dodges_self() >= 100
		&"resistance_is_worthwhile":
			return _stats().get_total_damage_resisted() >= 1000
		&"bring_out_your_dead":
			# Ally resurrections are the player's own raises (Icons + Minions).
			return _stats().get_total_resurrected() >= 500
		&"cannon_fodder":
			return _enemy_slain_of_class(Constants.CardClass.MINION) >= 1000
		&"jango_unchained":
			return _enemy_slain_of_class(Constants.CardClass.ICON) >= 500
		&"supersized":
			# Player-save provenance matters: developer tooling can seed shipped XL resources into
			# the roster, and those must not earn player progression.
			return _decks().has_saved_xl_deck()
		&"potion_master":
			return _gear_equipped_of_subclass("potion") >= 1000
		&"amulet_afficianado":
			return _gear_equipped_of_subclass("amulet") >= 1000
		&"like_a_glove":
			return _gear_equipped_of_subclass("armor") >= 1000
		&"and_my_axe":
			return _gear_equipped_of_subclass("weapon") >= 1000
		&"all_power_to_shields":
			return _gear_equipped_of_subclass("shield") >= 1000
		&"you_cant_win_em_all":
			return _stats().get_total_campaign_losses() >= 1
		&"commoner":
			return _all_s25_collected([Constants.Rarity.COMMON])
		&"odd_one_out":
			return _all_s25_collected([Constants.Rarity.ODD])
		&"cards_rare":
			return _all_s25_collected([Constants.Rarity.RARE])
		&"collector_exotica":
			return _all_s25_collected([Constants.Rarity.EXOTIC])
		&"faction_beat_imperial_legion":
			return _faction_wins(Constants.GuildFaction.IMPERIAL_LEGION) >= FACTION_BEAT_WINS
		&"faction_beat_mages_guild":
			return _faction_wins(Constants.GuildFaction.MAGES_GUILD) >= FACTION_BEAT_WINS
		&"faction_beat_trashfighters":
			return _faction_wins(Constants.GuildFaction.TRASHFIGHTERS) >= FACTION_BEAT_WINS
		&"faction_beat_bards_college":
			return _faction_wins(Constants.GuildFaction.BARDS_COLLEGE) >= FACTION_BEAT_WINS
		&"faction_beat_gourmet_guild":
			return _faction_wins(Constants.GuildFaction.GOURMET_GUILD) >= FACTION_BEAT_WINS
		&"faction_beat_shadow_legion":
			return _faction_wins(Constants.GuildFaction.SHADOW_LEGION) >= FACTION_BEAT_WINS
		&"td_unlock_odd":
			return _td_save().is_rarity_unlocked(1)
		&"td_unlock_rare":
			return _td_save().is_rarity_unlocked(2)
		&"td_unlock_exotic":
			return _td_save().is_rarity_unlocked(3)
		&"td_unlock_endless":
			return _td_save().is_rarity_unlocked(4)
		&"td_nice":
			return maxi(_td_save().get_stat("endless_best_wave"), _td_save().get_stat("s26_endless_best_wave")) >= 69
		&"td_tropical_towers":
			return _td_save().is_season_unlocked(Constants.Season.S26)
		&"td_no_specials":
			return _td_save().get_stat("matches_without_specials") >= 1
		&"td_impatient_defender":
			return _td_save().get_stat("early_waves") >= 100
		&"td_campaign_win":
			return _td_save().get_cleared_count() >= 1
		&"td_three_star_clear":
			return _td_save().get_best_stars() >= 3
		&"td_campaign_three_stars":
			return _td_save().has_campaign_completion(3)
		&"td_veteran_tower":
			return maxi(_td_save().get_stat("best_tower_level"), _td_save().get_stat("best_winning_tower_level")) >= 4
		&"td_icon_breaker":
			return _td_save().get_stat("boss_kills") >= 100
		&"td_prepared_caster":
			return _td_save().get_stat("best_winning_distinct_specials") >= 4
		&"td_concentrated_fire":
			return _td_save().get_stat("max_special_kills") >= 5
		&"empire_campaign_win":
			return _empire_save().get_wins() >= 1
		&"arena_campaign_win":
			return _arena_save().get_wins() >= 1
		&"brawl_campaign_win":
			return _brawl_save().get_wins() >= 1
	var text := str(id)
	for pair: Array in [["empire", "EmpireIconSaveManager"], ["arena", "IconArenaSaveManager"], ["brawl", "IconBrawlSaveManager"]]:
		if not text.begins_with(str(pair[0]) + "_"): continue
		var manager := get_node_or_null("/root/" + str(pair[1]))
		if manager == null: return false
		if text.begins_with(str(pair[0]) + "_victories_"):
			return manager.get_wins() >= text.get_slice("_", 2).to_int()
		if text == str(pair[0]) + "_battles_10":
			return manager.get_wins() + manager.get_losses() >= 10
	return false

## Campaign wins the player has tallied against one faction this profile (GuildFaction enum int →
## count, keyed by StatsMgr.record_campaign_win's opponent_faction). Unknown factions report 0.
func _faction_wins(faction: int) -> int:
	return int(_stats().get_wins_by_faction().get(faction, 0))

## Total elemental effects of one ElementType the player has inflicted on enemies this profile.
func _element_inflicted(element: int) -> int:
	return int(_stats().get_elements_inflicted().get(element, 0))

## Enemy creatures of one CardClass (ICON / MINION) the player has slain this profile.
func _enemy_slain_of_class(card_class: int) -> int:
	return int(_stats().get_enemy_slain_by_class().get(card_class, 0))

## Gear pieces of one subclass the player has equipped this profile. Subclass keys are stored
## lower-cased (see TCGMatchManager.request_equip_gear), so callers pass lower-case names.
func _gear_equipped_of_subclass(subclass: String) -> int:
	return int(_stats().get_gear_equipped_by_subclass().get(subclass, 0))

## True when every Season 25 card matching `rarities` is owned. An empty `rarities` means
## "every rarity". Returns false when the query is empty so an unseeded database never trips
## a collection achievement.
func _all_s25_collected(rarities: Array) -> bool:
	# Untyped Array: the call goes through an untyped /root node, so the typed return can't be
	# assigned straight into an Array[CardDefinition] without a conversion error.
	var cards: Array = _card_db().query([Constants.Season.S25], rarities)
	if cards.is_empty():
		return false
	for card: CardDefinition in cards:
		if not _collection().has_card(card.id):
			return false
	return true

# ---------------------------------------------------------------------------
# Standalone disk persistence (per-profile, independent of save slots)
# ---------------------------------------------------------------------------

func _commit_unlocks(newly: Array) -> bool:
	var owner := str(_profile().get_profile_id())
	if owner != _document_owner: return false
	var candidate := _document.duplicate(true)
	candidate.version = 1
	candidate.unlocked = _unlocked.keys()
	candidate.mod_progress = _mod_progress.duplicate(true)
	for entry: Dictionary in newly:
		if not candidate.unlocked.has(str(entry.id)): candidate.unlocked.append(str(entry.id))
	if ProfileJSON.write(_profile().get_profile_path(ACHIEVEMENTS_FILE), candidate) != OK: return false
	if owner != str(_profile().get_profile_id()) or not _load_from_disk(): return false
	_publish_unlocks(newly, owner)
	return true

func _publish_unlocks(newly: Array, owner: String) -> void:
	if owner != str(_profile().get_profile_id()): return
	for entry: Dictionary in newly:
		if owner != str(_profile().get_profile_id()): return
		achievement_unlocked.emit(StringName(entry.id), entry.title, entry.description)
	if owner == str(_profile().get_profile_id()): achievements_changed.emit()

func _save_to_disk() -> bool:
	if not _profile().has_profile() or _document_owner != str(_profile().get_profile_id()): return false
	var value := _document.duplicate(true)
	value.version = 1
	value.unlocked = _unlocked.keys()
	value.mod_progress = _mod_progress.duplicate(true)
	return ProfileJSON.write(_profile().get_profile_path(ACHIEVEMENTS_FILE), value) == OK

func reload_from_disk() -> void:
	_load_from_disk()

## Read/validate before replacing memory. Unknown IDs and fields stay in the document.
func _load_from_disk() -> bool:
	var owner := str(_profile().get_profile_id()) if _profile().has_profile() else ""
	if _document_owner != owner:
		_document_owner = owner
		_document.clear()
		_unlocked.clear()
		_mod_progress.clear()
	if owner.is_empty(): return false
	if ProfileJSON.recover(_profile().get_profile_dir()) != OK: return false
	var loaded := ProfileJSON.read(_profile().get_profile_path(ACHIEVEMENTS_FILE), {"unlocked": [], "mod_progress": {}})
	if loaded.error != OK: return false
	var value: Dictionary = loaded.data
	if value.has("version") and value.version != 1: return false
	if not value.get("unlocked") is Array: return false
	for id: Variant in value.unlocked:
		if not id is String: return false
	# Unlocks remain readable when a legacy counter is malformed. Mutation still
	# requires _valid_document(), so no migration overwrites the preserved bytes.
	_document = value.duplicate(true)
	_unlocked.clear()
	_mod_progress.clear()
	if value.get("mod_progress", {}) is Dictionary:
		for key: Variant in value.get("mod_progress", {}):
			var count: Variant = value.mod_progress[key]
			if key is String and (count is int or count is float) and is_finite(float(count)) and count == floor(count) and count >= 0 and count <= MAX_MOD_PROGRESS:
				_mod_progress[key] = int(count)
	for raw: String in _document.unlocked: _unlocked[str(migrate_id(StringName(raw)))] = true
	return true
