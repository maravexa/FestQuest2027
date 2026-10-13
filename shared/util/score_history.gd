class_name ScoreHistory
extends RefCounted
## Versioned, UI-neutral score/rating history boundary. It normalizes legacy game payloads but never
## calculates rewards, ratings, ranks, quests, or match outcomes; those remain consumer policy.

const SCHEMA_VERSION := 1
const DETAIL := &"detail"
const POINT := &"point"
const ROLLUP := &"rollup"


static func from_legacy(entries: Array, current_value: Variant, value_name: String = "Score") -> Dictionary:
	var samples: Array = []
	var cursor := 0
	for index: int in entries.size():
		var raw: Variant = entries[index]
		if not raw is Dictionary:
			continue
		var entry: Dictionary = raw
		var count := maxi(1, int(entry.get("match_count", 1)))
		var before: float = float(entry.get("score_before", 0))
		var after: float = float(entry.get("score_after", before))
		var kind := StringName(str(entry.get("kind", "detail")))
		var sample := {
			"id": str(entry.get("match_id", "sample-%d" % (index + 1))),
			"kind": kind,
			"count": count,
			"x_start": cursor + 1,
			"x_end": cursor + count,
			"open": before,
			"high": float(entry.get("score_high", maxf(before, after))),
			"low": float(entry.get("score_low", minf(before, after))),
			"close": after,
			"delta": float(entry.get("score_delta", after - before)),
			"outcome": "win" if bool(entry.get("won", false)) else "loss",
			"timestamp": int(entry.get("settled_at", 0)),
			"details": entry.duplicate(true),
		}
		if kind == ROLLUP:
			sample["outcome"] = "aggregate"
		samples.append(sample)
		cursor += count
	return {
		"schema_version": SCHEMA_VERSION,
		"value_name": value_name,
		"current_value": current_value,
		"represented_count": cursor,
		"samples": samples,
	}


static func validate(series: Variant) -> String:
	if not series is Dictionary:
		return "Score history must be a Dictionary."
	if int(series.get("schema_version", 0)) != SCHEMA_VERSION:
		return "Unsupported score history schema version."
	var samples: Variant = series.get("samples")
	if not samples is Array:
		return "Score history samples must be an Array."
	var previous_x := 0
	var previous_close: Variant = null
	for index: int in samples.size():
		var raw: Variant = samples[index]
		if not raw is Dictionary:
			return "Score history sample %d must be a Dictionary." % index
		var sample: Dictionary = raw
		for key: String in ["open", "high", "low", "close"]:
			var number: Variant = sample.get(key)
			if not (number is int or number is float) or not is_finite(float(number)):
				return "Score history sample %d has invalid %s." % [index, key]
		var count := int(sample.get("count", 0))
		var x_start := int(sample.get("x_start", 0))
		var x_end := int(sample.get("x_end", 0))
		if count < 1 or x_start != previous_x + 1 or x_end != x_start + count - 1:
			return "Score history sample %d has a discontinuous represented range." % index
		if float(sample.high) < maxf(float(sample.open), float(sample.close)) \
				or float(sample.low) > minf(float(sample.open), float(sample.close)):
			return "Score history sample %d has invalid high/low bounds." % index
		if previous_close != null and not is_equal_approx(float(sample.open), float(previous_close)):
			return "Score history sample %d breaks value continuity." % index
		previous_x = x_end
		previous_close = sample.close
	if int(series.get("represented_count", previous_x)) != previous_x:
		return "Score history represented_count does not match its samples."
	if previous_close != null and series.has("current_value") \
			and not is_equal_approx(float(series.current_value), float(previous_close)):
		return "Score history current_value does not match its final sample."
	return ""


static func samples(series: Dictionary) -> Array:
	return series.get("samples", []).duplicate(true)


static func legacy_details(sample: Dictionary) -> Dictionary:
	var detail: Variant = sample.get("details", {})
	return detail.duplicate(true) if detail is Dictionary else {}
