extends "res://shared/ui/score_history_overlay.gd"
## Iconic Elements adapter for the shared history screen. Score arithmetic, challenge vocabulary and
## catalogue artwork remain ruleset-owned; only normalized presentation crosses the shared boundary.

const Adapter = preload("res://mods/iconic_elements/scripts/card_adapter.gd")
const LEVEL_NAMES := ["Level 0", "Level 1", "Level 2", "Level 3", "Level 4", "Top 50", "False God"]

var initial_currency := false
var current_score := 0
var _score_series: Dictionary = {}
var _score_options: Dictionary = {}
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
	_score_series = series.duplicate(true)
	_score_options = options.duplicate(true)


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

func _ready() -> void:
	super._ready()
	var tabs := HBoxContainer.new()
	var column := _header.get_parent()
	column.add_child(tabs)
	column.move_child(tabs, _header.get_index() + 1)
	var group := ButtonGroup.new()
	for title in ["SCORE", "CURRENCY"]:
		var button := Button.new()
		button.text = title
		button.toggle_mode = true
		button.button_group = group
		button.button_pressed = (title == "CURRENCY") == initial_currency
		button.custom_minimum_size = Vector2(140, 44)
		button.pressed.connect(_select_history.bind(title == "CURRENCY"))
		tabs.add_child(button)
	var accounts := Button.new()
	accounts.text = "ACCOUNTS"
	accounts.custom_minimum_size = Vector2(140, 44)
	accounts.pressed.connect(func() -> void:
		var screen: Control = preload("res://shared/ui/currency_accounts.gd").new()
		screen.configure(preload("res://shared/util/game_currency.gd").for_context(5))
		add_child(screen)
		screen.closed.connect(screen.queue_free))
	tabs.add_child(accounts)
	if initial_currency: _select_history(true)

func _select_history(currency: bool) -> void:
	if not currency:
		set_series(_score_series, _score_options, _elements_detail, _elements_portrait)
		return
	const ID := "iconic_elements:electrum"
	var result: Error = CurrencyMgr.ensure_currency_history(ID)
	if result != OK:
		_result_body.text = "Currency history could not be opened safely: " + error_string(result)
		return
	var entries: Array = CurrencyMgr.get_currency_history(ID)
	set_series(HistoryModel.from_legacy(entries, CurrencyMgr.get_currency(ID), "Electrum"), {
		"title": "CURRENCY HISTORY", "value_label": "Electrum", "axis_label": "TRANSACTION",
		"theme_context": &"tcg_menu", "value_formatter": func(value: Variant) -> String: return str(int(value))
	}, _currency_detail)

func _currency_detail(sample: Dictionary, _index: int) -> Dictionary:
	var row: Dictionary = HistoryModel.legacy_details(sample)
	return {"heading": "OPENING BALANCE" if row.get("opening", false) else "TRANSACTION %d" % int(sample.x_end),
		"body": "[b]%s[/b]\n\nChange: %+d Electrum\nBalance: %d → %d\nRecorded: %s" % [
			Adapter.escaped(str(row.get("reason", "Balance adjustment"))), int(sample.delta), int(sample.open), int(sample.close), _format_time(int(sample.timestamp))]}
