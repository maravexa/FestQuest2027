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
| `icons_tcg/scripts/net/net_tournament_bridge.gd` (`NetTournamentBridge`) | Tournament-orchestration sync seam — sits alongside `NetMatchBridge`, syncing the LAN tournament bracket/screen state. |
| `icons_tcg/scripts/tournament_leader_controller.gd` (`TournamentLeaderController`) | The tournament leader (referee) screen — the host peer plays no match and authoritatively owns the bracket. |
| `icons_tcg/scripts/tournament_client_controller.gd` (`TournamentClientController`) | A tournament contestant / spectator screen — mirrors whatever screen the leader drives; owns no authority. |
| `icons_tcg/scripts/admin_control_bar.gd` (`AdminControlBar`) | The tournament leader's in-match control strip, sitting where the player hand would be (the leader holds no cards). |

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

Each side enters the flow with their saved **active deck** (`DeckMgr.get_active_deck()`): the
card-ids and representative guild ride along in the register RPC, and the host assembles the match
config (both decks, a shared `seed`, board theme) and broadcasts it on START.

The browser's left action rail places the active deck's square profile art shortly below REFRESH;
the deck name is overlaid inside its bottom edge on a translucent black plate, so the loadout stays
inside the rail and remains legible over bright art. Pressing it opens the in-game
`SavedDeckPickerPopup`, an art-first three-column grid matching Quickplay's deck tiles. Normal
profiles see only their saved Standard decks (no Random tile or shipped Exotic catalogue);
developer profiles also see the Exotic copies that `DeckMgr` seeds into their roster. A browser pick
updates the global active deck before hosting or joining.

**DECK SELECT (0.5.7).** The lobby's left action column ends with a **DECK SELECT** button (every
peer gets it — a tournament contestant sits in the lobby as a SPECTATOR yet plays with the deck it
registered, so the picker is not role-gated). It opens a small framed popup listing the profile's
saved decks (name · representative guild · card count, current pick marked); choosing one calls
`MultiplayerSession.set_local_deck()`, which updates the local handshake payload and — on a client
— relays `_rpc_update_deck` so the host's authoritative roster entry follows. The pick is
**lobby-scoped**: it retargets this session only and never touches DeckMgr's global active deck.
The relay deliberately does not re-run `_rpc_register` (a re-register from the seated PLAYER would
demote them, since their own presence already fills the seat). The payload derivations
(`deck_ids_of` / `deck_guild_of`) are statics on `MultiplayerSession`, shared with the browser so
a deck picked mid-lobby produces exactly the payload joining with it would. Adding the RPC bumped
`PROTOCOL_VERSION` to **2** — a v1 peer is refused at register rather than erroring on first use.

**MATCH RULES.** The host can edit the shared `TCGMatchRules` preset from the lobby. The session
validates it, serializes it as plain data in the match config, and the authoritative host engine
reconstructs the resource before setup. Guests and spectators do not simulate those rules; the
resulting board state continues to reach them through the ordinary snapshots. The control is
host-only so there is exactly one rules authority.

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

   **Where this block lives, and why it stays there.** The `apply_remote_*` / `referee_*` methods
   are the engine's *authoritative input surface*, not network code: the transport seam is
   `net_match_bridge.gd`, which resolves wire ids to instances and then calls them. Extracting them
   into a separate `TCGRemoteMatchAdapter` was evaluated in the 0.6 refactor audit (item BP-2) and
   **rejected**. The measured block is ~200 lines — not the ~630 the audit first estimated, which
   over-counted by ~430 lines of local/AI combat helpers that sat under the same section banner by
   accident of ordering (that banner is now corrected in the source). Those 200 lines call ~10
   private manager verbs (`_do_spawn`, `_do_equip`, `_resolve_special_play`, `_resolve_attack`,
   `_execute_end_phase`, `_end_match`, …) and mutate `awaiting_remote_*` directly, so an adapter
   would be a facade over the manager's internals rather than an independent seam — it would move a
   network peer's input validation away from the state it validates against, add a
   bridge → forwarder → adapter → private-verb hop, and buy ~5% off one file. It is also the one
   path no headless gate covers (the sim never drives the remote surface), so a silent
   transcription slip there would surface as a live desync rather than a failing test.
