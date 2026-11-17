# Campaign and content

[`CampaignMainController`](../../../icons_tcg/scripts/campaign_main_controller.gd) displays bounty boards and selects opponent decks. [`TCGMainController`](../../../icons_tcg/scripts/tcg_main_controller.gd) launches the production match, records its outcome, and awards currency. [`StatsMgr`](../../../autoloads/stats_manager.gd) owns persistent completion and unlock counters. Menus consume those services rather than keeping independent progression state.

## Bounties and tournaments

Common bounties have no win prerequisite. Odd requires 5 Common wins, Rare 10 Odd wins, Exotic 15 Rare wins, and Tournament 25 Exotic wins. Each season has its own track. The S25 XL track uses separate `xl_` tier keys and doubled thresholds (10/20/30/50). Existing S25 save keys remain unprefixed; later seasons are namespaced by `_tier_key()`.

The selected tier carries its season, deck, opponent portrait, and payout multiplier into the match. A normal Campaign victory advances that tier independently of its currency award. Currency uses `_compute_base_reward()` and the tier multiplier; ordinary Campaign defeats can deduct a clamped loss penalty. Quickplay losses do not use that Campaign penalty. Base reward bands currently compare HP against `Constants.PLAYER_MAX_HP`, not a custom match's maximum: do not assume custom HP settings preserve payout proportions.

Campaign tournaments use an eight-entrant [`TournamentRun`](../../../icons_tcg/scripts/tournament_run.gd). Human matches run through the engine; other bracket matches are resolved by the bracket's RNG. The approved format has winners/losers paths and **one grand final without a reset**. A winners-side loss before the final can continue through the losers side; losing the final ends the tournament even for an otherwise undefeated entrant. Currency and tournament completion rewards are awarded on winning the whole bracket, not intermediate wins. Progress and completion come from the bracket rather than a fixed match count. LAN tournament authority is covered in [networking](networking.md).

