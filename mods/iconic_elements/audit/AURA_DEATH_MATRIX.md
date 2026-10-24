# Aura and death-order audit: bounded adjacent paths

Latest implementation: [AURA_DEATH_IMPLEMENTATION](AURA_DEATH_IMPLEMENTATION.md) records the approved batch-clear/reservation correction, final Eclipse relay and Original creature-observer ordering. The three historical red expectations now pass unchanged. Callback depth inference and remaining policy/evidence limits are explicit there; older audit results below remain historical.

Subsequent observation: [RUFFLE_AURA_WITHDRAWAL](RUFFLE_AURA_WITHDRAWAL.md) resolves the tested immediate-versus-deferred casualty boundary in favor of clearing all lethal aura casualties before observers. It also establishes pending-slot reservations and records a distinct clip callback order. Older unresolved wording below is historical for that bounded question; general scheduler order and implementation remain open. No gameplay fixes were applied.

This audit adds tests and documentation only. It preserves the completed base Nightfall/Flooding corrections and ADR0111 first-winner policy. No new original-runtime experiment was run. It is a current scoped matrix, not full aura or engine parity certification.

## Evidence boundary

Original Elements 1.327 SHA-256: `ed265382a655c0341d33c4995e31449c5f338e68474150424f1270659946298f`, rechecked in this pass. Offsets use [ENGINE_EVIDENCE](../ENGINE_EVIDENCE.md)'s action-block convention. The private monitor payload A(6472071) hashes to `f75342cbe95af1fadf5056384430d14f772efa8ff1d8440d6a9f50cf5b2ce539`. Private expression reconstructions were checked against raw disassembly at the conditional branches, occupancy writes and observer loop back-edge; these are two views of the same bytes, not independent interpreters.

Primary sources are [static continuation](STATIC_CONTINUATION.md), the original action payloads and the already recorded [Ruffle traces](RUFFLE_TARGETED_FINAL.md). The original runtime was not launched. Ruffle-observed base Nightfall removal and replacement reservation are narrower evidence than every combination below. Native/Open code is comparison material only.

Evidence labels used below:

- **Static:** exact local assignments, guards and loop order are recoverable. Cross-clip scheduling is not implied.
- **Observed:** the existing instrumented Ruffle run demonstrated the stated slice, not Adobe behavior.
- **Composition:** an expected combination of separately supported rules; not a trace of that exact combined board.
- **Compatibility:** protects current behavior without claiming it is the original rule.

## Reconstruction of the supported transitions

An original shared aura level is zero, Nightfall one, or Eclipse two. Fresh installation affects occupied Death/Darkness creatures on both sides. New creature initialization adds the current level to attack and one to current/base health unless a copy path takes over. Duplicate sources do not add another level. Native effective-stat queries represent those modifiers lazily; raw native HP/maxHP must not be compared directly with the original's already-adjusted fields.

The monitor rescans both sides' permanent slots. When level two falls to one, it removes one attack and no health. When the last source disappears, it visits creature positions in ascending order, human then opponent within each position. For a qualifying occupied creature it removes one current/base health and the old attack bonus, invokes Voodoo if applicable, then clears card/occupancy and routes a nonpositive-health creature to reset. These local operations are static facts at A(6472071):340–2050. The repeated Ruffle positive-HP doll experiment corroborates the Voodoo damage slice. It does not establish when all resulting death-effect clips execute relative to the remainder of the monitor loop.

Ordinary reset selects Phoenix/Aflatoxin replacement; the death effect reserves replacement occupancy before calling `deathtrigger`. The helper visits Scavengers in increasing slot order, human then opponent, before later Bones/permanent observers. Newly reserved occupancy and initialized replacement fields are distinct concepts. Existing Ruffle probes establish reservation and ordinary later-slot Scavenger rescue; they do not establish a general recursive damaging observer chain.

### Worked examples

1. A Skeleton starts at 1/1. Fresh Nightfall gives effective 2/2, another Nightfall keeps 2/2. Fresh Eclipse gives 3/2. Removing Eclipse while Nightfall remains returns it to 2/2. This avoids the separate Eclipse upgrade defect described below.
2. A one-health Vulture under Nightfall has effective two health. One real damage leaves effective one and raw native zero. Removing the last aura makes effective health zero. Original monitor clears its occupancy; the current engine leaves it on the board. That is a distinct gap from the already repaired Voodoo relay.
3. Four Scavengers at seat 1 slots 1/2 and seat 2 slots 1/2 should receive the original helper's growth in order 1:1, 2:1, 1:2, 2:2. Native currently groups all of the dead creature owner's observers before the other owner. Totals agree but order does not.

## Current source-to-test matrix

All new tests are permanent in [flash1327_auras.rs](../native/tests/flash1327_auras.rs); existing adjacent cases remain in [flash1327_events.rs](../native/tests/flash1327_events.rs). Both source owners/target seats are included where indicated. No failed test is ignored.

