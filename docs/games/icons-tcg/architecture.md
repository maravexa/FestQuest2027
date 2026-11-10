# TCG architecture

Read this map before changing ownership or crossing the match/UI boundary. [`project.godot`](../../../project.godot) registers shared services; [`TCGMainController`](../../../icons_tcg/scripts/tcg_main_controller.gd) coordinates the TCG menus, game modes, match launch, and post-match rewards.

| Responsibility | Owner and boundary |
| --- | --- |
| Authored card/deck/rules data | `shared/types/` resources, `shared/data/`, and `icons_tcg/data/match_rules/`; loaded through `CardDatabase` and relevant managers |
| Match lifetime and actions | [`TCGMatchManager`](../../../icons_tcg/scripts/tcg_match_manager.gd): setup, turns, commits and signals; [`tcg_play_validation.gd`](../../../icons_tcg/scripts/match/tcg_play_validation.gd) shares side-explicit hand-action validation |
| Match model | [`TCGBoardState`](../../../icons_tcg/scripts/tcg_board_state.gd) and [`TCGCardInstance`](../../../icons_tcg/scripts/tcg_card_instance.gd): piles, placement, target queries, mutable creature state, live costs and auras |
| Effect calculations | [`attack_outcome.gd`](../../../icons_tcg/scripts/effects/attack_outcome.gd) supplies pure direct-hit predictions to UI/AI; [`special_effect_catalog.gd`](../../../icons_tcg/scripts/effects/special_effect_catalog.gd) owns shared Special values; resolvers commit effects and [`TCGUpkeepResolver`](../../../icons_tcg/scripts/match/tcg_upkeep_resolver.gd) orchestrates upkeep |
| Local presentation | [`CardBattleController`](../../../icons_tcg/scripts/card_battle_controller.gd), [`battle/`](../../../icons_tcg/scripts/battle/), and [`ui/`](../../../icons_tcg/ui/): selection, presenters, highlights, layout, input, animation and logs |
| AI | [`AIController`](../../../icons_tcg/scripts/ai/ai_controller.gd) and its scorer/evaluator helpers; the production manager applies their plans |
| LAN authority/viewing | [`MultiplayerBattleViewController`](../../../icons_tcg/scripts/multiplayer_battle_view_controller.gd), [`MultiplayerSession`](../../../icons_tcg/scripts/net/multiplayer_session.gd), and the network bridges |
| Progress/profile/decks | `ProfileMgr`, `StatsMgr`, `CurrencyMgr`, `CardCollectionMgr`, `DeckMgr`, and `MatchHistoryMgr`; editor save workflows live in [`scripts/editor/`](../../../icons_tcg/scripts/editor/); see [decks and history](decks-editors-and-history.md) |

## Action and event flow

Local UI calls manager `request_*` methods. Remote clients send action dictionaries; the host resolves instance IDs, checks the sending seat, then calls `apply_remote_*`. Local and remote spawn, equip and Special requests use the same side-explicit validation before the existing commit methods. Transport/turn gates remain in the manager. AI returns a scored plan that the manager executes with live checks. AI and activated-creature action paths retain separate orchestration; changes to legality must inspect their consumers and [`TurnActionAvailability`](../../../icons_tcg/scripts/battle/turn_action_availability.gd).

The manager emits signals observed by UI, statistics, combat events, network snapshots, and replay recording. Event order, instance identity, death cleanup, and RNG consumption are compatibility surfaces. A scene-free calculation should not reach into `CardBattleController`; presentation instances reconstructed from snapshots must not become authoritative gameplay objects.

Definitions describe authored cards; instances hold mutable HP, shields, status, stance, owner/controller, and equipment. Board methods maintain placement/cache/aura state. Public row access returns live arrays and invalidates caches; new mutations should prefer board operations rather than writing around them. Match rules are copied at setup but remain mutable resources, and some values are also stored on the board. Do not describe this as an immutable rules snapshot.

## Shared systems and persistence

[`BuildProfile`](../../../shared/util/build_profile.gd) controls product and platform capabilities; [`StatsMgr`](../../../autoloads/stats_manager.gd) combines build availability with release/profile season gates at read boundaries. Shared data, collection, and profile services serve other games too. Preserve their contracts and [accepted decisions](../../architecture/decisions/) when changing the TCG consumer.

The live board is match-scoped. Supported local recovery uses the authoritative
match snapshot/journal and session coordinator, rather than presentation replay.
Quick Play, Standard/XL Campaign, tutorials and local tournament matches have
explicit safe checkpoint boundaries. The tournament progress service additionally
persists run/match identity, seeded admission and between-round bracket/RNG.
[ADR 0164](../../architecture/decisions/0164-active-tournament-recovery.md) owns
atomic bracket advancement with result/profile receipts. LAN and arbitrary
coroutine restoration remain unsupported.

[`card_view_codec.gd`](../../../icons_tcg/scripts/presentation/card_view_codec.gd)
owns card display encoding/decoding. Replay records and LAN views remain
presentation data and do not restore the engine. Profile managers persist
progression/decks independently of save slots. See [networking](networking.md),
[decks/editors/history](decks-editors-and-history.md) and the
[verification matrix](verification.md#cross-ruleset-foundation-conformance).


## Source checks and limits

The board owns `match_rng`, shared with its live cards and effect resolvers. Setup, shuffles and committed combat do not consume the process-global stream. AI has separate derived streams, and previews consume neither. Unbound card instances retain the old global fallback for tools and other games. The RNG transition changes historical seeded baselines; see [ADR 0011](../../architecture/decisions/0011-tcg-match-randomness-and-prediction.md).

This ownership map does not certify complete action parity, replay compatibility across releases, or save durability. AI planning currently reads mutable board/card graphs synchronously on the authoritative thread. Plans carry match-generation and state-revision tokens, and delayed application revalidates live state; background planning remains gated on a detached immutable input model. See [AI](ai.md) and [verification](verification.md).

The shared TCG shell resolves menu, profile and editor integration through
[`TCGRulesetHost`](../../../shared/util/tcg_ruleset_host.gd). Its core and optional Elements
providers publish capability, display, settings, theme and preset identities without sharing a
rules engine. Optional provider code remains path-loaded so stripped products do not parse it; see
[ADR 0078](../../architecture/decisions/0078-tcg-ruleset-host-providers.md).
