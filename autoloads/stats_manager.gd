## StatsMgr — per-profile gameplay statistics for Icons & Minions.
## Tracks Campaign wins by rarity tier and owns the tier-unlock gating consumed by the
## Campaign menu. Persists to user://profiles/<id>/stats.json immediately on every
## change so it survives restarts independent of save slots — mirroring how
## CurrencyMgr/CardCollectionMgr persist. SaveManager also serializes it into save slots.
##
## Registered as an autoload AFTER ProfileMgr so it can resolve the active profile path
## in its own _ready().
extends Node

const ProfileJSON = preload("res://shared/util/profile_json.gd")

signal stats_changed

## Emitted when a newly-unlocked Campaign bounty rarity opens a batch of cards for purchase in the
## Icons TCG shop, carrying the count of cards it added. The in-game unlock popup listens for this to
## announce "[N] New Cards Unlocked in Shop". See check_shop_card_unlocks.
signal shop_cards_unlocked(count: int)

## Emitted when a concept-art collectable is won from the slot machine, carrying its `res://` path.
## The gallery listens so a tab left open un-greys the item without a reopen.
signal collectable_unlocked(art_path: String)

## Standalone per-profile persistence file name (resolved against the active profile dir).
const STATS_FILE: String = "stats.json"

## Campaign bounty tiers whose unlock opens a rarity of cards for purchase in the Icons TCG shop, in
## unlock order. "common" is always unlocked, so on Season 25 it only consumes the announce seed on
## the very first check — but on a LATER season it is a real batch (that season's Commons arrive the
## moment its board opens), which is why _shop_unlock_card_count maps it to Rarity.COMMON rather
## than to nothing. "tournament" is not a card rarity, so it is omitted.
## Used by check_shop_card_unlocks, once per (season, tier).
const SHOP_CARD_TIERS: Array[String] = ["common", "odd", "rare", "exotic"]

## Nesting depth of open save batches (see begin_batch). While > 0 every _save_to_disk() records
## that a write is owed instead of performing one; end_batch() pays the debt exactly once.
var _batch_depth: int = 0
## True when a _save_to_disk() was suppressed by an open batch, so end_batch knows a write is owed.
## A batch that records nothing writes nothing.
var _batch_dirty: bool = false

## Shop-card tiers already announced via shop_cards_unlocked this run, stored as a set keyed by the
## season-scoped tier key (_tier_key), so S25's Rares and S26's Rares announce independently.
## In-memory only: each launch the first check_shop_card_unlocks seeds it from the already-unlocked
## rarities silently, so a returning profile's shop never replays a flurry of popups.
var _announced_shop_tiers: Dictionary = {}
## False until the first check_shop_card_unlocks adopts the current unlock state silently (mirrors
## ProfileMgr's banner announce seed), so previously-earned rarities never replay as popups on launch.
var _shop_unlock_seeded: bool = false

## Campaign tier-unlock prerequisites: tier_id → {tier: prerequisite_tier_id, wins: count}.
## "common" has no entry — it is always unlocked.
##   Odd        ← win 5 Common bounties
##   Rare       ← win 10 Odd bounties
##   Exotic     ← win 15 Rare bounties
##   Tournament ← win 25 Exotic bounties
## The seasons that run a Campaign bounty board. Each keeps its OWN copy of the tier track (see
## _tier_key), so a player starts every season's board at Common and works up through it again.
## S27 is listed so its board behaves like the others the moment the season is revealed.
const CAMPAIGN_SEASONS: Array[int] = [
	Constants.Season.S25, Constants.Season.S26, Constants.Season.S27,
]

const TIER_PREREQS: Dictionary = {
	"odd": {"tier": "common", "wins": 5},
	"rare": {"tier": "odd", "wins": 10},
	"exotic": {"tier": "rare", "wins": 15},
	"tournament": {"tier": "exotic", "wins": 25},
	# The S25 XL bounty board (DeckXL mode) runs the same ladder on its own "xl_"-prefixed
	# tier ids, with every win requirement DOUBLED — the mode doubles the decks, so it
	# doubles the track. XL Common has no entry: like Common, it is always unlocked.
	"xl_odd": {"tier": "xl_common", "wins": 10},
	"xl_rare": {"tier": "xl_odd", "wins": 20},
	"xl_exotic": {"tier": "xl_rare", "wins": 30},
	"xl_tournament": {"tier": "xl_exotic", "wins": 50},
}

## Campaign wins keyed by SEASON-SCOPED tier key — see _tier_key. Season 25 uses the bare tier_id
## ("common" / "odd" / …) exactly as it always has, so existing saves load unmodified; later seasons
## are namespaced ("s26:common"). Every season therefore runs its own independent unlock track.
var _campaign_wins: Dictionary = {}

## Campaign losses keyed by tier_id, mirroring _campaign_wins. A loss is recorded when a
## Campaign match ends in defeat or is forfeited (quit mid-match). Does not gate tier unlocks.
var _campaign_losses: Dictionary = {}

## Season 26 cheat-unlock flag, set by the Dev Console's `vampirates26` / `opensesame`. Persisted to
## disk and serialized into save slots like the rest of the campaign progress.
##
## Its weight depends on Constants.S26_RELEASED (see is_s26_campaign_unlocked): once S26 ships this
## is merely a shortcut past the 25-Exotic-win requirement, but while S26 is unreleased it is the
## ONLY path to the season.
var _s26_campaign_unlocked: bool = false

## Season 27 unlock flag. S27 has NO in-play unlock path at all — it is unreleased content, hidden
## from the shop, the guild filters, the bounty board and every roster/bracket season list until
## the Dev Console's `opensesame` cheat flips this (see unlock_s27). Persisted alongside the S26
## flag so a cheated profile keeps its access across restarts.
var _s27_unlocked: bool = false

## Cards whose SHOP UNLOCK the player has bought outright, as a set { card_id_string: true }.
##
## A third route into the shop alongside the two that already existed (owning a copy, or the bounty
## track opening a whole rarity). It exists for Exotic Icons, which the bounty track deliberately
## never opens wholesale — before this the only way to make one purchasable was to win a copy in the
## slot machine, so a player with the doubloons and no luck had no path at all. Paying
## Constants.EXOTIC_ICON_UNLOCK_COST makes that ONE card purchasable at its normal price; it does
## not grant a copy.
##
## Keyed by card id rather than rarity so it stays a per-card record, and stored per profile in
## stats.json alongside the tier unlocks it complements.
var _purchased_card_unlocks: Dictionary = {}
var _storage_scope := ""
var _storage_revision := -1

## Concept-art collectables the player has won, as a set { art_res_path: true }.
##
## Collectables are the gallery's art items (ConceptArtLibrary), won from the campaign slot
## machine. The gallery shows every item always — locked ones greyed and unopenable — so this set
## is what turns one on. Keyed by the art's full `res://` path, which is ConceptArtLibrary's only
## stable identity (titles repeat across guild sections, and indices shift whenever art is added).
## Stored per profile in stats.json beside the other unlock records.
var _unlocked_collectables: Dictionary = {}

## Campaign wins/losses keyed by the opponent's GuildFaction (enum int) — the data behind the
## faction heatmaps on the Stats screen. Counted only when the opponent faction is known.
var _wins_by_faction: Dictionary = {}
var _losses_by_faction: Dictionary = {}

## Cumulative combat damage keyed by ElementType (enum int). "Dealt" is damage the player's
## creatures inflicted; "taken" is damage the opponent inflicted on the player's side. The
## per-element totals sum to the headline damage figures shown on the Stats screen.
var _damage_dealt_by_element: Dictionary = {}
var _damage_taken_by_element: Dictionary = {}

## Creatures slain, split by side and broken down two ways. "Enemy" creatures are opponent-
## controlled creatures that fell (the player's kills); "ally" creatures are player-controlled
## creatures that fell (the player's losses). Each side is tallied both by Rarity (enum int) and
## by CardClass (enum int — only ICON / MINION are counted). Gear/Special never die as creatures.
var _enemy_slain_by_rarity: Dictionary = {}
var _enemy_slain_by_class: Dictionary = {}
var _ally_slain_by_rarity: Dictionary = {}
var _ally_slain_by_class: Dictionary = {}