2. **Per-recipient snapshots.** `TCGCardInstance.to_net_view` / `from_net_view` and
   `TCGBoardState.build_side_view` / `apply_display_side` (all additive) produce the
   Variant-safe snapshot in `net_match_bridge.gd`. After each state-changing engine signal the
   host coalesces a single `broadcast_snapshots()`; each PLAYER gets their own hand revealed and
   the opponent's hidden; SPECTATORS get neither hand. Instances are referenced by a stable
   per-match `inst` id the host assigns lazily, plus `card_id` resolved through `CardDatabase`.
   The per-side `you_board_aura_effects` / `their_board_aura_effects` summaries travel beside the
   economy-effect summaries so every identity popup shows the authoritative aura countdown.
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
- **Shared UI predicates must be viewer-aware.** `CardBattleController.interaction_state` is parked
  at `WAITING` for a viewer's whole match (the guest runs the `_v_sel` machine instead), so anything
  derived from it silently reports the idle answer on a guest seat. `has_pending_target_selection()`
  — which holds the hand's half-drop peek and pins the keyboard cursor to the board while a card is
  waiting for a square — branches on `is_viewer` for exactly this reason. The viewer's selection
  teardown is likewise split in two: `cancel_selection()` is the player backing out or committing
  (ends the peek, returns the cursor, repaints idle highlights), while `clear_selection()` drops
  state only and is what snapshot ingestion calls, so a snapshot landing mid-aim never yanks the
  hand around.
- **The viewer follows the engine's ONE-PHASE turn** (DRAW → PLAY → END; combat runs inside PLAY —
  the separate COMBAT phase no longer exists). Every guest verb gates on PLAY: an attacker is
  picked straight off the idle board exactly as the host's `PLAY_IDLE` click does, selection keeps
  the creature's CURRENT stance (right-click flips it, relayed live), a multi-speed attacker stays
  selected between swings via the snapshot preservation path, and a HEAL-element attacker heals a
  clicked ally (`apply_remote_attack` accepts the friendly target, matching `request_attack`).
- **End Turn parity.** The guest's END always relays `skip_combat`: its host-side application
  (`apply_remote_skip_combat`) first spends remaining attacks on an UNDEFENDED face — the same
  auto-swing the local End Turn performs — then ends the turn. Before relaying, the guest gets the
  identical "You still have …" confirmation the host gets (`_confirm_end_turn` with a viewer
  commit). It warns only about combat attacks that would be forfeited: banked SP and playable cards
  are valid resources/options to preserve for later, while face-spendable attackers are excluded
  because the relayed end spends rather than wastes them. After every own-turn PLAY snapshot, the viewer rebuilds both the board
  and the newest hand before running the shared legal-action query. If no attack or card with a
  legal destination remains, it relays one automatic hand-off. This covers actionless turn starts
  and final card plays as well as final attacks, without testing a stale previous-snapshot hand.

**Viewer audio.** No engine (and thus no `BattleAudioPresenter`) runs on a viewer, so the viewer
seam makes its own noise from what it already receives: `setup_viewer` starts the battle music
(restored to the menu loop by `_exit_tree`, as on the host), the turn chime fires when a snapshot
advances the turn counter, `card_play` fires on the guest's own submits and on relayed flashes,
element-keyed hit/heal sounds replay off the damage tracers (each carries `dmg` + `el`; AudioMgr's
repeat guard folds splash batches exactly as it does live), and the multiplayer view controller
plays the seat-relative victory/defeat sting on conclude. The tournament referee's self-fed
spectator view sets `viewer_audio_muted` — its process already hears the match through the hidden
authoritative engine's presenter, and would otherwise sound everything twice. Replay playback rides
the same viewer seam and inherits the same music + sounds.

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
Each event carries endpoints + `dmg` + `el` (element) + `at` — the damage type driving the tracer
silhouette (melee bar / dart run / spell wave; see `docs/ICONS_AND_MINIONS.md` → "Attack Arrows"), so a
spectator sees the same line the host does. A peer that omits `at` falls back to `-1` = the classic
arrow. The authored projectile *shape* is deliberately NOT relayed — it is a local cosmetic.

**Turn clock (MP only).** The host arms `TCGMatchManager.turn_time_limit = 60s`; the manager counts
down during PLAY/COMBAT in `_process` and calls `force_end_turn()` on expiry, reusing the guarded
`request_*` / `apply_remote_*` transitions. The remaining seconds ride in each snapshot
(`turn_seconds_left`) and show in the bottom bar; viewers tick locally between snapshots for a
smooth countdown. Single-player leaves `turn_time_limit` at 0 (untimed).

