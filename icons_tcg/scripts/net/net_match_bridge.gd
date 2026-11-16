## NetMatchBridge — the in-match networking seam for Icons & Minions LAN play.
##
## STATUS: live. This bridge transports the server-authoritative match: per-recipient board
## snapshots host → viewers, relayed actions viewer → host, match conclusion, and a late-join /
## rejoin snapshot pull. It serves both the 1v1 mode (one local + one remote seat) and the
## tournament refereed mode (both seats remote — the relayed action carries its `sender_id` so the
## host can gate it by seat). See docs/games/icons-tcg/networking.md.
##
## The host drives local seats through request_* and remote seats through apply_remote_*.
## Viewers render authoritative snapshots and submit supported actions without simulating combat.
## Tournament matches may have two remote seats or one remote human and one AI.
##
## Per-recipient snapshots are how hidden information is enforced: each player sees only their
## own hand; spectators see neither hand. Only the board (creatures, HP, graveyards, deck
## counts, element stacks) and public events are ever sent face-up.
##
## This node is created by the battle scene and, like MultiplayerSession, must sit at a stable
## RPC path. The battle-view controller reparents it to `/root/MpMatchBridge`.
class_name NetMatchBridge
extends Node

## Fixed name when reparented to /root, so RPC paths match across peers.
const BRIDGE_NODE_NAME: StringName = &"MpMatchBridge"

## Snapshot/protocol version. Bump when the snapshot Dictionary shape below changes.
const SNAPSHOT_VERSION: int = 5

## Emitted on a viewer (client/spectator) when a fresh authoritative board snapshot arrives.
## The battle view rebuilds its read-only board from `snapshot`.
signal snapshot_received(snapshot: Dictionary)

## Emitted on the host when a remote player's action arrives and should be applied to the
## authoritative match (after validation). The host's match driver consumes this. `sender_id` is the
## submitting peer — in 1v1 it is always the single PLAYER, but a tournament refereed match has TWO
## remote seats, so the driver gates the action by which seat the sender occupies vs. whose turn it
## is.
signal remote_action_received(action: Dictionary, sender_id: int)
## Host-side readiness event for the pre-turn opening presentation barrier.
signal opening_ready_received(sender_id: int)

## Emitted on every peer when the match concludes (host broadcasts the result). `stats` carries the
## host-perspective end-of-match summary (turn count, match_stats, final HP, deck counts) so viewers
## can render the full post-game screen; empty on a bare/early conclude.
signal match_concluded(result: String, stats: Dictionary)

## The owning session (for role checks + viewer enumeration). Set by the battle-view controller.
var session: MultiplayerSession = null

## Host only: builds the per-recipient snapshot for a given peer id. Set by the host match driver
## (the battle controller) to a Callable taking (peer_id: int) -> Dictionary. The bridge stays
## agnostic of the board internals — it only transports what this Callable produces.
var build_snapshot_callable: Callable = Callable()