## Win-streak tracking. _current_win_streak resets to 0 on any loss; _longest_win_streak is the
## high-water mark across the profile's lifetime.
var _current_win_streak: int = 0
var _longest_win_streak: int = 0

## Total tournaments won — one per tournament bracket half fully cleared.
var _tournaments_won: int = 0

## Total lifetime HP healed onto the player's own creatures.
var _total_healing: int = 0

## Elemental effects (element stacks) applied, keyed by ElementType (enum int). "Inflicted" lands
## on enemy creatures; "taken" lands on the player's own creatures.
var _elements_inflicted: Dictionary = {}
var _elements_taken: Dictionary = {}

## Creatures resurrected, split by side and broken down two ways, mirroring the slain tallies.
## "Ally" creatures are player-controlled creatures the player raised (the player's own
## resurrections); "enemy" creatures are opponent-controlled creatures the opponent raised. Each
## side is tallied by Rarity (enum int) and by CardClass (enum int — only ICON / MINION).
var _enemy_resurrected_by_rarity: Dictionary = {}
var _enemy_resurrected_by_class: Dictionary = {}
var _ally_resurrected_by_rarity: Dictionary = {}
var _ally_resurrected_by_class: Dictionary = {}

## Total lifetime HP damage prevented by the player's own creatures' resistances (HIGH_HEAT,
## RESIST, ANTIDOTE, resist buffs, and full immunities).
var _total_damage_resisted: int = 0

## Total special cards the player has played across all competitive matches.
var _specials_played: int = 0

## Gear the player has equipped, keyed by gear subclass (lower-case string → count).
var _gear_equipped_by_subclass: Dictionary = {}

## Dodges, split by side: "self" counts the player's own creatures evading an attack; "enemy"
## counts the opponent's creatures evading the player's attacks.
var _dodges_self: int = 0
var _dodges_enemy: int = 0

## Stuns measured as total turns lost to a stun, split by side: "self" is turns the player's own
## creatures were stunned; "enemy" is turns the opponent's creatures were stunned.
var _stuns_self: int = 0
var _stuns_enemy: int = 0

## Gear steals, split by side: "self" counts steals performed by the player's creatures; "enemy"
## counts steals performed by the opponent's creatures.
var _steals_self: int = 0
var _steals_enemy: int = 0

## Gear DESTROYED — wrecked out of the match rather than taken. Counts all three sources
## (TCGMatchStats.record_gear_destroyed): a DISABLE_GEAR, a DISPEL, and the gear a slain creature was
## still wearing. "self" is gear the player destroyed; "enemy" is gear the player lost.
## Distinct from _steals_* on purpose: a stolen piece is still a card someone can play.
var _gear_destroyed_self: int = 0
var _gear_destroyed_enemy: int = 0

## Icons TCG tutorial lessons this profile has beaten, stored as a set: { level_id: true }
## ("tutorial_1" … "tutorial_5" — the ids in TutorialLevels.LEVELS). Written by
## record_tutorial_completed when a tutorial match is won; read by the Campaign board's
## Tutorial page (completion checkmarks) and the "Icons 101" achievement. A repeat win of an
## already-completed lesson changes nothing.
var _completed_tutorials: Dictionary = {}

# ---------------------------------------------------------------------------
# Lifecycle
# ---------------------------------------------------------------------------

func _ready() -> void:
	if _profile().has_profile():
		_load_from_disk()

## Reaches ProfileMgr through the scene tree rather than its global autoload identifier.
## Referencing the global here would make this autoload statically depend on ProfileMgr,
## reintroducing the inter-autoload cyclic dependency that Godot surfaces as
## non-deterministic "Identifier not found" compile errors (see profile_manager.gd
## ::_sibling for the full rationale). The /root/ lookup resolves at runtime — ProfileMgr
## is registered before this autoload, so the node always exists by the time it is used.
func _profile() -> Node:
	return get_node("/root/ProfileMgr")

## Clears stats for a freshly created (or deleted) profile and persists the empty state.
## Called by ProfileMgr.
func reset_for_new_profile() -> void:
	_campaign_wins.clear()
	_campaign_losses.clear()
	_s26_campaign_unlocked = false
	_s27_unlocked = false
	_purchased_card_unlocks.clear()
	_storage_scope = str(_profile().get_profile_dir()) if _profile().has_profile() else ""
	_storage_revision = -1
	_unlocked_collectables.clear()
	_wins_by_faction.clear()
	_losses_by_faction.clear()
	_damage_dealt_by_element.clear()
	_damage_taken_by_element.clear()
	_enemy_slain_by_rarity.clear()
	_enemy_slain_by_class.clear()
	_ally_slain_by_rarity.clear()
	_ally_slain_by_class.clear()
	_current_win_streak = 0
	_longest_win_streak = 0
	_tournaments_won = 0
	_total_healing = 0
	_elements_inflicted.clear()
	_elements_taken.clear()
	_enemy_resurrected_by_rarity.clear()
	_enemy_resurrected_by_class.clear()
	_ally_resurrected_by_rarity.clear()
	_ally_resurrected_by_class.clear()
	_total_damage_resisted = 0
	_specials_played = 0
	_gear_equipped_by_subclass.clear()
	_dodges_self = 0
	_dodges_enemy = 0
	_stuns_self = 0
	_stuns_enemy = 0
	_steals_self = 0
	_steals_enemy = 0
	_gear_destroyed_self = 0
	_gear_destroyed_enemy = 0
	_completed_tutorials.clear()
	# Re-seed the shop-card unlock announcer for the fresh (empty) profile up front: adopt the
	# always-unlocked Common rarity as the silent baseline (so it never pops a notification) while
	# leaving the announcer SEEDED. That way the first rarity the player later unlocks — or a cheat
	# such as opensesame unlocks — is detected as genuinely new and fires its popup, instead of being
	# silently swallowed as a first-ever seed (which is why shop unlocks never used to notify).
	_announced_shop_tiers.clear()
	_shop_unlock_seeded = false
	_seed_shop_unlocks()
	_save_to_disk()
	stats_changed.emit()

# ---------------------------------------------------------------------------
# Campaign wins / losses
# ---------------------------------------------------------------------------

## Records a Campaign victory for the given rarity tier, advancing the unlock track. When the
## defeated opponent's faction is known (>= 0) it is also tallied for the win heatmap.
## The storage key for one season's copy of a rarity tier. Season 25 keeps the BARE tier id — it is
## the original track, and namespacing it would orphan every existing save's progress — while each
## later season gets its own prefixed namespace so its wins never feed Season 25's unlocks (or the
## reverse). Defaults to Season 25 so every pre-existing call site keeps its exact meaning.
static func _tier_key(tier_id: String, season: int) -> String:
	if season == Constants.Season.S25:
		return tier_id
	return "s%d:%s" % [season, tier_id]

func record_campaign_win(tier_id: String, opponent_faction: int = -1,
		season: int = Constants.Season.S25) -> void:
	if not _prepare_stats_mutation():
		return
	if tier_id == "":
		return
	_campaign_wins[_tier_key(tier_id, season)] = get_campaign_wins(tier_id, season) + 1
	if opponent_faction >= 0:
		_wins_by_faction[opponent_faction] = int(_wins_by_faction.get(opponent_faction, 0)) + 1
	_save_to_disk()
	stats_changed.emit()

## Records a Campaign loss for the given rarity tier (a defeat or a forfeited match). When the
## opponent's faction is known (>= 0) it is also tallied for the loss heatmap. Does not affect
## tier unlocks.
func record_campaign_loss(tier_id: String, opponent_faction: int = -1,
		season: int = Constants.Season.S25) -> void:
	if not _prepare_stats_mutation():
		return
	if tier_id == "":
		return
	_campaign_losses[_tier_key(tier_id, season)] = get_campaign_losses(tier_id, season) + 1
	if opponent_faction >= 0:
		_losses_by_faction[opponent_faction] = int(_losses_by_faction.get(opponent_faction, 0)) + 1
	_save_to_disk()
	stats_changed.emit()

## Number of Campaign wins recorded for a rarity tier IN ONE SEASON (Season 25 by default).
func get_campaign_wins(tier_id: String, season: int = Constants.Season.S25) -> int:
	return int(_campaign_wins.get(_tier_key(tier_id, season), 0))

