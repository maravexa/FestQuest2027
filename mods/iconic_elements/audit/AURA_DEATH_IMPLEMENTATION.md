# Original aura/death implementation

This bounded correction implements the three gaps from [AURA_DEATH_MATRIX](AURA_DEATH_MATRIX.md), using the [18-run withdrawal evidence](RUFFLE_AURA_WITHDRAWAL.md). It preserves the earlier Flooding and base Nightfall fixes, reward code/schema/amounts, and [ADR0111 first-winner policy](../../../docs/architecture/decisions/0111-iconic-elements-first-winner.md).

## Resolution boundary and reservation model

Final Nightfall or Eclipse removal records occupied creatures' effective health before unlinking the source. In ascending slot order, interleaving seats, it applies the actual lost-health Voodoo relay and clears creatures that become lethal. All such casualties leave the active board before any of their death observers execute. A surviving aura produces no health loss, hence no new damage/casualty. The calculation does not subtract raw HP twice.

Each cleared casualty retains its identity and original slot in a transient reservation list. Generic creature placement skips those pending slots. At that casualty's explicit dispatch, its reservation is released, then the existing predeath/replacement/death-observer path runs. Aflatoxin/intrinsic replacements therefore retain their slot ahead of Boneyard, and Boneyard cannot claim another pending casualty's vacancy. The reservation list is cloned and participates in hashing while nonempty; ordinary completed states have no added hash contribution. It is not a persisted profile schema.

Ordinary single-creature death still uses the same completion routine immediately; only aura-withdrawal casualties are deferred by this new path. Open rules do not enter the aura batching or Original observer traversal branches. Existing custom predeath handling is retained; this does not claim exhaustive custom-card or arbitrary recursive callback parity.

## Three different orders

1. **Aura scan:** ascending slot, seat 1 then seat 2. Original monitor A(6472071):1214–2035 establishes the local stat/Voodoo/clear sequence. The experiment establishes that lethal casualties clear before their death observers.
2. **Casualty dispatch:** descending authored parent-clip depth, using the recovered root frame 152 placement table. This reproduces recorded c2-before-c1 and ce1-before-c1 cases. Depths are nonmonotonic by slot (c1=6144, c2=6444, c3=5844), so reversing slot indices would be wrong.
3. **Creature observer traversal within a death call:** ascending slot, interleaved seats, following A(96403):16253–16790. Own-death replacement remains before that pass. The rest of the existing player/permanent/equipment dispatch remains outside this correction; it is not claimed to reproduce every original Bones/Soul Catcher timing detail.

The depth mapping for **unprobed positions is an explicit, bounded remaster inference** based on actual placement metadata and the observed callback sequences. It is not verified Adobe scheduling or a universal Flash rule. The standard adapter is a two-player game. Unsupported multi-player layouts and arbitrary dynamic clip topology have no original-parity claim. This contract must not be mistaken for a blanket reversal of ordinary turn/death ordering.

The first committed winner remains fixed while the authored removal finishes both Voodoo relays, clears casualties and runs their committed death effects. No draw or second settlement is introduced. Existing reward idempotency remains independently covered; this batch does not add a combined aura-to-journal crash test.

## Evidence-to-test mapping

Permanent cases are in [flash1327_auras.rs](../native/tests/flash1327_auras.rs), with prior adjacent coverage in [flash1327_events.rs](../native/tests/flash1327_events.rs).

| Expectation | Evidence / status | Regression |
| --- | --- | --- |
| Last Eclipse relays actual lost-health Voodoo damage | Static shared zero-level monitor branch; no adoption of installation defect | `last_eclipse_withdrawal_calls_voodoo_like_last_nightfall` (previously red, unchanged) |
| Lethal aura withdrawal clears occupancy | Static monitor plus observed batch boundary | `final_nightfall_withdrawal_clears_lethal_occupied_creature` (previously red, unchanged) |
| Scavengers interleave seats by slot | Static death helper | `death_scavenger_dispatch_interleaves_seats_by_slot` (previously red, unchanged) |
| Two one-health Scavengers cannot rescue each other; later pending slot cannot be stolen | Mirrored Nightfall/Eclipse Ruffle cases | `aura_batch_cannot_rescue_doomed_scavengers_and_reserves_pending_slots`; also compares observer-on/off state hash and next RNG |
| Two-health survivor drops to one, then grows to two | Mirrored Ruffle control | `aura_survivor_receives_growth_only_after_withdrawal` |
| Intrinsic Aflatoxin replacement precedes Boneyard | Composition of existing replacement evidence with new batch contract | `aura_batch_preserves_intrinsic_replacement_before_boneyard` |
| c1/c3 dispatch follows depth, not reversed slot | Static depth table plus explicit unprobed-slot remaster inference | `aura_dispatch_uses_authored_depth_not_reverse_slot_contract` |
| Cross-seat casualty callbacks follow ce1 then c1 | Recorded cross-seat clips, both source owners | `aura_cross_seat_callbacks_follow_recorded_depth_order` |
| Both lethal Voodoo hits and casualty effects finish; first winner sticks | Accepted ADR0111 composed with shared-withdrawal path | `lethal_eclipse_dolls_complete_deaths_and_keep_first_winner` |

