## Shared console commands route through game-specific handlers; TCG and TD progress stay separate.
class_name DevCheats
extends RefCounted

const TDProfileCheats = preload("res://icons_td/scripts/dev/td_profile_cheats.gd")

## Which mini-game a console is running under. Drives command filtering.
## New games are appended at the END so existing serialized int values never shift.
enum Game { ICONS_MINIONS, ICONS_TD, EMPIRE_ICON, ICON_ARENA, ICON_BRAWL, ICONIC_ELEMENTS }

## Display names, used in "only available in …" messages.
const GAME_NAMES: Dictionary = {
	Game.ICONS_MINIONS: "Icons & Minions",
	Game.ICONS_TD: "IconsTD",
	Game.EMPIRE_ICON: "Empire Icon",
	Game.ICON_ARENA: "Icon Arena",
	Game.ICON_BRAWL: "Icon Brawl",
	Game.ICONIC_ELEMENTS: "Iconic Elements",
}

## Commands available in every mini-game.
const UNIVERSAL_COMMANDS: PackedStringArray = ["help", "ilovemoney", "bighead"]
## Commands available only in Icons & Minions (TCG-only progression/state).
const ICONS_MINIONS_COMMANDS: PackedStringArray = ["cardcollector", "unlock", "achieve", "opensesame", "vampirates26", "curator", "deckmaxxing"]

## Copies of each card granted by `/cardcollector` (and by `/opensesame`).
const CARD_COLLECTOR_COPIES: int = 5
## Doubloons (copper units) handed out by `/opensesame`.
const OPENSESAME_DOUBLOONS: int = 1000000
## Source tag recorded against cards/currency granted from a console.
const SOURCE: String = "dev_console"

## The Big Head cheat's target, referenced by path rather than by class name. See _cmd_bighead().
const HUMANOID_BODY_SHAPE_PATH: String = "res://shared/3d/humanoid_body_shape.gd"
## Campaign tiers `/unlock` accepts. "common" is always unlocked, so it is not a target here.
const UNLOCKABLE_TIERS: PackedStringArray = ["odd", "rare", "exotic", "tournament"]
## Directory of default decks `/opensesame` copies into the player's saved decks (the Exotic group
## holds one of each themed deck — its Tournament twin reuses the names — so this folder grants every
## unique default deck exactly once).
const DEFAULT_DECKS_DIR: String = "res://shared/data/decks/exotic/"

# ---------------------------------------------------------------------------
# Public API
# ---------------------------------------------------------------------------

## True when [command] (lowercased, no leading slash) is allowed under [game].
static func is_available(command: String, game: int) -> bool:
	if game == Game.ICONIC_ELEMENTS:
		return command in ["help", "ilovemoney", "cardcollector", "deckmaxxing", "opensesame", "etg"]
	if command in UNIVERSAL_COMMANDS:
		return true
	if game == Game.ICONS_TD and (command in TDProfileCheats.COMMANDS or command == "curator"): return true
	if command in ICONS_MINIONS_COMMANDS:
		return game == Game.ICONS_MINIONS
	return false

