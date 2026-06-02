## NetMatchBridge — the in-match networking SEAM for Icons & Minions LAN play.
##
## STATUS: SCAFFOLD. This file defines the wire contract and the integration points for the
## server-authoritative match, but the body of each sync method is an intentional TODO. The
## lobby/handshake (multiplayer_session.gd) and the LAN browser are complete and functional;
## wiring the live match is the dedicated follow-up task (see docs/MULTIPLAYER_LAN.md and the
## follow-up prompt committed alongside this file).
##
## WHY A SEPARATE BRIDGE: the existing match engine (tcg_match_manager.gd) is hardwired so the
## LOCAL player drives one side via UI `request_*` calls while the opponent side is driven
## synchronously by the AI (`_run_ai_play_phase`, `_run_ai_combat`). There is no symmetric
## "human opponent" seam. Rather than thread network code through 2000 lines of engine, the
## chosen architecture keeps the host authoritative and replicates STATE to viewers:
##
##   HOST (authority)                         CLIENT (player)              SPECTATOR
##   ───────────────────────────              ──────────────────          ─────────────
##   runs the real TCGMatchManager            renders host snapshots       renders host snapshots
##   player 1 = local UI                      sends its actions up         (no input)
##   player 2 = remote actions applied        own hand visible             both hands HIDDEN
##   after each engine signal:                opponent hand hidden
##     serialize a per-recipient snapshot
##     and push it to each viewer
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
const SNAPSHOT_VERSION: int = 1

## Emitted on a viewer (client/spectator) when a fresh authoritative board snapshot arrives.
## The battle view rebuilds its read-only board from `snapshot`.
signal snapshot_received(snapshot: Dictionary)

## Emitted on the host when a remote player's action arrives and should be applied to the
## authoritative match (after validation). The host's match driver consumes this.
signal remote_action_received(action: Dictionary)

## Emitted on every peer when the match concludes (host broadcasts the result).
signal match_concluded(result: String)

## The owning session (for role checks). Set by the battle-view controller after construction.
var session: MultiplayerSession = null

# ===========================================================================
# SNAPSHOT SCHEMA (the authoritative -> viewer contract)
# ===========================================================================
#
# A snapshot is a plain Dictionary (JSON/Variant-safe — no object refs) describing the public
# board from ONE recipient's perspective. Card instances are referenced by a stable per-match
# `inst` id (assigned by the host) plus their `card_id` (resolved through CardDatabase, which
# every peer already has). Suggested shape — finalized in the follow-up:
#
#   {
#     "v": SNAPSHOT_VERSION,
#     "turn": int, "phase": int(Constants.TurnPhase), "your_turn": bool,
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
#     "elements": { element_int: stacks, ... }, "gear": [ card_id, ... ],
#   }
#
# ACTION SCHEMA (player -> authoritative host). Mirrors the match manager's request_* API:
#
#   { "type": "spawn",   "hand_index": int, "slot": int }
#   { "type": "equip",   "hand_index": int, "target_inst": int }
#   { "type": "special", "hand_index": int, "target_inst": int (or -1 for untargeted) }
#   { "type": "end_play" }
#   { "type": "attack",  "attacker_inst": int, "stance": int, "target_inst": int }
#   { "type": "direct",  "attacker_inst": int }
#   { "type": "skip_combat" }
#   { "type": "mulligan", "kept": [int, ...] }
#
# ===========================================================================

# ---------------------------------------------------------------------------
# Host side (authority)  — TODO: implement in the follow-up
# ---------------------------------------------------------------------------

## Host: serialize the authoritative board for `recipient_id` (hiding hands per the rules
## above) and push it. Called after every state-changing match-manager signal.
## TODO(follow-up): build the snapshot from TCGBoardState and rpc_id it to the recipient.
func push_snapshot(_recipient_id: int) -> void:
	pass

## Host: serialize + push a snapshot to every connected viewer (player + spectators).
## TODO(follow-up): iterate connected peers and call push_snapshot for each.
func broadcast_snapshots() -> void:
	pass

## Host: broadcast the final result to all peers and emit `match_concluded` locally.
## TODO(follow-up): rpc the result string.
func conclude_match(_result: String) -> void:
	pass

## Client(player) -> Host. The remote player's chosen action, to validate + apply.
## TODO(follow-up): on the host, validate against current phase/turn and emit
## `remote_action_received`; reject illegal input.
@rpc("any_peer", "call_remote", "reliable")
func _rpc_submit_action(_action: Dictionary) -> void:
	pass

# ---------------------------------------------------------------------------
# Viewer side (client / spectator)  — TODO: implement in the follow-up
# ---------------------------------------------------------------------------

## Host -> viewer. Deliver a per-recipient board snapshot.
## TODO(follow-up): emit `snapshot_received` so the read-only board view rebuilds itself.
@rpc("authority", "call_remote", "reliable")
func _rpc_snapshot(_snapshot: Dictionary) -> void:
	pass

## Host -> all. The match ended.
@rpc("authority", "call_remote", "reliable")
func _rpc_match_concluded(_result: String) -> void:
	pass

## Client(player): send a local action up to the host. Called by the interactive battle UI.
## TODO(follow-up): rpc_id(1, "_rpc_submit_action", action).
func submit_action(_action: Dictionary) -> void:
	pass
