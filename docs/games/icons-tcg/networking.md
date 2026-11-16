# LAN networking

LAN matches use host-authoritative ENet. The host runs the production engine; players and spectators render snapshots. There is no client-side lockstep simulation or hosted internet matchmaking service in this implementation. Browser builds hide the LAN entry through [`BuildProfile.has_lan_multiplayer()`](../../../shared/util/build_profile.gd).

## Connection and authority

[`MultiplayerSession`](../../../icons_tcg/scripts/net/multiplayer_session.gd) owns the roster, roles, match config, and connection lifecycle. The game port is 9510; [`LanDiscovery`](../../../icons_tcg/scripts/net/lan_discovery.gd) owns discovery on 9511. The RPC session and bridges need stable root node paths; `NetMatchBridge` uses `/root/MpMatchBridge` and `NetTournamentBridge` uses `/root/MpTournamentBridge`.

Protocol mismatch is rejected (`PROTOCOL_VERSION = 3`; version 3 adds the seated opening-presentation acknowledgement). A differing/unknown build version requires the compatibility flow, including host acceptance; acceptance does not establish matching rules or card content. Standard peers also require the capability declarations in [ADR 0082](../../architecture/decisions/0082-tcg-lan-required-capabilities.md). Missing, malformed, or incomplete required capabilities reject without a user override, even when builds match; unknown well-formed capabilities are additive. Match config includes decks, seed, seats, serialized `TCGMatchRules`, and each seat's optional half-board-background roster id. Background ids resolve only against local packaged assets; peers never supply resource paths. It does not distribute arbitrary custom-card definitions. The host receives both deck lists, so this is not a secrecy boundary against the host.

The browser shows the local build and each host's OS/architecture; the lobby shows these for every participant. [`build_identity.gd`](../../../icons_tcg/scripts/net/build_identity.gd) reports `OS.get_name()` and the running binary's architecture, normalized to labels such as `Windows · amd64` or `Android · arm64`. Under emulation this describes the binary, not the physical processor. Optional `build_os`/`build_arch` fields travel in the existing identity envelope, discovery beacon and roster. Older or unrecognized values display as unknown. Platform differences do not reject a connection; game-version compatibility checks remain separate.

An optional `mod` identity (`id`, `name`, `version`) travels in discovery, the existing registration identity envelope, roster, and match config. The browser and lobby append `MOD: <name>` beside build/platform identity; standard games omit the tag and wire field. Both peers must use the same mod ID and ruleset version. This check cannot be overridden by accepting a different game build. Browser preflight, host registration, guest roster reception, and match launch all reject a different ruleset. The standard protocol version and RPC method signatures remain unchanged.

[`NetMatchBridge`](../../../icons_tcg/scripts/net/net_match_bridge.gd) accepts action RPCs only from registered PLAYER roles. [`MultiplayerBattleViewController._on_remote_action()`](../../../icons_tcg/scripts/multiplayer_battle_view_controller.gd) additionally checks tournament seats and resolves stable instance IDs before dispatching to the manager. `apply_remote_*` methods validate active turn/phase and relevant resources/targets; combat and stance then use the same side-explicit admission and commit paths as local input. Clients cannot make their local display state authoritative.

## Current guest actions

The implemented dispatch handles `draw`, `spawn`, `restless_bones`, `equip`, `special`, `end_play`, `stance`, `attack`, `direct`, `conjure_minion`, `recycle_gear`, `launcher`, `empower_icon`, and the compatibility verb `skip_combat`. Spawn rows follow class placement. Paid draws use the host's current progressive price. Equip replacement goes through the same mutation that discards the displaced piece. Restless Bones uses the same side-explicit graveyard admission and commit for local, remote, and AI actions. Ordinary attack dispatch also covers supported heal/Cannibalize targets; Special dispatch carries Grave Robbing and Necromancy graveyard picks for host revalidation. RAISE_DEAD and RECYCLE packets carry stable instance IDs for the actor and explicit graveyard choice, plus the graveyard source in absolute host-side coordinates; the host resolves and revalidates them before mutation. LAUNCHER carries exact actor, sacrifice and enemy-target IDs. The targeted Scholar action is `empower_icon`; passive AMPLIFY remains an aura and needs no activated verb. Regrowth may carry stable Special and graveyard IDs for an exact pick; omission preserves the older resolver fallback.

Human matches intentionally auto-keep their opening hands; there is no interactive mulligan action to relay. Retired REUSE has no guest dispatch verb. A creature with a specialized action may still use its ordinary supported attack where the authored rules allow it. A comment listing a hypothetical wire verb is not proof that the dispatcher implements it. See [ADR 0081](../../architecture/decisions/0081-tcg-specialized-action-wire-verbs.md) for exact identities and legacy Regrowth omission; its permissive cross-build conclusion is superseded by ADR 0082.