## Runs one command line and returns the output as log lines: an Array of
## `{ "text": String, "level": String }` where level is one of "head" / "info" / "ok" / "error".
## The caller renders each line in its own chrome (the combat log maps levels to event types; the Dev
## Console maps them to its terminal colours). A single leading "/" is stripped if present.
##
## [extra_help] lets a host advertise its own context-only commands (e.g. the in-match `/sandbox`,
## or `/clear`) in the `/help` listing — each entry is a pre-formatted "  /cmd   description" string.
static func run(raw: String, game: int, extra_help: Array = []) -> Array:
	if game == Game.ICONIC_ELEMENTS:
		if not TCGModContext.elements_enabled(game) or not DevTools.is_dev_tools_enabled():
			return [_err("Enable Iconic Elements and Dev Tools first.")]
		var handler := load("res://mods/iconic_elements/scripts/dev_cheats.gd") as GDScript
		return handler.run(raw, extra_help)
	var line: String = raw.strip_edges()
	if line.begins_with("/"):
		line = line.substr(1).strip_edges()
	if line.is_empty():
		return [_err("type a command, e.g. /help")]

	var parts: PackedStringArray = line.split(" ", false)
	var command: String = parts[0].to_lower()
	var args: PackedStringArray = parts.slice(1)

	if game == Game.ICONS_TD and command != "help" and not DevTools.is_button_visible():
		return [_err("Enable Dev Tools first.")]
	if not is_available(command, game):
		# A known Icons & Minions cheat asked for from the wrong mini-game gets a specific message.
		if command in ICONS_MINIONS_COMMANDS:
			return [_err("/%s is only available in %s." % [command, GAME_NAMES[Game.ICONS_MINIONS]])]
		return [_err("unknown command '/%s'. Type /help for the command list." % command)]

	if game == Game.ICONS_TD and command in TDProfileCheats.COMMANDS:
		return TDProfileCheats.run(command, args)
	match command:
		"help":
			return _cmd_help(game, extra_help)
		"ilovemoney":
			return _cmd_ilovemoney(args, game)
		"bighead":
			return _cmd_bighead(args)
		"cardcollector":
			return _cmd_cardcollector()
		"unlock":
			return _cmd_unlock(args)
		"achieve":
			return _cmd_achieve(args)
		"opensesame":
			return _cmd_opensesame()
		"vampirates26":
			return _cmd_vampirates26()
		"curator":
			return _cmd_curator()
		"deckmaxxing":
			return _cmd_deckmaxxing()
	return [_err("unknown command '/%s'." % command)]

# ---------------------------------------------------------------------------
# Commands
# ---------------------------------------------------------------------------

## /help — lists only the commands available under [game], plus any host [extra_help] lines.
static func _cmd_help(game: int, extra_help: Array) -> Array:
	var lines: Array = []
	lines.append(_head("Available commands:"))
	lines.append(_info("  /help                  show this list"))
	lines.append(_info("  /ilovemoney <amount>   add <amount> doubloons to the purse"))
	lines.append(_info("  /bighead [on|off]      toggle Big Head mode (giant heads on MakeHuman-base characters)"))
	if game == Game.ICONS_MINIONS:
		lines.append(_info("  /cardcollector         add 5 copies of every card (unlock all cards)"))
		lines.append(_info("  /unlock <tier>         unlock a Campaign tier: odd | rare | exotic | tournament"))
		lines.append(_info("  /achieve <all | name>  unlock all achievements, or one by id (e.g. first_blood)"))
		lines.append(_info("  /opensesame            unlock everything (tiers, S26 + S27, cards, doubloons, decks, achievements, banners)"))
		lines.append(_info("  /curator               unlock all concept art and card-art skins"))
		lines.append(_info("  /deckmaxxing           unlock all S25 cards and save every Exotic deck to the deck editor"))
		if not Constants.S26_RELEASED:
			lines.append(_info("  /vampirates26          reveal the unreleased Season 26 (Vampirates) and nothing else"))
	if game == Game.ICONS_TD:
		for entry: String in TDProfileCheats.help(): lines.append(_info(entry))
		lines.append(_info("  /curator                   unlock shared concept art and card skins"))
	for entry: Variant in extra_help:
		lines.append(_info(str(entry)))
	return lines

## /ilovemoney <amount> — add <amount> doubloons (in copper units) to the purse.
static func _cmd_ilovemoney(args: PackedStringArray, game: int = Game.ICONS_MINIONS) -> Array:
	if args.is_empty():
		return [_err("usage: /ilovemoney <amount>")]
	if not args[0].is_valid_int():
		return [_err("'%s' is not a whole number." % args[0])]
	var amount: int = args[0].to_int()
	CurrencyMgr.add_doubloons(amount, "Developer cheat /ilovemoney", str(preload("res://shared/util/game_currency.gd").for_context(game).game_id))
	var d: Dictionary = CurrencyMgr.get_doubloons_display()
	return [_ok("added %d doubloons. Balance: %d (%dg %ds %dc)." % [
		amount, CurrencyMgr.get_doubloons_raw(), d["gold"], d["silver"], d["copper"]])]