# ===========================================================================
# SNAPSHOT SCHEMA (the authoritative -> viewer contract)
# ===========================================================================
#
# A snapshot is a plain Dictionary (JSON/Variant-safe — no object refs) describing the public
# board from ONE recipient's perspective. Card instances are referenced by a stable per-match
# `inst` id (assigned by the host) plus their `card_id` (resolved through CardDatabase, which
# every peer already has). Current core shape (additional display fields are built by the snapshot provider):
#
#   {
#     "v": SNAPSHOT_VERSION,
#     "turn": int, "phase": int(Constants.TurnPhase), "your_turn": bool,
#     "opening_side": int,             # immutable authoritative side (1 = seat A, 0 = seat B)
#     "opening_pending": bool,         # true only before the authoritative first turn starts
#     "opening_result_index": int,     # absolute: 0 = Living/seat A, 1 = Undead/seat B
#     "opening_result_text": String,   # perspective-local copy; never used as semantic identity
#     "turn_seconds_left": float,   # turn clock; -1 when untimed
#     "active_is_player": bool,     # is the recipient's bottom (player) side the one acting now
#                                   # (drives the on-board turn-clock square's side)
#     "you_board_aura_effects": [ effect_dict, ... ],
#     "their_board_aura_effects": [ effect_dict, ... ], # identity-popup side auras
#     "you":  side_dict,     # the recipient's side (full hand for a PLAYER; empty for spectators)
#     "them": side_dict,     # the opponent's side (hand_count only — cards face-down)
#     "log": [ event_dict, ... ],   # public events since the last snapshot (attacks, deaths…)
#   }
#
#   side_dict = {
#     "hp": int, "shield": int, "deck_count": int,
#     "front": [ slot_or_null, ... ],   # FRONT_ROW_SIZE entries
#     "back":  [ slot_or_null, ... ],   # BACK_ROW_SIZE entries
#     "graveyard": [ card_view, ... ],
#     "hand": [ card_view, ... ],       # PLAYER's own side only; [] when hidden
#     "hand_count": int,                # always present (face-down count for the opponent)
#   }
#
#   card_view (a board creature) = {
#     "inst": int, "card_id": String, "hp": int, "max_hp": int, "atk": int, "shield": int,
#     "speed": int, "stance": int, "state": int(Constants.CreatureState),
#     "targetable_while_spawning": bool,
#     "can_act": bool, "can_surface": bool,
#     "stunned": bool, "stun_turns": int, "stun_source": String, "stun_source_kind": String,
#     "frozen": bool, "frozen_source": String, "frozen_source_kind": String,
#     "elements": { element_int: stacks, ... },
#     "gear": [ card_id, ... ],   # all FIVE slots; the viewer re-slots them by subclass
#     "potion_turns": int,        # rounds left on the equipped potion, 0 when none
#     "feast_heal": int, "feast_turns": int, "feast_source": String,
#                                 # recurring Feast of Champions owner-upkeep pulse
#     "board_auras": [ aura_dict, ... ], # contributions shown in this creature's Active Effects
#   }
#   Built by TCGCardInstance.to_net_view() and consumed by from_net_view() — keep all three in
#   sync. Missing additive fields default on the viewer. Review old readers and stored replays when
#   changing semantics; defaults alone do not prove compatibility.
#
# ACTION SCHEMA (player -> authoritative host). Mirrors the match manager's request_* API:
#
#   { "type": "spawn",   "hand_index": int, "slot": int }
#   { "type": "restless_bones", "grave_inst": int }  # paid self-respawn from own graveyard
#   { "type": "equip",   "hand_index": int, "target_inst": int }
#   { "type": "special", "hand_index": int, "target_inst": int (or -1 for untargeted),
#     "grave_rob_insts": [int, ...] (optional Grave Robbing picks),
#     "necromancy_insts": [int, ...] (optional Necromancy Common-Minion picks) }
#   { "type": "draw" }  # spend the configured SP price to draw the configured card count
#   { "type": "end_play" }
#   { "type": "stance",  "attacker_inst": int, "stance": int }  # live planning-stance flip (pre-attack)
#   { "type": "attack",  "attacker_inst": int, "stance": int, "target_inst": int }
#   { "type": "direct",  "attacker_inst": int }
#   { "type": "skip_combat" }
# Human seats keep their opening hand; the dispatcher has no mulligan action.
#
# ===========================================================================

# ---------------------------------------------------------------------------
# Host side (authority)
# ---------------------------------------------------------------------------

## Host: serialize the authoritative board for `recipient_id` (hiding hands per the rules above)
## and push it. Called after every state-changing match-manager signal, and once on connect for
## late-joining spectators. No-op unless we are the host with a snapshot provider and a live peer.
func push_snapshot(recipient_id: int) -> void:
	if session == null or session.role != MultiplayerSession.Role.HOST:
		return
	if not build_snapshot_callable.is_valid():
		return
	if not multiplayer.has_multiplayer_peer():
		return
	var snapshot: Dictionary = build_snapshot_callable.call(recipient_id)
	if snapshot.is_empty():
		return
	_rpc_snapshot.rpc_id(recipient_id, snapshot)

