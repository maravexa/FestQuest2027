## IconsSaveManager — per-layer save manager for the Icons TCG.
## Holds TCG-specific persistent state that has no home on the cross-layer spine.
## Registered as the "IconsSaveManager" autoload; its payload is collected and restored by
## the plugin save pipeline (IconsAndMinionsEntry.extract_save / load_save → SaveOrchestrator),
## which stores it under save["plugins"]["icons_and_minions"]["data"].
##
## No class_name: an autoload's singleton name and a global class_name must not collide.
## Reference it everywhere as the autoload global `IconsSaveManager`.
##
## STATUS: the match-history store below was superseded before it was ever fed. The shipped Match
## History feature (0.5.6 — Player Profile → Stats → Match History, with replays) lives in the
## MatchHistoryMgr autoload instead, PROFILE-scoped and immediate rather than save-slot-scoped:
## history is a chronicle of matches actually played, so loading an older save slot must not
## un-play them, and the replay blobs have no business inside a save file. This store's schema is
## kept (0.4.2 saves already carry the key) but deliberately stays unfed — do NOT wire
## record_match() without first deciding it should diverge from MatchHistoryMgr.
## set_sandbox_state() is likewise still unfed.
extends Node

## Payload schema version. Absent in a payload written before this constant existed, which is
## treated as version 1 — those payloads are all empty, so there is nothing to migrate.
## Bump this and add a _migrate_payload() arm whenever a stored field changes shape or meaning.
const SCHEMA_VERSION: int = 1

## Hard cap on retained match-history entries; the oldest are dropped first.
## Every entry is rewritten into the save file on every save, so an uncapped log would make
## save size — and save/load time — a function of total playtime.
const MAX_MATCH_HISTORY: int = 200

## Emitted after deserialize() has restored this manager's state.
signal load_completed

## TCG match history, oldest first.
## Entry schema (frozen — see SCHEMA_VERSION): {
##   "opponent": String,      # display name of the defeated/victorious Icon
##   "won": bool,             # binary, matching the engine's own only outcome concept
##   "bracket_id": String,    # "" for a casual match outside a tournament
##   "timestamp": int,        # Unix seconds, UTC — sortable and locale-independent
## }
var _match_history: Array[Dictionary] = []

## Sandbox state persists across sessions (sandbox deck selections, etc.).
## Must hold only JSON-round-trippable values: the payload goes through JSON.stringify, so
## keys come back as String and numbers come back as float regardless of what was stored.
var _sandbox_state: Dictionary = {}

## The Jukebox tab's display preferences, so it reopens the way the player left it.
## Entry schema (frozen — see SCHEMA_VERSION): {
##   "visualizer": String,    # a JukeboxPanel visualiser id; "" or unknown falls back to the first
##   "palette": String,       # a JukeboxPanel palette id; unknown (a re-locked season) falls back
##   "cycle": bool,           # palette rotation on/off
##   "hold": float,           # seconds a palette stays up
##   "fade": float,           # seconds a palette handover takes
## }
## Empty until the player opens the tab, which is why every read is defaulted rather than assumed.
var _jukebox_prefs: Dictionary = {}

# ---------------------------------------------------------------------------
# Match history
# ---------------------------------------------------------------------------

## Records the result of a completed match, trimming the oldest entries past MAX_MATCH_HISTORY.
## Pass an empty bracket_id for a casual match.
func record_match(opponent_name: String, won: bool, bracket_id: StringName) -> void:
	_match_history.append({
		"opponent": opponent_name,
		"won": won,
		"bracket_id": str(bracket_id),
		# Unix seconds rather than a formatted datetime string: the display format is a UI
		# decision, and only a number can be compared, sorted or bucketed after the fact.
		"timestamp": int(Time.get_unix_time_from_system()),
	})
	if _match_history.size() > MAX_MATCH_HISTORY:
		_match_history = _match_history.slice(_match_history.size() - MAX_MATCH_HISTORY)

## Returns all recorded matches, oldest first.
func get_match_history() -> Array[Dictionary]:
	return _match_history.duplicate(true)

## Clears the recorded history (profile reset / new game).
func clear_match_history() -> void:
	_match_history.clear()

# ---------------------------------------------------------------------------
# Sandbox state
# ---------------------------------------------------------------------------

func set_sandbox_state(state: Dictionary) -> void:
	_sandbox_state = _normalize_string_keys(state)

func get_sandbox_state() -> Dictionary:
	return _sandbox_state.duplicate(true)

# ---------------------------------------------------------------------------
# Jukebox preferences
# ---------------------------------------------------------------------------