| Slice and evidence | Current implementation | Test and result | Classification / consequence |
| --- | --- | --- | --- |
| Fresh source, existing/new creatures, duplicate sources: A(6178626):1473–2153; mirror A(6209685); A(6261394):1294–1378 | `skill.rs:nightfall`, `game.rs:truehp/trueatk`, `new_thing` | `fresh_auras_and_new_creatures_use_one_health_and_highest_attack_bonus`: pass, both source owners, both birth orders and aura types | Static, scoped equivalence; non-Death/Darkness control unaffected |
| Eclipse-to-Nightfall downgrade removes attack only: A(6472071):809–1188 | Pure highest-bonus query after source removal | `eclipse_downgrade_to_nightfall_changes_attack_only`: pass, mirrored legal Destroy actions and no damage events | Static, scoped equivalence |
| Last Eclipse removal uses the same zero-level Voodoo branch: A(6472071):1214–2035 | `game.rs:remove` correction intentionally recognizes only base Nightfall | `last_eclipse_withdrawal_calls_voodoo_like_last_nightfall`: **fail**, expected HP 99/99 and two events, actual 100/100 and zero | Static confirmed gap; no new Eclipse runtime trace |
| Last Nightfall removal clears a now-lethal creature: A(6472071):1571–1643 and 1963–2035 | `remove` updates effective stats but does not process non-Voodoo lethal creatures | `final_nightfall_withdrawal_clears_lethal_occupied_creature`: **fail**, all four source/owner cases retain occupied zero-health Vulture | Static confirmed occupancy gap; exact later observer timing remains unresolved |
| Scavenger dispatch: A(96403):16253–16790 | `game.rs:proc_data` groups owner then foe | `death_scavenger_dispatch_interleaves_seats_by_slot`: **fail**, both dying-owner cases; uses actual poisoned-creature death, unmodified Vultures | Static confirmed ordering gap. Ordinary growth totals remain equal; general gameplay consequences depend on other callbacks |
| Aflatoxin replaces Phoenix before Boneyard claims vacancies; new Skeleton inherits aura | `die`, `deatheffect`, `boneyard`, pure aura queries | `aflatoxin_and_boneyard_replacements_inherit_only_applicable_aura`: pass; two deaths, distinct reserved Cells and Skeletons, both seats | Composition of observed reservation and static initialization. Exact combined board not runtime-observed |
| Wound, heal to cap, remove fresh Nightfall without residual health | `dmg_die`, effective HP | `nightfall_wounded_healing_cap_and_removal_have_no_residual_bonus`: pass, all source/target pairs | Static arithmetic composition; no cross-clip timing claim |
| Nightfall-to-Eclipse asymmetric installation | Current highest-bonus model is symmetric | `current_symmetric_eclipse_upgrade_is_compatibility_not_original_parity`: pass | Compatibility only; original defect/policy decision remains open |
| Base Nightfall two-doll lethal chain | Existing approved removal patch and `die` winner latch | Existing `nightfall_lethal_chain_retains_first_winner_in_slot_then_seat_order`: retained | Observed damage plus deliberate first-winner remaster policy; already committed effects finish |

Initial test authoring used the wrong Horned Frog printed stats (2/2 instead of catalogue 3/3); corrected before final results. That fixture error is not a game gap.

## Eclipse installation contradiction: do not silently copy it

A(6178626):2383–2415 adds one health unconditionally to human-side creatures on Eclipse installation, even from shared level one. Its opposing branch at 2727–2772 adds `1 - old level`. A(6209685):2090–2135 and 2447–2492 uses that latter formula for both sides. Later final withdrawal removes only one health. A residual extra health can therefore result from one original installation path. This is a probable original defect, not an approved remaster rule. The current symmetric model is documented as compatibility; passing its test does not settle the policy.

## Proposed narrow fixes — not implemented

1. Extend actual lost-health Voodoo relay to final Eclipse withdrawal, retaining surviving-aura controls and first-winner behavior. Do not adopt the asymmetric installation health artifact. Add mirrored lethal/nonlethal Eclipse controls before applying.
2. Make lethal aura withdrawal clear occupancy and enter a defined ordinary death path. **Decision needed:** when to dispatch each queued replacement/death observer relative to other aura casualties. The original local clear is known, but clip scheduling across a multi-casualty sweep is not. Immediate callback dispatch can let Scavengers rescue later casualties; clearing all casualties before callbacks cannot. Do not choose between them merely to pass the occupancy test.
3. Correct the Original Scavenger observer pass to slot-interleaved seats without reordering every event or Open mode. Preserve own-death replacement reservation and avoid duplicate growth. Before implementation, add tests around newly created observers and permanent-observer boundaries; this pass does not prove a global `proc_data` rewrite safe.

## Accounted-for unresolved edges

