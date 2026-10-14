class_name RuntimeWorkMetrics
extends RefCounted
## Bounded diagnostic samples. No timers, scene state, rule values or RNG are touched.
const SAMPLE_LIMIT := 256
const CATEGORY_LIMIT := 64
static var enabled: bool = "--measure-mini-games" in OS.get_cmdline_user_args()
static var _categories: Dictionary = {}

static func record(category: StringName, elapsed_us: int, counters: Dictionary = {}) -> void:
	if not enabled: return
	if not _categories.has(category):
		if _categories.size() >= CATEGORY_LIMIT: return
		_categories[category] = {"count": 0, "total_us": 0, "max_us": 0,
			"samples": PackedInt64Array(), "cursor": 0, "counters": {}}
	var metric: Dictionary = _categories[category]
	var duration := maxi(0, elapsed_us)
	metric.count += 1
	metric.total_us += duration
	metric.max_us = maxi(int(metric.max_us), duration)
	var samples: PackedInt64Array = metric.samples
	if samples.size() < SAMPLE_LIMIT: samples.append(duration)
	else:
		samples[int(metric.cursor)] = duration
		metric.cursor = (int(metric.cursor) + 1) % SAMPLE_LIMIT
	metric.samples = samples
	metric.counters = counters.duplicate(true)

static func snapshot(category: StringName = &"") -> Dictionary:
	if category == &"":
		var all: Dictionary = {}
		for key: StringName in _categories: all[str(key)] = snapshot(key)
		return all
	if not _categories.has(category): return {}
	var metric: Dictionary = _categories[category]
	var samples: PackedInt64Array = (metric.samples as PackedInt64Array).duplicate()
	samples.sort()
	return {"count": int(metric.count), "mean_us": float(metric.total_us) / maxf(1, float(metric.count)),
		"max_us": int(metric.max_us), "p50_us": _percentile(samples, 0.5),
		"p95_us": _percentile(samples, 0.95), "p99_us": _percentile(samples, 0.99),
		"sample_count": samples.size(), "counters": metric.counters.duplicate(true)}

static func _percentile(samples: PackedInt64Array, fraction: float) -> int:
	return int(samples[mini(samples.size() - 1, maxi(0, ceili(samples.size() * fraction) - 1))]) if not samples.is_empty() else 0

static func reset() -> void:
	_categories.clear()