## Number of Campaign losses recorded for a rarity tier in one season (Season 25 by default).
func get_campaign_losses(tier_id: String, season: int = Constants.Season.S25) -> int:
	return int(_campaign_losses.get(_tier_key(tier_id, season), 0))

## Wins for a rarity tier summed ACROSS every season — what a lifetime stats readout means by
## "Common wins", as opposed to the per-season figures the unlock tracks run on.
func get_campaign_wins_all_seasons(tier_id: String) -> int:
	var total: int = 0
	for season: int in CAMPAIGN_SEASONS:
		total += get_campaign_wins(tier_id, season)
	return total

## Losses for a rarity tier summed across every season. The counterpart to
## get_campaign_wins_all_seasons.
func get_campaign_losses_all_seasons(tier_id: String) -> int:
	var total: int = 0
	for season: int in CAMPAIGN_SEASONS:
		total += get_campaign_losses(tier_id, season)
	return total

## Total Campaign wins across every tier.
func get_total_campaign_wins() -> int:
	return _sum_values(_campaign_wins)

## Total Campaign losses across every tier.
func get_total_campaign_losses() -> int:
	return _sum_values(_campaign_losses)

## Total Campaign matches played (wins + losses, all tiers) — win or lose.
func get_total_matches_played() -> int:
	return get_total_campaign_wins() + get_total_campaign_losses()

## Wins tallied per opponent faction (GuildFaction enum int → count). Copy, safe to mutate.
func get_wins_by_faction() -> Dictionary:
	return _wins_by_faction.duplicate()

## Losses tallied per opponent faction (GuildFaction enum int → count). Copy, safe to mutate.
func get_losses_by_faction() -> Dictionary:
	return _losses_by_faction.duplicate()

## Sums all integer values in a dictionary.
func _sum_values(d: Dictionary) -> int:
	var total: int = 0
	for v: Variant in d.values():
		total += int(v)
	return total

# ---------------------------------------------------------------------------
# Per-match detail stats (damage by element, creatures slain) — folded in at match end
# ---------------------------------------------------------------------------

## Folds a finished match's detail tallies (TCGMatchManager.get_match_stats()) into the lifetime
## counters: damage dealt/taken by element and enemy/ally creatures slain by rarity and class.
## Sandbox matches must not call this — only competitive matches (Quickplay / Campaign /
## Tournament) feed the profile. Persists once for the whole batch.
## Pure after-image shared by legacy aggregation and journaled match settlement.
static func match_statistics_candidate(before: Dictionary, match_stats: Dictionary) -> Dictionary:
	var candidate := before.duplicate(true)
	_merge_candidate_counts(candidate, "damage_dealt_by_element", match_stats.get("player_damage_by_element", {}))
	_merge_candidate_counts(candidate, "damage_taken_by_element", match_stats.get("opponent_damage_by_element", {}))
	_merge_candidate_counts(candidate, "enemy_slain_by_rarity", match_stats.get("enemy_slain_by_rarity", {}))
	_merge_candidate_counts(candidate, "enemy_slain_by_class", match_stats.get("enemy_slain_by_class", {}))
	_merge_candidate_counts(candidate, "ally_slain_by_rarity", match_stats.get("ally_slain_by_rarity", {}))
	_merge_candidate_counts(candidate, "ally_slain_by_class", match_stats.get("ally_slain_by_class", {}))
	_merge_candidate_counts(candidate, "elements_inflicted", match_stats.get("elements_inflicted", {}))
	_merge_candidate_counts(candidate, "elements_taken", match_stats.get("elements_taken", {}))
	_merge_candidate_counts(candidate, "enemy_resurrected_by_rarity", match_stats.get("enemy_resurrected_by_rarity", {}))
	_merge_candidate_counts(candidate, "enemy_resurrected_by_class", match_stats.get("enemy_resurrected_by_class", {}))
	_merge_candidate_counts(candidate, "ally_resurrected_by_rarity", match_stats.get("ally_resurrected_by_rarity", {}))
	_merge_candidate_counts(candidate, "ally_resurrected_by_class", match_stats.get("ally_resurrected_by_class", {}))
	_merge_candidate_counts(candidate, "gear_equipped_by_subclass", match_stats.get("gear_equipped_by_subclass", {}))
	candidate["total_healing"] = int(candidate.get("total_healing", 0)) + int(match_stats.get("player_healing", 0))
	candidate["total_damage_resisted"] = int(candidate.get("total_damage_resisted", 0)) + int(match_stats.get("player_damage_resisted", 0))
	candidate["specials_played"] = int(candidate.get("specials_played", 0)) + int(match_stats.get("player_specials_used", 0))
	candidate["dodges_self"] = int(candidate.get("dodges_self", 0)) + int(match_stats.get("dodges_self", 0))
	candidate["dodges_enemy"] = int(candidate.get("dodges_enemy", 0)) + int(match_stats.get("dodges_enemy", 0))
	candidate["stuns_self"] = int(candidate.get("stuns_self", 0)) + int(match_stats.get("stuns_self", 0))
	candidate["stuns_enemy"] = int(candidate.get("stuns_enemy", 0)) + int(match_stats.get("stuns_enemy", 0))
	candidate["steals_self"] = int(candidate.get("steals_self", 0)) + int(match_stats.get("steals_self", 0))
	candidate["steals_enemy"] = int(candidate.get("steals_enemy", 0)) + int(match_stats.get("steals_enemy", 0))
	candidate["gear_destroyed_self"] = int(candidate.get("gear_destroyed_self", 0)) + int(match_stats.get("gear_destroyed_self", 0))
	candidate["gear_destroyed_enemy"] = int(candidate.get("gear_destroyed_enemy", 0)) + int(match_stats.get("gear_destroyed_enemy", 0))
	return candidate

static func _merge_candidate_counts(candidate: Dictionary, key: String, amounts: Dictionary) -> void:
	var merged: Dictionary = candidate.get(key, {}).duplicate(true)
	# Normalize JSON keys; int and string enum keys must never become duplicate buckets.
	var normalized: Dictionary = {}
	for existing: Variant in merged:
		normalized[str(existing)] = int(merged[existing])
	for id: Variant in amounts:
		normalized[str(id)] = int(normalized.get(str(id), 0)) + int(amounts[id])
	candidate[key] = normalized

func record_match_stats(match_stats: Dictionary) -> void:
	if not _prepare_stats_mutation():
		return
	_load_from_data(match_statistics_candidate(serialize(), match_stats))
	_save_to_disk()
	stats_changed.emit()

## Records a finished competitive match's outcome for win-streak tracking. A win extends the
## current streak (and the longest if it sets a new high); any other result breaks it.
func record_match_result(won: bool) -> void:
	if not _prepare_stats_mutation():
		return
	if won:
		_current_win_streak += 1
		_longest_win_streak = maxi(_longest_win_streak, _current_win_streak)
	else:
		_current_win_streak = 0
	_save_to_disk()
	stats_changed.emit()

## Records a tournament victory — one bracket half (Winners or Losers) fully cleared.
func record_tournament_won() -> void:
	if not _prepare_stats_mutation():
		return
	_tournaments_won += 1
	_save_to_disk()
	stats_changed.emit()

## Adds every {key → int} pair from src into dst, keeping keys as ints (so JSON-loaded string
## keys and live enum-int keys land on the same bucket).
func _merge_int_dict(dst: Dictionary, src: Variant) -> void:
	if not (src is Dictionary):
		return
	for key: Variant in (src as Dictionary).keys():
		var k: int = int(key)
		dst[k] = int(dst.get(k, 0)) + int((src as Dictionary)[key])

## Adds every {String → int} pair from src into dst, keeping keys as Strings (used for the
## gear-equipped-by-subclass tally, whose keys are subclass names rather than enum ints).
func _merge_string_dict(dst: Dictionary, src: Variant) -> void:
	if not (src is Dictionary):
		return
	for key: Variant in (src as Dictionary).keys():
		var k: String = str(key)
		dst[k] = int(dst.get(k, 0)) + int((src as Dictionary)[key])

# ---------------------------------------------------------------------------
# Damage / creatures-slain / streak / tournament getters (consumed by the Stats screen)
# ---------------------------------------------------------------------------