## /bighead [on|off] — toggle the global Big Head cheat. With no argument it flips the current state.
## Drives HumanoidBodyShape.set_big_head_cheat(), which re-drives every live MakeHuman-base character so
## the overworld + all 3D mini-games get giant heads at once. Available in every game (universal).
static func _cmd_bighead(args: PackedStringArray) -> Array:
	# HumanoidBodyShape is loaded by PATH, not named: it drives Skeleton3D, and DevCheats is reachable
	# from the Icons TCG boot path, whose standalone runs on a disable_3d engine template where
	# resolving that class at parse time is a boot failure (see BuildProfile.has_3d). The cheat has
	# nothing to act on there — the card game renders no rigged character.
	var shape: GDScript = load(HUMANOID_BODY_SHAPE_PATH) as GDScript if BuildProfile.has_3d() else null
	if shape == null:
		return [_err("/bighead needs the 3D character system, which this build does not ship.")]
	var on: bool
	if args.is_empty():
		on = not shape.big_head_cheat
	else:
		var a: String = args[0].to_lower()
		if a in ["on", "1", "true", "yes"]:
			on = true
		elif a in ["off", "0", "false", "no"]:
			on = false
		else:
			return [_err("usage: /bighead [on|off]")]
	shape.set_big_head_cheat(on)
	return [_ok("Big Head mode %s." % ("ON — MakeHuman-base characters now have giant heads" if on else "OFF"))]


## /cardcollector — add 5 copies of every card to the collection, unlocking all cards.
static func _cmd_cardcollector() -> Array:
	var granted: int = CardCollectionMgr.grant_all_cards(CARD_COLLECTOR_COPIES, SOURCE)
	return [_ok("unlocked all cards: granted %d copies each of %d cards." % [CARD_COLLECTOR_COPIES, granted])]

## /unlock <tier> — unlock a Campaign bounty tier (odd | rare | exotic | tournament).
static func _cmd_unlock(args: PackedStringArray) -> Array:
	if args.is_empty():
		return [_err("usage: /unlock <%s>" % " | ".join(UNLOCKABLE_TIERS))]
	var tier: String = args[0].to_lower()
	if tier not in UNLOCKABLE_TIERS:
		return [_err("'%s' is not an unlockable tier. Choose: %s." % [tier, ", ".join(UNLOCKABLE_TIERS)])]
	var stats: Node = _node("StatsMgr")
	if stats == null:
		return [_err("StatsMgr unavailable.")]
	stats.unlock_campaign_tier(tier)
	return [_ok("unlocked the %s Campaign bounty tier." % tier.capitalize())]

## /achieve <all | name> — unlock every achievement, or the single achievement with the given id.
static func _cmd_achieve(args: PackedStringArray) -> Array:
	if args.is_empty():
		return [_err("usage: /achieve <all | achievement_name>")]
	var mgr: Node = _node("AchievementMgr")
	if mgr == null:
		return [_err("AchievementMgr unavailable.")]
	var target: String = args[0].to_lower()
	if target == "all":
		var count: int = mgr.unlock_all()
		if count > 0:
			return [_ok("unlocked %d achievement%s." % [count, "" if count == 1 else "s"])]
		return [_ok("every achievement was already unlocked.")]
	var id: StringName = StringName(target)
	if mgr.force_unlock(id):
		return [_ok("unlocked the '%s' achievement." % target)]
	if mgr.has_achievement(id):
		return [_err("the '%s' achievement is already unlocked." % target)]
	return [_err("'%s' is not a known achievement id (e.g. first_blood). Type /help for usage." % target)]

