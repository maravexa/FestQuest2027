## BracketSelectorUI — shows available tournament brackets and manages a tournament run.
## Attached to icons_tcg/scenes/bracket_selector.tscn.
##
## Back-navigation contract:
##   - Implements setup(context: Dictionary) — called by GameLayerMgr after instantiation.
##   - Uses GameLayerMgr.pop_layer() to go back — never queue_free() itself.
##   - Never directly references the parent layer — communicates via signals or autoloads only.
class_name BracketSelectorUI
extends Control

## Context from GameLayerMgr.
var context: Dictionary = {}
## Defaults to Season 25 alone — what a fresh profile has. Which brackets actually list is decided by
## BracketSelector against GameLayerMgr's active seasons, themselves narrowed by the profile's season
## unlocks, so a wider context here can never surface a locked season's brackets.
var season_filter: Array = [Constants.Season.S25]

## Currently selected bracket.
var _selected_bracket: TournamentBracket = null

## Active tournament manager (created when a bracket is selected and match begins).
var _tournament_manager: TournamentManager = null

## Selector helper (stateless RefCounted).
var _selector: BracketSelector = BracketSelector.new()

# Node references.
@onready var _bracket_list: VBoxContainer = $MainVBox/BracketListScroll/BracketListContainer
@onready var _detail_panel: PanelContainer = $MainVBox/DetailPanel
@onready var _bracket_name_label: Label = $MainVBox/DetailPanel/DetailVBox/BracketNameLabel
@onready var _rounds_container: VBoxContainer = $MainVBox/DetailPanel/DetailVBox/RoundsScroll/RoundsContainer
@onready var _begin_btn: Button = $MainVBox/DetailPanel/DetailVBox/BeginRoundButton
@onready var _status_label: Label = $MainVBox/StatusLabel

func _ready() -> void:
	_begin_btn.pressed.connect(_on_begin_round_pressed)
	preload("res://shared/ui/design/compatibility.gd").action(_begin_btn)
	_bracket_name_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	# The unified top bar, same as every other mini-game screen; its red ✕ is this screen's back
	# control (it replaced a full-width "< Back to Icons TCG" button along the bottom, then a
	# floating ✕). The scene's column drops below the bar's band.
	var profile_bar: ProfileBar = ProfileBar.new()
	profile_bar.exit_action = _on_back_pressed
	add_child(profile_bar)
	var vbox: Control = get_node_or_null("MainVBox")
	if vbox != null:
		vbox.offset_top = 150.0
	_detail_panel.visible = false
	# Populate with the default season filter; setup() will refresh if a filtered context arrives.
	# These two lines used to sit at the BOTTOM OF _unhandled_input, so the list was built only
	# after the player pressed Esc — i.e. never, since Esc also leaves the screen. It went unnoticed
	# because this script had not compiled since BracketProgress's registry moved to TournamentMgr.
	_populate_bracket_list()


## Esc / pad-B leaves the selector immediately.
func _unhandled_input(event: InputEvent) -> void:
	if not event.is_action_pressed(&"ui_cancel"):
		return
	# Consumed before leaving: backing out pops the layer, after which get_viewport() is null.
	get_viewport().set_input_as_handled()
	_on_back_pressed()

## Called by GameLayerMgr immediately after add_child (after _ready has run).
func setup(ctx: Dictionary) -> void:
	context = ctx
	if ctx.has("season_filter"):
		season_filter = ctx["season_filter"]
	# Refresh the bracket list with the correct season filter from context.
	_populate_bracket_list()

# ---------------------------------------------------------------------------
# Bracket list population
# ---------------------------------------------------------------------------

func _populate_bracket_list() -> void:
	# Clear existing entries.
	for child in _bracket_list.get_children():
		child.queue_free()

	# Update season filter on the selector so it reflects current context.
	var brackets: Array[TournamentBracket] = _selector.get_available_brackets()

	if brackets.is_empty():
		var lbl: Label = Label.new()
		lbl.text = "No brackets available."
		_bracket_list.add_child(lbl)
		return

	for bracket: TournamentBracket in brackets:
		_create_bracket_entry(bracket)

	# Seed keyboard/controller focus on the first bracket so the list is navigable without a mouse.
	# It used to sit on the BACK button at the bottom of the screen; that button is the floating ✕
	# now, and the list is the thing a player actually walks.
	_focus_first_bracket.call_deferred()