## Damage dealt per ElementType (enum int → total). Copy, safe to mutate.
func get_damage_dealt_by_element() -> Dictionary:
	return _damage_dealt_by_element.duplicate()

## Damage taken per ElementType (enum int → total). Copy, safe to mutate.
func get_damage_taken_by_element() -> Dictionary:
	return _damage_taken_by_element.duplicate()

## Total cumulative damage dealt across every element.
func get_total_damage_dealt() -> int:
	return _sum_values(_damage_dealt_by_element)

## Total cumulative damage taken across every element.
func get_total_damage_taken() -> int:
	return _sum_values(_damage_taken_by_element)

## Enemy creatures slain per Rarity (enum int → count). Copy, safe to mutate.
func get_enemy_slain_by_rarity() -> Dictionary:
	return _enemy_slain_by_rarity.duplicate()

## Enemy creatures slain per CardClass (enum int → count). Copy, safe to mutate.
func get_enemy_slain_by_class() -> Dictionary:
	return _enemy_slain_by_class.duplicate()

## Ally creatures slain per Rarity (enum int → count). Copy, safe to mutate.
func get_ally_slain_by_rarity() -> Dictionary:
	return _ally_slain_by_rarity.duplicate()

## Ally creatures slain per CardClass (enum int → count). Copy, safe to mutate.
func get_ally_slain_by_class() -> Dictionary:
	return _ally_slain_by_class.duplicate()

## Total enemy creatures slain (the player's lifetime kill count).
func get_total_enemy_slain() -> int:
	return _sum_values(_enemy_slain_by_rarity)

## Total ally creatures slain (the player's lifetime losses).
func get_total_ally_slain() -> int:
	return _sum_values(_ally_slain_by_rarity)

## Total creatures slain across the player's matches — enemy kills plus ally losses.
func get_total_creatures_slain() -> int:
	return get_total_enemy_slain() + get_total_ally_slain()

## The active (unbroken) win streak.
func get_current_win_streak() -> int:
	return _current_win_streak

## The longest win streak ever achieved on this profile.
func get_longest_win_streak() -> int:
	return _longest_win_streak

## Total tournaments won (bracket halves cleared).
func get_tournaments_won() -> int:
	return _tournaments_won

## Total lifetime HP healed onto the player's own creatures.
func get_total_healing() -> int:
	return _total_healing

## Elemental effects inflicted on enemies per ElementType (enum int → count). Copy.
func get_elements_inflicted() -> Dictionary:
	return _elements_inflicted.duplicate()

## Elemental effects taken from enemies per ElementType (enum int → count). Copy.
func get_elements_taken() -> Dictionary:
	return _elements_taken.duplicate()

## Total elemental effects inflicted on enemies across every element.
func get_total_elements_inflicted() -> int:
	return _sum_values(_elements_inflicted)

## Total elemental effects taken from enemies across every element.
func get_total_elements_taken() -> int:
	return _sum_values(_elements_taken)

## Enemy creatures resurrected per Rarity (enum int → count). Copy, safe to mutate.
func get_enemy_resurrected_by_rarity() -> Dictionary:
	return _enemy_resurrected_by_rarity.duplicate()

## Enemy creatures resurrected per CardClass (enum int → count). Copy, safe to mutate.
func get_enemy_resurrected_by_class() -> Dictionary:
	return _enemy_resurrected_by_class.duplicate()

## Ally (the player's own) creatures resurrected per Rarity (enum int → count). Copy.
func get_ally_resurrected_by_rarity() -> Dictionary:
	return _ally_resurrected_by_rarity.duplicate()

## Ally (the player's own) creatures resurrected per CardClass (enum int → count). Copy.
func get_ally_resurrected_by_class() -> Dictionary:
	return _ally_resurrected_by_class.duplicate()

## Total enemy creatures resurrected (the opponent's resurrections).
func get_total_enemy_resurrected() -> int:
	return _sum_values(_enemy_resurrected_by_rarity)

## Total ally creatures resurrected (the player's own resurrections).
func get_total_ally_resurrected() -> int:
	return _sum_values(_ally_resurrected_by_rarity)

## Total creatures the player has resurrected (Icons plus Minions) — the player's own raises.
func get_total_resurrected() -> int:
	return get_total_ally_resurrected()

## Total lifetime HP damage prevented by the player's own creatures' resistances.
func get_total_damage_resisted() -> int:
	return _total_damage_resisted

## Total special cards the player has played.
func get_specials_played() -> int:
	return _specials_played

## Gear equipped per subclass (lower-case subclass string → count). Copy, safe to mutate.
func get_gear_equipped_by_subclass() -> Dictionary:
	return _gear_equipped_by_subclass.duplicate()

## Total gear pieces the player has equipped across all subclasses.
func get_total_gear_equipped() -> int:
	return _sum_values(_gear_equipped_by_subclass)

## Dodges by the player's own creatures.
func get_dodges_self() -> int:
	return _dodges_self

## Dodges by the opponent's creatures.
func get_dodges_enemy() -> int:
	return _dodges_enemy

## Turns the player's own creatures spent stunned.
func get_stuns_self() -> int:
	return _stuns_self

## Turns the opponent's creatures spent stunned.
func get_stuns_enemy() -> int:
	return _stuns_enemy

## Gear steals performed by the player's own creatures.
func get_steals_self() -> int:
	return _steals_self

## Gear steals performed by the opponent's creatures.
func get_steals_enemy() -> int:
	return _steals_enemy

## Pieces of gear the player has destroyed — the "Trash Collector" achievement's counter.
func get_gear_destroyed_self() -> int:
	return _gear_destroyed_self

## Pieces of the player's own gear destroyed by the opponent.
func get_gear_destroyed_enemy() -> int:
	return _gear_destroyed_enemy

# ---------------------------------------------------------------------------
# Icons TCG tutorial lessons (the Campaign board's Icons 101 page)
# ---------------------------------------------------------------------------

## Records a won tutorial lesson ("tutorial_1" … "tutorial_5"). Idempotent — replaying a beaten
## lesson persists and announces nothing new. Fires stats_changed so the Campaign board's
## Tutorial page can flip its completion mark without leaving the menu.
func record_tutorial_completed(level_id: String) -> void:
	if not _prepare_stats_mutation():
		return
	if level_id == "" or bool(_completed_tutorials.get(level_id, false)):
		return
	_completed_tutorials[level_id] = true
	_save_to_disk()
	stats_changed.emit()

## True when the given tutorial lesson has been beaten on this profile.
func is_tutorial_completed(level_id: String) -> bool:
	return bool(_completed_tutorials.get(level_id, false))

## How many distinct tutorial lessons this profile has beaten. The "Icons 101" achievement
## compares this against the size of the tutorial roster.
func get_completed_tutorial_count() -> int:
	return _completed_tutorials.size()

# ---------------------------------------------------------------------------
# Tier-unlock gating (consumed by the Campaign menu)
# ---------------------------------------------------------------------------

## True when a Campaign tier's win prerequisite is met. Tiers with no prereq entry
## (Common) are always unlocked. TIER_PREREQS owns each threshold: Tournament requires 25
## Exotic wins and XL Tournament requires 50 XL Exotic wins, tracked per season.
func is_tier_unlocked(tier_id: String, season: int = Constants.Season.S25) -> bool:
	if not TIER_PREREQS.has(tier_id):
		return true
	var req: Dictionary = TIER_PREREQS[tier_id]
	return get_campaign_wins(str(req["tier"]), season) >= int(req["wins"])

## True when Season 26 has been unlocked — i.e. whether its bounty board and guild filters EXIST at
## all. Returns false on a fresh profile.
##
## Two paths, and which of them exist depends on Constants.S26_RELEASED:
##   S26_RELEASED == true  — the normal shipped behaviour. Clearing the Season 25 board through to
##                           the Tournament tier (25 Exotic wins) opens it, OR the cheat flag.
##   S26_RELEASED == false — the 0.4.3-Alpha behaviour. S26 is UNRELEASED: the earn-it path is
##                           switched off entirely and the cheat flag (`/vampirates26`, or
##                           `/opensesame`) is the only way in. A player who clears the S25 board
##                           to Tournament sees no S26, exactly as if the season did not exist.
##
## This is the season gate, NOT the tier gate. Opening S26 hands the player a fresh board that starts
## at Common and is worked up exactly like Season 25's, on its own counters (see _tier_key) — it does
## not hand them a cleared board, and it does not open the S26 cards in the shop beyond the Commons.
func is_s26_campaign_unlocked() -> bool:
	if _s26_campaign_unlocked:
		return true
	if not Constants.S26_RELEASED:
		return false
	return is_tier_unlocked("tournament")

