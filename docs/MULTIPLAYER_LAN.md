# Icons & Minions — LAN Multiplayer

LAN-only multiplayer for the Icons TCG, reached from the **MULTIPLAYER** button on the Icons &
Minions main menu (`tcg_main.tscn`). Scope is local-network play only — no internet/matchmaking.

Three features, as specified:

- **Host a server** — opens an authoritative server that advertises itself on the LAN so it
  appears in other players' browsers.
- **Join game** — connects as the opponent (player 2). When the host starts, the match begins.
- **Join spectator** — connects as a watcher. The server is authoritative; spectators see the
  **field only**, never either player's hand cards.

## Status

| Layer | State |
|-------|-------|
| Main-menu button → server browser | ✅ done |
| LAN discovery (UDP broadcast advertise/listen) | ✅ done |
| ENet host / join / spectate connection | ✅ done |
| Lobby: roles, roster, ready, deck handshake, host Start | ✅ done |
| Transition into the battle scene (all peers together) | ✅ done |
| **Live, server-authoritative in-match board sync** | ✅ **done** — `net_match_bridge.gd` + host driver + viewer |

The host runs the real `TCGMatchManager`; player 1 plays on the normal local UI; the opponent
side is driven by the remote player's relayed, validated actions instead of the AI; and the host
streams per-recipient board snapshots to every viewer after each state-changing engine signal.
See **Live match implementation** below for the design, the one architecture deviation, and the
known limitations / verification status.

## Files

| File | Role |
|------|------|
| `icons_tcg/scripts/net/lan_discovery.gd` | UDP beacon broadcast (host) + listen (browser). Port `9511`. |
| `icons_tcg/scripts/net/multiplayer_session.gd` | ENet peer, roles, lobby roster, deck handshake, ready/start. Game port `9510`. |
| `icons_tcg/scripts/net/net_match_bridge.gd` | In-match sync seam — per-recipient snapshot push, action relay, conclude, late-join pull. |
| `icons_tcg/scripts/multiplayer_browser_controller.gd` + `scenes/multiplayer_browser.tscn` | CS-style server browser. |
| `icons_tcg/scripts/multiplayer_lobby_controller.gd` + `scenes/multiplayer_lobby.tscn` | Pre-match lobby. |
| `icons_tcg/scripts/multiplayer_battle_view_controller.gd` + `scenes/multiplayer_battle_view.tscn` | Battle destination. Role-driven: every role hosts a `CardBattleController` — HOST runs the authoritative engine + streams snapshots; PLAYER/SPECTATOR run it in **viewer mode** (`setup_viewer` / `apply_snapshot`) so the view is byte-for-byte the single-player scene (the player also relays actions). |
| `icons_tcg/scripts/tcg_main_controller.gd` | Owns the flow: browser → lobby → battle, plus session lifetime. |

## Architecture

```
Main menu (MULTIPLAYER)
   │
   ▼
Server browser ──Host──► host_game()  ──► advertise on LAN ──► Lobby (HOST)
   │  ▲                                                          │
   │  └── LAN beacons (UDP :9511) ◄──────────────────────────────┘
   │
   └──Join / Spectate──► join_game() ──ENet :9510──► Lobby (PLAYER / SPECTATOR)
                                                          │
                              host presses START ─────────┤ (config broadcast to all peers)
                                                          ▼
                                              Battle view  ── NetMatchBridge
                                              (authoritative on host;
                                               read-only viewers elsewhere)
```

### Authority & node paths

The host (ENet peer id 1) is authoritative. Clients **register** (name, deck card-ids, role)
with the host; the host owns the canonical roster and re-broadcasts it. Godot high-level RPCs
require the node to sit at the **same path on every peer**, so both networked nodes are
reparented to `/root` under fixed names — `/root/MpSession` (`MultiplayerSession`) and
`/root/MpMatchBridge` (`NetMatchBridge`) — without adding a project-wide autoload. Anchoring at
`/root` also keeps networking alive while a parent game layer is `process_mode`-disabled by the
CyberGIRL layer manager.

### Roles

- **HOST** — runs the server, plays as player 1, and is the authoritative simulator. Advertises.
- **PLAYER** — the single opponent (player 2). A second player joining is auto-demoted to
  spectator.
- **SPECTATOR** — any number; render the field only, hands hidden.

### Deck handshake

Per the design decision, each side uses their own saved **active deck**
(`DeckMgr.get_active_deck()`) — no in-flow deck picker. The joining player's deck card-ids and
representative guild ride along in the register RPC; the host assembles the match config (both
decks, a shared `seed`, board theme) and broadcasts it on START.

### Same-machine limitation

Only one browser can bind the discovery port per machine, so two browsers on one box can't both
scan. Hosting + browsing on a single machine is fine (the advertiser is send-only). Cross-machine
LAN play — the target — is unaffected.

## Live match implementation — server-authoritative

The four pieces, as built:

