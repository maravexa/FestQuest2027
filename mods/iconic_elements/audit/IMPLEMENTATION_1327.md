# Elements 1.327 behavioral fixes and permanent regressions

This implementation follows [the gap audit](ENGINE_GAP_AUDIT.md), [static continuation](STATIC_CONTINUATION.md) and [evidence ledger](../ENGINE_EVIDENCE.md). It preserves the existing idempotent Original Neurotoxin fix. It does not establish full parity or resolve nested death/win scheduling.

## Resolved slices

Permanent owner: [native/tests/flash1327_rules.rs](../native/tests/flash1327_rules.rs), automatically discovered by Cargo and therefore included by the existing `build_native.py --test` and integrity CI command. The existing [poison fixtures](../native/tests/flash1327_poison.rs) remain unchanged. Tests use both seats where seat-dependent and independent expected values from the cited original slices.

| Gap | Change and permanent test coverage | Remaining scope |
| --- | --- | --- |
| G02 Nymph | Both variants cost nine; `nymph_affordability_and_payment_boundary_both_seats` checks rejection at eight and exact payment at nine | Historical versions other than this artifact |
| G03 Draw | Original empty-deck check precedes full-hand capacity; `original_draw_checks_exhaustion_before_full_hand`; nonempty/full-hand and Open guards | Special spell-specific draw policies and terminal scheduling |
| G04 Neutral spending | Original selects uniformly among element indices, rejecting empty pools; quantity no longer weights selection. `original_neutral_payment_uses_uniform_nonempty_elements_and_pays_full_cost` | RNG stream differs historically; see retained safeguards below |
| G07 Self-Purify | Apply the Original human Neurotoxin play consequence before self-cure; -2 becomes -1 then -3 | Historical AI uses another order; the remaster applies the human rule symmetrically |
| G09 Adrenaline | Poison/Neurotoxin hit gates admit first and last strike; sequence and blocked-strike fixtures, plus real full-block/dodge attacks | Other throttled skills, dynamic attack changes and broader repeat scheduling |
| G10 Flooding | Completed placement and established state preserve five slots; adapter vulnerability metadata matches. Both-seat initial boundary and existing exemption fixtures pass | Same-tick placement, removal and failed-upkeep scheduling remains unresolved |
| G11/G12 Ice Bolt | Original own-target probability threshold (60% at damage two) and three-turn freeze for both variants; twenty-bucket boundary and duration fixtures | High-damage opposing-target anomaly is not copied; full reflection/status interactions remain partial |
| G31/G32/G33 Integrity | Original shard-code consumption, Golem play initialization, attack/health weights, ordered skill overwrites and activation costs; all twelve shard types, upgrades, mixed recipes and creature Heal5 for one Earth tested | Six-Aether Quint is an approved intentional repair of the probable `immortal`/`immortality` spelling defect; not literal parity |
| G40 Patience | Both original helpers give +2/+2 normally, +5/+5 to Water beyond slot five while Flooding is active. `patience_original_stats_and_flooded_sixth_water_slot_both_seats` | Broader phase/resource ordering remains unchanged |

Patience's evidence is A(96403):20972–21765 and mirrored 21766–22560, on the original artifact hash in ENGINE_EVIDENCE. It supersedes the later-wiki +1/+0, +2/+2 and +4/+4 expectations previously used by the current engine. The sixth-slot failure in aggregate validation led to this explicit source comparison; it was not fixed merely by rewriting a failing assertion.

## Scope and retained policies

The user requested original rules without blindly copying original bugs. These decisions keep a single playable simulation while labeling the limits:

- Preserve guaranteed full neutral payment and valid random neutral gains/refunds. Do not reproduce the 200-attempt underpayment cap or element-zero lost-refund artifact. G05/G35 remain deliberate retained safeguards, not claimed original equivalence.
- Use the human self-Purify order for both remaster seats. Do not recreate a human/AI distinction inside one engine.
- Use Ice Bolt's own-target `candidate >= 1` interpretation symmetrically. Do not introduce the opposing-target `candidate == 1` high-damage anomaly. Historical RNG identity is not promised.
- Preserve symmetric Aflatoxin copying pending a specific rule decision; the compatibility test is explicitly named as a retained policy, not Flash parity. Do not adopt Eclipse's asymmetric extra health or pre-target activation cancellation losses in this batch.
- Retain the current first committed winner as the user-selected intentional remaster policy; see [ADR 0111](../../../docs/architecture/decisions/0111-iconic-elements-first-winner.md). Later committed effects may continue without changing the winner. Do not introduce full-chain draws or reproduce original/Ruffle loss-then-win double settlement. Other unresolved death scheduling remains unchanged. Exactly-once reward coverage is not established by the sticky-winner tests. The later approved Flooding boundary and intentional six-Aether repair are recorded below. Do not treat aggregate tests as proof of original equivalence.

Open's existing hit throttle, upgraded Ice Bolt, full-hand draw behavior and counted Neurotoxin remain covered by compatibility tests. Open's regular ability branches and weighted neutral-spend algorithm are unchanged. Presentation mechanisms are unchanged; Flooding metadata and rule descriptions were updated to describe the changed rules accurately.

## Audit corrections

The opt-in Adrenaline diagnostic created a zero-attack Dune Scorpion while describing a one-attack sequence. The permanent fixture explicitly sets attack to one. Corrected pre-fix execution still reproduces first-two versus first/last disagreement. The old diagnostic remains a historical artifact, not the authoritative regression.

