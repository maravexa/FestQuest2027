# Follow-up prompt — Icons & Minions LAN multiplayer: live server-authoritative match

Paste the block below into a **fresh** Claude Code session on this repo to implement the
remaining work. The LAN foundation (server browser, UDP discovery, ENet host/join/spectate,
lobby, deck handshake, scene transition) is already merged; this task fills in the live match.

---

You are implementing the live, server-authoritative match for the Icons & Minions LAN
multiplayer mode. The LAN **foundation is already done and merged** — server browser, UDP LAN
discovery, ENet host/join/spectate connection, the lobby (roles, roster, ready, deck handshake),
and the transition that moves all peers into the battle scene together. Your job is to make the
match actually play over the network. **Read `docs/games/icons-tcg/networking.md` first**, then
`icons_tcg/scripts/net/net_match_bridge.gd` (it documents the full snapshot + action schema and
is the seam you will fill in).

Context you must absorb before writing code:
- `icons_tcg/scripts/tcg_match_manager.gd` — the authoritative engine. It is hardwired for
  player-vs-AI: the local player drives one side via `request_*` methods guarded by
  `is_player_turn`; the opponent side runs synchronously in `_run_ai_play_phase()` /
  `_run_ai_combat()` via `AIController`. Public actions: `request_spawn`, `request_equip_gear`,
  `request_play_special`, `request_end_play_phase`, `request_attack`,
  `request_resolve_single_direct_attack`, `request_skip_combat`, plus `request_conjure_minion` /
  `request_launch_attack`. State-change signals are declared at the top of the file
  (`turn_started`, `phase_changed`, `creature_spawned`, `attack_resolved`, `creature_killed`,
  `element_stack_applied`, `match_ended`, etc.).
- `icons_tcg/scripts/card_battle_controller.gd::setup_match(...)` and
  `icons_tcg/ui/game_board_controller.gd` — the battle UI. `GameBoardController` renders from a
  live `TCGBoardState` via `refresh_full_board()`; the opponent hand is already never shown.
- `icons_tcg/scripts/tcg_board_state.gd` and `tcg_card_instance.gd` — no serialization exists yet.
- `icons_tcg/scripts/multiplayer_battle_view_controller.gd` — the foundation placeholder you will
  replace/extend; it already instantiates `NetMatchBridge` at `/root/MpMatchBridge` and receives
  `session: MultiplayerSession` and `config: Dictionary` (both decks' card-ids, `seed`, guilds,
  names) from `tcg_main_controller.gd`.

Implement, on branch `claude/multiplayer-lan-mode-tiSGv` (or a new branch off it):

1. **Host authority.** On the HOST, stand up a real `TCGMatchManager` (reuse
   `CardBattleController` where practical). Player 1 stays on local UI. Drive player 2 from the
   remote player's relayed actions instead of the AI: gate the opponent's PLAY/COMBAT on
   `NetMatchBridge.remote_action_received` rather than `_run_ai_play_phase`/`_run_ai_combat`,
   adding a symmetric "human opponent" path (a side-parameterised `request_*` for the opponent
   side, or an input-injection adapter that satisfies the same validation). Validate every remote
   action against the current turn/phase; reject illegal input.

2. **Per-recipient snapshots.** Add serialization to `TCGBoardState`/`TCGCardInstance` producing
   the snapshot in `net_match_bridge.gd` (Variant/JSON-safe; reference cards by a stable
   per-match `inst` id + `card_id` resolved through `CardDatabase`). After each state-changing
   match-manager signal, build a snapshot **per recipient** — each PLAYER sees only their own
   hand; SPECTATORS see neither hand; only the field/HP/graveyards/deck-counts/element-stacks and
   public events are sent face-up — and push it via `NetMatchBridge.push_snapshot` /
   `broadcast_snapshots`.

3. **Read-only viewers.** On clients/spectators, rebuild a display-only `TCGBoardState` from each
   snapshot and feed `GameBoardController.refresh_full_board()`. Add an `is_spectator` /
   read-only mode to `CardBattleController` that hides the hand panel and early-returns from all
   input handlers (`_on_hand_card_clicked`, `_on_board_slot_clicked`, `_on_identity_clicked`,
   hotkeys). The PLAYER client keeps interactive controls but routes them through
   `NetMatchBridge.submit_action` instead of calling the match manager directly.

4. **Determinism, end, late join.** Use `config.seed` for any shared RNG (coin flip, shuffles).
   Broadcast the result through `NetMatchBridge.conclude_match` and show a real post-game screen.
   Send a full snapshot to a spectator on connect so mid-match joins render correctly.

Constraints: GDScript only, Godot 4.6, tab indentation, typed vars/returns, `StringName` ids, no
`print()` (use `push_warning`). There is **no Godot binary in this environment** — you cannot run
the project, so review every edited file by hand for syntax/types/signal signatures before
committing. Keep the existing single-player flows (Quickplay/Campaign/Sandbox) working unchanged.
Commit and push to the branch; do not open a PR unless asked.
