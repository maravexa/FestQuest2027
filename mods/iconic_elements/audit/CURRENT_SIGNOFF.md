# Current engine sign-off ledger

Latest implementation: [AURA_DEATH_IMPLEMENTATION](AURA_DEATH_IMPLEMENTATION.md) records the approved batch-clear/reservation correction, final Eclipse relay and Original creature-observer ordering. The three historical red expectations now pass unchanged. Callback depth inference and remaining policy/evidence limits are explicit there; older audit results below remain historical.

Historical observation milestone: [RUFFLE_AURA_WITHDRAWAL](RUFFLE_AURA_WITHDRAWAL.md) resolves the tested immediate-versus-deferred casualty boundary in favor of clearing all lethal aura casualties before observers. It also establishes pending-slot reservations and records a distinct clip callback order. Older unresolved wording below is historical for that bounded question; general scheduler order remained open at that milestone. Its implementation is now recorded above.

Historical pre-fix audit: [AURA_DEATH_MATRIX](AURA_DEATH_MATRIX.md) adds eight permanent cases, with three then-active failures for final Eclipse Voodoo relay, lethal aura occupancy and interleaved Scavenger dispatch. Earlier green totals below describe the preceding correction, not this expanded suite. No new gameplay fix was applied.

This page consolidates current status; earlier audit reports retain historical findings and validation totals. Passing implementation tests are not evidence of complete original parity. The subsequent approved narrow correction implements the Flooding and Nightfall paths below; other rules remain unchanged.

Current validated gate: **142 native/upstream tests, 130 deterministic replays, 13/13 headless suites**, including 139 reward checks. Normal profile inventory: 613 files unchanged. See the implementation report for commands, evidence, inference boundaries and rollback. No full-parity sign-off is implied.

## Evidence and test boundary

Primary artifact: Elements 1.327 SHA-256 `ed265382a655c0341d33c4995e31449c5f338e68474150424f1270659946298f`. [Final targeted observations](RUFFLE_TARGETED_FINAL.md) identify the pinned Ruffle build, private variant hashes and original action offsets. Observations establish that emulator's instrumented behavior, not independent Adobe scheduling proof or historical server behavior.

Permanent cases live in [flash1327_events.rs](../native/tests/flash1327_events.rs), discovered by the standard native test command and integrity gate. Both seats are exercised. Ordered records use the existing 15-field observation contract; no callback or production instrumentation was added. Controlled starting HP/poison are fixture inputs. The Nightfall test uses a legal Deflagration action; the original observation removed the source directly, so full historical targeting equivalence is not asserted.

| Status | Scope and source | Permanent test / remaining work |
| --- | --- | --- |
| Tested equivalent, scoped | Competing Flooding: opposing source survives removal/upkeep; two own sources with one Water retain the first; five safe slots. A(6472071):2051–2300; A(6213786):2843–3028 and mirror | `competing_flooding_identity_payment_and_slots` checks source identity, payment and ordered casualty identities |
| Corrected and regression-tested | Original creature deaths precede unpaid source removal (frames159/164 and192/197). Native `v_endturn` now defers Flooding upkeep alone until after creature traversal | `original_flooding_deaths_before_failed_upkeep` now passes death/death/death/removal in all four mirrored cases; previously removal came first. Other permanent timing is unchanged |
| Tested equivalent, scoped | Scavenger204 in later slot grows before its poison; earlier Scavenger dies first. A(96403):16276–17969 | `scavenger_rescue_and_boneyard_slot_reservation` checks heal-to-two before poison-to-one, casualty identities and distinct Skeleton slots. Native1204 is named Vulture; Skeleton is1206 |
| Tested equivalent, scoped | Aflatoxin reserves replacement before Boneyard; it overrides Phoenix. A(6259671):694–828; A(96403):17080–17969 | `aflatoxin_phoenix_replacement_before_boneyard` checks Cell in original slot, Skeleton in next slot, death before replacement observation. Does not establish every Phoenix/upgraded/cross-clip chain |
| Corrected and regression-tested | Nightfall removal reduces each Voodoo Doll17→16 and damages opposing player. A(6472071):1259–1643; A(96403):14719–15192 | `original_nightfall_removal_delivers_voodoo_damage` now passes HP1/1 and two damage events on both seats and slot orders; previously HP2/2 and zero events |
| Deliberate divergence, tested within native chains | [ADR0111 first-winner](../../../docs/architecture/decisions/0111-iconic-elements-first-winner.md), committed effects may continue | `first_winner_survives_committed_flooding_deaths` and `first_winner_survives_scavenger_rescue_and_boneyard_chain`: lethal damage precedes subsequent deaths/replacement/rescue while winner stays fixed |
| Complete within documented persistence boundary | [Reward settlement](REWARD_SETTLEMENT.md) | Existing `verify_rewards.gd` and `verify_transactions.gd` cover repeated callbacks/receipt replay and journal recovery. These are separate layer tests, not a new end-to-end settlement replay of every chain |
| Native lethal chain verified; persistence separately verified | Nightfall/Voodoo first-winner | `nightfall_lethal_chain_retains_first_winner_in_slot_then_seat_order` covers both source owners, tied slots and either seat delayed one slot. Both damage events complete, first winner sticks. Existing reward fixtures separately cover receipts; no new combined chain-to-restart fixture |

