## BracketSelector — determines which tournament brackets are available based on game state.
## Used by the CyberGIRL menu (future) to populate the bracket list.
class_name BracketSelector
extends RefCounted

const BRACKETS_DIR: String = "res://shared/data/brackets/"

# ---------------------------------------------------------------------------
# Public API
# ---------------------------------------------------------------------------

## Returns all brackets available to the player in display order (winners first, then losers).
## Filters by act progression and layer context.
func get_available_brackets() -> Array[TournamentBracket]:
	var all_brackets: Array[TournamentBracket] = _load_all_brackets()
	var available: Array[TournamentBracket] = []
	for bracket: TournamentBracket in all_brackets:
		if is_bracket_unlocked(bracket):
			available.append(bracket)
	# Sort: WINNERS before LOSERS, then by act.
	available.sort_custom(func(a: TournamentBracket, b: TournamentBracket) -> bool:
		if a.act != b.act:
			return a.act < b.act
		return a.bracket_type < b.bracket_type
	)
	return available

## Returns the existing BracketProgress for the given bracket_id, or creates a new one.
##
## The registry lives on TournamentMgr, not on BracketProgress: it used to be a set of statics on
## the resource itself, and TournamentMgr took it over so SaveManager could iterate every bracket
## from the cross-layer spine (see its class docs). This call site was left pointing at the old
## `BracketProgress.get_progress` / `.create_for` statics, which is what broke the whole screen.
## `get_or_create` is the two-step lookup-then-create in one call, and — unlike the old pair — the
## instance it creates is REGISTERED, so a bracket first touched here is persisted with the save.
func get_progress_for_bracket(bracket_id: StringName) -> BracketProgress:
	return TournamentMgr.get_or_create(bracket_id)

## Returns true if the player meets the prerequisites to enter the given bracket.
func is_bracket_unlocked(bracket: TournamentBracket) -> bool:
	# S25 brackets are always available.
	if bracket.act == Constants.Season.S25:
		return true

	# S26 brackets require Act 2 to be unlocked (checked via GameLayerMgr).
	if bracket.act == Constants.Season.S26:
		var active_seasons: Array = GameLayerMgr.get_active_seasons()
		return Constants.Season.S26 in active_seasons

	# S27 brackets are only available from the FF27 layer context (CyberGIRL Option 1).
	if bracket.act == Constants.Season.S27:
		var active_seasons: Array = GameLayerMgr.get_active_seasons()
		return Constants.Season.S27 in active_seasons

	return false

# ---------------------------------------------------------------------------
# Internals
# ---------------------------------------------------------------------------

## Loads all TournamentBracket .tres files from the brackets directory.
func _load_all_brackets() -> Array[TournamentBracket]:
	var result: Array[TournamentBracket] = []
	var dir: DirAccess = DirAccess.open(BRACKETS_DIR)
	if dir == null:
		push_warning("BracketSelector: cannot open '%s'" % BRACKETS_DIR)
		return result
	# Exported builds expose resources as ".tres.remap" stubs, so a directory scan
	# for plain ".tres" matches nothing. Normalize "<name>.tres.remap" back to
	# "<name>.tres" (load() follows the remap) and de-duplicate against any plain
	# ".tres" the editor would also list.
	var names: Dictionary = {}
	dir.list_dir_begin()
	var fname: String = dir.get_next()
	while fname != "":
		if not dir.current_is_dir():
			if fname.ends_with(".tres"):
				names[fname] = true
			elif fname.ends_with(".tres.remap"):
				names[fname.trim_suffix(".remap")] = true
		fname = dir.get_next()
	dir.list_dir_end()
	for name: String in names:
		var res: Resource = load(BRACKETS_DIR + name)
		if res is TournamentBracket:
			result.append(res as TournamentBracket)
	return result