**Combat-phase timeout auto-attack (MP only).** When the clock expires during COMBAT,
`force_end_turn` first runs `_auto_attack_undefended_player(attacking_is_player)` before skipping:
if there are **no face blockers** on the opposing field, every still-able creature on the timing-out
side spends its remaining attacks on the opponent's face (HEAL-element creatures abstain, mirroring
the End-Phase forfeit rule); if **any** defenders remain, the unused attacks are forfeited and
nothing is auto-targeted. Each hit flows through `_resolve_direct_player_damage`, so the existing
`direct_damage_dealt` → snapshot/tracer relay carries it to all viewers. Applies on both the host's
own turn (`request_skip_combat` path) and the remote client's turn (`apply_remote_skip_combat`).

**Unified special targeting.** Specials no longer diverge between host and client — both route
through the same targeting phase with the same affected-creature hover tracers (see
`docs/ICONS_AND_MINIONS.md` → *Special Targeting*). The client relays the chosen target inst (or
`-1` for AoE / face specials) and the host resolves it through `apply_remote_special`.

**Graveyard picks over the wire.** Graveyard entries receive stable instance ids in the per-side
snapshot. The guest opens the same Local/Opponent grave tabs as the host seat and submits either
`grave_rob_insts: [int, ...]` or `necromancy_insts: [int, ...]` on the normal special action. The
host resolves those ids, then the special resolver revalidates each selected card's graveyard,
class, and rarity eligibility before moving it. Regrowth's optional exact graveyard-creature pick is
still not exposed on the guest relay and falls back to the host's automatic best-creature choice.

## LAN Tournament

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

### Tournament — leader-refereed live match (wired)

The leader now runs a **real, authoritative match** between the two seated contestants — one match at
a time. The seam below is closed: the engine drives **both** player seats from relayed client input.

**Both seats remote.** `TCGMatchManager` gained a `remote_player_one` mode alongside `remote_opponent`.
With both set, the engine plays NEITHER seat locally: on each side's turn it pauses
(`awaiting_remote_play` / `awaiting_remote_combat`) and applies that side's relayed actions through the
`apply_remote_*` family, which were generalised from the hardcoded `false` side to act on whichever
side's turn it is (`_remote_turn_active()`, the PLAY/COMBAT phase entry, and `force_end_turn()` all
branch on the active side). Single-player (AI) and 1v1 (one local + one remote) are untouched — the new
flag defaults off.

**Human vs. Exotic bot.** A bracket padded with bots can pair a human against a bot. The leader seats
the human on **seat A** (player one, relayed) and runs the bot on **seat B** as the AI
(`remote_player_one = true`, `remote_opponent = false`), so one seat is relayed and the other is the
engine's existing AI path. `next_player_match()` only returns matches with at least one human, so
seat A is always a real contestant.

**Who runs what.** The leader (host) owns the engine inside a refereed `MultiplayerBattleViewController`
(`referee = true`): the authoritative `CardBattleController` runs **hidden**, and the leader watches the
match through a self-fed **spectator** view, driving it only via the `AdminControlBar` (End Phase / End
Turn / Sandbox / End Match → `referee_end_phase` / `force_end_turn` / `sandbox_mode` /
`referee_force_win`). The engine's victory/defeat verdict fires `referee_concluded`, which auto-advances
the leader to the post-match screen with the winner pre-filled.

**Seat-aware snapshots + input.** The host's snapshot builder and action relay are seat-aware: the
match config carries `seat_a_peer` / `seat_b_peer`, each viewer is given its own seat's perspective
("you" hand revealed, opponent hidden; spectators see neither), and a relayed action is gated by the
sender's seat vs. whose turn it is. The two seated contestants and every other contestant/spectator
mount the **same** `MultiplayerBattleViewController` from the leader's broadcast `match_config` (seated
peers relay input; the rest watch).

### Spectator live join + rejoin (wired, both modes)

The host keeps a record of the in-progress match/tournament (`_match_in_progress` / `_active_match_config`,
`_tournament_in_progress` / `_active_tournament_config`). When any peer **registers** mid-game, the host
sends that one peer a targeted `start_match` / `start_tournament`, dropping them straight into the live
battle/tournament instead of leaving them in the lobby. The transition is handled at the **session**
level in `tcg_main_controller` (not just from the lobby), so it works whatever screen the joiner is on.
This covers both first-time live joiners and a spectator who dropped and reconnects — the host is still
hosting, still advertising "in progress", so they re-enter the same running match and pull a fresh
snapshot. (Reconnection of an *active player* mid-match is still out of scope — only spectators rejoin.)

### Known limitations / next steps