The raw vendor `Game::next` is not the public action validator. Duplicate terminal input is rejected by `backend.rs:validate_move` and `match.gd` guards, with reward idempotency independently tested. An initial fixture incorrectly expected raw `next` to reject another End; that assumption was removed, not treated as a gameplay defect. An incorrect Skeleton1210 fixture was corrected against the catalogue1206 before final validation.

## Accepted divergences and pending decisions

Accepted: retain first winner rather than original/Ruffle loss-then-win double settlement; retain working six-Aether Golem as intentional repair of the probable immortal/immortality spelling defect. Existing scoped remaster policies preserve full neutral payment/refunds and selected human-path symmetric Purify/Ice Bolt expectations; see [implementation ledger](IMPLEMENTATION_1327.md).

Resolved in the authorized correction: Flooding upkeep follows creature traversal; removing base Nightfall applies actual lost effective HP as Voodoo damage in slot-then-seat order. First-winner retention follows ADR0111 while both committed damage events finish. Pending: Aflatoxin copy asymmetry, Eclipse removal/health asymmetry and pre-target cancellation loss policy. These were not changed.

## Unresolved or untested coverage

- Broad turn/resource/death traversal dependencies, newly spawned observers, upgraded/fake-death readiness and cross-clip timing are not closed by the narrow replacement cases.
- No verified authored damaging death-observer reentry was found. Synthetic damaging callbacks would not resolve original behavior.
- Full targeting/cancellation/copy caller coverage, negative/zero attack defenses, dynamic Freedom/Nightfall/Eclipse/cloak/swarm/Hope interactions, Mutation pools and broader Adrenaline interactions remain in [gap audit](ENGINE_GAP_AUDIT.md).
- Legacy aliases/sentinels and `moo` reachability, special draw/setup boundaries and historical same-seed RNG are not fully established. The inventory is not a behavioral completeness denominator.
- Pre-journal crash loses the unsaved terminal match; concurrent profile writers and power-loss durability are not established. New durable-match storage requires design approval, not an implicit reward-schema change.
- Sound trigger completeness, quanta particles, animation interruption, responsive visual/device UI and win-to-title profiling remain later work. Headless contracts do not prove visual/audio parity. Original assets remain private; rights are unresolved.

## Delivery and remaining decisions

The two active red regressions were retained and now pass after the authorized correction. Only base Nightfall removal and Flooding upkeep timing changed, via an additive vendor patch. Broader turn ordering, Eclipse removal and aura changes outside removal remain unresolved. No dependency/lock change, original execution, commit or push occurred. Earlier reports remain historical evidence; this ledger governs current disposition.

Validation results for this milestone are recorded below after execution.

## Historical regression-only validation (before correction)

Seven new permanent tests: **five pass, two fail**, none ignored. Combined current native/upstream result: **122 passed, two failed** (117 previous tests remain passing). The failures are exactly the Flooding ordering and Nightfall/Voodoo rows above. **130 deterministic terminal replays** pass. Standalone Godot4.7.2 passes extension smoke, isolated import and **13/13 headless suites**, including **139 reward checks**. No new restart/journal interruption tests were run; their earlier five-boundary evidence remains historical.

The standard integrity command correctly stopped at the native failure. A private audit driver then ran native tests with `--no-fail-fast`, upstream tests, build/provenance, replays and all normal Godot stages independently. It retained the native failure and returned overall failure; no check was suppressed or changed to a passing expectation. Logs: `/tmp/iconic-events-gate` (standard stop) and `/tmp/iconic-events-all` (all stages). Private evidence label `analysis/event-order/` contains the driver, before/after inventories and machine-readable summary.

Every game-loading route used existing disposable-profile preflight/isolation. All **613 normal-profile files** retained identical hashes with no additions/deletions; final scoped host process inspection found no test Godot processes. Cargo.lock retained SHA-256 `a4961b818ceb406fde66e5816ab5085a7b3e18ec66fa0f8fc4b001e71747c7fa`. Vendor verification passed **37 pinned files / 36 reviewed patches**. Test rustfmt, ledger links and diff whitespace checks passed. No production source changed. Strict Clippy was not rerun for this test/documentation-only batch; previously reported backend warnings are not resolved by this milestone.

Focused command (the two failures below were historical; the correction now makes this suite green):

