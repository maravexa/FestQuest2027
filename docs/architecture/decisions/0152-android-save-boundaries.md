# ADR 0152: Campaign reward and player deck save boundaries

Status: implemented for local recoverable TCG matches and Iconic Elements; standard tournament persistence excluded

Date: 2026-11-08

## Context

Android feedback on the cumulative 0.7.6-Alpha baseline identified profile writes at match completion, between reward spins, and slow deck edits. The durable match checkpoint and the player's long-lived profile have different jobs: reducing profile writes must preserve the recovery checkpoint until settlement succeeds.

## Decision

Local recoverable TCG results retain their terminal checkpoint and frozen reward plan. The results screen previews the payout and reveals spins in memory. The completed spin sequence commits match progression, currency and claimed reel rewards together through the existing profile journal. No-spin matches commit when leaving results. Background and exit boundaries flush revealed rewards; recovery retires only after all pending rewards are settled. Existing settlement and individual-spin receipts remain readable.

Iconic Elements stages match progression, currency, achievements and revealed spin outcomes in one pending after-image, then commits through its existing profile transaction. Each reel uses independent RNG derived from match identity and spin index so restarting before the profile batch cannot reroll that spin. Background and explicit exit commit the revealed subset. A failed commit retains the pending batch and blocks normal dismissal for retry. Abrupt process termination relies on the retained terminal match checkpoint; the existing policy forfeits unstarted spins after an already committed result.

Player deck mutations remain in memory. Exit and background save legal player decks through their existing managers. An unfinished list is stored separately as a profile-local draft and restored on reopening; it does not replace the playable deck. Successful explicit saves invalidate a prior draft. Developer core-deck overrides remain explicit. Neither a stale draft nor a reward callback may write into a different active profile.

The redundant pause-menu save actions and their explanatory labels are removed. Existing automatic recovery and quit/forfeit controls retain their ownership.

## Scope and limitations

Standard/tournament reel settlement is unchanged: automatic approval review rejected extending the patch into championship reward persistence. That path still requires explicit approval and separate validation. This decision does not reopen the paused mini-game foundation refactor or the IconsTD/EmpireIcon gate.

The checks exercise disposable profiles, real journal failures/retries, mounted Android-sized layouts, deck drafts and existing restart contracts. Headless geometry is not a physical Android performance or rendered-device acceptance result.

## Owners and checks

- `icons_tcg/scripts/persistence/tcg_session_coordinator.gd` stages/flushes recoverable TCG results; `tcg_match_settlement.gd` and `tcg_campaign_rewards.gd` own atomic after-images.
- `mods/iconic_elements/scripts/reward_flow.gd` owns Elements reward batches.
- Player controllers own draft boundaries; `DeckMgr` and Elements collection service retain playable-deck persistence.
- `android_feedback`, `tcg_campaign_restart`, `tcg_settlement_restart`, `elements_session_recovery`, and the Elements reward/transaction checks cover the changed contracts.

This refines the result/profile timing of ADRs 0143–0144; active-match journal durability from ADRs 0145–0150 is unchanged.
