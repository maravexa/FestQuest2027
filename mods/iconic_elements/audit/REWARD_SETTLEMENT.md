# First-winner reward settlement

This verification follows [ADR 0111](../../../docs/architecture/decisions/0111-iconic-elements-first-winner.md). First winner remains authoritative even while committed healing/overkill effects continue. Reward amounts, progression economics, receipt/journal schemas and engine rules are unchanged.

## Flow and guarantees

The native engine commits an action and retains its first winner. The match wrapper adopts that complete state. Campaign menu terminal handling calls `RewardFlow.settle()` before deferring result presentation. Closing an active battle first attempts forfeit and settlement; closing a completed result does not create another match entitlement.

Settlement has two persistent duplicate guards: `iconic_elements_rewards.json` records `matches[match_id]`, while the currency document records `iconic_elements:reward:<match_id>`. Currency, receipt, collection/progression/score history and achievement progress are coordinated through the existing ProfileJSON journal. A new presenter consults the receipt before preparing another grant. A cached result prevents repeated work within one RewardFlow instance.

This establishes idempotent settlement of an identified match and recoverable committed transactions in the supported single-process profile model. It is not an unconditional promise that every interrupted victory earns rewards:

- Before a reward journal exists, a crash loses the unsaved terminal match; matches are not persisted/resumable. No new durable-match schema or recovery policy was introduced.
- After the journal exists, recovery validates participant before/after images, reapplies replacements and removes the journal. Repeated recovery/receipt retries do not repeat grants.
- Unexpected file edits/corrupt participants fail closed. Concurrent processes writing one profile and filesystem/power-loss durability are outside the contract; Godot does not provide the directory-fsync guarantee here. See [ADR 0042](../../../docs/architecture/decisions/0042-profile-economy-transactions.md).
- Unstarted reward spins remain forfeitable under the existing policy. This work does not change entry-fee or abandoned-match economics.

## Narrow corrections

`menu.gd:_show_results` now captures the battle view, match and reward flow before awaiting animation. On resumption it checks their identities, lifetime and profile binding. A callback from a closed battle cannot consume the newly opened battle or its reward flow.

`reward_flow.gd` includes the winner in its in-memory settlement result. On receipt replay it uses the already stored winner for the result screen, rather than the potentially stale wrapper winner. No persisted field was added: receipts already stored the winner. Repeated result entry reuses its existing screen; duplicate receipt replay does not rewrite the receipt or grant new currency/spins.

## Regression evidence

The new cases in [verify_rewards.gd](../tests/verify_rewards.gd) failed before the source fixes with **139 checks, 3 failures**: missing persisted-winner settlement result, wrong reopened result outcome, and a cancelled callback replacing the next battle. After the fixes all **139 checks passed**. Existing cases also cover active-match no-pay, duplicate settlement/presenters, profile ownership, Back/reopen, abandoned unstarted spins and interrupted-spin retry.

[verify_transactions.gd](../tests/verify_transactions.gd) now recreates a stale terminal presenter after process restart, reuses the original match identity and confirms that the recovered receipt retains the winning outcome without another currency payment or receipt rewrite. Five reward boundaries were exercised in separate prepare/recover processes: after 0, 1, 2, 3 and 4 participant replacements, including the final-replacement-before-journal-deletion case. Every case verified the exact balance, inventory, progression, score-history and achievement count, one receipt, idempotent currency identity, and the new presenter retry.

These fixtures model interruption by leaving a valid journal with partial after-images and exiting, then starting a fresh process. They are not forced power-loss tests. Existing native `original_healing_precedes_attacks_and_first_lethal_result_is_sticky` and `original_burrow_halves_live_strength_and_terminal_volley_tracks_overkill` remain the coverage for committed post-lethal effects; the reward tests do not pretend to independently reproduce every engine chain.

## Repeatable validation

Use the existing installed toolchain and standalone executable, without installation or dependency changes:

```sh
RUSTUP_TOOLCHAIN=1.94.1-x86_64-unknown-linux-gnu CARGO_NET_OFFLINE=true \
GODOT_BIN=/home/mara/.local/opt/godot-4.7.2/godot \
python3 mods/iconic_elements/tests/run_integrity.py --output /tmp/elements-settlement-gate-NEW
```

The integrity runner checks a no-autoload disposable-profile probe before any game-level Godot load and runs native tests, deterministic replays, extension smoke, import and the 13 headless suites. The existing separate restart runner `tests/run_transaction_checks.py --godot /path/to/verified/godot` contains all operation boundaries; this pass exercised only its five reward boundaries using an equivalent private driver with a separate no-autoload preflight for each disposable profile. Other transaction operations were not newly rerun.

Private evidence label `analysis/reward-settlement/`: exact initial source hashes, unapplied-before-test patch, before/after profile inventories, focused runner, five-boundary driver and validation summary. Focused evidence: `/tmp/iconic-settlement-before` and `/tmp/iconic-settlement-after`. Restart evidence: `/tmp/iconic-settlement-restarts`. Full gate evidence: `/tmp/iconic-settlement-gate-rust194`.

The first focused import encountered sandbox-local listener errors; the three explicit regression assertions are recorded separately. Supported-host focused execution passed. The first full-gate attempt selected Rust 1.85 and stopped before tests because the unchanged Godot crate requires 1.94; selecting installed 1.94.1 resolved it. No dependency versions or lockfile changed.

## Rollback and scope

Only the result callback guard, receipt-based presentation and their regression tests changed in production/test code. Reversing this task's four-file patch restores that prior behavior; do not reset the repository or revert unrelated existing edits. Documentation records the guarantees and limits. No commit, push, installation, runtime probe or original-game execution was performed.

## Completed gate and preservation check

The supported-host run with existing Rust 1.94.1 and standalone Godot 4.7.2 passed **117 native/upstream tests, 130 terminal deterministic replays, extension smoke and 13/13 headless suites**. The focused reward suite passed **139 checks**; the five reward interruption boundaries passed **184 prepare/recover assertions** across ten fresh game processes, with five separate isolation preflights. Vendor provenance passed: 37 pinned files and 36 reviewed patches.

All **613** inventoried normal-profile files retained identical hashes; no files were added or removed in the inventoried trees. The final scoped process check found no settlement test Godot processes. Cargo.lock remains `a4961b818ceb406fde66e5816ab5085a7b3e18ec66fa0f8fc4b001e71747c7fa`. The four-file applied code/test patch and copied result logs are retained privately in `analysis/reward-settlement/applied.patch` and `gate-evidence/`; no commit or push was made.

Changed code/tests: `scripts/menu.gd`, `scripts/reward_flow.gd`, `tests/verify_rewards.gd`, and `tests/verify_transactions.gd`. Documentation changed in this report, ENGINE_RECONSTRUCTION, ENGINE_EVIDENCE, IMPLEMENTATION_1327 and ADR 0111. Existing unrelated edits were preserved.