Local tournament admission persists a run ID, frozen entrants, bracket/RNG and
match ID before mounting the battle. Back from its bracket leaves that run
resumable; explicit abandonment and confirmed match forfeit are separate actions.
Before a safe checkpoint, restart recreates the same seeded admitted match. Later
restart restores the authoritative match checkpoint. A terminal result freezes
its bracket after-image and rewards before presentation; bracket advancement,
statistics, currency/inventory and receipts commit through one recoverable profile
transaction. Failed writes retain the terminal and retry ownership. Intermediate
wins grant no championship payout, and retries cannot advance or pay twice.
Malformed/unknown run data blocks admission and is preserved. See
[ADR 0164](../../architecture/decisions/0164-active-tournament-recovery.md) and
[focused recovery checks](verification.md#cross-ruleset-foundation-conformance).
The older pending finished-result reward plan remains supported independently.

[`CoreRewardPolicy`](../../../shared/progression/core_reward_policy.gd) owns standard
Doubloon campaign probabilities and spin allowances; the shared
[resolver and batch participants](../../../shared/progression/core_campaign_rewards.gd)
freeze outcomes and prepare the inventory/art/skin/currency after-image. The TCG
persistence path remains a compatibility adapter with unchanged seeds and receipts.
[`SlotMachineController`](../../../icons_tcg/ui/slot_machine_controller.gd) presents
resolved rewards. Tutorial matches and sandbox do not use normal reward reels.

[Shared reel timing](../../../shared/ui/reel_timing.gd) uses the authored Elements
21 Hz cadence: manual locks at 25/38/64 frames, completion at 79; Spin All locks at
19/26/46, completion at 57 with a final three-frame pause. Elements retains its own
loot policy, Electrum account and settlement. Core Campaign and alternate reward
providers share presentation timing, never economy ownership. Won-card previews
remain until replaced or the spin sequence finishes.

## Tutorials

[`TutorialLevels.LEVELS`](../../../icons_tcg/scripts/tutorial/tutorial_levels.gd) defines five Icons 101 lessons and the prose shared by popups and Help. [`TutorialDirector`](../../../icons_tcg/scripts/tutorial/tutorial_director.gd) queues each hint once from live events and gates AI actions while a hint is showing. Readiness requires an available attack, enemy ownership uses the current controller, and counterattacks do not count toward the two-action speed hint. Match end and director removal release the gate.

[`tutorial_scenarios.gd`](../../../icons_tcg/scripts/tutorial/tutorial_scenarios.gd) defines repeatable starting positions and actions. [`TutorialDemoMatch`](../../../icons_tcg/scripts/tutorial/tutorial_demo_match.gd) runs a private, seeded production match for each loop; [`TutorialDemoBoard`](../../../icons_tcg/scripts/tutorial/tutorial_demo_board.gd) renders its actual card state and combat results. Spawn, stance, attacks, Specials, equipment, recycling and turn boundaries use manager action paths. Demo data cannot script damage, healing, pips or stat changes as action outcomes. Starting wounded creatures, existing stacks and grown bodies are explicitly scenario state. Icons occupy back rows, and popup content scrolls while Continue stays accessible.

These examples are controlled positions, not a recording of the learner's match or proof that every hint will fire during every playthrough. [`verify_tutorial.gd`](../../../tools/verify_tutorial.gd) checks all scenario actions, independent expected outcomes, trigger/gate behavior, popup containment, real battle wiring and tutorial rewards. [`verify_tcg_tutorial_contracts.gd`](../../../tools/verify_tcg_tutorial_contracts.gd) separately exercises the taught mechanics through the engine. Card abilities and generated descriptions remain authoritative for intended behavior; discrepancies require reconciliation rather than changing gameplay to fit a lesson.
Tutorial opponent decks in [`shared/data/decks/tutorial/`](../../../shared/data/decks/tutorial/) intentionally violate ordinary construction limits and keep authored draw order. Opponents start at 20 HP; Basics limits its AI to two spawns per turn. These are teaching fixtures, not generally legal deck examples.

Each tutorial win, including a replay, grants 5 doubloons and marks that lesson completed. Lessons update lifetime match statistics but do not advance Campaign rarity counters, charge a Campaign defeat penalty, or run reward reels. `StatsMgr` stores distinct completed lesson IDs; repeat wins do not create extra distinct completions. Fresh-profile onboarding can enter the tutorial page, while ordinary Campaign visits open on the first non-tutorial page.

## Season gates and authored content

Three questions are separate: whether the binary includes a season, whether it is released, and whether this profile has access. [`BuildProfile.shipped_seasons()`](../../../shared/util/build_profile.gd) reads export feature tags or `--seasons=`; untagged runs include all season slugs. [`StatsMgr.is_season_unlocked()`](../../../autoloads/stats_manager.gd) applies the build gate before the profile/release rules. A cheat cannot expose resources omitted by the binary.

At this audited source baseline, [`Constants.S26_RELEASED`](../../../autoloads/constants/constants.gd) is **false**. S26 has no normal earned unlock until that flag changes; its developer unlock can reveal included S26 content. When released, reaching S25's Tournament tier can open the S26 season, whose own rarity ladder still starts at Common. S27 is developer-unlocked only. MOD content is controlled by the mod loader rather than these season slugs. A folder, resource, or developer-visible page is not evidence that its content is publicly released or complete.

`StatsMgr.filter_unlocked_seasons()` is the normal menu read boundary. Keep persisted collection/deck/progress data intact when filtering visibility. The Card/Deck Editor can deliberately expose authored resources outside ordinary progression; tooling visibility must not be described as player entitlement.

## Content ownership and verification

Card definitions and deck resources are authoritative for the authored roster and composition. Keyword IDs/aliases and live effects belong to the TCG constants, instance model, and resolvers described in [turns and combat](turns-and-combat.md). Card text, tutorial hints, demos, preview, and committed resolution must agree; old balance reports or lore analogies are not executable rules.

Card art, skin choices, and gallery unlocks consume shared content/profile services; preserve asset provenance and licenses when removing borrowed product comparisons from technical prose. Avoid hard-coded public card counts: build season filters, mods, and ongoing authoring change the visible catalogue.

Source checks establish these progression branches. See [verification](verification.md) for tutorial/campaign checks and known failures. A passing hint-layout test does not establish fresh-profile progression, correct rewards, every tutorial mechanic, or content readiness across exported products.

## Named S25 balance encounters

The eight named encounter families supplement the original eighteen packages. Each has five tier-specific rosters, explicit AI difficulty and a fixed leader portrait; Standard S25 selection samples factions before decks. The [balance playtest contract](balance-playtest.md) owns their generators, composition, authoring and current experimental economy.