## Focuses the first bracket row, if the list has one.
func _focus_first_bracket() -> void:
	for child: Node in _bracket_list.get_children():
		if child is Button and not (child as Button).disabled:
			(child as Button).grab_focus()
			return

func _create_bracket_entry(bracket: TournamentBracket) -> void:
	var btn: Button = Button.new()
	var progress: BracketProgress = _selector.get_progress_for_bracket(bracket.bracket_id)

	var type_label: String = "Winners" if bracket.bracket_type == Constants.BracketType.WINNERS else "Losers"
	var act_label: String = _act_label(bracket.act)
	var status: String = _bracket_status(progress)

	btn.text = "%s — %s Bracket  %s" % [act_label, type_label, status]
	preload("res://shared/ui/design/compatibility.gd").action(btn)
	btn.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	btn.pressed.connect(_on_bracket_selected.bind(bracket))
	_bracket_list.add_child(btn)

func _act_label(season: Constants.Season) -> String:
	match season:
		Constants.Season.S25:
			return "Act 1 (S25)"
		Constants.Season.S26:
			return "Act 2 (S26)"
		Constants.Season.S27:
			return "FF27 (S27)"
		_:
			return "Unknown"

func _bracket_status(progress: BracketProgress) -> String:
	if progress.tournament_complete_winners and progress.tournament_complete_losers:
		return "[COMPLETE]"
	if progress.current_round > 0:
		return "[IN PROGRESS]"
	return ""

# ---------------------------------------------------------------------------
# Bracket selection and detail view
# ---------------------------------------------------------------------------

func _on_bracket_selected(bracket: TournamentBracket) -> void:
	_selected_bracket = bracket
	_detail_panel.visible = true
	_status_label.text = ""
	_refresh_bracket_detail()

func _refresh_bracket_detail() -> void:
	if _selected_bracket == null:
		return

	# Tear down any prior tournament manager.
	_cleanup_tournament_manager()

	# Create a fresh tournament manager for this selection.
	_tournament_manager = TournamentManager.new()
	add_child(_tournament_manager)
	_connect_tournament_signals()

	var progress: BracketProgress = _selector.get_progress_for_bracket(_selected_bracket.bracket_id)

	# TournamentManager expects the winners bracket always; pass winners even if showing losers.
	var winners_bracket: TournamentBracket = _resolve_winners_bracket(_selected_bracket)
	_tournament_manager.start_tournament(winners_bracket, progress)

	# Set a default player deck (test deck fallback for Phase 5).
	_tournament_manager.player_deck = load("res://icons_tcg/data/test/test_player_deck.tres")

	_update_detail_display()

func _resolve_winners_bracket(bracket: TournamentBracket) -> TournamentBracket:
	if bracket.bracket_type == Constants.BracketType.WINNERS:
		return bracket
	# Find the matching winners bracket by act.
	var all_brackets: Array[TournamentBracket] = _selector.get_available_brackets()
	for b: TournamentBracket in all_brackets:
		if b.act == bracket.act and b.bracket_type == Constants.BracketType.WINNERS:
			return b
	# Fallback: return the bracket as-is (will show a warning in TournamentManager).
	return bracket

func _update_detail_display() -> void:
	if _tournament_manager == null or _selected_bracket == null:
		return

	var active_bracket: TournamentBracket = _tournament_manager.active_bracket
	if active_bracket == null:
		return

	var type_label: String = "Winners" if active_bracket.bracket_type == Constants.BracketType.WINNERS else "Losers"
	_bracket_name_label.text = "%s — %s Bracket" % [_act_label(active_bracket.act), type_label]

	# Clear and rebuild round entries.
	for child in _rounds_container.get_children():
		child.queue_free()

	var round_data: Array[Dictionary] = _tournament_manager.get_bracket_display_data()
	for i: int in range(round_data.size()):
		var rd: Dictionary = round_data[i]
		_create_round_entry(i + 1, rd)

	_begin_btn.disabled = _tournament_manager.progress == null or \
		_tournament_manager.progress.current_round >= active_bracket.get_round_count()

