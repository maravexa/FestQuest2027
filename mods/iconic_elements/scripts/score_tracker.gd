extends "res://shared/ui/score_history_overlay.gd"
## Iconic Elements adapter for the shared history screen. Score arithmetic, challenge vocabulary and
## catalogue artwork remain ruleset-owned; only normalized presentation crosses the shared boundary.

const Adapter = preload("res://mods/iconic_elements/scripts/card_adapter.gd")
const LEVEL_NAMES := ["Level 0", "Level 1", "Level 2", "Level 3", "Level 4", "Top 50", "False God"]

var current_score := 0
var catalog: RefCounted


func configure(entries: Array, score: int, source_catalog: RefCounted = null) -> void:
	current_score = score
	catalog = source_catalog
	var normalized := HistoryModel.from_legacy(entries, score, "Score")
	set_series(normalized, {
		"title": "SCORE TRACKER",
		"value_label": "Score",
		"detail_title": "MATCH RESULTS",
		"theme_context": &"tcg_menu",
		"accent": Color("e8c77c"),
		"empty_chart_text": "No campaign matches recorded yet.",
		"empty_detail_text": "Select a graph point to inspect that match.\n\nMatch-by-match tracking starts with the next settled Campaign result.",
	}, Callable(self, "_elements_detail"), Callable(self, "_elements_portrait"))


func _elements_detail(sample: Dictionary, _index: int) -> Dictionary:
	var entry := HistoryModel.legacy_details(sample)
	var first := int(sample.get("x_start", 1))
	var last := int(sample.get("x_end", first))
	var heading := "MATCH %d" % last if first == last else "MATCHES %d–%d" % [first, last]
	var portrait_id := str(entry.get("opponent_portrait_id", ""))
	if str(entry.get("kind", "detail")) == "rollup":
		return {
			"heading": heading,
			"portrait_id": portrait_id,
			"body": "[b]CONSOLIDATED HISTORY[/b]\n\n%d matches\nWins: %d\nLosses: %d\nScore: %d → %d\nRange: %d–%d" % [
				int(entry.get("match_count", 1)), int(entry.get("wins", 0)), int(entry.get("losses", 0)),
				int(entry.get("score_before", 0)), int(entry.get("score_after", 0)),
				int(entry.get("score_low", 0)), int(entry.get("score_high", 0))],
		}
	if str(entry.get("kind", "detail")) == "point":
		var point_delta := int(entry.get("score_delta", 0))
		return {
			"heading": heading,
			"portrait_id": portrait_id,
			"body": "[b]%s[/b]\n\nOlder match details were consolidated.\n\nScore change: %s%d\nScore: %d → %d" % [
				"VICTORY" if bool(entry.get("won", false)) else "DEFEAT",
				"+" if point_delta >= 0 else "", point_delta,
				int(entry.get("score_before", 0)), int(entry.get("score_after", 0))],
		}
	var level := clampi(int(entry.get("level", 0)), 0, LEVEL_NAMES.size() - 1)
	var delta := int(entry.get("score_delta", 0))
	var opponent := str(entry.get("opponent", "")).strip_edges()
	if opponent.is_empty():
		opponent = "Unknown opponent"
	var deck_name := str(entry.get("opponent_deck", opponent)).strip_edges()
	return {
		"heading": heading,
		"portrait_id": portrait_id,
		"body": "[b]%s[/b]\n\nChallenge: %s\nOpponent: %s\nDeck: %s\nMatch length: %s\nTurns: %d\nYour HP: %d / %d\nOpponent HP: %d / %d\nCards remaining: %d / %d\nScore change: %s%d\nScore: %d → %d\nPlayed: %s" % [
			"VICTORY" if bool(entry.get("won", false)) else "DEFEAT",
			LEVEL_NAMES[level], opponent, deck_name,
			_format_duration(int(entry.get("match_duration_seconds", 0))), int(entry.get("turns", 1)),
			int(entry.get("player_hp", 0)), int(entry.get("max_hp", 100)),
			int(entry.get("opponent_hp", 0)), int(entry.get("opponent_max_hp", 100)),
			int(entry.get("player_deck_remaining", 0)), int(entry.get("opponent_deck_remaining", 0)),
			"+" if delta >= 0 else "", delta,
			int(entry.get("score_before", 0)), int(entry.get("score_after", 0)),
			_format_time(int(entry.get("settled_at", 0))),
		],
	}


func _elements_portrait(_sample: Dictionary, presentation: Dictionary) -> Texture2D:
	var id := str(presentation.get("portrait_id", ""))
	if catalog != null and catalog.get("cards") is Dictionary:
		return Adapter.card_art(catalog.cards.get(id, {}))
	return null


func _format_duration(seconds: int) -> String:
	return "Unknown" if seconds <= 0 else "%d:%02d" % [seconds / 60, seconds % 60]


func _format_time(timestamp: int) -> String:
	if timestamp <= 0:
		return "Unknown"
	var date: Dictionary = Time.get_datetime_dict_from_unix_time(timestamp)
	return "%04d-%02d-%02d %02d:%02d UTC" % [date.year, date.month, date.day, date.hour, date.minute]
