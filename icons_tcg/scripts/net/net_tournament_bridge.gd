## NetTournamentBridge — the tournament-orchestration sync seam for LAN tournaments.
##
## Sits alongside NetMatchBridge: where that bridge streams the authoritative board for a single
## match, THIS bridge streams the authoritative TOURNAMENT state — which screen everyone should be
## on (lobby / bracket / live match / post-match), the serialized double-elim bracket, and which
## two contestants are playing the current match. The tournament LEADER (host, peer 1) owns and
## broadcasts it; every contestant/spectator follows. Only the leader may advance.
##
## Like the session and match bridge it is reparented to /root under a FIXED name so the RPC node
## path matches on every peer, and so it survives a parent game layer being process-disabled.
##
## SCOPE: this bridge carries the tournament's *screen + bracket* state, the active pairing, and the
## active match's Variant-safe config (so each contestant/spectator mounts its own battle view). The
## live board itself flows over NetMatchBridge snapshots, with the leader running a both-seats-remote
## refereed match (see docs/games/icons-tcg/networking.md).
class_name NetTournamentBridge
extends Node

## Fixed name when reparented to /root, so RPC paths line up across peers.
const BRIDGE_NODE_NAME: StringName = &"MpTournamentBridge"

## Bumped when the tournament wire format changes.
const STATE_VERSION: int = 1

## Phases a contestant's client mirrors from the leader.
const PHASE_LOBBY: String = "lobby"
const PHASE_BRACKET: String = "bracket"
const PHASE_MATCH: String = "match"
const PHASE_POSTMATCH: String = "postmatch"
const PHASE_DONE: String = "done"

## Client-side: a fresh authoritative tournament state arrived from the leader.
signal tournament_state_received(state: Dictionary)

## Owning session (role checks + peer enumeration).
var session: MultiplayerSession = null

## Leader-side cache of the last broadcast state, replayed to a late joiner on request.
var _last_state: Dictionary = {}

# ---------------------------------------------------------------------------
# Leader -> everyone
# ---------------------------------------------------------------------------

## Leader-only: push the authoritative tournament state to all peers (and cache it for late
## joiners). `state` is built by the leader controller — see make_state().
func broadcast_state(state: Dictionary) -> void:
	if session == null or session.role != MultiplayerSession.Role.HOST:
		return
	_last_state = state.duplicate(true)
	if multiplayer.has_multiplayer_peer():
		_rpc_state.rpc(state)

## Builds the wire state. `bracket` is a TournamentRun.serialize_display() dict (or {}); `active`
## describes the current pairing ({} when none).
static func make_state(phase: String, bracket: Dictionary, active: Dictionary = {}, extra: Dictionary = {}) -> Dictionary:
	var state: Dictionary = {
		"v": STATE_VERSION,
		"phase": phase,
		"bracket": bracket,
		"active": active,
	}
	for key: Variant in extra:
		state[key] = extra[key]
	return state

# ---------------------------------------------------------------------------
# Client -> leader (late join only)
# ---------------------------------------------------------------------------

## Client-side: ask the leader for the current tournament state (initial entry / late join).
func request_state() -> void:
	if multiplayer.has_multiplayer_peer():
		_rpc_request_state.rpc_id(1)

# ---------------------------------------------------------------------------
# RPCs
# ---------------------------------------------------------------------------

@rpc("authority", "call_remote", "reliable")
func _rpc_state(state: Dictionary) -> void:
	tournament_state_received.emit(state)

@rpc("any_peer", "call_remote", "reliable")
func _rpc_request_state() -> void:
	if session == null or session.role != MultiplayerSession.Role.HOST:
		return
	if _last_state.is_empty():
		return
	_rpc_state.rpc_id(multiplayer.get_remote_sender_id(), _last_state)
