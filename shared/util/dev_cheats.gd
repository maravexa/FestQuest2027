## DevCheats — the shared, slash-command cheat processor used by every mini-game's in-match
## combat-log console AND by the title-screen Dev Console (the ">_" overlay). It owns the cheat
## registry, runs each cheat against the live autoloads, and — crucially — filters which cheats are
## available by which mini-game is asking.
##
## Availability:
##   - `/help` and `/ilovemoney` work in ALL three mini-games (Icons & Minions, IconsTD, Empire Icon).
##   - The rest (`/cardcollector`, `/unlock`, `/achieve`, `/opensesame`) are Icons & Minions only —
##     they manipulate TCG-only progression (Campaign bounty tiers, the card collection, achievements,
##     profile banners) that the other two mini-games don't have.
##   - `/help` lists ONLY the commands available under the asking game.
##
## Slash convention: every cheat starts with a leading "/" so a console (the combat log) can tell a
## chat message apart from a dev command. `run()` tolerates the slash being present or absent so the
## dedicated Dev Console can pass input through unchanged.
##
## Reusable, stateless helper (all commands act on autoloads): call the static API directly,
## `DevCheats.run("/ilovemoney 500", DevCheats.Game.ICONS_TD)`.
class_name DevCheats
extends RefCounted

## Which mini-game a console is running under. Drives command filtering.
## New games are appended at the END so existing serialized int values never shift.
enum Game { ICONS_MINIONS, ICONS_TD, EMPIRE_ICON, ICON_ARENA, ICON_BRAWL }

## Display names, used in "only available in …" messages.
const GAME_NAMES: Dictionary = {
	Game.ICONS_MINIONS: "Icons & Minions",
	Game.ICONS_TD: "IconsTD",
	Game.EMPIRE_ICON: "Empire Icon",
	Game.ICON_ARENA: "Icon Arena",
	Game.ICON_BRAWL: "Icon Brawl",
}

## Commands available in every mini-game.
const UNIVERSAL_COMMANDS: PackedStringArray = ["help", "ilovemoney", "bighead"]
## Commands available only in Icons & Minions (TCG-only progression/state).
const ICONS_MINIONS_COMMANDS: PackedStringArray = ["cardcollector", "unlock", "achieve", "opensesame", "vampirates26"]

## Copies of each card granted by `/cardcollector` (and by `/opensesame`).
const CARD_COLLECTOR_COPIES: int = 5
## Doubloons (copper units) handed out by `/opensesame`.
const OPENSESAME_DOUBLOONS: int = 1000000
## Source tag recorded against cards/currency granted from a console.
const SOURCE: String = "dev_console"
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
	if command in UNIVERSAL_COMMANDS:
		return true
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
	var line: String = raw.strip_edges()
	if line.begins_with("/"):
		line = line.substr(1).strip_edges()
	if line.is_empty():
		return [_err("type a command, e.g. /help")]

	var parts: PackedStringArray = line.split(" ", false)
	var command: String = parts[0].to_lower()
	var args: PackedStringArray = parts.slice(1)

	if not is_available(command, game):
		# A known Icons & Minions cheat asked for from the wrong mini-game gets a specific message.
		if command in ICONS_MINIONS_COMMANDS:
			return [_err("/%s is only available in %s." % [command, GAME_NAMES[Game.ICONS_MINIONS]])]
		return [_err("unknown command '/%s'. Type /help for the command list." % command)]

	match command:
		"help":
			return _cmd_help(game, extra_help)
		"ilovemoney":
			return _cmd_ilovemoney(args)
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
		if not Constants.S26_RELEASED:
			lines.append(_info("  /vampirates26          reveal the unreleased Season 26 (Vampirates) and nothing else"))
	for entry: Variant in extra_help:
		lines.append(_info(str(entry)))
	return lines

## /ilovemoney <amount> — add <amount> doubloons (in copper units) to the purse.
static func _cmd_ilovemoney(args: PackedStringArray) -> Array:
	if args.is_empty():
		return [_err("usage: /ilovemoney <amount>")]
	if not args[0].is_valid_int():
		return [_err("'%s' is not a whole number." % args[0])]
	var amount: int = args[0].to_int()
	CurrencyMgr.add_doubloons(amount)
	var d: Dictionary = CurrencyMgr.get_doubloons_display()
	return [_ok("added %d doubloons. Balance: %d (%dg %ds %dc)." % [
		amount, CurrencyMgr.get_doubloons_raw(), d["gold"], d["silver"], d["copper"]])]

## /bighead [on|off] — toggle the global Big Head cheat. With no argument it flips the current state.
## Drives HumanoidBodyShape.set_big_head_cheat(), which re-drives every live MakeHuman-base character so
## the overworld + all 3D mini-games get giant heads at once. Available in every game (universal).
static func _cmd_bighead(args: PackedStringArray) -> Array:
	var on: bool
	if args.is_empty():
		on = not HumanoidBodyShape.big_head_cheat
	else:
		var a: String = args[0].to_lower()
		if a in ["on", "1", "true", "yes"]:
			on = true
		elif a in ["off", "0", "false", "no"]:
			on = false
		else:
			return [_err("usage: /bighead [on|off]")]
	HumanoidBodyShape.set_big_head_cheat(on)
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
	# both seasons as reachable.
	stats.unlock_s26_campaign()
	stats.unlock_s27()
	# Then clear every tier on EVERY season's board. Each season runs its own track now, so looping
	# the tiers alone would have opened the S26/S27 boards at Common and called that "everything".
	for season: int in stats.CAMPAIGN_SEASONS:
		for tier: String in UNLOCKABLE_TIERS:
			stats.unlock_campaign_tier(tier, season)
	var granted: int = CardCollectionMgr.grant_all_cards(CARD_COLLECTOR_COPIES, SOURCE)
	CurrencyMgr.add_doubloons(OPENSESAME_DOUBLOONS)
	var decks_added: int = _grant_default_decks()
	var achievements_unlocked: int = achievements.unlock_all()
	var banners_unlocked: int = profile.unlock_all_banners()
	# Announce the shop cards the just-unlocked rarities opened for purchase.
	stats.check_shop_card_unlocks()
	var d: Dictionary = CurrencyMgr.get_doubloons_display()
	return [_ok("unlocked everything: all S25 + S26 Campaign tiers, Season 27, %d copies each of %d cards, %d default decks, %d achievements, %d banners, +%d doubloons. Balance: %d (%dg %ds %dc)." % [
		CARD_COLLECTOR_COPIES, granted, decks_added, achievements_unlocked, banners_unlocked, OPENSESAME_DOUBLOONS,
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
	if stats.is_s26_campaign_unlocked():
		return [_err("Season 26 is already unlocked on this profile.")]
	stats.unlock_s26_campaign()
	# Announce any S26 shop cards the reveal just made purchasable, matching /opensesame's behaviour.
	stats.check_shop_card_unlocks()
	return [_ok("Season 26 (Vampirates) revealed. Its bounty board starts at Common and is worked up on its own track. Note: S26 card art is incomplete — cards without art render as guild-coloured placeholders.")]

## Copies every default deck (the Exotic group) into the player's saved decks. Each deck is duplicated
## before being handed to DeckMgr — never the shared on-disk resource. Returns the number added.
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
