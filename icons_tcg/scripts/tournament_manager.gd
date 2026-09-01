## TournamentManager — orchestrates a full tournament run.
## Sits between the bracket UI (future) and TCGMatchManager.
## Handles win/loss routing, exotic rewards, and bracket transitions.
## Not an autoload — instantiated per tournament session.
class_name TournamentManager
extends Node

# ---------------------------------------------------------------------------
# Signals
# ---------------------------------------------------------------------------

signal tournament_started(bracket_id: StringName)
signal round_starting(challenge: IconChallenge, round_num: int, bracket_type: Constants.BracketType)
signal round_won(challenge: IconChallenge, is_first_clear: bool)
signal round_lost(challenge: IconChallenge)
signal dropped_to_losers()
signal tournament_failed()
signal bracket_completed(bracket_type: Constants.BracketType, bracket_id: StringName)

# ---------------------------------------------------------------------------
# State
# ---------------------------------------------------------------------------

## The currently active bracket (switches from winners to losers on first loss).
var active_bracket: TournamentBracket = null

## Progress tracker for the current tournament run.
var progress: BracketProgress = null

## Always the winners bracket passed to start_tournament (used for losers lookup).
var _winners_bracket: TournamentBracket = null

## The losers bracket, loaded lazily on first transition.
var _losers_bracket: TournamentBracket = null

## The match manager for the current round (created fresh each round).
var _match_manager: TCGMatchManager = null

## The player's deck for this tournament. Must be set before calling begin_current_round().
var player_deck: DeckDefinition = null

# ---------------------------------------------------------------------------
# Setup
# ---------------------------------------------------------------------------

## Reaches StatsMgr through the scene tree rather than its global autoload identifier.
## StatsMgr is part of the ProfileMgr autoload cluster whose cyclic dependency makes its
## compile-time global identifier resolve non-deterministically as "Identifier not found"
## (see profile_manager.gd::_sibling). The /root/ lookup resolves at runtime — StatsMgr is
## always registered by the time a tournament round is being played.
func _stats() -> Node:
	return get_node("/root/StatsMgr")

## Starts or resumes a tournament. bracket must be the WINNERS bracket.
## Pass existing_progress to resume a saved run, or null to create fresh progress.
func start_tournament(bracket: TournamentBracket, existing_progress: BracketProgress) -> void:
	active_bracket = bracket
	_winners_bracket = bracket

	if existing_progress != null:
		progress = existing_progress
	else:
		progress = TournamentMgr.get_or_create(bracket.bracket_id)

	# Initialize round counter for a brand-new run.
	if progress.current_round == -1:
		progress.current_round = 0

	# If resuming mid-losers, load the losers bracket and switch active.
	if progress.current_bracket_type == Constants.BracketType.LOSERS:
		_losers_bracket = _find_losers_bracket()
		if _losers_bracket != null:
			active_bracket = _losers_bracket
		else:
			push_warning("TournamentManager: no losers bracket found for act %d" % bracket.act)

	tournament_started.emit(bracket.bracket_id)

# ---------------------------------------------------------------------------
# Round flow
# ---------------------------------------------------------------------------

## Prepares and launches the current round's match via TCGMatchManager.
func begin_current_round() -> void:
	if active_bracket == null or progress == null:
		push_warning("TournamentManager.begin_current_round: not initialized")
		return

	var challenge: IconChallenge = progress.get_current_challenge(active_bracket)
	if challenge == null:
		push_warning("TournamentManager.begin_current_round: no challenge at round %d" % progress.current_round)
		return

	if player_deck == null:
		push_warning("TournamentManager.begin_current_round: player_deck is null")
		return

	round_starting.emit(challenge, progress.current_round, progress.current_bracket_type)

	# Tear down any previous match manager.
	if _match_manager != null:
		if _match_manager.match_ended.is_connected(on_match_ended):
			_match_manager.match_ended.disconnect(on_match_ended)
		_match_manager.queue_free()
		_match_manager = null

	_match_manager = TCGMatchManager.new()
	add_child(_match_manager)
	_match_manager.match_ended.connect(on_match_ended)
	_match_manager.setup_match(
		player_deck,
		challenge.deck,
		challenge.ai_personality,
		active_bracket.season_filter
	)
	_match_manager.start_match()

## Connected to TCGMatchManager.match_ended. Routes to win or loss handling.
func on_match_ended(result: String) -> void:
	if active_bracket == null or progress == null:
		return

	# Capture challenge at the current round before record_win/loss advances the index.
	var challenge: IconChallenge = active_bracket.get_round(progress.current_round)
	if challenge == null:
		return

	# Fold the round's detail stats and outcome into the profile (damage by element, creatures
	# slain, win streak) before routing to win/loss handling.
	#
	# Batched: these two records plus whatever _handle_win/_handle_loss add (a bracket clear reaches
	# record_tournament_won) were one full profile write each. Both of this function's early returns
	# sit ABOVE this point, and the match statement below cannot return past it, so the batch always
	# closes.
	_stats().begin_batch()
	if _match_manager != null:
		_stats().record_match_stats(_match_manager.get_match_stats())
	_stats().record_match_result(result == "victory")

	match result:
		"victory":
			_handle_win(challenge)
		"defeat", "draw":
			_handle_loss(challenge)
	_stats().end_batch()