Existing tests retain overlapping aura/downgrade controls, effective healing caps, Open Nightfall behavior, ordinary poison/death rescue, and replacement reservations. The symmetric Nightfall-to-Eclipse installation test remains explicitly **current compatibility**, not proof of the asymmetric original branch. That probable defect is not reproduced.

## Patch, scope and rollback

[original-1327-aura-deaths-game.patch](../third_party/openetg/original-1327-aura-deaths-game.patch) appends to the existing patch chain; it changes only vendored `game.rs`. `UPSTREAM.json` records it, and the verifier reverses all patches to the pinned upstream hashes. No mixed earlier patch was reverted wholesale.

Pre-fix focused run reproduced five passes/three failures. Post-fix focused run passes 14 aura tests plus 11 adjacent event tests. The three existing failure assertions were not weakened. Six new tests cover the batch boundary and controls above. Full validation is recorded below.

Private evidence label `analysis/aura-fixes/` retains pre-change hashes/source/test snapshots and exact code/test deltas. To roll back only this batch, reverse the appended patch, remove its manifest entry and reverse only the six added tests/documentation updates. Preserve prior fixes and unrelated dirty work. No commit, push, dependency install or original-runtime experiment belongs to this batch.

## Remaining limits

This closes the scoped implementation gaps, not full aura/death parity. General aura transformation-in-place, copied/changed eligibility, unrelated Freedom/Hope/swarm interactions, all equipment/permanent callback priorities and authored damaging observer recursion remain outside the demonstrated coverage. Descending-depth dispatch outside the observed positions is an inference as stated above. First-winner and the working six-Aether Golem remain intentional remaster policies; Eclipse's original installation asymmetry remains a separate decision. Pre-journal crash recovery remains unsupported.

## Completed validation

The full standard gate passed on standalone Godot 4.7.2 (`4.7.2.stable.official.ed1daf0bf`): **142 native/upstream tests, 130 deterministic terminal replays from 65 decks, and 13/13 headless suites**. The reward suite passed 139 checks. Profile preflight passed before game loading; all 613 inventoried normal-profile files retained their hashes afterward, with no additions/deletions and no remaining scoped Godot processes.

Vendor verification passed for 37 pinned files and 38 patches. The changed regression file passed rustfmt, local documentation links resolve, and `git diff --check` passed. The native lockfile remains SHA-256 `a4961b818ceb406fde66e5816ab5085a7b3e18ec66fa0f8fc4b001e71747c7fa`. Comparison against pre-batch hashes limits existing-file changes to the intended engine, test, manifest and documentation files. No reward/persistence code changed. Clippy was not rerun in this batch; its previously reported findings are not claimed resolved.

Repeat from the repository root, using a new output directory:

```sh
RUSTUP_TOOLCHAIN=1.94.1-x86_64-unknown-linux-gnu CARGO_NET_OFFLINE=true \
GODOT_BIN=/home/mara/.local/opt/godot-4.7.2/godot \
python3 mods/iconic_elements/tests/run_integrity.py --output /tmp/iconic-aura-fixes-repeat
```

This run's logs are `/tmp/iconic-aura-fixes-gate`; private evidence label `analysis/aura-fixes/` also retains the pre-fix/focused logs, aggregate logs, profile hash inventories, delivery summary and exact source/test/manifest delta. These machine-local paths supplement the committed source-to-test mapping above rather than replace it. No new original-runtime observation was performed. Headless success does not establish visual/audio parity or comprehensive original scheduling parity.