The graveyard verbs did not change the general protocol number, but their declared capabilities are now required for standard matches. A guest from before their introduction cannot pass the current standard handshake; build-version acceptance cannot override that requirement.
See [ADR 0079](../../architecture/decisions/0079-tcg-graveyard-action-wire-verbs.md) for the payload boundary and [ADR 0085](../../architecture/decisions/0085-human-opening-hands-and-raise-dead-eligibility.md) for the current Minion-and-Icon RAISE_DEAD eligibility. ADR 0082 supersedes ADR 0079's permissive cross-build capability conclusion.

PLAY is the full interactive phase. The timer decreases only in PLAY; `TCGMatchManager.force_end_turn()` closes that turn when it expires. `referee_end_phase()` currently ends PLAY as well. The retained COMBAT enum/legacy action names do not create a second interactive phase.

Rachel's Command uses the existing `attack` packet with her own instance as target
and ATTACK as the stance. The host validates it and resolves the complete order
atomically. Ordered children do not submit packets or recursively activate Command.

## Views, tournament, and disconnects

`TCGBoardState.build_side_view()` and `TCGCardInstance.to_net_view()` serialize per-recipient state. Players receive their own hand face-up; the opponent's hand is hidden. Spectator board snapshots hide both hands. Viewers reconstruct display instances using `from_net_view()`. Snapshot shape, defaults, stance/status fields, board effects, and instance IDs must be changed together with consumers; the version constant alone does not prove compatibility.

Standard board snapshot version 5 adds host-computed `order_ready` to public card
views. A creature can be ready for a bonus order after spending its ordinary attack;
viewers must not infer that readiness from `can_attack`. Missing fields in older
presentation replays default to false. This is not a claim of cross-version live
match or active-checkpoint compatibility. Typed replay records the order followed
by its ordinary child hits; checkpoints resume at committed action boundaries.
See [ADR 0203](../../architecture/decisions/0203-tcg-line-of-sight-and-orders.md).

Snapshots contain full board state and buffered damage tracers/card flashes. Tracer entries may add
normalized `ox`/`oy` vectors for parallel lanes; missing fields mean the original center lane, and
mirrored seats invert the vertical vector with the endpoints. Rendered host combat-log lines are not
relayed as a complete, perspective-correct viewer log. Local replay recording captures those lines
separately. Full-state rendering and cosmetic event coalescing are presentation behavior, not a
guarantee that every intermediate model mutation becomes its own snapshot.

The version-3 snapshot carries the immutable opening side, a perspective-local result index/copy,
whether the engine is still in `SETUP`, and each card's match-scoped spawn-targetability policy.
The host and seated clients present the resolved opening result with
the shared coin overlay. Turn one begins only after the local host and every connected player seat
acknowledge completion; acknowledgement cannot select an outcome. Spectators may see the opening but
do not join the barrier, and a late join after `opening_pending` clears does not replay or delay it.

An earned enemy-deck reveal is private to the controlling seat. Its own side view may contain `revealed_enemy_top`; the opponent and spectators receive no revealed identity. Drawing or shuffling clears the knowledge and does not expose the next card automatically. Older snapshots omit the field and clear any previous display value. See [ADR 0013](../../architecture/decisions/0013-private-deck-reveal.md).

LAN tournament mode uses the host as referee. [`TournamentLeaderController`](../../../icons_tcg/scripts/tournament_leader_controller.gd) seats humans or a human and an AI, drives one authoritative match at a time, and broadcasts bracket state through [`NetTournamentBridge`](../../../icons_tcg/scripts/net/net_tournament_bridge.gd). `TournamentRun` supports 8/16/32 entrants; the LAN builder pads to a supported field with a minimum of 16. `MultiplayerSession.MAX_PEERS = 33` is passed to the ENet server connection-limit argument; the tournament field supports up to 32 contestants. Total connection capacity has not been load-tested. The bracket has a single grand final without a reset; avoid promising that every entrant always receives two losses before elimination.

The session sends current match/tournament config to accepted mid-game joiners, enabling spectator live join/rejoin. Active players have no seat-restoration/rejoin flow: the host treats a seated player's disconnect as a concession, sets that seat's HP to zero, and broadcasts the engine's result. Spectator disconnects do not decide a match. If the host disappears, viewers leave the session without inventing a winner. No resumed-match persistence is promised.