1. **Host drives both sides.** The battle-view controller, on the HOST, stands up a real
   `CardBattleController` (reused unchanged — it already drives player 1 via `request_*` and
   renders *every* match-manager signal regardless of which side acted). `TCGMatchManager` gains
   an opt-in `remote_opponent` mode: when it is the opponent's turn the engine pauses
   (`awaiting_remote_play` / `awaiting_remote_combat`) instead of running `_run_ai_play_phase` /
   `_run_ai_combat`, and the host feeds in the remote player's relayed actions through new
   `apply_remote_spawn / equip / special / end_play / attack / direct_attack / skip_combat`
   methods. Each `apply_remote_*` guards on turn + phase + the awaiting flag and re-validates
   legality (hand index, spawn cost, valid targets, can-attack) — illegal input is rejected. The
   single-player / AI path is untouched (the flags default off).
2. **Per-recipient snapshots.** `TCGCardInstance.to_net_view` / `from_net_view` and
   `TCGBoardState.build_side_view` / `apply_display_side` (all additive) produce the
   Variant-safe snapshot in `net_match_bridge.gd`. After each state-changing engine signal the
   host coalesces a single `broadcast_snapshots()`; each PLAYER gets their own hand revealed and
   the opponent's hidden; SPECTATORS get neither hand. Instances are referenced by a stable
   per-match `inst` id the host assigns lazily, plus `card_id` resolved through `CardDatabase`.