## Dev/cheat: reveals the Season 26 bounty board without playing the Season 25 track to the
## Tournament tier. Each S26 tier still checks its own win prerequisites. Invoked by the Dev Console's `vampirates26` and
## `opensesame` commands. While Constants.S26_RELEASED is false this is the ONLY way to reach S26.
## Idempotent: persists and emits stats_changed only when the flag actually flips, so a repeat call
## is a no-op.
func unlock_s26_campaign() -> void:
	if not _prepare_stats_mutation():
		return
	if _s26_campaign_unlocked:
		return
	_s26_campaign_unlocked = true
	_save_to_disk()
	stats_changed.emit()

## True when Season 27 content is visible. S27 is unreleased: it has no in-play unlock path, so this
## is false on every profile until the Dev Console's `opensesame` cheat calls unlock_s27().
func is_s27_unlocked() -> bool:
	return _s27_unlocked

## Dev/cheat: reveals Season 27 across the shop, the guild filters, the bounty board and every
## season list. Invoked by the Dev Console's `opensesame` command — the only unlock path. Idempotent.
func unlock_s27() -> void:
	if not _prepare_stats_mutation():
		return
	if _s27_unlocked:
		return
	_s27_unlocked = true
	_save_to_disk()
	stats_changed.emit()

## THE season gate every menu asks. A season's cards, guild filters, bounty board page and bracket
## acts stay hidden until this returns true for it.
##
## Three independent conditions have to agree, outermost first:
##   1. Does this BINARY ship the season at all (BuildProfile.ships_season)? The Icons TCG micro
##      build exports S25 alone, so S26/S27 are not merely locked there — their cards, art and decks
##      are not in the pack. This is checked FIRST and no cheat can talk past it.
##   2. Is the season RELEASED (Constants.S26_RELEASED)? Content-readiness, independent of 1.
##   3. Has the PROFILE earned it? Per-save progress.
##
## Given all three:
##   S25 — always available (a fresh profile starts here and sees nothing else).
##   S26 — while Constants.S26_RELEASED is false (0.4.3-Alpha): the `vampirates26` / `opensesame`
##         cheats only. Once it flips true: clearing the S25 board to the Tournament tier, or a cheat.
##   S27 — the `opensesame` cheat only.
##   MOD — always available; content packs carry their own load gating, not a season unlock.
## Any other value (an unknown/garbage season) is treated as locked.
func is_season_unlocked(season: int) -> bool:
	# S25 and MOD pass this trivially — S25 is in every build by definition (filter_unlocked_seasons
	# falls back to it), and MOD is outside the season slugs entirely.
	if not BuildProfile.ships_season(season):
		return false
	match season:
		Constants.Season.S25, Constants.Season.MOD:
			return true
		Constants.Season.S26:
			return is_s26_campaign_unlocked()
		Constants.Season.S27:
			return is_s27_unlocked()
	return false

## Every unlocked season as a Constants.Season array, in season order — the season filter a menu or
## a mini-game launch context should use. Never empty: S25 is always in it. Season.MOD is omitted;
## callers that want modded cards append it themselves (see TCGMainController._build_season_filter).
## Routed through is_season_unlocked rather than asking the campaign flags directly, so the build
## axis (BuildProfile.ships_season) applies here too — otherwise a cheat-unlocked S26 would still
## reach this list in a binary that never exported Season 26.
func get_unlocked_seasons() -> Array:
	var out: Array = [Constants.Season.S25]
	if is_season_unlocked(Constants.Season.S26):
		out.append(Constants.Season.S26)
	if is_season_unlocked(Constants.Season.S27):
		out.append(Constants.Season.S27)
	return out

## Narrows a requested season filter to the seasons the profile has actually unlocked. The READ
## boundary for season gating: a caller passes whatever its context allows and gets back only what
## the player may see. Season.MOD survives untouched. An empty result falls back to [S25] so a
## caller never ends up with a filter that matches no card at all.
func filter_unlocked_seasons(seasons: Array) -> Array:
	var out: Array = []
	for season: int in seasons:
		if is_season_unlocked(season):
			out.append(season)
	if out.is_empty():
		out.append(Constants.Season.S25)
	return out

## Dev/cheat: force-unlocks a Campaign tier (and every tier beneath it) by satisfying the
## win prerequisites along the unlock chain. Walks Common → Odd → Rare → Exotic → Tournament up
## to the target and, for each tier that has a prereq, tops up the prerequisite tier's win count
## to the required threshold so is_tier_unlocked() reports true for the whole chain. Existing
## wins above a threshold are left untouched. Used by the dev console; unknown tier_ids
## are ignored. Persists once and emits stats_changed.
func unlock_campaign_tier(tier_id: String, season: int = Constants.Season.S25) -> void:
	if not _prepare_stats_mutation():
		return
	const ORDER: Array[String] = ["common", "odd", "rare", "exotic", "tournament"]
	var target_index: int = ORDER.find(tier_id)
	if target_index < 0:
		return
	for i: int in range(target_index + 1):
		var t: String = ORDER[i]
		if not TIER_PREREQS.has(t):
			continue
		var req: Dictionary = TIER_PREREQS[t]
		var prereq_tier: String = str(req["tier"])
		var need: int = int(req["wins"])
		# Written against the season's OWN counters, so unlocking S26's Rare tier cannot advance
		# Season 25's track (or the reverse).
		if get_campaign_wins(prereq_tier, season) < need:
			_campaign_wins[_tier_key(prereq_tier, season)] = need
	_save_to_disk()
	stats_changed.emit()

## Announces the Icons TCG shop cards that a newly-unlocked Campaign bounty rarity opens for
## purchase, emitting shop_cards_unlocked (and so an unlock popup) once per rarity with the count of
## cards it added to the shop. Mirrors ProfileMgr.check_banner_unlocks — invoked at the same
## checkpoints (gamemode load / exit) where tier progress may have advanced. The FIRST call on a run
## adopts the already-unlocked rarities silently, so a returning profile's shop never replays as a
## flurry of popups; only rarities that cross their threshold afterwards are announced. No-op without
## a profile.
##
## Walked per SEASON as well as per tier: each season runs its own tier track, so opening Season 26
## announces its Commons, and each later S26 tier announces its own rarity as it is cleared.
func check_shop_card_unlocks() -> void:
	if not _profile().has_profile():
		return
	# Walked PER SEASON, since each season runs its own tier track: clearing S26's Rare tier opens
	# the S26 Rares and nothing else. A season the player has not reached yet is skipped entirely —
	# its cards are invisible, so "N new cards" would be announcing content that isn't there.
	var newly: Array[Array] = []  # [tier_id, season] pairs
	for season: int in CAMPAIGN_SEASONS:
		if not is_season_unlocked(season):
			continue
		for tier_id: String in SHOP_CARD_TIERS:
			if not is_tier_unlocked(tier_id, season):
				continue
			var key: String = _tier_key(tier_id, season)
			if _announced_shop_tiers.has(key):
				continue
			_announced_shop_tiers[key] = true
			newly.append([tier_id, season])
	if newly.is_empty():
		return
	# The first check just adopts the current state; later checks announce newly-opened rarities.
	var seed_only: bool = not _shop_unlock_seeded
	_shop_unlock_seeded = true
	if seed_only:
		return
	for pair: Array in newly:
		var count: int = _shop_unlock_card_count(str(pair[0]), int(pair[1]))
		if count > 0:
			shop_cards_unlocked.emit(count)

# ---------------------------------------------------------------------------
# Per-card shop unlocks (bought outright — see _purchased_card_unlocks)
# ---------------------------------------------------------------------------