Referee winner selection records a concession for the other seat through the same HP-zero engine path. The authoritative match stays alive until a result is recorded; a referee choice or later disconnect cannot replace an already decided result. See [turns and combat](turns-and-combat.md#match-endings-and-exhausted-decks) for the shared termination rule.

## Verification and platform limits

The real-ENet [version verifier](../../../tools/verify_multiplayer_versions.tscn) covers handshake compatibility, not complete gameplay or hostile-input coverage. See [verification](verification.md) for manager/relay assertions and manual host/guest/spectator checks. Desktop-to-Android interoperability and exported permission behavior still need artifact/device verification. Discovery uses limited and guessed `/24` directed broadcast addresses; router isolation, routing, and device behavior can prevent discovery or connection. A typed address only bypasses discovery; it does not guarantee network reachability.

## IconicElements LAN duels

The mod's PVP entry reuses the production browser, lobby, deck portrait, profile bar, and build compatibility prompt. The bottom-left deck square and its shared saved-deck picker resolve Original artwork through the mod catalogue and can change the session loadout before hosting or while in the lobby. Standard match-settings and tournament controls are hidden for this ruleset. The mod runs its own host-authoritative engine through [`network_bridge.gd`](../../../mods/iconic_elements/scripts/network_bridge.gd) at `/root/IconicElementsBridge`; it never launches the standard TCG battle controller. See [ADR 0026](../../architecture/decisions/0026-iconic-elements-presentation-and-lan.md).

The Elements presentation protocol requires a completion acknowledgement from
each seated presenter for the current revision. The host holds actions and the
turn clock until both finish; spectators do not delay the match. Stale completion
messages cannot release a newer revision. Compatibility includes the presentation
protocol suffix in the mod identity. See [ADR 0053](../../architecture/decisions/0053-elements-action-presentation.md).

The host runs the native Original rules engine and retains both registered decks and the shuffle seed. Guest/spectator config omits both decks, seed and standard match rules. Ruleset `0.6.0` accepts the pinned 478 Original identities (`etg_v_<code>`) with explicit, validated per-profile stat/art overrides. The first authenticated request receives those definitions and temporary S25/S26 artwork donor IDs; values must match the local original registry plus the declared bounded overrides. The host applies those same values to its native engine before creating match instances. Converted mappings remain inactive and untouched. Host loadouts, visible references and events are validated before installation; Season 27 donors, undeclared stat changes, and changes to fixed identity/ability fields are rejected. Public deck portraits use a selected Original identity that must occur in the submitted deck and survive native state refreshes; they do not expose deck order. The local identity resolves its picture through ProfileMgr. No Resource objects are serialized. See [ADR 0028](../../architecture/decisions/0028-iconic-elements-original-validation.md) and [ADR 0031](../../architecture/decisions/0031-iconic-elements-card-customization.md).

Snapshots remove deck order. Each player sees their own hand; enemy hands require native precognition and no enemy cloak. Spectators receive neither private hand. Hidden hand targets contain only an opaque UID and generic back fields. Cloak removes hidden field units and suppresses identifying play/resource events; play history uses pre-action visibility. A hidden event retains its sequence watermark without exposing card, source, element or amount.

Only the registered opponent can submit action packets. The host validates the packet's expected revision, bounds its size/rate, then calls the same native action API used locally. A stale hand-index request cannot play a different card. Late spectators request their first snapshot after mounting the bridge; their input and disconnects cannot decide the match. Guest disconnect applies immediate native player death as an administrative forfeit. Ordinary inactive resignation remains pending until that player's next turn, following Original rules. Losing an active host exits without inventing a result; a decided result survives later disconnection. Exiting releases the bridge, ENet peer, discovery socket and shared session root.

The mod uses the production LAN default of 60 seconds (`MultiplayerBattleViewController.MP_TURN_SECONDS`); the standard `TCGMatchRules` resource has no timer property. The host owns expiry, submits the engine's legal end-turn action, and discards hand index zero when a full hand requires one. A successful turn advance resets the clock exactly once. Guests and spectators only interpolate the displayed time between host corrections every 0.25 seconds. Clock packets cannot advance board revisions or replace a later turn, and terminal results stop the clock. The shared board timer presenter reads these values. Snapshots also carry the bounded public event ring and monotonic event sequence for play previews and quanta flashes. Iconic Elements public play events identify the played card's runtime UID so a retained board can place it immediately during resource presentation; concealed events redact that identity. New views initialize their presentation watermark from the current sequence; repeated snapshots and clock corrections do not replay old events.

Run the separate-process transport and UI route checks with:

```sh
python3 mods/iconic_elements/tests/run_network_checks.py --godot godot
```

Build the optional native extension first using the [mod instructions](../../../mods/iconic_elements/native/README.md). Each process receives disposable XDG directories; the runner retains logs, commands and results. Cases cover legal/illegal/stale requests, private views, fixed original identities and validated host overrides, guest/host disconnects, mod/version mismatches, late spectator privacy/authority, full-hand timeout, forbidden payloads, event sequencing/watermarks, and the actual browser → lobby → match → postgame → exit route. These loopback tests require free port 9510 and do not establish physical cross-device discovery, exported networking permissions, internet matchmaking, reconnecting player seats or balance.

Player loadouts enforce the Elements six-copy family limit (base and upgraded combined), excluding generated tokens and exempting pillars/pendulums. Opening seat is selected by the host seed without changing seat ownership. LAN remains friendly play with no Electrum, score, quests or Oracle awards. The mod uses no online competitive services. See [ADR 0046](../../architecture/decisions/0046-elements-fidelity-and-mod-currencies.md).