```sh
ICONIC_ELEMENTS_RULES_REVISION=0.7.1-Alpha \
RUSTUP_TOOLCHAIN=1.94.1-x86_64-unknown-linux-gnu CARGO_NET_OFFLINE=true \
cargo test --release --locked --manifest-path mods/iconic_elements/native/Cargo.toml \
  --test flash1327_events -- --nocapture
```

Repeat the standard fail-fast gate:

```sh
RUSTUP_TOOLCHAIN=1.94.1-x86_64-unknown-linux-gnu CARGO_NET_OFFLINE=true \
GODOT_BIN=/home/mara/.local/opt/godot-4.7.2/godot \
python3 mods/iconic_elements/tests/run_integrity.py --output /tmp/iconic-events-NEW
```

Rollback is limited to removing the new `native/tests/flash1327_events.rs` and this ledger, and reversing this milestone's links in ENGINE_RECONSTRUCTION, ENGINE_EVIDENCE and ENGINE_GAP_AUDIT. Do not reset those previously edited documents or any gameplay/vendor files wholesale. No commit or push was made.

## Approved narrow correction

[original-1327-event-order-game.patch](../third_party/openetg/original-1327-event-order-game.patch) is appended to the existing vendor chain. It does not revert mixed patches. Flooding sources retain their identity and traversal order; only their OwnAttack/upkeep dispatch moves after creatures, before shield/weapon processing. Sources removed during creature processing are not charged again. Other permanent callbacks and mark timing remain unchanged.

On successful removal of base Nightfall 2106, the engine snapshots occupied Voodoo creatures in increasing slot order, seat 1 then seat 2. After unlinking the source, only positive effective-health decreases damage each doll's opposing player. Raw doll HP is not reduced again. A surviving Nightfall or Eclipse HP aura means no decrease and no damage. Re-removing the already unlinked source does nothing. Open and Eclipse removal paths are excluded. This is a narrow removal implementation, not a general historical monitor/recomputation emulation.

The shared lethal effect completes both damage calls while `winner` remains the first committed winner. This intentionally differs from the Ruffle single-win or loss-then-win timeline behavior. Tests cover both source owners and both asymmetric slot orders; winner priority is slot/seat order, not source owner or active player. Reward amounts, receipt/journal schema and presentation code are unchanged. Broader reactive aura changes, transformation-in-place, low-health doll death handling and historical server resolution are not established by this slice.

Additional tests cover remaining aura/no-Voodoo controls, unchanged Open removal behavior, and identical state/hash/RNG with observation collection enabled or disabled. Pre-fix rerun: five passed/two failed. Post-fix focused run: eleven passed/zero failed. Full-gate and profile verification follow below.

### Correction validation and rollback

The standard isolated gate passed: **128 native/upstream tests, zero failures; 130 deterministic terminal replays; extension smoke; isolated editor import; 13/13 headless suites**, including 139 reward checks. Both previously failing expectations remained unchanged and now pass. The four new tests bring the focused event module to eleven passing tests. Provenance passes 37 pinned files / 37 additive patches; formatting, whitespace and ledger-link checks pass.

Existing standalone Godot 4.7.2 was selected through `GODOT_BIN`. Disposable-profile preflight passed before game loading. All **613 normal-profile files** retained identical hashes, with no additions/deletions; no scoped test Godot processes remained. Cargo.lock is unchanged. Final evidence: `/tmp/iconic-event-fixes-gate/results.json`, native/replay/contracts logs, and private package `analysis/event-fixes/` (before snapshots, before/after test logs, profile inventories, exact code/test delta and summary). No original runtime was executed.

Rollback of this correction alone: reverse `original-1327-event-order-game.patch` and remove its final manifest entry; reverse this pass's four added tests and documentation updates using the private delta/evidence. Retain the earlier seven event tests and unrelated user edits. Do not reset the repository or revert the existing patch chain wholesale. Nine files changed in this correction, including the new vendor patch; reward code, schema, amounts, UI/audio and dependencies did not change. No commit or push occurred.

Remaining limits are unchanged: emulator evidence is not Adobe proof; broad turn/death/targeting/copy interactions, Eclipse removal and general aura recomputation are not signed off. Native lethal-chain assertions and the existing reward/journal tests are separate coverage layers, not a new combined crash-recovery test of every chain. Pre-journal match recovery remains unsupported.

## Latest aura/death audit validation

The expanded [aura matrix](AURA_DEATH_MATRIX.md) now supersedes the preceding green total: **133 native/upstream pass, three active audit failures; 130 replays and 13/13 headless suites pass**. The earlier two fixes remain passing. Production code is unchanged. Normal-profile inventory remains 613 unchanged files, with no test processes remaining. Next decisions and proposed narrow fixes are listed in the matrix; no new casualty-dispatch policy was selected.
