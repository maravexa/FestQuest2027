## Stable season/map identities; progression remains owned by IconsTDSaveManager.
class_name TDCampaignCatalog
extends RefCounted

const SEASONS: Array[int] = [Constants.Season.S25, Constants.Season.S26]
const S26_UNLOCK_WAVE: int = 69
const S25_IDS: Array[StringName] = [
	&"td_l1_harbor_approach", &"td_l2_market_row", &"td_l3_guild_gate",
	&"td_l4_inner_keep", &"td_l5_throne_siege",
]
const S26_IDS: Array[StringName] = [
	&"td_s26_l1_harbor_approach", &"td_s26_l2_market_row", &"td_s26_l3_guild_gate",
	&"td_s26_l4_inner_keep", &"td_s26_l5_throne_siege",
]

static func ids(season: int) -> Array[StringName]:
	return S25_IDS.duplicate() if season == Constants.Season.S25 else S26_IDS.duplicate() if season == Constants.Season.S26 else []

static func all_ids(finite_only: bool = false) -> Array[StringName]:
	var result: Array[StringName] = []
	for season: int in SEASONS:
		result.append_array(ids(season).slice(0, 4 if finite_only else 5))
	return result

static func season_for(level_id: StringName) -> int:
	if level_id in S25_IDS: return Constants.Season.S25
	if level_id in S26_IDS: return Constants.Season.S26
	return -1

static func is_endless(level_id: StringName) -> bool:
	return level_id == S25_IDS[4] or level_id == S26_IDS[4]

static func best_wave_key(season: int) -> String:
	return "endless_best_wave" if season == Constants.Season.S25 else "s26_endless_best_wave"

static func shipped_seasons() -> Array[int]:
	return SEASONS.filter(func(season: int) -> bool: return BuildProfile.ships_season(season))