## /opensesame — unlock everything: every S25 Campaign bounty tier, the whole S26 bounty board, the
## unreleased Season 27, 5 copies of every card, 1,000,000 doubloons, the default decks, every
## achievement, every banner.
##
## This is the ONLY route to Season 27. S27 has no in-play unlock path — until this runs its cards
## are absent from the shop, its guilds are absent from every filter bar, and its bounty board page
## does not exist. S26 opens here too, short-circuiting the requirement that normally opens it
## (clear the S25 board through the Tournament tier — 25 Exotic wins).
static func _cmd_opensesame() -> Array:
	var stats: Node = _node("StatsMgr")
	var achievements: Node = _node("AchievementMgr")
	var profile: Node = _node("ProfileMgr")
	if stats == null or achievements == null or profile == null:
		return [_err("a required manager is unavailable.")]
	# Reveal Season 26's board ahead of the Tournament-tier win requirement that normally opens it,
	# and reveal the unreleased Season 27 — before clearing tiers, so the shop announcer below sees
	# both seasons as reachable. Each is skipped when this BINARY did not export the season: the
	# profile flag would be set on content that is not in the pack, and the summary line below would
	# claim an unlock the player can never see (StatsMgr.is_season_unlocked vetoes it).
	var seasons_revealed: PackedStringArray = PackedStringArray()
	if BuildProfile.ships_season(Constants.Season.S26):
		stats.unlock_s26_campaign()
		seasons_revealed.append("S26")
	if BuildProfile.ships_season(Constants.Season.S27):
		stats.unlock_s27()
		seasons_revealed.append("Season 27")
	# Then clear every tier on EVERY season's board. Each season runs its own track now, so looping
	# the tiers alone would have opened the S26/S27 boards at Common and called that "everything".
	for season: int in stats.CAMPAIGN_SEASONS:
		for tier: String in UNLOCKABLE_TIERS:
			stats.unlock_campaign_tier(tier, season)
	var granted: int = CardCollectionMgr.grant_all_cards(CARD_COLLECTOR_COPIES, SOURCE)
	CurrencyMgr.add_doubloons(OPENSESAME_DOUBLOONS, "Developer cheat /opensesame", "icons_and_minions")
	var decks_added: int = _grant_default_decks()
	var achievements_unlocked: int = achievements.unlock_all()
	var banners_unlocked: int = profile.unlock_all_banners()
	# Announce the shop cards the just-unlocked rarities opened for purchase.
	stats.check_shop_card_unlocks()
	var d: Dictionary = CurrencyMgr.get_doubloons_display()
	# The season clause names only what this build could actually reveal, so the summary never
	# advertises a season that was never exported.
	var season_note: String = ("all Campaign tiers (%s)" % ", ".join(seasons_revealed)) \
		if not seasons_revealed.is_empty() else "all S25 Campaign tiers"
	return [_ok("unlocked everything: %s, %d copies each of %d cards, %d default decks, %d achievements, %d banners, +%d doubloons. Balance: %d (%dg %ds %dc)." % [
		season_note, CARD_COLLECTOR_COPIES, granted, decks_added, achievements_unlocked, banners_unlocked, OPENSESAME_DOUBLOONS,
		CurrencyMgr.get_doubloons_raw(), d["gold"], d["silver"], d["copper"]])]

## /vampirates26 — reveal Season 26 (Vampirates) and nothing else.
##
## S26 is unreleased while Constants.S26_RELEASED is false: its card art is 22% complete, so the
## season is hidden from the shop, the guild filters, the bounty board and every roster/bracket
## season list, and clearing the S25 board to the Tournament tier does NOT open it. This command is
## the authoring/balance-testing way in, and the narrow counterpart to `/opensesame` — it unlocks
## the season and grants nothing: no cards, no doubloons, no tiers beyond the board's own Common
## start, so S26 can be played and balanced from a realistic progression state.
##
## Once Constants.S26_RELEASED flips true this command becomes redundant (the season opens by
## playing) but stays harmless: it degrades to the same shortcut `/opensesame` already applies.
static func _cmd_vampirates26() -> Array:
	var stats: Node = _node("StatsMgr")
	if stats == null:
		return [_err("StatsMgr is unavailable.")]
	# Refused rather than silently no-oping: in a build exported without Season 26 the cards, art and
	# decks are not in the pack at all, so setting the profile flag would unlock a season that has
	# nothing behind it (StatsMgr.is_season_unlocked keeps it hidden regardless).
	if not BuildProfile.ships_season(Constants.Season.S26):
		return [_err("This build does not ship Season 26 — there is no S26 content in it to reveal.")]
	if stats.is_s26_campaign_unlocked():
		return [_err("Season 26 is already unlocked on this profile.")]
	stats.unlock_s26_campaign()
	# Announce any S26 shop cards the reveal just made purchasable, matching /opensesame's behaviour.
	stats.check_shop_card_unlocks()
	return [_ok("Season 26 (Vampirates) revealed. Its bounty board starts at Common and is worked up on its own track. Note: S26 card art is incomplete — cards without art render as guild-coloured placeholders.")]