## Stores the Jukebox tab's display preferences. Coerced into the frozen schema on the way in as
## well as on the way out, so a caller cannot put a shape into the save file that the loader will
## not accept back.
func set_jukebox_prefs(prefs: Dictionary) -> void:
	_jukebox_prefs = _sanitize_jukebox_prefs(prefs)

## The stored preferences, or an empty dictionary if the player has never opened the tab. Empty is
## deliberately distinguishable from "all defaults": the panel uses it to mean "leave everything as
## it was built", which is not the same as writing defaults over a future field.
func get_jukebox_prefs() -> Dictionary:
	return _jukebox_prefs.duplicate(true)

# ---------------------------------------------------------------------------
# Serialization (consumed by IconsAndMinionsEntry → SaveOrchestrator)
# ---------------------------------------------------------------------------

func serialize() -> Dictionary:
	var history: Array = []
	for entry: Dictionary in _match_history:
		history.append(_sanitize_match_entry(entry))
	# "jukebox_prefs" is ADDITIVE, which is why SCHEMA_VERSION does not move: a payload written
	# before it existed simply lacks the key and reads back as "no preferences saved", and a build
	# that predates it ignores the key rather than rejecting the whole payload as from the future.
	# Bumping the version for an added field would make old builds drop match history too.
	return {
		"version": SCHEMA_VERSION,
		"match_history": history,
		"sandbox_state": _sandbox_state.duplicate(true),
		"jukebox_prefs": _jukebox_prefs.duplicate(true),
	}

func deserialize(data: Dictionary) -> void:
	_match_history.clear()
	_sandbox_state.clear()

	var version: int = int(data.get("version", 1))
	if version > SCHEMA_VERSION:
		# A save written by a newer build. Restoring fields we cannot interpret is worse than
		# starting empty, so drop the payload rather than half-read it.
		push_warning("IconsSaveManager: payload schema v%d is newer than v%d — skipping restore"
			% [version, SCHEMA_VERSION])
		load_completed.emit()
		return

	# Every value below is re-coerced rather than trusted: JSON hands back floats for ints and
	# String for StringName, and a hand-edited or modded save can hand back anything at all.
	# A typed `for entry: Dictionary in ...` over that would abort the whole load on one bad row.
	for raw: Variant in _as_array(data.get("match_history", [])):
		if raw is Dictionary:
			_match_history.append(_sanitize_match_entry(raw as Dictionary))
	if _match_history.size() > MAX_MATCH_HISTORY:
		_match_history = _match_history.slice(_match_history.size() - MAX_MATCH_HISTORY)

	var sandbox: Variant = data.get("sandbox_state", {})
	if sandbox is Dictionary:
		_sandbox_state = _normalize_string_keys(sandbox as Dictionary)

	var jukebox: Variant = data.get("jukebox_prefs", {})
	if jukebox is Dictionary and not (jukebox as Dictionary).is_empty():
		_jukebox_prefs = _sanitize_jukebox_prefs(jukebox as Dictionary)

	load_completed.emit()

# ---------------------------------------------------------------------------
# Internal
# ---------------------------------------------------------------------------

## Forces the Jukebox preferences into their frozen schema. The durations are clamped to a sane
## span here rather than trusted: they come back from JSON as floats and drive a timer, so a
## hand-edited save with a zero hold would spin the palette cycle at frame rate.
func _sanitize_jukebox_prefs(prefs: Dictionary) -> Dictionary:
	return {
		"visualizer": str(prefs.get("visualizer", "")),
		"palette": str(prefs.get("palette", "")),
		"cycle": bool(prefs.get("cycle", false)),
		"hold": clampf(float(prefs.get("hold", 15.0)), 1.0, 600.0),
		"fade": clampf(float(prefs.get("fade", 2.0)), 0.0, 60.0),
	}


## Forces one history row into the frozen entry schema, filling defaults for missing fields.
func _sanitize_match_entry(entry: Dictionary) -> Dictionary:
	return {
		"opponent": str(entry.get("opponent", "")),
		"won": bool(entry.get("won", false)),
		"bracket_id": str(entry.get("bracket_id", "")),
		"timestamp": int(entry.get("timestamp", 0)),
	}

## Rewrites keys as String so an in-memory dict keyed by StringName compares equal to the same
## dict after a save/load round trip — JSON has no StringName, so without this a get() that
## worked before saving silently misses afterwards.
func _normalize_string_keys(source: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	for key: Variant in source.keys():
		out[str(key)] = source[key]
	return out

## Narrows a Variant to an Array, so a malformed payload yields an empty list instead of an error.
func _as_array(value: Variant) -> Array:
	return value as Array if value is Array else []