## True when this card's shop unlock has been bought. Purchasability also has two other routes
## (owning a copy, the rarity's bounty tier) — see DeckBuilderController._is_card_unlocked, which is
## the single place the three are combined.
func is_card_unlock_purchased(card_id: StringName) -> bool:
	return _purchased_card_unlocks.has(str(card_id))


## Records a bought shop unlock and persists it. Returns false when the id is empty or was already
## unlocked, so a caller never charges twice for the same card. The CALLER spends the doubloons —
## this only records the result, keeping the currency transaction in one place (the shop).
func mark_card_unlock_purchased(card_id: StringName) -> bool:
	if not _prepare_stats_mutation():
		return false
	if card_id == &"" or is_card_unlock_purchased(card_id):
		return false
	_purchased_card_unlocks[str(card_id)] = true
	_save_to_disk()
	stats_changed.emit()
	return true

## Prepares the stats participant for a recoverable Shop unlock without mutating live state.
## Empty legacy stats documents remain valid; a malformed purchased-unlock field blocks writes.
func prepare_shop_unlock_transaction(card_id: StringName, profile_id: String) -> Dictionary:
	if card_id == &"" or not _profile().has_profile() or str(_profile().get_profile_id()) != profile_id:
		return {"error": ERR_UNAUTHORIZED, "candidate": {}}
	var scope: String = str(_profile().get_profile_dir())
	var recovered := ProfileJSON.recover(scope)
	if recovered != OK:
		return {"error": recovered, "candidate": {}}
	var loaded := ProfileJSON.read(scope.path_join(STATS_FILE), {})
	if loaded.error != OK:
		return {"error": loaded.error, "candidate": {}}
	var purchased: Variant = loaded.data.get("purchased_card_unlocks", [])
	if not purchased is Array or not purchased.all(func(value: Variant) -> bool: return value is String and not value.is_empty()):
		return {"error": ERR_FILE_CORRUPT, "candidate": {}}
	if (_storage_scope != scope or _storage_revision != ProfileJSON.revision(scope)) and FileAccess.file_exists(scope.path_join(STATS_FILE)):
		_load_from_data(loaded.data)
		_storage_scope = scope
		_storage_revision = ProfileJSON.revision(scope)
	if is_card_unlock_purchased(card_id):
		return {"error": ERR_ALREADY_EXISTS, "candidate": {}}
	var candidate := serialize()
	candidate.purchased_card_unlocks.append(str(card_id))
	return {"error": OK, "candidate": candidate}

## Read authoritative stats after recovering a pending transaction. No live mutation
## or signal is allowed until every participant and the receipt have committed.
func prepare_match_result_transaction(match_stats: Dictionary, won: bool, profile_id: String, campaign: Dictionary = {}, tutorial_id: String = "") -> Dictionary:
	if not _profile().has_profile() or str(_profile().get_profile_id()) != profile_id or _batch_depth != 0:
		return {"error": ERR_UNAUTHORIZED, "candidate": {}}
	var scope: String = _profile().get_profile_dir()
	var recovered := ProfileJSON.recover(scope)
	if recovered != OK:
		return {"error": recovered, "candidate": {}}
	var loaded := ProfileJSON.read(scope.path_join(STATS_FILE), serialize())
	if loaded.error != OK or not _valid_stats_document(loaded.data) or not _valid_match_counts(match_stats):
		return {"error": loaded.error if loaded.error != OK else ERR_FILE_CORRUPT, "candidate": {}}
	var candidate := match_statistics_candidate(loaded.data, match_stats)
	candidate.current_win_streak = int(candidate.get("current_win_streak", 0)) + 1 if won else 0
	candidate.longest_win_streak = maxi(int(candidate.get("longest_win_streak", 0)), candidate.current_win_streak)
	if not campaign.is_empty():
		var tally := "campaign_wins" if won else "campaign_losses"
		candidate[tally] = candidate.get(tally, {}).duplicate()
		var key := _tier_key(str(campaign.tier), int(campaign.season))
		candidate[tally][key] = int(candidate[tally].get(key, 0)) + 1
		var factions := "wins_by_faction" if won else "losses_by_faction"
		candidate[factions] = JSON.parse_string(JSON.stringify(candidate.get(factions, {})))
		var faction := str(int(campaign.faction))
		candidate[factions][faction] = int(candidate[factions].get(faction, 0)) + 1
	if won and not tutorial_id.is_empty():
		candidate.completed_tutorials = candidate.get("completed_tutorials", []).duplicate()
		if not candidate.completed_tutorials.has(tutorial_id): candidate.completed_tutorials.append(tutorial_id)
	return {"error": OK if _valid_stats_candidate(candidate) else ERR_INVALID_DATA, "candidate": candidate}

func _valid_stats_document(data: Dictionary) -> bool:
	var defaults := serialize()
	for key: String in defaults:
		if not data.has(key): continue
		var expected: Variant = defaults[key]
		var actual: Variant = data[key]
		if expected is Dictionary:
			if not actual is Dictionary: return false
			for amount: Variant in actual.values():
				if not _valid_counter(amount): return false
		elif expected is Array:
			if not actual is Array or not actual.all(func(item: Variant) -> bool: return item is String): return false
		elif expected is bool:
			if not actual is bool: return false
		elif not _valid_counter(actual): return false
	return true

static func _valid_counter(value: Variant) -> bool:
	return (value is int or value is float) and is_finite(float(value)) and value == floor(value) and absf(float(value)) <= 9007199254740991.0

static func _valid_match_counts(data: Dictionary) -> bool:
	for key: String in ["player_damage_by_element", "opponent_damage_by_element", "enemy_slain_by_rarity", "enemy_slain_by_class", "ally_slain_by_rarity", "ally_slain_by_class", "elements_inflicted", "elements_taken", "enemy_resurrected_by_rarity", "enemy_resurrected_by_class", "ally_resurrected_by_rarity", "ally_resurrected_by_class", "gear_equipped_by_subclass"]:
		if not data.get(key, {}) is Dictionary: return false
		for amount: Variant in data.get(key, {}).values():
			if not _valid_counter(amount): return false
	for key: String in ["player_healing", "player_damage_resisted", "player_specials_used", "dodges_self", "dodges_enemy", "stuns_self", "stuns_enemy", "steals_self", "steals_enemy", "gear_destroyed_self", "gear_destroyed_enemy"]:
		if not _valid_counter(data.get(key, 0)): return false
	return true

static func _valid_stats_candidate(value: Variant, depth: int = 0) -> bool:
	if depth > 16: return false
	if value is Dictionary:
		for key: Variant in value:
			if not (key is String or key is StringName or key is int) or not _valid_stats_candidate(value[key], depth + 1): return false
		return true
	if value is Array:
		for item: Variant in value:
			if not _valid_stats_candidate(item, depth + 1): return false
		return true
	if value is int or value is float:
		return is_finite(float(value)) and float(value) == floor(float(value)) and absf(float(value)) <= 9007199254740991.0
	return value is String or value is StringName or value is bool or value == null

func accept_match_result_transaction() -> void:
	_load_from_disk()
	stats_changed.emit()

## Publishes the detached stats after-image after the shared journal commits.
func accept_shop_unlock_transaction(candidate: Dictionary) -> void:
	_load_from_data(candidate)
	_storage_scope = str(_profile().get_profile_dir())
	_storage_revision = ProfileJSON.revision(_storage_scope)
	stats_changed.emit()


# ---------------------------------------------------------------------------
# Collectables (concept-art gallery unlocks — see _unlocked_collectables)
# ---------------------------------------------------------------------------

## True when this gallery art item has been won. `art_path` is the item's full `res://` path.
func is_collectable_unlocked(art_path: String) -> bool:
	return _unlocked_collectables.has(art_path)


## Every collectable the player has unlocked.
func unlocked_collectables() -> PackedStringArray:
	var out: PackedStringArray = []
	for k: Variant in _unlocked_collectables:
		out.append(str(k))
	return out


## Prefix marking a collectable that is a CARD ART SKIN rather than a gallery image. The slot
## machine pays both from one pool, and `unlock_collectable` routes on this prefix.
const SKIN_COLLECTABLE_PREFIX: String = "skin:"

