# LAN networking

LAN matches use host-authoritative ENet. The host runs the production engine; players and spectators render snapshots. There is no client-side lockstep simulation or hosted internet matchmaking service in this implementation. Browser builds hide the LAN entry through [`BuildProfile.has_lan_multiplayer()`](../../../shared/util/build_profile.gd).

## Connection and authority

[`MultiplayerSession`](../../../icons_tcg/scripts/net/multiplayer_session.gd) owns the roster, roles, match config, and connection lifecycle. The game port is 9510; [`LanDiscovery`](../../../icons_tcg/scripts/net/lan_discovery.gd) owns discovery on 9511. The RPC session and bridges need stable root node paths; `NetMatchBridge` uses `/root/MpMatchBridge` and `NetTournamentBridge` uses `/root/MpTournamentBridge`.

Protocol mismatch is rejected (`PROTOCOL_VERSION = 2`). A differing/unknown build version requires the compatibility flow, including host acceptance; acceptance does not establish matching rules or card content. Match config includes decks, seed, seats, and serialized `TCGMatchRules`. It does not distribute arbitrary custom-card definitions. The host receives both deck lists, so this is not a secrecy boundary against the host.

The browser shows the local build and each host's OS/architecture; the lobby shows these for every participant. [`build_identity.gd`](../../../icons_tcg/scripts/net/build_identity.gd) reports `OS.get_name()` and the running binary's architecture, normalized to labels such as `Windows · amd64` or `Android · arm64`. Under emulation this describes the binary, not the physical processor. Optional `build_os`/`build_arch` fields travel in the existing identity envelope, discovery beacon and roster. Older or unrecognized values display as unknown. Platform differences do not reject a connection; game-version compatibility checks remain separate.

[`NetMatchBridge`](../../../icons_tcg/scripts/net/net_match_bridge.gd) accepts action RPCs only from registered PLAYER roles. [`MultiplayerBattleViewController._on_remote_action()`](../../../icons_tcg/scripts/multiplayer_battle_view_controller.gd) additionally checks tournament seats and resolves stable instance IDs before dispatching to the manager. `apply_remote_*` methods validate active turn/phase and relevant resources/targets; clients cannot make their local display state authoritative.

## Current guest actions

The implemented dispatch handles `draw`, `spawn`, `restless_bones`, `equip`, `special`, `end_play`, `stance`, `attack`, `direct`, and the compatibility verb `skip_combat`. Spawn rows follow class placement. Paid draws use the host's current progressive price. Equip replacement goes through the same mutation that discards the displaced piece. Ordinary attack dispatch also covers supported heal/Cannibalize targets; Special dispatch carries Grave Robbing and Necromancy graveyard picks for host revalidation.

Interactive mulligan, LAUNCHER sacrifice/launch, RAISE_DEAD conjure, RECYCLE/REUSE, and AMPLIFY ally-empower do not have guest dispatch verbs. A creature with those abilities may still use its ordinary supported attack. Regrowth's optional exact graveyard pick is not carried by the guest action payload; the resolver uses its fallback. Human seats keep their opening hands. A comment listing a hypothetical wire verb is not proof that the dispatcher implements it.

PLAY is the full interactive phase. The timer decreases only in PLAY; `TCGMatchManager.force_end_turn()` closes that turn when it expires. `referee_end_phase()` currently ends PLAY as well. The retained COMBAT enum/legacy action names do not create a second interactive phase.

## Views, tournament, and disconnects

`TCGBoardState.build_side_view()` and `TCGCardInstance.to_net_view()` serialize per-recipient state. Players receive their own hand face-up; the opponent's hand is hidden. Spectator board snapshots hide both hands. Viewers reconstruct display instances using `from_net_view()`. Snapshot shape, defaults, stance/status fields, board effects, and instance IDs must be changed together with consumers; the version constant alone does not prove compatibility.

Snapshots contain full board state and buffered damage tracers/card flashes. Rendered host combat-log lines are not relayed as a complete, perspective-correct viewer log. Local replay recording captures those lines separately. Full-state rendering and cosmetic event coalescing are presentation behavior, not a guarantee that every intermediate model mutation becomes its own snapshot.

An earned enemy-deck reveal is private to the controlling seat. Its own side view may contain `revealed_enemy_top`; the opponent and spectators receive no revealed identity. Drawing or shuffling clears the knowledge and does not expose the next card automatically. Older snapshots omit the field and clear any previous display value. See [ADR 0013](../../architecture/decisions/0013-private-deck-reveal.md).

LAN tournament mode uses the host as referee. [`TournamentLeaderController`](../../../icons_tcg/scripts/tournament_leader_controller.gd) seats humans or a human and an AI, drives one authoritative match at a time, and broadcasts bracket state through [`NetTournamentBridge`](../../../icons_tcg/scripts/net/net_tournament_bridge.gd). `TournamentRun` supports 8/16/32 entrants; the LAN builder pads to a supported field with a minimum of 16. `MultiplayerSession.MAX_PEERS = 33` is passed to the ENet server connection-limit argument; the tournament field supports up to 32 contestants. Total connection capacity has not been load-tested. The bracket has a single grand final without a reset; avoid promising that every entrant always receives two losses before elimination.

The session sends current match/tournament config to accepted mid-game joiners, enabling spectator live join/rejoin. Active players have no seat-restoration/rejoin flow: the host treats a seated player's disconnect as a concession, sets that seat's HP to zero, and broadcasts the engine's result. Spectator disconnects do not decide a match. If the host disappears, viewers leave the session without inventing a winner. No resumed-match persistence is promised.

Referee winner selection records a concession for the other seat through the same HP-zero engine path. The authoritative match stays alive until a result is recorded; a referee choice or later disconnect cannot replace an already decided result. See [turns and combat](turns-and-combat.md#match-endings-and-exhausted-decks) for the shared termination rule.

## Verification and platform limits

The real-ENet [version verifier](../../../tools/verify_multiplayer_versions.tscn) covers handshake compatibility, not complete gameplay or hostile-input coverage. See [verification](verification.md) for manager/relay assertions and manual host/guest/spectator checks. Desktop-to-Android interoperability and exported permission behavior still need artifact/device verification. Discovery uses limited and guessed `/24` directed broadcast addresses; router isolation, routing, and device behavior can prevent discovery or connection. A typed address only bypasses discovery; it does not guarantee network reachability.
