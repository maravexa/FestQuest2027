## TD-scoped profile commands, shared by the title console and in-match console.
extends RefCounted
const Opponents = preload("res://icons_td/scripts/data/td_opponent_catalog.gd")
const COMMANDS: PackedStringArray = ["cardcollector", "unlock", "achieve", "opensesame", "deckmaxxing", "tdprogress", "tdopponents"]
const TIERS: PackedStringArray = ["common", "odd", "rare", "exotic", "endless"]

static func help() -> Array:
	return ["  /cardcollector              grant five copies of S25 and playable Redfang cards",
		"  /unlock odd|rare|exotic|endless|s26  unlock a TD rarity tier",
		"  /achieve all|td_id           unlock TD achievements only",
		"  /deckmaxxing                grant TD cards and save available pillar loadouts",
		"  /opensesame                 TD unlocks, loadouts, achievements and doubloons",
		"  /tdprogress tier wins stars set TD test progress (persistent)",
		"  /tdopponents [guild prefix] list TD commanders and deck identities"]

static func run(command: String, args: PackedStringArray) -> Array:
	if not DevTools.is_button_visible(): return _out("Enable Dev Tools first.", false)
	if command == "tdopponents":
		if args.size() > 1 or (args.size() == 1 and not Opponents.PILLARS.has(args[0])): return _out("Usage: /tdopponents [il|mg|bc|gg|sl|tf|ra]", false)
		var lines: Array = []
		for id: StringName in Opponents.ids() + Opponents.ids(Constants.Season.S26):
			if args.is_empty() or str(id).begins_with(args[0] + "_") or (args[0] == "ra" and str(id).begins_with("s26_ra_")):
				var deck: Dictionary = Opponents.describe(id)
				lines.append({"text": "%s — %s: %s" % [id, deck.name, deck.description], "level": "info"})
		return lines
	if not ProfileMgr.has_profile(): return _out("Create or select a profile first.", false)
	match command:
		"cardcollector":
			if not args.is_empty(): return _out("Usage: /cardcollector", false)
			return _out("Granted five copies of %d TD cards." % _grant_cards())
		"unlock":
			if args.size() == 1 and args[0] == "s26":
				var ok: bool = IconsTDSaveManager.dev_unlock_season26()
				return _out("TD Season 26 unlocked." if ok else "Season 26 is unavailable in this build.", ok)
			if args.size() != 1 or args[0] not in TIERS: return _out("Usage: /unlock odd|rare|exotic|endless|s26", false)
			var ok: bool = IconsTDSaveManager.dev_unlock_tier(IconsTDSaveManager.BUILT_IN_IDS[TIERS.find(args[0])])
			return _out("TD tier unlocked." if ok else IconsTDSaveManager.get_last_error(), ok)
		"tdprogress":
			if args.size() != 3 or args[0] not in TIERS.slice(0, 4) or not args[1].is_valid_int() or not args[2].is_valid_int(): return _out("Usage: /tdprogress common|odd|rare|exotic <wins 0..1000000> <stars 0..3>", false)
			if int(args[1]) < 0 or int(args[1]) > 1000000 or int(args[2]) < 0 or int(args[2]) > 3: return _out("Wins must be 0..1000000 and stars 0..3.", false)
			var ok: bool = IconsTDSaveManager.dev_set_progress(IconsTDSaveManager.CAMPAIGN_IDS[TIERS.find(args[0])], int(args[1]), int(args[2]))
			return _out("TD test progress saved." if ok else IconsTDSaveManager.get_last_error(), ok)
		"achieve":
			if args.size() != 1: return _out("Usage: /achieve all|td_achievement_id", false)
			if args[0] != "all" and (not AchievementMgr.has_achievement(StringName(args[0])) or AchievementMgr.game_for(StringName(args[0])) != &"icons_td"): return _out("Choose a TD achievement ID.", false)
			var count: int = 0
			for entry: Dictionary in AchievementMgr.get_roster():
				if entry.get("game", &"") == &"icons_td" and (args[0] == "all" or str(entry.id) == args[0]):
					if AchievementMgr.force_unlock(entry.id): count += 1
			return _out("Unlocked %d TD achievements." % count)
		"deckmaxxing", "opensesame":
			if not args.is_empty(): return _out("Usage: /" + command, false)
			_grant_cards()
			if command == "opensesame": IconsTDSaveManager.dev_unlock_season26()
			var saved: int = 0
			for pillars: Array in Opponents.PILLARS.values():
				for pillar: String in pillars:
					if pillar.begins_with("s26/") and not IconsTDSaveManager.is_season_unlocked(Constants.Season.S26): continue
					var source: DeckDefinition = load(Opponents.pillar_path(pillar))
					var roster: Dictionary = TDRosterPolicy.normalize(source.card_ids)
					if not IconsTDSaveManager.save_named_deck("DEV: " + source.deck_name, roster.card_ids): return _out(IconsTDSaveManager.get_last_error(), false)
					saved += 1
			if command == "opensesame":
				if not IconsTDSaveManager.dev_unlock_tier(IconsTDSaveManager.ENDLESS_ID): return _out(IconsTDSaveManager.get_last_error(), false)
				if IconsTDSaveManager.is_season_unlocked(Constants.Season.S26):
					IconsTDSaveManager.dev_unlock_tier(TDCampaignCatalog.S26_IDS[4])
				CurrencyMgr.add_doubloons(1000000, "Developer cheat", "icons_td")
				run("achieve", PackedStringArray(["all"]))
			return _out("Saved %d TD pillar loadouts%s." % [saved, "; unlocked TD tiers, achievements and doubloons" if command == "opensesame" else ""])
	return _out("Unknown TD profile command.", false)

static func _out(message: String, ok: bool = true) -> Array:
	return [{"text": message, "level": "ok" if ok else "error"}]

static func _grant_cards() -> int:
	var count: int = CardCollectionMgr.grant_cards_for_season(Constants.Season.S25, 5, "dev_console")
	for card: CardDefinition in CardDatabase.query([Constants.Season.S26], [], &""):
		if not TDRosterPolicy.supports(card): continue
		for copy: int in maxi(0, 5 - CardCollectionMgr.get_owned_count(card.id)):
			CardCollectionMgr.add_card(card.id, "dev_console")
		count += 1
	return count