3. **Read-only viewers.** Clients/spectators rebuild a display-only `TCGBoardState` from each
   snapshot and feed `GameBoardController.refresh_full_board()`. Display-only instances carry a
   `net_display` flag so the effective-stat getters short-circuit to the authoritative values the
   host sent (the viewer never re-derives stats it can't see). The PLAYER also gets an
   interaction layer (hand strip + context action bar) that routes inputs through
   `NetMatchBridge.submit_action`; spectators get no input.
4. **Determinism / late join.** The host seeds the global RNG from `config.seed` at match setup,
   so the authoritative simulation is reproducible (only the host simulates — clients never do,
   so cross-peer RNG lockstep isn't required). Viewers pull a full snapshot on entry via
   `request_initial_snapshot()`, which also serves mid-match late joins (the host replies with a
   per-recipient snapshot to whoever asks).

### Unified view — guest & spectator reuse the single-player scene

Every role renders the **same** `CardBattleController` so the board, identity squares, hand panel,
combat log, bottom bar, card preview and last-played-card flash are identical across single-player,
quickplay, host, guest and spectator. The guest/spectator path is a read-only **viewer mode** on
that controller:

- `setup_viewer(player_guild, opp_guild, theme, is_spectator, player_name, player_pic, opp_name,
  opp_pic)` builds the full chrome but runs no engine, and paints both identity squares with the
  two accounts' usernames + profile pictures.
- `apply_snapshot(snapshot)` rebuilds the display-only board from each host snapshot, refreshes the
  guest's hand, resyncs the turn clock, and flashes any just-played card.
- The existing interactive handlers branch (`if is_viewer`) to a lightweight viewer path that
  relays spawn / equip / special / end-play / attack / direct / skip up to the host via
  `viewer_action_submitter` (→ `NetMatchBridge.submit_action`). The single-player path is untouched
  (`is_viewer` defaults false).

**Identity profiles.** Both squares show usernames + avatars in MP. The avatar card-id rides along
in the lobby handshake (`MultiplayerSession` register RPC → match config `host_pic`/`client_pic`);
the host calls `CardBattleController.set_identity_profiles(...)`, and viewers pass them through
`setup_viewer`. `GameBoardController.set_side_identity()` paints each square.

**Spectator card flash.** The host tags each snapshot with the just-played card
(`flash: {card_id, is_player}`), mapped to the recipient's seat. Spectators (who see no hands) get
the flash for **both** sides via `GameBoardController.flash_card(is_player, card)` — the player back
row gained a flash slot mirroring the opponent's — so a watcher can follow the action. A guest, like
single-player, only flashes the opponent's plays.

**Damage tracers (MP only).** The host's `CardBattleController` already draws a flash arrow for
every combat hit, heal, cleanse, momentum hop, splash, and direct attack. Those all funnel through
one choke point — `AttackArrowsOverlay.add_flash_arrow()` — which emits `flash_arrow_added`. On the
host the controller normalizes each arrow's endpoints to board-relative (0..1) fractions and re-emits
`net_tracer_fired`; the battle-view controller buffers them and attaches them to the next snapshot's
`log`, remapped per recipient (the guest's board is vertically mirrored, so its y fractions are
flipped; the spectator shares the host's orientation). Viewers replay each event as a flash arrow on
their own board in `apply_snapshot` → `_viewer_replay_tracers`. Momentum / splash arrows fire on a
short delay, so recording a tracer also schedules a fresh snapshot broadcast so it isn't missed.

**Turn clock (MP only).** The host arms `TCGMatchManager.turn_time_limit = 60s`; the manager counts
down during PLAY/COMBAT in `_process` and calls `force_end_turn()` on expiry, reusing the guarded
`request_*` / `apply_remote_*` transitions. The remaining seconds ride in each snapshot
(`turn_seconds_left`) and show in the bottom bar; viewers tick locally between snapshots for a
smooth countdown. Single-player leaves `turn_time_limit` at 0 (untimed).

**Combat-phase timeout auto-attack (MP only).** When the clock expires during COMBAT,
`force_end_turn` first runs `_auto_attack_undefended_player(attacking_is_player)` before skipping:
if there are **no** opposing creatures on the field, every still-able creature on the timing-out
side spends its remaining attacks on the opponent's face (HEAL-element creatures abstain, mirroring
the End-Phase forfeit rule); if **any** defenders remain, the unused attacks are forfeited and
nothing is auto-targeted. Each hit flows through `_resolve_direct_player_damage`, so the existing
`direct_damage_dealt` → snapshot/tracer relay carries it to all viewers. Applies on both the host's
own turn (`request_skip_combat` path) and the remote client's turn (`apply_remote_skip_combat`).

**Unified special targeting.** Specials no longer diverge between host and client — both route
through the same targeting phase with the same affected-creature hover tracers (see
`docs/ICONS_AND_MINIONS.md` → *Special Targeting*). The client relays the chosen target inst (or
`-1` for AoE / face specials) and the host resolves it through `apply_remote_special`.

## LAN Tournament (scaffold)

A second multiplayer mode, started from the lobby's host-only **START TOURNAMENT** button
(`MultiplayerSession.start_tournament()` → `tournament_starting` on every peer). It reuses the same
ENet session/roster but adds a **tournament leader** role and a many-contestant field.

**Roles.** The host is the **tournament leader** — a *referee* who plays no match, authoritatively
owns the double-elimination bracket, and is the only peer who can advance any screen. Every other
peer is a **contestant**: they join (as `SPECTATOR`) and spectate the bracket until the leader seats
them for their match, then drop back to spectating afterwards. `MAX_PEERS` is raised to 33 (leader +
32 contestants). The leader seats the two active contestants per match via
`MultiplayerSession.assign_match_players(a, b)` (everyone else → SPECTATOR); the role change rides the
normal roster broadcast, and clients now read their own role straight off their roster entry
(`_rpc_lobby`).

**Bracket + fill.** `TournamentRun` was generalized from the hardcoded 8 to a programmatic
double-elim generator for **8 / 16 / 32** (`_build_generic`; the Campaign 8-bracket path is
unchanged). The leader builds entrants from the connected contestants and, if fewer than 16, pads the
field with random **Exotic-deck AI bots** up to the next supported size
(`TournamentRun.bracket_size_for`, floor 16). Human contestants are flagged `is_player` ("needs a
real game") so `next_player_match()` returns the next human match while bot-vs-bot matches
auto-resolve. The leader reports each result with the referee reporter `report_result(match_id,
winner_idx)`.

**Screen sync.** `NetTournamentBridge` (anchored at `/root/MpTournamentBridge`) carries the
authoritative tournament state — phase (`lobby` / `bracket` / `match` / `postmatch` / `done`), the
serialized bracket (`TournamentRun.serialize_display()`, deck-free + Variant-safe), and the active
pairing — leader → all peers, with a `request_state()` pull for entry / late join.
`TournamentClientController` mirrors it: read-only bracket (own entrant accented via `peer_id`),
spectate or "your match" during a match, result on post-match, never an advance control.

**Admin control bar.** `AdminControlBar` repurposes the player-hand slot: instead of a hand of cards
it lays out card-shaped, hand-outline-styled toggle/action buttons — **End Phase**, **End Turn**,
**Sandbox** (toggle), **End Match**, **Next** — the leader's only in-match interface
(`TournamentLeaderController`).

### Tournament scaffold — what's wired vs. the seam

Wired: the leader/contestant role split, the 16/32 field with Exotic-bot fill, the generalized
double-elim bracket + drawing, screen-state broadcast/follow, spectator↔active routing, and the full
admin screen flow (End Match → post-match → Next → bracket → next match), with the leader declaring
the winner on the post-match screen.

**Seam (next step):** the leader-refereed *live* match needs the engine to drive **both** player
seats from relayed client input — the existing `TCGMatchManager.remote_opponent` mode handles at most
**one** remote seat. Until that lands, the leader's match screen is a board placeholder, the active
contestants see a "your match" banner, and the winner is the leader's referee call. The board itself
would then flow over `NetMatchBridge` snapshots exactly as in the 1v1 mode.

### Known limitations / next steps

- **No Godot binary in this environment**, so every file was hand-reviewed for syntax, types,
  signal signatures, and tab indentation, but the live flow has **not been run**. Expect the
  client interaction layer (selection/targeting UX) to need runtime polish.
- The remote opponent's interaction covers spawn / equip / special / end-play / attack / direct /
  skip. Niche combat verbs (LAUNCHER launch, GRAVE_ROB conjure) and an interactive mulligan are
  **not** wired for the remote client yet (both sides auto-keep their opening hand in MP).
- Snapshots are full board states; the `log` field now carries combat **damage tracers** (replayed
  as flash arrows on viewers), but board state itself is still re-rendered wholesale each update
  rather than animating per-creature deltas.
- Late-join still requires the joiner to already be in the battle scene; the lobby→battle
  transition for a spectator that connects mid-match is a separate flow.