- Remote interaction covers spawn / equip / special / stance / end-turn / attack / direct, ally- or
  self-heal, Restless Bones graveyard respawns, and Cannabilize's friendly-Skeleton targeting. The
  host resolves graveyard cards by stable instance ID and revalidates ownership, phase, board space,
  live SP cost, stance, and target legality before applying either new action.
  Equip targeting mirrors local play: empty matching slots are green, occupied matching slots are
  yellow, and the guest confirms replacement against a full detail preview of the discarded card
  before relaying the ordinary `equip` action. The host's `_do_equip` remains authoritative and
  discards the prior piece, so no extra trust-bearing network field is required.
  Niche combat verbs (LAUNCHER launch, RAISE_DEAD conjure, RECYCLE/REUSE, AMPLIFY ally-empower) and
  an interactive mulligan are **not** wired for the remote client yet (human seats auto-keep their
  opening hand in MP; a bot seat still AI-mulligans). A guest's creature with one of those verbs can
  still make its plain attacks.
- Snapshots are full board states; the `log` field carries combat **damage tracers** (replayed as
  flash arrows + element sounds on viewers), but board state itself is still re-rendered wholesale
  each update.
- **Combat-log LINES are not relayed** — a viewer's log holds only its local hints (join line,
  selection hints, turn prefixes), not the host's rendered play-by-play. The capture seam exists
  (`CombatLogController.event_sink`, already used by `MatchReplayRecorder`), but the rendered lines
  are host-perspective ("You play…", host-oriented TCGNotation squares), so relaying them raw would
  read wrong on the mirrored guest seat; doing this properly needs per-seat pronoun/square mapping
  or a structured-event log renderer on the viewer.
- A dropped **active player** (not spectator) does not yet rejoin mid-match — their seat is left
  idle until the leader's turn clock force-ends it / the referee ends the match.

## Android

LAN play on Android needs permissions the APK does not get by default. Godot's Android exporter
writes **no `<uses-permission>` entries at all** unless the preset asks for them, and every preset
here shipped with an empty permission set through 0.5.2-Alpha. The symptom is not a subtle one:

| Action | What the player saw | Why |
|---|---|---|
| Host a game | an error opening the game port | `ENetMultiplayerPeer.create_server()` cannot create a socket without `INTERNET` |
| Join a game | an error about the discovery port | `PacketPeerUDP.bind(9511)` fails for the same reason, on a port that is provably free |

Both are one root cause — a **packaging** fault, not a networking one. Confirm it on any build by
reading the manifest out of the APK itself rather than trusting the preset:

```bash
AAPT=~/Android/Sdk/build-tools/35.0.0/aapt2
$AAPT dump xmltree --file AndroidManifest.xml build/iconsmini/IconsMini2D-<version>.apk \
  | grep -A1 uses-permission
```

Four permissions must appear. All three Android presets carry them in
`permissions/custom_permissions`, which is used in preference to the exporter's per-permission
booleans because it writes the permission strings verbatim and cannot be silently dropped by a
key-name mismatch:

| Permission | Needed for |
|---|---|
| `INTERNET` | every socket — ENet host/join AND the UDP discovery bind |
| `ACCESS_NETWORK_STATE` | interface enumeration behind `IP.get_local_addresses()` |
| `ACCESS_WIFI_STATE` | as above, on Wi-Fi |
| `CHANGE_WIFI_MULTICAST_STATE` | the multicast/broadcast lock Android's Wi-Fi stack checks |

### Broadcast reception is still not guaranteed

`CHANGE_WIFI_MULTICAST_STATE` grants the *right* to hold a `WifiManager.MulticastLock`, but
**Godot does not expose the lock** and so never acquires one. Android's Wi-Fi driver may therefore
still drop inbound limited-broadcast (`255.255.255.255`) frames to save power, which shows up as a
browser that binds cleanly and then lists nothing.

`LanDiscovery` works around this without a plugin: a host beacons to `255.255.255.255` **and** to
the subnet-directed broadcast of every local IPv4 interface (`192.168.1.42` → `192.168.1.255`).
A directed broadcast is an ordinary frame addressed to the subnet and survives that filtering; some
consumer routers also drop `255.255.255.255` between wireless clients while forwarding directed
broadcasts normally. The /24 prefix is assumed because Godot exposes no netmask — a wrong guess
costs one wasted packet per second and never a failure, since the limited broadcast is always sent
as well. The listening socket also enables broadcast explicitly, which some platforms require
before they will deliver broadcast frames to a bound socket at all.

If discovery still comes up empty on a phone, the remaining causes are outside the app: AP client
isolation (very common on guest Wi-Fi), the two devices being on different subnets, or a VPN
holding the default route. Joining by typed address still works in all three cases.