The original Integrity audit misstated the current Light entry as owner-healing `v_heal`. The preserved baseline actually selects `mend`, but its activation-cost match omits `mend` and falls back to zero. The new recipe explicitly selects creature Heal5 for one Earth, verified by a committed activation test. This correction does not change the separately reproduced 0/0 placement and shard-consumption failures.

## Reproduction and provenance

Four additive patches follow the existing vendor patches: `original-1327-actions.patch`, `original-1327-abilities.patch`, `original-1327-catalogue.patch` and `original-1327-rule-text.patch`. The manifest keeps the immutable upstream hashes; verification reverses all patches to those hashes. No original assets or bulk recovered source are included.

Before fixes, the corrected expanded nineteen-test fixture produced four passes and fifteen assertion failures. Neutral sampling and Patience were then independently demonstrated red before their respective fixes. The completed permanent file contains twenty-three tests, including compatibility and existing-equivalence guards. Local validation outcomes are recorded in the final task handoff; strict Clippy's three previously reproduced backend warnings are separate from these behavioral findings.

Standard commands, using the existing toolchain and locked offline dependency cache:

```sh
python3 mods/iconic_elements/native/build_native.py --test
python3 mods/iconic_elements/tests/run_integrity.py --native-only --output /tmp/iconic-elements-integrity
```

No additional CI workflow is needed: the existing standard native test command discovers the new file. No remote CI, push or release is part of this change.

## Godot catalogue integration follow-up

The standalone Godot integration exposed two remaining G02 mismatches: imported
catalogue costs for 1320/3320 were eight while native costs were nine. The runtime
catalogue now overlays nine Gravity for these two identities before applying
profile customizations. The pinned JSON/CSV and raw provenance fields remain
unchanged. Original evidence is A(5157852):215 and A(5302444):215 under the artifact
hash recorded in ENGINE_EVIDENCE.md. `tests/verify_vanilla_catalog.gd` independently
checks both literal costs, neighboring unchanged costs, rebuilds, detached user
customizations and restoration of the corrected defaults. Existing full
native/catalogue comparisons exercise both representations together.

## Approved Flooding boundary and Golem repair

The Original Flooding catalogue now initializes both 1713 and 3713 with `flooding=5`, consumed by the existing Original zero-based boundary conversion as five safe positions. This removes only the blanket initial eight-slot grace after completed placement. Open catalogue and Open turn behavior are unchanged. Upkeep, monitor/removal timing, death ordering and terminal settlement are unchanged and remain limited by the scheduling evidence.

The six-Aether Golem retains its working targeted Quint ability as an **intentional remaster repair**, not literal original-client parity. The probable `immortal`/`immortality` spelling defect is not emulated. Activation costs two Earth, makes a legal creature target immaterial and clears freeze; unrelated poison remains. Two-Aether passive immunity is separate.

Permanent tests in [flash1327_rules.rs](../native/tests/flash1327_rules.rs) add `completed_flooding_placement_has_five_safe_slots_on_both_seats` (both source owners, both acting seats and both Flooding variants, all first eight positions) and `six_aether_golem_retains_intentional_remaster_repair` (both seats, Integrity variants and target seats; affordability, payment, readiness, freeze and poison). The boundary test failed at slot six before the correction, then all 25 tests in that file passed. Existing exemption and native snapshot tests now describe five-safe placement. Their success establishes these scoped native contracts, not original runtime scheduling.

Four additive `original-1327-flood-repair-{cards,game,skill,text}.patch` files preserve the previous patch chain. Only the catalogue patch changes vendor gameplay data; game/skill changes are explanatory comments, and text changes remove the Original initial-eight description. Vendor verification reverses 36 patches across 37 pinned files to the recorded upstream hashes.

See [offline observation plan](OFFLINE_OBSERVATION_PLAN.md) for the unexecuted next phase. Runtime inventory is blocked before SSH connection by the local system SSH configuration owner/permissions error; no configuration bypass or repair was attempted.

Validation after this continuation: **117 native/upstream tests, 130 deterministic replays and 13/13 headless suites passed** on standalone Godot `4.7.2.stable.official.ed1daf0bf`. The disposable-profile preflight ran before game loading; clean editor import, extension smoke and contract checks passed. All 613 inventoried normal-profile files retained their hashes, with no additions or deletions. Cargo.lock is unchanged. Vendor provenance, relative documentation links and diff whitespace passed. No visual/audio parity or original-runtime coverage is implied.

Repeat the complete gate with the existing direct Rust toolchain on PATH and the existing offline dependency cache:

```sh
GODOT_BIN=/path/to/verified/standalone/godot CARGO_NET_OFFLINE=true \
  python3 mods/iconic_elements/tests/run_integrity.py --output /tmp/iconic-elements-flood-check
```

Choose a fresh output directory. The two permanent fixtures are included automatically. No original Flash game, runtime installation, persistent security change, push or release was performed. Keep the previous Clippy findings separate; this continuation used the complete integrity gate and did not perform unrelated lint cleanup.


## First-winner reward settlement

The approved narrow follow-up guards suspended result callbacks against closed/replaced battles and derives reopened result outcomes from persisted receipts. [Verification and limits](REWARD_SETTLEMENT.md) include three pre-fix regression failures, 139 passing focused reward checks after the fix, and five separate-process reward recovery boundaries. No reward amount, progression economics, persisted schema or engine rule changed. Exactly-once processing of a committed journal does not cover a crash before any reward journal exists.