## Handles a round win: awards exotic on first clear, advances round, checks completion.
func _handle_win(challenge: IconChallenge) -> void:
	var was_first_clear: bool = false

	if challenge.exotic_card_id != &"" and challenge.first_clear_only:
		if not progress.is_first_clear(challenge.icon_id):
			was_first_clear = true
			_award_exotic(challenge)

	progress.record_win(challenge.icon_id)
	round_won.emit(challenge, was_first_clear)

	# Check if all rounds in the current bracket half are cleared.
	if progress.current_round >= active_bracket.get_round_count():
		_on_bracket_half_completed()

## Handles a round loss: transitions to losers or signals full elimination.
func _handle_loss(challenge: IconChallenge) -> void:
	round_lost.emit(challenge)
	var prev_type: Constants.BracketType = progress.current_bracket_type
	progress.record_loss()

	if progress.needs_restart():
		tournament_failed.emit()
		return

	# If we just transitioned from winners to losers, load the losers bracket.
	if prev_type == Constants.BracketType.WINNERS:
		if _losers_bracket == null:
			_losers_bracket = _find_losers_bracket()
		if _losers_bracket != null:
			active_bracket = _losers_bracket
		else:
			push_warning("TournamentManager: no losers bracket found for act %d" % _winners_bracket.act)
		dropped_to_losers.emit()

## Called when all rounds in the current bracket half are cleared.
func _on_bracket_half_completed() -> void:
	var completed_type: Constants.BracketType = progress.current_bracket_type
	if completed_type == Constants.BracketType.WINNERS:
		progress.tournament_complete_winners = true
	else:
		progress.tournament_complete_losers = true
	_stats().record_tournament_won()
	bracket_completed.emit(completed_type, progress.bracket_id)

# ---------------------------------------------------------------------------
# Exotic reward delivery
# ---------------------------------------------------------------------------

## Awards the exotic card for the given challenge.
## S27 brackets → exotic datashard (deferred open from CyberGIRL).
## S25/S26 brackets → direct add to CardCollectionMgr.
## The datashard route is only taken when the layer stack exists: the ONLY code that can
## take a shard back out of DatashardInventory is the ff27 datashard opener, which is
## reached through the CyberGIRL. Without it (the `tcg_only` standalone) a shard is a
## black hole, so the reward falls back to the direct grant every other act uses.
func _award_exotic(challenge: IconChallenge) -> void:
	if active_bracket.act == Constants.Season.S27 and BuildProfile.has_layer_stack():
		_deliver_as_datashard(challenge)
	else:
		CardCollectionMgr.add_card(
			challenge.exotic_card_id,
			"bracket_" + str(active_bracket.bracket_id)
		)

## Creates an exotic Datashard with the card pre-assigned and adds it to DatashardInventory.
func _deliver_as_datashard(challenge: IconChallenge) -> void:
	var shard: Datashard = Datashard.new()
	shard.shard_id = StringName("exotic_" + str(challenge.icon_id))
	shard.rarity = Constants.Rarity.EXOTIC
	shard.contains_card = true
	shard.pre_assigned_card_id = challenge.exotic_card_id
	shard.source = "bracket"
	shard.bracket_id = active_bracket.bracket_id
	DatashardInventory.add_shard(shard)

# ---------------------------------------------------------------------------
# Losers bracket lookup
# ---------------------------------------------------------------------------

## Scans the brackets directory for the losers bracket matching _winners_bracket.act.
func _find_losers_bracket() -> TournamentBracket:
	# ResourceLibrary handles the exported-build `.tres.remap` naming a bare filter would miss —
	# without it the losers bracket is unreachable in a shipped build.
	for path: String in ResourceLibrary.list_resource_paths("res://shared/data/brackets/"):
		var res: Resource = load(path)
		if res is TournamentBracket:
			var tb: TournamentBracket = res as TournamentBracket
			if tb.act == _winners_bracket.act and tb.bracket_type == Constants.BracketType.LOSERS:
				return tb
	return null

# ---------------------------------------------------------------------------
# UI data
# ---------------------------------------------------------------------------

## Returns per-round display data for the bracket UI (populated in a later phase).
## Each entry: {icon_name, portrait, personality_hint, is_cleared, is_current, is_locked}
func get_bracket_display_data() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	if active_bracket == null or progress == null:
		return result

	for i: int in range(active_bracket.get_round_count()):
		var ch: IconChallenge = active_bracket.get_round(i)
		var personality_hint: String = ""
		if ch != null and ch.ai_personality != null:
			personality_hint = Constants.AIPersonalityMode.keys()[ch.ai_personality.mode]

		result.append({
			"icon_name": ch.icon_name if ch != null else "",
			"portrait": ch.portrait if ch != null else null,
			"personality_hint": personality_hint,
			"is_cleared": i < progress.current_round,
			"is_current": i == progress.current_round,
			"is_locked": i > progress.current_round,
		})
	return result
