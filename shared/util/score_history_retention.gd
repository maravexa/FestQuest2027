class_name ScoreHistoryRetention
extends RefCounted
## Generic bounded-history compactor for cumulative win/loss score series. It preserves open/high/low/
## close continuity and represented counts, but owns no game reward, rating, rank, or quest policy.


static func compact(
	history_value: Array,
	archive_value: Array,
	detail_limit: int,
	point_limit: int,
	archive_limit: int
) -> Dictionary:
	var history := history_value.duplicate(true)
	var archive := archive_value.duplicate(true)
	var history_limit := maxi(0, detail_limit) + maxi(0, point_limit)
	for index: int in maxi(0, history.size() - maxi(0, detail_limit)):
		if str(history[index].get("kind", "detail")) != "point":
			history[index] = compact_point(history[index])
	while history.size() > history_limit:
		archive.append(rollup_from_entry(history.pop_front()))
		if archive.size() > maxi(1, archive_limit):
			archive = compress_archive(archive)
	return {
		"history": history,
		"archive": archive,
		"represented_count": represented_matches(archive, history),
	}


static func compact_point(entry: Dictionary) -> Dictionary:
	return {
		"kind": "point",
		"match_count": 1,
		"won": bool(entry.get("won", false)),
		"score_before": int(entry.get("score_before", 0)),
		"score_delta": int(entry.get("score_delta", 0)),
		"score_after": int(entry.get("score_after", 0)),
	}


static func rollup_from_entry(entry: Dictionary) -> Dictionary:
	var before := int(entry.get("score_before", 0))
	var after := int(entry.get("score_after", before))
	var wins := int(entry.get("wins", 1 if bool(entry.get("won", false)) else 0))
	var losses := int(entry.get("losses", 0 if bool(entry.get("won", false)) else 1))
	return {
		"kind": "rollup",
		"match_count": int(entry.get("match_count", 1)),
		"score_before": before,
		"score_after": after,
		"score_low": int(entry.get("score_low", mini(before, after))),
		"score_high": int(entry.get("score_high", maxi(before, after))),
		"wins": wins,
		"losses": losses,
	}


static func merge_rollups(left: Dictionary, right: Dictionary) -> Dictionary:
	return {
		"kind": "rollup",
		"match_count": int(left.match_count) + int(right.match_count),
		"score_before": int(left.score_before),
		"score_after": int(right.score_after),
		"score_low": mini(int(left.score_low), int(right.score_low)),
		"score_high": maxi(int(left.score_high), int(right.score_high)),
		"wins": int(left.wins) + int(right.wins),
		"losses": int(left.losses) + int(right.losses),
	}


static func compress_archive(archive: Array) -> Array:
	var compressed: Array = []
	var index := 0
	while index < archive.size():
		if index + 1 < archive.size():
			compressed.append(merge_rollups(archive[index], archive[index + 1]))
		else:
			compressed.append(archive[index])
		index += 2
	return compressed


static func represented_matches(archive: Array, history: Array) -> int:
	var count := 0
	for entry: Dictionary in archive:
		count += int(entry.get("match_count", 1))
	for entry: Dictionary in history:
		count += int(entry.get("match_count", 1))
	return count