## Every gallery art item NOT yet unlocked, in library order, PLUS every earned-only card skin still
## locked. This is the pool the slot machine draws a collectable win from, so a win always lands
## something new while anything remains.
##
## Skins ride the same pool rather than a second one because they are the same reward to a player —
## art they did not have before — and a separate pool would need its own drop rate, its own
## exhaustion rule and its own reel face for no design gain.
func locked_collectables() -> PackedStringArray:
	var out: PackedStringArray = []
	for season: Variant in ConceptArtLibrary.list_entries_by_season():
		for entry: Dictionary in ConceptArtLibrary.list_entries_by_season()[season]:
			var path: String = str(entry.get("path", ""))
			if path != "" and not _unlocked_collectables.has(path):
				out.append(path)
	var skin_mgr: Node = get_node_or_null("/root/CardSkinMgr")
	if skin_mgr != null:
		for skin: StringName in CardSkinMgr.EARNED_SKINS:
			if not skin_mgr.is_skin_unlocked(skin):
				out.append(SKIN_COLLECTABLE_PREFIX + String(skin))
	return out


## Records a won collectable and persists it. Returns false when the path is empty or was already
## unlocked, so a caller can tell a fresh unlock from a duplicate.
func unlock_collectable(art_path: String) -> bool:
	if not _prepare_stats_mutation():
		return false
	if art_path == "" or _unlocked_collectables.has(art_path):
		return false
	# A skin collectable is owned by CardSkinMgr, not by the gallery set — record it there and let
	# the same signals fire, so a caller cannot tell the two reward kinds apart.
	if art_path.begins_with(SKIN_COLLECTABLE_PREFIX):
		var skin_mgr: Node = get_node_or_null("/root/CardSkinMgr")
		if skin_mgr == null:
			return false
		var skin := StringName(art_path.trim_prefix(SKIN_COLLECTABLE_PREFIX))
		if skin_mgr.is_skin_unlocked(skin):
			return false
		skin_mgr.unlock_skin(skin)
		collectable_unlocked.emit(art_path)
		stats_changed.emit()
		return true
	_unlocked_collectables[art_path] = true
	_save_to_disk()
	collectable_unlocked.emit(art_path)
	stats_changed.emit()
	return true


## Seeds the shop-card announce state from whatever rarities are currently unlocked, WITHOUT
## announcing them, and marks the announcer seeded. Establishing the baseline at profile activation
## means the first rarity unlocked afterwards (in play or via a cheat) is detected as genuinely new
## and fires its popup, rather than being adopted as the first-ever silent seed.
func _seed_shop_unlocks() -> void:
	for season: int in CAMPAIGN_SEASONS:
		if not is_season_unlocked(season):
			continue
		for tier_id: String in SHOP_CARD_TIERS:
			if is_tier_unlocked(tier_id, season):
				_announced_shop_tiers[_tier_key(tier_id, season)] = true
	_shop_unlock_seeded = true

## Number of Icons TCG shop cards one season's tier unlock newly makes purchasable — that season's
## cards of the rarity the tier gates. Exotic Icons are excluded: they unlock per card by ownership
## or a bought unlock, never via the bounty track, so the exotic tier only opens the non-Icon
## exotics. Mirrors DeckBuilderController._is_card_unlocked's gate.
##
## "common" maps to no GATED rarity (_shop_tier_rarity returns -1 for it, since Common is open from
## the start) but its cards are still real cards arriving in the shop the moment its season opens,
## so it is counted as Rarity.COMMON here rather than as nothing.
func _shop_unlock_card_count(tier_id: String, season: int) -> int:
	var rarity: int = _shop_tier_rarity(tier_id)
	if rarity < 0:
		if tier_id != "common":
			return 0
		rarity = Constants.Rarity.COMMON
	return _rarity_shop_card_count(season, rarity)

## Purchasable cards of one rarity in one season — the shared body behind both count paths above.
## Exotic Icons never count: they reach the shop only by being owned.
func _rarity_shop_card_count(season: int, rarity: int) -> int:
	# Untyped Array: the call goes through an untyped /root node, so the typed return can't be
	# assigned straight into an Array[CardDefinition] without a conversion error.
	var cards: Array = get_node("/root/CardDatabase").query([season], [rarity])
	var count: int = 0
	for card: CardDefinition in cards:
		if rarity == Constants.Rarity.EXOTIC and card.card_class == Constants.CardClass.ICON:
			continue
		count += 1
	return count

## The card Rarity a Campaign bounty tier's unlock makes purchasable in the Icons TCG shop, or -1 for
## tiers that open no purchasable rarity (Common is always available; Tournament is not a card rarity).
func _shop_tier_rarity(tier_id: String) -> int:
	match tier_id:
		"odd":
			return Constants.Rarity.ODD
		"rare":
			return Constants.Rarity.RARE
		"exotic":
			return Constants.Rarity.EXOTIC
	return -1

## Human-readable prerequisite for a locked tier, with current progress ON THAT SEASON's track
## (e.g. "Win 5 Odd matches (2/5)"). Returns "" for always-unlocked tiers.
func get_unlock_requirement_text(tier_id: String, season: int = Constants.Season.S25) -> String:
	if not TIER_PREREQS.has(tier_id):
		return ""
	var req: Dictionary = TIER_PREREQS[tier_id]
	var need: int = int(req["wins"])
	var have: int = mini(get_campaign_wins(str(req["tier"]), season), need)
	var noun: String = "match" if need == 1 else "matches"
	# XL tier ids pretty-print as "XL Common" rather than capitalize()'s "Xl_common".
	var tier_name: String = str(req["tier"])
	if tier_name.begins_with("xl_"):
		tier_name = "XL " + tier_name.trim_prefix("xl_").capitalize()
	else:
		tier_name = tier_name.capitalize()
	return "Win %d %s %s (%d/%d)" % [need, tier_name, noun, have, need]

# ---------------------------------------------------------------------------
# Serialization helpers (called by SaveManager)
# ---------------------------------------------------------------------------

func serialize() -> Dictionary:
	return {
		"campaign_wins": _campaign_wins.duplicate(),
		"campaign_losses": _campaign_losses.duplicate(),
		"s26_campaign_unlocked": _s26_campaign_unlocked,
		"s27_unlocked": _s27_unlocked,
		"purchased_card_unlocks": _purchased_card_unlocks.keys(),
		"unlocked_collectables": _unlocked_collectables.keys(),
		"wins_by_faction": _wins_by_faction.duplicate(),
		"losses_by_faction": _losses_by_faction.duplicate(),
		"damage_dealt_by_element": _damage_dealt_by_element.duplicate(),
		"damage_taken_by_element": _damage_taken_by_element.duplicate(),
		"enemy_slain_by_rarity": _enemy_slain_by_rarity.duplicate(),
		"enemy_slain_by_class": _enemy_slain_by_class.duplicate(),
		"ally_slain_by_rarity": _ally_slain_by_rarity.duplicate(),
		"ally_slain_by_class": _ally_slain_by_class.duplicate(),
		"longest_win_streak": _longest_win_streak,
		"current_win_streak": _current_win_streak,
		"tournaments_won": _tournaments_won,
		"total_healing": _total_healing,
		"elements_inflicted": _elements_inflicted.duplicate(),
		"elements_taken": _elements_taken.duplicate(),
		"enemy_resurrected_by_rarity": _enemy_resurrected_by_rarity.duplicate(),
		"enemy_resurrected_by_class": _enemy_resurrected_by_class.duplicate(),
		"ally_resurrected_by_rarity": _ally_resurrected_by_rarity.duplicate(),
		"ally_resurrected_by_class": _ally_resurrected_by_class.duplicate(),
		"total_damage_resisted": _total_damage_resisted,
		"specials_played": _specials_played,
		"gear_equipped_by_subclass": _gear_equipped_by_subclass.duplicate(),
		"dodges_self": _dodges_self,
		"dodges_enemy": _dodges_enemy,
		"stuns_self": _stuns_self,
		"stuns_enemy": _stuns_enemy,
		"steals_self": _steals_self,
		"steals_enemy": _steals_enemy,
		"gear_destroyed_self": _gear_destroyed_self,
		"gear_destroyed_enemy": _gear_destroyed_enemy,
		"completed_tutorials": _completed_tutorials.keys(),
	}

func deserialize(data: Dictionary) -> void:
	if not _prepare_stats_mutation():
		return
	_load_from_data(data)
	_save_to_disk()
	stats_changed.emit()