| Edge | What is established | What is still missing |
| --- | --- | --- |
| Aura replacement/downgrade | Source presence and effective-level arithmetic; completed explicit removal | Atomic replacement versus transient remove/add, stolen sources, source transformation in place; authored original callers and scheduling need mapping |
| Multi-casualty aura death | Per-slot stat change, Voodoo call, occupancy clear, reset request | Whether a resulting death observer runs before later monitor slots; no approved new runtime observation in this pass |
| Newly initialized replacement | Occupancy reservation precedes Boneyard selection; effective aura on ordinary native birth | Exact cross-clip initialization visibility, copied/transformed replacement flags and all upgraded/fake-death variants |
| Chained/recursive observers | Direct helper grows creatures, updates Bones/Boneyard/Soul Catcher; two ordinary deaths reserve distinct slots | Verified authored damaging observer reentry has not been found; do not manufacture one with a synthetic callback |
| Qualifier changes | Original uses Death/Darkness element predicates; native uses nocturnal flags | Mutations, edited cards and transformations changing eligibility while an aura persists |
| Other auras | Prior ledger tracks Freedom, cloak, swarm and Hope | Exhaustive stacking, recomputation cadence and interleavings remain outside this adjacent Nightfall/Eclipse milestone |
| Terminal settlement | First winner retained; existing reward receipts/journal tests | No new combined aura-casualty-to-restart test; pre-journal crash window remains unsupported |

No unavailable tool or access is required to continue the remaining static caller mapping. Dynamic original scheduling is a separate evidence limit, not permission for runtime execution. No broad fix or additional experiment is implied by this report.

### Smallest discriminating observation, proposed only

If static caller/lifetime analysis cannot close the casualty boundary, use two wounded original Scavengers in adjacent slots, each at effective one health while Nightfall is active, with Boneyard present. Remove the final aura through an authored legal action. Record monitor slot visits, occupancy clears, death-helper entry, growth and replacement reservation. Immediate first-death growth could leave the later Scavenger alive; clearing both before callbacks would yield two casualties. Mirror the seats and reverse slot identities. This scenario has not been run or authorized in this pass, and no synthetic damaging observer should be injected. Ruffle-only results would still not independently establish Adobe scheduling.

## Executed validation and delivery

Focused module: **eight tests, five passed and three failed**. Full native/upstream run: **133 passed, three failed**. All preceding 128 tests remain passing. The three failures are exactly last-Eclipse Voodoo relay, lethal aura occupancy, and Scavenger observer order; none is ignored, converted to a current-behavior oracle or hidden.

The standard integrity runner correctly stops at native failure (`/tmp/iconic-aura-standard`). A private continuation driver runs native with `--no-fail-fast` and then the unchanged independent stages, preserving overall failure. **130 deterministic terminal replays, extension smoke, isolated editor import and 13/13 headless suites pass**, including 139 reward checks. Vendor provenance passes 37 pinned files / 37 patches. Formatting, diff-whitespace and local links pass. No strict Clippy or fresh journal-interruption matrix was run for this test/documentation-only change.

Existing standalone Godot4.7.2 is selected via `GODOT_BIN`; disposable-profile preflight passes before game loading. All **613 normal-profile files** retain identical hashes with no additions/deletions. No scoped test Godot processes remain. Production source, existing tests, vendor patches and Cargo.lock are unchanged. Only the new aura test and this matrix plus links/status in ENGINE_RECONSTRUCTION, ENGINE_EVIDENCE and CURRENT_SIGNOFF changed. No commit/push, gameplay fix, original execution, installation or reward change occurred.

Evidence: `/tmp/iconic-aura-all/results.json`, native/upstream/replay/contracts logs; private `analysis/aura-audit/` contains the continuation driver, baseline file/profile inventories, final inventories, focused log and summary. The original SWF remains private and retains its recorded hash.

Repeat focused expectations:

```sh
ICONIC_ELEMENTS_RULES_REVISION=0.7.1-Alpha \
RUSTUP_TOOLCHAIN=1.94.1-x86_64-unknown-linux-gnu CARGO_NET_OFFLINE=true \
cargo test --release --locked --manifest-path mods/iconic_elements/native/Cargo.toml \
  --test flash1327_auras -- --nocapture
```

Repeat the standard gate (expected to stop on the three active failures):

```sh
RUSTUP_TOOLCHAIN=1.94.1-x86_64-unknown-linux-gnu CARGO_NET_OFFLINE=true \
GODOT_BIN=/home/mara/.local/opt/godot-4.7.2/godot \
python3 mods/iconic_elements/tests/run_integrity.py --output /tmp/iconic-aura-NEW
```

Rollback is limited to these two new files and this pass's documentation links/status; preserve every prior engine fix and unrelated edit. Proposed fixes above require a subsequent implementation scope; this audit authorizes none implicitly.