## Copies every default deck (the Exotic group) into the player's saved decks. Each deck is duplicated
## before being handed to DeckMgr — never the shared on-disk resource. Returns the number added.
## /curator — unlock every gallery collectable AND every earned-only card-art skin.
##
## Both ride StatsMgr's single collectable pool (see StatsMgr.locked_collectables), so this walks
## that pool rather than the ConceptArtLibrary and the skin registry separately — a new reward kind
## added to the pool is picked up here for free, and "already unlocked" stays StatsMgr's call.
##
## The narrow ART counterpart to /opensesame: it grants no cards, no tiers and no currency, so a
## profile can browse the whole gallery and every skin from an otherwise untouched progression.
static func _cmd_curator() -> Array:
	var stats: Node = _node("StatsMgr")
	if stats == null:
		return [_err("StatsMgr is unavailable.")]
	var art: int = 0
	var skins: int = 0
	# locked_collectables() returns a snapshot, so unlocking as we walk it is safe.
	for entry: String in stats.locked_collectables():
		if not stats.unlock_collectable(entry):
			continue
		if entry.begins_with(stats.SKIN_COLLECTABLE_PREFIX):
			skins += 1
		else:
			art += 1
	if art == 0 and skins == 0:
		return [_ok("nothing left to unlock — every collectable and skin is already yours.")]
	return [_ok("curator: unlocked %d gallery collectable(s) and %d card-art skin(s)." % [art, skins])]

## /deckmaxxing — unlock every SEASON 25 card and save all 18 Exotic decks into the deck editor.
##
## Deliberately narrower than /cardcollector: it stops at S25, so a profile set up this way still
## shows the real season gating (S26 hidden while unreleased, S27 absent from the build) while
## holding everything the shipped season can build. That makes it the deck-building and balance
## command, where an S26 card turning up in the editor would be a bug rather than a convenience.
static func _cmd_deckmaxxing() -> Array:
	var granted: int = CardCollectionMgr.grant_cards_for_season(
		Constants.Season.S25, CARD_COLLECTOR_COPIES, SOURCE)
	var decks_added: int = _grant_default_decks()
	return [_ok("deckmaxxing: %d copies each of %d S25 cards, and %d Exotic deck(s) saved to the deck editor." % [
		CARD_COLLECTOR_COPIES, granted, decks_added])]

static func _grant_default_decks() -> int:
	# ResourceLibrary rather than a bare .tres filter: exported builds list these as
	# `<name>.tres.remap`, so the filter matched nothing and the cheat granted zero decks.
	var added: int = 0
	for path: String in ResourceLibrary.list_resource_paths(DEFAULT_DECKS_DIR):
		var deck: DeckDefinition = load(path) as DeckDefinition
		if deck == null:
			continue
		var copy: DeckDefinition = DeckDefinition.new()
		copy.deck_name = deck.deck_name
		copy.card_ids = deck.card_ids.duplicate()
		DeckMgr.save_deck(copy)
		added += 1
	return added

# ---------------------------------------------------------------------------
# Internal — line builders + autoload access
# ---------------------------------------------------------------------------

static func _head(text: String) -> Dictionary:
	return {"text": text, "level": "head"}

static func _info(text: String) -> Dictionary:
	return {"text": text, "level": "info"}

static func _ok(text: String) -> Dictionary:
	return {"text": text, "level": "ok"}

static func _err(text: String) -> Dictionary:
	return {"text": text, "level": "error"}

## Resolves an autoload by name through the scene tree root. Used for StatsMgr / AchievementMgr /
## ProfileMgr, whose autoload-cluster cyclic dependency makes their compile-time global identifiers
## resolve unreliably from a shared script (see ProfileBar::_profile / profile_manager.gd for the
## full rationale). CurrencyMgr / CardCollectionMgr / DeckMgr resolve cleanly as globals, so those
## are referenced directly above.
static func _node(autoload_name: String) -> Node:
	var loop: MainLoop = Engine.get_main_loop()
	if loop is SceneTree:
		return (loop as SceneTree).root.get_node_or_null("/root/" + autoload_name)
	return null
