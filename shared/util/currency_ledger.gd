extends RefCounted
## Exact integer ledger validation. Charts are derived views, never persistence.
static func reconcile(rows: Array, id: String, balance: int) -> String:
	if rows.is_empty(): return "History has not started."
	var previous := -1
	for raw: Variant in rows:
		if not raw is Dictionary: return "Invalid transaction."
		var row: Dictionary = raw
		if str(row.get("currency_id", "")) != id: return "Mixed accounts."
		for key: String in ["score_before", "score_delta", "score_after", "settled_at"]:
			var value: Variant = row.get(key)
			if not (value is int or value is float) or not is_finite(float(value)) or float(value) != floor(float(value)): return "Invalid amount/date."
		if not row.get("reason") is String or not row.get("game_id", "") is String: return "Invalid provenance."
		if int(row.score_before) < 0 or int(row.score_after) < 0 or int(row.score_before) + int(row.score_delta) != int(row.score_after): return "Invalid balance change."
		if previous >= 0 and int(row.score_before) != previous: return "Balance discontinuity."
		previous = int(row.score_after)
	if not rows[0].get("opening", false) or int(rows[0].score_delta) != 0: return "Missing opening balance."
	return "" if previous == balance else "Ledger does not reconcile with balance."

## Inclusive chronological row range; UTC time window [from, until).
## game_id selects recorded balance observations, NOT a separate game balance.
static func select(rows: Array, id: String, first: int = 0, last: int = -1, from_time: int = 0, until_time: int = 0, game_id: String = "") -> Array:
	var result: Array = []
	for i: int in rows.size():
		var row: Dictionary = rows[i]
		if str(row.get("currency_id", "")) != id or i < first or (last >= 0 and i > last): continue
		var timestamp := int(row.get("settled_at", 0))
		if timestamp < from_time or (until_time > 0 and timestamp >= until_time): continue
		if not game_id.is_empty() and str(row.get("game_id", "")) != game_id: continue
		result.append(row.duplicate(true))
	return result

## OHLC uses actual account balances, including both sides of every included mutation.
## Time buckets align to Unix/UTC boundaries; empty buckets are omitted, never fabricated.
static func candles(rows: Array, id: String, bundle: int = 1, seconds: int = 0) -> Array:
	var result: Array = []
	var ordinal := 0
	var last_key := -1
	for row: Dictionary in rows:
		if str(row.get("currency_id", "")) != id: continue
		var timestamp := int(row.get("settled_at", 0))
		var key := int(timestamp / float(seconds)) if seconds > 0 else int(ordinal / float(maxi(bundle, 1)))
		var before := int(row.score_before)
		var after := int(row.score_after)
		if result.is_empty() or key != last_key:
			result.append({"id": "%s:%d" % [id, ordinal], "kind": "rollup", "count": 0, "x_start": ordinal + 1, "x_end": ordinal + 1,
				"open": before, "close": after, "high": maxi(before, after), "low": mini(before, after), "timestamp": timestamp,
				"timestamp_start": timestamp, "timestamp_end": timestamp, "currency_id": id, "details": {"rows": []}})
		var candle: Dictionary = result.back()
		candle.count += 1
		candle.x_end = ordinal + 1
		candle.close = after
		candle.timestamp_end = timestamp
		candle.high = maxi(int(candle.high), maxi(before, after))
		candle.low = mini(int(candle.low), mini(before, after))
		candle.delta = int(candle.close) - int(candle.open)
		candle.outcome = "win" if candle.delta >= 0 else "loss"
		candle.details.rows.append(row)
		ordinal += 1
		last_key = key
	return result
