extends RefCounted
## TD adapter for frozen core campaign spoils. Historical flags are retained as-is.
const Core = preload("res://shared/progression/core_campaign_rewards.gd")
const Policy = preload("res://shared/progression/core_reward_policy.gd")
const Opponents = preload("res://icons_td/scripts/data/td_opponent_catalog.gd")

static func freeze(run: Dictionary) -> Dictionary:
	var level := TDLevelLibrary.get_level(StringName(str(run.level_id)))
	var pool := Opponents.spoils_cards(StringName(str(run.get("opponent_id", ""))))
	# Missing historical opponents cannot establish which rewards were earned.
	if level == null or pool.is_empty(): return {"claimed": false}
	var spins := Core.freeze("icons_td:" + str(run.run_id), {"season": level.season}, pool, level.tier)
	return {"version": 1, "claimed": spins.is_empty(), "run": run.duplicate(true),
		"tier": level.tier, "season": level.season, "spins": spins, "cursor": 0, "transaction": ""}

static func valid_records(records: Variant, profile_id: String) -> bool:
	if not records is Dictionary: return false
	for id: Variant in records:
		var raw: Variant = records[id]
		if not raw is Dictionary or not raw.get("claimed") is bool: return false
		if not raw.has("version"): continue
		if raw.version != 1 or not raw.get("run") is Dictionary: return false
		var run: Dictionary = raw.run
		if run.get("profile_id") != profile_id or run.get("run_id") != id or run.get("mode") != "campaign" or run.get("developer") != false or run.get("modded") != false: return false
		if not run.get("level_id") is String or StringName(run.level_id) not in TDCampaignCatalog.all_ids(true): return false
		if not run.get("opponent_id") is String or run.opponent_id.is_empty(): return false
		var tier: Variant = raw.get("tier")
		if not (tier is int or tier is float) or tier != floor(tier) or int(tier) not in [0, 1, 2, 3]: return false
		if raw.get("season") != TDCampaignCatalog.season_for(StringName(run.level_id)): return false
		if not Core.valid_spins(raw.get("spins"), int(Policy.TIER_SPINS[int(raw.tier)])) or raw.spins.size() != int(Policy.TIER_SPINS[int(raw.tier)]): return false
		var cursor: Variant = raw.get("cursor")
		if not (cursor is int or cursor is float) or cursor != floor(cursor) or cursor < 0 or cursor > raw.spins.size(): return false
		if raw.claimed != (cursor == raw.spins.size()): return false
		if not raw.get("transaction") is String or (cursor == 0 and raw.transaction != "") or (cursor > 0 and raw.transaction != identity(str(id), int(cursor))): return false
	return true

static func identity(run_id: String, count: int) -> String:
	return "td-spoils-batch:v1:%s:%d" % [run_id, count]
