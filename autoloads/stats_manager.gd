## StatsMgr — per-profile gameplay statistics for Icons & Minions.
## Tracks Campaign wins by rarity tier and owns the tier-unlock gating consumed by the
## Campaign menu. Persists to user://profiles/<id>/stats.json immediately on every
## change so it survives restarts independent of save slots — mirroring how
## CurrencyMgr/CardCollectionMgr persist. SaveManager also serializes it into save slots.
##
## Registered as an autoload AFTER ProfileMgr so it can resolve the active profile path
## in its own _ready().
extends Node

signal stats_changed

## Standalone per-profile persistence file name (resolved against the active profile dir).
const STATS_FILE: String = "stats.json"

## Campaign tier-unlock prerequisites: tier_id → {tier: prerequisite_tier_id, wins: count}.
## "common" has no entry — it is always unlocked.
##   Odd        ← win 1 Common match
##   Rare       ← win 5 Odd matches
##   Exotic     ← win 25 Rare matches
##   Tournament ← win 10 Exotic matches
const TIER_PREREQS: Dictionary = {
	"odd": {"tier": "common", "wins": 1},
	"rare": {"tier": "odd", "wins": 5},
	"exotic": {"tier": "rare", "wins": 25},
	"tournament": {"tier": "exotic", "wins": 10},
}

## Campaign wins keyed by tier_id ("common" / "odd" / "rare" / "exotic" / "tournament").
var _campaign_wins: Dictionary = {}

## Campaign losses keyed by tier_id, mirroring _campaign_wins. A loss is recorded when a
## Campaign match ends in defeat or is forfeited (quit mid-match). Does not gate tier unlocks.
var _campaign_losses: Dictionary = {}

## Campaign wins/losses keyed by the opponent's GuildFaction (enum int) — the data behind the
## faction heatmaps on the Stats screen. Counted only when the opponent faction is known.
var _wins_by_faction: Dictionary = {}
var _losses_by_faction: Dictionary = {}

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
	_wins_by_faction.clear()
	_losses_by_faction.clear()
	_save_to_disk()
	stats_changed.emit()

# ---------------------------------------------------------------------------
# Campaign wins / losses
# ---------------------------------------------------------------------------

## Records a Campaign victory for the given rarity tier, advancing the unlock track. When the
## defeated opponent's faction is known (>= 0) it is also tallied for the win heatmap.
func record_campaign_win(tier_id: String, opponent_faction: int = -1) -> void:
	if tier_id == "":
		return
	_campaign_wins[tier_id] = get_campaign_wins(tier_id) + 1
	if opponent_faction >= 0:
		_wins_by_faction[opponent_faction] = int(_wins_by_faction.get(opponent_faction, 0)) + 1
	_save_to_disk()
	stats_changed.emit()

## Records a Campaign loss for the given rarity tier (a defeat or a forfeited match). When the
## opponent's faction is known (>= 0) it is also tallied for the loss heatmap. Does not affect
## tier unlocks.
func record_campaign_loss(tier_id: String, opponent_faction: int = -1) -> void:
	if tier_id == "":
		return
	_campaign_losses[tier_id] = get_campaign_losses(tier_id) + 1
	if opponent_faction >= 0:
		_losses_by_faction[opponent_faction] = int(_losses_by_faction.get(opponent_faction, 0)) + 1
	_save_to_disk()
	stats_changed.emit()

## Number of Campaign wins recorded for a rarity tier.
func get_campaign_wins(tier_id: String) -> int:
	return int(_campaign_wins.get(tier_id, 0))

## Number of Campaign losses recorded for a rarity tier.
func get_campaign_losses(tier_id: String) -> int:
	return int(_campaign_losses.get(tier_id, 0))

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
# Tier-unlock gating (consumed by the Campaign menu)
# ---------------------------------------------------------------------------

## True when a Campaign tier's win prerequisite is met. Tiers with no prereq entry
## (Common) are always unlocked. Tournament unlocks at 10 Exotic wins like any other
## wins-gated tier.
func is_tier_unlocked(tier_id: String) -> bool:
	if not TIER_PREREQS.has(tier_id):
		return true
	var req: Dictionary = TIER_PREREQS[tier_id]
	return get_campaign_wins(req["tier"]) >= int(req["wins"])

## Human-readable prerequisite for a locked tier, with current progress
## (e.g. "Win 5 Odd matches (2/5)"). Returns "" for always-unlocked tiers.
func get_unlock_requirement_text(tier_id: String) -> String:
	if not TIER_PREREQS.has(tier_id):
		return ""
	var req: Dictionary = TIER_PREREQS[tier_id]
	var need: int = int(req["wins"])
	var have: int = mini(get_campaign_wins(req["tier"]), need)
	var noun: String = "match" if need == 1 else "matches"
	return "Win %d %s %s (%d/%d)" % [need, str(req["tier"]).capitalize(), noun, have, need]

# ---------------------------------------------------------------------------
# Serialization helpers (called by SaveManager)
# ---------------------------------------------------------------------------

func serialize() -> Dictionary:
	return {
		"campaign_wins": _campaign_wins.duplicate(),
		"campaign_losses": _campaign_losses.duplicate(),
		"wins_by_faction": _wins_by_faction.duplicate(),
		"losses_by_faction": _losses_by_faction.duplicate(),
	}

func deserialize(data: Dictionary) -> void:
	_load_from_data(data)
	_save_to_disk()
	stats_changed.emit()

## Populates every stat dictionary from a parsed payload (used by both deserialize and the
## standalone disk load). Tier counts keep their string keys; faction counts are re-keyed to
## ints since JSON object keys arrive as strings.
func _load_from_data(data: Dictionary) -> void:
	_campaign_wins = _read_string_keyed_ints(data.get("campaign_wins", {}))
	_campaign_losses = _read_string_keyed_ints(data.get("campaign_losses", {}))
	_wins_by_faction = _read_int_keyed_ints(data.get("wins_by_faction", {}))
	_losses_by_faction = _read_int_keyed_ints(data.get("losses_by_faction", {}))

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

func _save_to_disk() -> void:
	if not _profile().has_profile():
		return
	var path: String = _profile().get_profile_path(STATS_FILE)
	var file: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		push_warning("StatsMgr: cannot write stats to '%s'" % path)
		return
	file.store_string(JSON.stringify(serialize(), "\t"))
	file.close()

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