## Populates every stat dictionary from a parsed payload (used by both deserialize and the
## standalone disk load). Tier counts keep their string keys; faction counts are re-keyed to
## ints since JSON object keys arrive as strings.
func _load_from_data(data: Dictionary) -> void:
	_campaign_wins = _read_string_keyed_ints(data.get("campaign_wins", {}))
	_campaign_losses = _read_string_keyed_ints(data.get("campaign_losses", {}))
	_s26_campaign_unlocked = bool(data.get("s26_campaign_unlocked", false))
	_s27_unlocked = bool(data.get("s27_unlocked", false))
	# Stored as a list of ids, re-inflated to a set. Absent on profiles that predate shop unlocks.
	_purchased_card_unlocks.clear()
	for cid: Variant in data.get("purchased_card_unlocks", []):
		_purchased_card_unlocks[str(cid)] = true
	# Same list→set shape. Absent on profiles that predate collectables.
	_unlocked_collectables.clear()
	for ap: Variant in data.get("unlocked_collectables", []):
		_unlocked_collectables[str(ap)] = true
	_wins_by_faction = _read_int_keyed_ints(data.get("wins_by_faction", {}))
	_losses_by_faction = _read_int_keyed_ints(data.get("losses_by_faction", {}))
	_damage_dealt_by_element = _read_int_keyed_ints(data.get("damage_dealt_by_element", {}))
	_damage_taken_by_element = _read_int_keyed_ints(data.get("damage_taken_by_element", {}))
	_enemy_slain_by_rarity = _read_int_keyed_ints(data.get("enemy_slain_by_rarity", {}))
	_enemy_slain_by_class = _read_int_keyed_ints(data.get("enemy_slain_by_class", {}))
	_ally_slain_by_rarity = _read_int_keyed_ints(data.get("ally_slain_by_rarity", {}))
	_ally_slain_by_class = _read_int_keyed_ints(data.get("ally_slain_by_class", {}))
	_longest_win_streak = int(data.get("longest_win_streak", 0))
	_current_win_streak = int(data.get("current_win_streak", 0))
	_tournaments_won = int(data.get("tournaments_won", 0))
	_total_healing = int(data.get("total_healing", 0))
	_elements_inflicted = _read_int_keyed_ints(data.get("elements_inflicted", {}))
	_elements_taken = _read_int_keyed_ints(data.get("elements_taken", {}))
	_enemy_resurrected_by_rarity = _read_int_keyed_ints(data.get("enemy_resurrected_by_rarity", {}))
	_enemy_resurrected_by_class = _read_int_keyed_ints(data.get("enemy_resurrected_by_class", {}))
	_ally_resurrected_by_rarity = _read_int_keyed_ints(data.get("ally_resurrected_by_rarity", {}))
	# Legacy saves only tracked the player's own resurrections by class — migrate them into the
	# ally (player-side) class bucket so the figure carries forward.
	_ally_resurrected_by_class = _read_int_keyed_ints(data.get("ally_resurrected_by_class", data.get("resurrected_by_class", {})))
	_total_damage_resisted = int(data.get("total_damage_resisted", 0))
	_specials_played = int(data.get("specials_played", 0))
	_gear_equipped_by_subclass = _read_string_keyed_ints(data.get("gear_equipped_by_subclass", {}))
	_dodges_self = int(data.get("dodges_self", 0))
	_dodges_enemy = int(data.get("dodges_enemy", 0))
	_stuns_self = int(data.get("stuns_self", 0))
	_stuns_enemy = int(data.get("stuns_enemy", 0))
	_steals_self = int(data.get("steals_self", 0))
	_steals_enemy = int(data.get("steals_enemy", 0))
	# Absent on profiles saved before 0.6.0 — they start the counter at zero rather than
	# back-filling, since no earlier save recorded what it would need.
	_gear_destroyed_self = int(data.get("gear_destroyed_self", 0))
	_gear_destroyed_enemy = int(data.get("gear_destroyed_enemy", 0))
	# Same list→set shape as the unlock sets above. Absent on profiles that predate the tutorial.
	_completed_tutorials.clear()
	for tid: Variant in data.get("completed_tutorials", []):
		_completed_tutorials[str(tid)] = true

## Reads a {string → int} dictionary, normalizing keys to String and values to int.
func _read_string_keyed_ints(src: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	for key: Variant in src.keys():
		out[str(key)] = int(src[key])
	return out

## Reads a {int → int} dictionary, normalizing keys to int (JSON delivers them as strings).
func _read_int_keyed_ints(src: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	for key: Variant in src.keys():
		out[int(key)] = int(src[key])
	return out

# ---------------------------------------------------------------------------
# Standalone disk persistence (per-profile, independent of save slots)
# ---------------------------------------------------------------------------

## Opens a save batch: until the matching end_batch(), the record_* calls still mutate state and
## still emit stats_changed, but their disk writes collapse into one write at the end.
##
## The motivating case is the end of a match, where the award path calls record_match_stats,
## record_match_result and record_campaign_win/record_tournament_won back to back — four full
## JSON.stringify-and-write passes in a single frame, behind the results screen, on a machine whose
## budget is an integrated GPU.
##
## Mirrors CardCollectionMgr's _suspend_autosave, with a depth counter because the award paths nest
## (the tournament award runs inside the match award). Self-healing: a leaked batch is flushed by the
## next begin_batch rather than suppressing writes for the rest of the session.
func begin_batch() -> void:
	if _batch_depth <= 0 and _batch_dirty:
		# A previous batch never closed. Pay its debt now so the leak costs one delayed write
		# rather than every write from here on.
		_batch_depth = 0
		_batch_dirty = false
		_save_to_disk()
	_batch_depth += 1

## Closes a save batch opened by begin_batch, performing the single owed write once the outermost
## batch closes. Safe to over-call: the depth floors at zero.
func end_batch() -> void:
	_batch_depth = maxi(_batch_depth - 1, 0)
	if _batch_depth > 0 or not _batch_dirty:
		return
	_batch_dirty = false
	_save_to_disk()

## Legacy stats mutations must not overwrite one participant of a pending journal.
## Recover and refresh first, or refuse the mutation before changing live state.
func _prepare_stats_mutation() -> bool:
	if not _profile().has_profile(): return true
	var scope: String = _profile().get_profile_dir()
	var result := ProfileJSON.recover(scope)
	if result != OK:
		push_warning("StatsMgr: pending profile transaction blocks statistics changes")
		return false
	if _storage_scope != scope or _storage_revision != ProfileJSON.revision(scope):
		_load_from_disk()
	return true

func _save_to_disk() -> void:
	if _batch_depth > 0:
		_batch_dirty = true
		return
	if not _profile().has_profile(): return
	var scope: String = _profile().get_profile_dir()
	# Mutators already recovered before changing memory. Never replay a newly pending
	# transaction here and overwrite its after-image with stale live statistics.
	if FileAccess.file_exists(scope.path_join(ProfileJSON.JOURNAL)):
		push_warning("StatsMgr: pending profile transaction blocks statistics write")
		return
	var result := ProfileJSON.write(scope.path_join(STATS_FILE), serialize())
	if result != OK:
		push_warning("StatsMgr: cannot commit statistics")
	else:
		_storage_scope = scope
		_storage_revision = ProfileJSON.revision(scope)

## Public recovery entry point: re-reads this profile's stats from disk. Used by the
## Settings → Refresh Profile button. No-op without an active profile.
func reload_from_disk() -> void:
	if not _profile().has_profile():
		return
	_load_from_disk()


func _load_from_disk() -> void:
	var path: String = _profile().get_profile_path(STATS_FILE)
	if not FileAccess.file_exists(path):
		return
	var file: FileAccess = FileAccess.open(path, FileAccess.READ)
	if file == null:
		push_warning("StatsMgr: cannot read stats from '%s'" % path)
		return
	var text: String = file.get_as_text()
	file.close()
	var parsed: Variant = JSON.parse_string(text)
	if parsed is Dictionary:
		_load_from_data(parsed as Dictionary)
		_storage_scope = str(_profile().get_profile_dir())
		_storage_revision = ProfileJSON.revision(_storage_scope)