## Host: serialize + push a per-recipient snapshot to every connected viewer (the PLAYER and all
## SPECTATORs). Each gets a view built for them (own hand only; spectators see neither hand).
func broadcast_snapshots() -> void:
	if session == null or session.role != MultiplayerSession.Role.HOST:
		return
	for viewer_id: int in session.get_viewer_peer_ids():
		push_snapshot(viewer_id)

## Host: broadcast the final result + end-of-match stats to all viewers and emit `match_concluded`
## locally. `stats` is the host-perspective summary the post-game screen renders.
func conclude_match(result: String, stats: Dictionary = {}) -> void:
	if session == null or session.role != MultiplayerSession.Role.HOST:
		return
	if multiplayer.has_multiplayer_peer():
		_rpc_match_concluded.rpc(result, stats)
	match_concluded.emit(result, stats)

## Client(player) -> Host. The remote player's chosen action, to validate + apply. Runs on the
## host. Only the registered PLAYER may submit actions — spectator/unknown input is dropped here;
## the match manager performs full turn/phase/legality validation when the action is applied.
@rpc("any_peer", "call_remote", "reliable")
func _rpc_submit_action(action: Dictionary) -> void:
	if session == null or session.role != MultiplayerSession.Role.HOST:
		return
	var sender: int = multiplayer.get_remote_sender_id()
	if session.role_of(sender) != MultiplayerSession.Role.PLAYER:
		return
	remote_action_received.emit(action, sender)

# ---------------------------------------------------------------------------
# Viewer side (client / spectator)
# ---------------------------------------------------------------------------

## Host -> viewer. Deliver a per-recipient board snapshot; the battle view rebuilds its read-only
## board from it.
@rpc("authority", "call_remote", "reliable")
func _rpc_snapshot(snapshot: Dictionary) -> void:
	snapshot_received.emit(snapshot)

## Host -> all. The match ended.
@rpc("authority", "call_remote", "reliable")
func _rpc_match_concluded(result: String, stats: Dictionary) -> void:
	match_concluded.emit(result, stats)

## Client(player): send a local action up to the host. Called by the interactive battle UI.
func submit_action(action: Dictionary) -> void:
	if not multiplayer.has_multiplayer_peer():
		return
	_rpc_submit_action.rpc_id(1, action)


## Seated viewer: report that the authoritative opening result finished presenting locally.
func report_opening_ready() -> void:
	if not multiplayer.has_multiplayer_peer():
		return
	_rpc_opening_ready.rpc_id(1)


@rpc("any_peer", "call_remote", "reliable")
func _rpc_opening_ready() -> void:
	if session == null or session.role != MultiplayerSession.Role.HOST:
		return
	var sender: int = multiplayer.get_remote_sender_id()
	if session.role_of(sender) == MultiplayerSession.Role.PLAYER:
		opening_ready_received.emit(sender)

## Viewer (player/spectator): ask the host for a fresh full snapshot. Called once when the viewer
## enters the battle scene (initial render) and serves double duty for mid-match late joins —
## the host replies by pushing a per-recipient snapshot to the requester.
func request_initial_snapshot() -> void:
	if not multiplayer.has_multiplayer_peer():
		return
	_rpc_request_snapshot.rpc_id(1)

## Viewer -> Host. Runs on the host: pushes a current snapshot back to whoever asked. Allowed for
## any peer so spectators (who never submit actions) can still pull their initial/late-join view.
@rpc("any_peer", "call_remote", "reliable")
func _rpc_request_snapshot() -> void:
	if session == null or session.role != MultiplayerSession.Role.HOST:
		return
	push_snapshot(multiplayer.get_remote_sender_id())