func _create_round_entry(round_num: int, rd: Dictionary) -> void:
	var lbl: Label = Label.new()
	var prefix: String = ""
	if rd.get("is_cleared", false):
		prefix = "[✓] "
	elif rd.get("is_current", false):
		prefix = "[→] "
	else:
		prefix = "[ ] "

	var icon_name: String = rd.get("icon_name", "???")
	var personality: String = rd.get("personality_hint", "")
	var locked_suffix: String = "  (locked)" if rd.get("is_locked", false) else ""

	lbl.text = "%sRound %d: %s  (%s)%s" % [prefix, round_num, icon_name, personality, locked_suffix]
	lbl.modulate = Color(0.5, 0.5, 0.5) if rd.get("is_locked", false) else Color.WHITE
	_rounds_container.add_child(lbl)

# ---------------------------------------------------------------------------
# Begin round
# ---------------------------------------------------------------------------

func _on_begin_round_pressed() -> void:
	if _tournament_manager == null:
		return
	_status_label.text = "Round starting..."
	_begin_btn.disabled = true
	_tournament_manager.begin_current_round()

# ---------------------------------------------------------------------------
# Tournament signal handlers
# ---------------------------------------------------------------------------

func _connect_tournament_signals() -> void:
	_tournament_manager.round_won.connect(_on_round_won)
	_tournament_manager.round_lost.connect(_on_round_lost)
	_tournament_manager.dropped_to_losers.connect(_on_dropped_to_losers)
	_tournament_manager.tournament_failed.connect(_on_tournament_failed)
	_tournament_manager.bracket_completed.connect(_on_bracket_completed)

func _on_round_won(challenge: IconChallenge, is_first_clear: bool) -> void:
	var msg: String = "Victory vs %s!" % challenge.icon_name
	if is_first_clear and challenge.exotic_card_id != &"":
		msg += "  [Exotic card awarded!]"
	_status_label.text = msg
	_update_detail_display()

func _on_round_lost(challenge: IconChallenge) -> void:
	_status_label.text = "Defeated by %s." % challenge.icon_name
	_update_detail_display()

func _on_dropped_to_losers() -> void:
	_status_label.text = "Dropped to Losers Bracket."
	_update_detail_display()

func _on_tournament_failed() -> void:
	_status_label.text = "Tournament over. You can restart."
	_begin_btn.disabled = true
	_cleanup_tournament_manager()

func _on_bracket_completed(bracket_type: Constants.BracketType, _bracket_id: StringName) -> void:
	var type_name: String = "Winners" if bracket_type == Constants.BracketType.WINNERS else "Losers"
	_status_label.text = "%s Bracket complete! Returning to bracket list." % type_name
	_cleanup_tournament_manager()
	_detail_panel.visible = false
	_populate_bracket_list()

# ---------------------------------------------------------------------------
# Cleanup
# ---------------------------------------------------------------------------

func _cleanup_tournament_manager() -> void:
	if _tournament_manager != null and is_instance_valid(_tournament_manager):
		if _tournament_manager.round_won.is_connected(_on_round_won):
			_tournament_manager.round_won.disconnect(_on_round_won)
		if _tournament_manager.round_lost.is_connected(_on_round_lost):
			_tournament_manager.round_lost.disconnect(_on_round_lost)
		if _tournament_manager.dropped_to_losers.is_connected(_on_dropped_to_losers):
			_tournament_manager.dropped_to_losers.disconnect(_on_dropped_to_losers)
		if _tournament_manager.tournament_failed.is_connected(_on_tournament_failed):
			_tournament_manager.tournament_failed.disconnect(_on_tournament_failed)
		if _tournament_manager.bracket_completed.is_connected(_on_bracket_completed):
			_tournament_manager.bracket_completed.disconnect(_on_bracket_completed)
		_tournament_manager.queue_free()
	_tournament_manager = null

func _exit_tree() -> void:
	_cleanup_tournament_manager()

# ---------------------------------------------------------------------------
# Back navigation
# ---------------------------------------------------------------------------

func _on_back_pressed() -> void:
	GameLayerMgr.pop_layer()
