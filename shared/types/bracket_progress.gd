## BracketProgress — tracks a player's current position in a tournament run.
## Persisted in save data. first_clears survives tournament restarts (exotic drops once, ever).
## One BracketProgress exists per bracket_id; registered globally for SaveManager access.
class_name BracketProgress
extends Resource

# ---------------------------------------------------------------------------
# Static registry — allows SaveManager to iterate all active progress objects.
# ---------------------------------------------------------------------------

static var _registry: Dictionary = {}  # StringName bracket_id -> BracketProgress

## Registers a BracketProgress in the global registry (called on creation/load).
static func register(progress: BracketProgress) -> void:
	_registry[progress.bracket_id] = progress

## Returns the registered progress for a bracket_id, or null if not found.
static func get_progress(bracket_id: StringName) -> BracketProgress:
	return _registry.get(bracket_id, null)

## Returns a copy of the full registry (used by SaveManager).
static func get_all_registered() -> Dictionary:
	return _registry.duplicate()

## Clears the registry (called on new game or when loading a save).
static func clear_registry() -> void:
	_registry.clear()

# ---------------------------------------------------------------------------
# Per-bracket progress state
# ---------------------------------------------------------------------------

var bracket_id: StringName = &""
## Which side of the tournament the player is currently on.
var current_bracket_type: Constants.BracketType = Constants.BracketType.WINNERS
## Index of the current round. -1 = not yet started (call begin_current_round to start).
var current_round: int = -1
## Losses in the current bracket half. 0 always in WINNERS (any loss transitions immediately).
var losses_in_current: int = 0
## Persistent first-clear map: icon_id -> true. Never reset by restart_tournament().
var first_clears: Dictionary = {}  # {StringName -> bool}
## True once the winners bracket has been fully cleared.
var tournament_complete_winners: bool = false
## True once the losers bracket has been fully cleared.
var tournament_complete_losers: bool = false

# ---------------------------------------------------------------------------
# Factory
# ---------------------------------------------------------------------------

## Creates a new BracketProgress for the given bracket and registers it.
static func create_for(bracket_id: StringName) -> BracketProgress:
	var bp: BracketProgress = BracketProgress.new()
	bp.bracket_id = bracket_id
	BracketProgress.register(bp)
	return bp

# ---------------------------------------------------------------------------
# State mutations
# ---------------------------------------------------------------------------

## Records a win for the given icon. Marks first clear if needed and advances round.
func record_win(icon_id: StringName) -> void:
	if icon_id != &"" and not first_clears.has(icon_id):
		first_clears[icon_id] = true
	current_round += 1

## Records a loss and transitions bracket state.
## Returns the bracket type the player is now in after the loss.
## Call needs_restart() after this to check for elimination.
func record_loss() -> Constants.BracketType:
	if current_bracket_type == Constants.BracketType.WINNERS:
		# First loss from winners: drop to losers at round 0.
		current_bracket_type = Constants.BracketType.LOSERS
		current_round = 0
		losses_in_current = 0
		return Constants.BracketType.LOSERS
	else:
		# Already in losers: second loss means elimination.
		losses_in_current += 1
		return Constants.BracketType.LOSERS

# ---------------------------------------------------------------------------
# State queries
# ---------------------------------------------------------------------------

## Returns true if this icon has already yielded its exotic reward on this save file.
func is_first_clear(icon_id: StringName) -> bool:
	return first_clears.get(icon_id, false)

## Returns true if the player has been eliminated (lost twice in the losers bracket).
func needs_restart() -> bool:
	return current_bracket_type == Constants.BracketType.LOSERS and losses_in_current >= 1

## Returns the active IconChallenge for the current round from the given bracket.
## Pass the bracket matching current_bracket_type.
func get_current_challenge(bracket: TournamentBracket) -> IconChallenge:
	if current_round < 0 or current_round >= bracket.get_round_count():
		return null
	return bracket.get_round(current_round)

# ---------------------------------------------------------------------------
# Restart
# ---------------------------------------------------------------------------

## Resets round progress but preserves first_clears (exotic flags are permanent).
func restart_tournament() -> void:
	current_bracket_type = Constants.BracketType.WINNERS
	current_round = -1
	losses_in_current = 0
	tournament_complete_winners = false
	tournament_complete_losers = false

# ---------------------------------------------------------------------------
# Serialization helpers (called by SaveManager)
# ---------------------------------------------------------------------------

func serialize() -> Dictionary:
	var fc_data: Dictionary = {}
	for key: StringName in first_clears.keys():
		fc_data[str(key)] = first_clears[key]
	return {
		"bracket_id": str(bracket_id),
		"current_bracket_type": current_bracket_type,
		"current_round": current_round,
		"losses_in_current": losses_in_current,
		"first_clears": fc_data,
		"tournament_complete_winners": tournament_complete_winners,
		"tournament_complete_losers": tournament_complete_losers,
	}

static func deserialize(data: Dictionary) -> BracketProgress:
	var bp: BracketProgress = BracketProgress.new()
	bp.bracket_id = StringName(data.get("bracket_id", ""))
	bp.current_bracket_type = data.get("current_bracket_type", Constants.BracketType.WINNERS) as Constants.BracketType
	bp.current_round = data.get("current_round", -1)
	bp.losses_in_current = data.get("losses_in_current", 0)
	bp.tournament_complete_winners = data.get("tournament_complete_winners", false)
	bp.tournament_complete_losers = data.get("tournament_complete_losers", false)
	var fc: Dictionary = data.get("first_clears", {})
	for key: String in fc.keys():
		bp.first_clears[StringName(key)] = fc[key]
	BracketProgress.register(bp)
	return bp
