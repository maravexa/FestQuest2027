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
| **Live, server-authoritative in-match board sync** | 🚧 **scaffold (follow-up)** — `net_match_bridge.gd` |

The in-match sync is intentionally a scaffold: the existing match engine
(`tcg_match_manager.gd`) is hardwired for player-vs-AI (the local player drives one side via
`request_*` calls; the opponent side runs the AI synchronously), so making it
server-authoritative is a focused, separate task. See **Follow-up** below.

## Files

| File | Role |
|------|------|
| `icons_tcg/scripts/net/lan_discovery.gd` | UDP beacon broadcast (host) + listen (browser). Port `9511`. |
| `icons_tcg/scripts/net/multiplayer_session.gd` | ENet peer, roles, lobby roster, deck handshake, ready/start. Game port `9510`. |
| `icons_tcg/scripts/net/net_match_bridge.gd` | In-match sync seam — snapshot/action schema + RPCs (**scaffold**). |
| `icons_tcg/scripts/multiplayer_browser_controller.gd` + `scenes/multiplayer_browser.tscn` | CS-style server browser. |
| `icons_tcg/scripts/multiplayer_lobby_controller.gd` + `scenes/multiplayer_lobby.tscn` | Pre-match lobby. |
| `icons_tcg/scripts/multiplayer_battle_view_controller.gd` + `scenes/multiplayer_battle_view.tscn` | Battle destination (foundation placeholder hosting the bridge). |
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

## Follow-up — server-authoritative live match

Implemented through `net_match_bridge.gd` (which documents the full snapshot/action schema):

1. **Host drives both sides.** On the host, run the real `TCGMatchManager`. Keep player 1 on
   local UI. Replace the opponent's AI with the remote player's relayed actions: gate the
   opponent's PLAY/COMBAT on `remote_action_received` instead of `_run_ai_play_phase` /
   `_run_ai_combat`, validating each action against the current turn/phase.
2. **Per-recipient snapshots.** After each state-changing match-manager signal, serialize a
   public board snapshot **per recipient** (each player sees only their own hand; spectators see
   neither) and push it via the bridge. Reference card instances by a stable per-match `inst` id
   + `card_id` (resolved through `CardDatabase`, which every peer has).
3. **Read-only viewers.** On clients/spectators, rebuild a read-only board from snapshots. The
   `GameBoardController` already renders from a `TCGBoardState`, so reconstruct a display-only
   board state from the snapshot and call `refresh_full_board()`. Add an `is_spectator` /
   read-only guard to `CardBattleController` input handlers and hide the hand panel.
4. **Determinism / late join.** Use the config `seed` for any shared RNG; gate spectator joins
   mid-match by sending a full snapshot on connect.
