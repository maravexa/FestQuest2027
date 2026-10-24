# ADR 0111: IconicElements retains the first winner

Status: accepted

Date: 2026-10-23

## Context

The preserved Elements 1.327 client can execute loss followed by win handlers under the observed Ruffle scheduling. This is emulator evidence, not proof of Adobe scheduling. The user explicitly chose to retain the current first-winner policy after reviewing full-chain draw and first-winner alternatives.

## Decision

Retain the current first committed winner as an intentional remaster policy. Once assigned, later damage, healing or another lethal result must not replace that winner. Do not introduce full-chain draw semantics or reproduce the preserved client's loss-then-win double settlement.

Retaining current behavior does **not** mean cancelling every already committed effect at first lethal. Existing tests deliberately allow later committed healing and overkill while keeping the winner fixed. This decision records the current outcome policy; it makes no gameplay or test change and does not authorize a new effect-cancellation model.

## Consequences and verification limits

Resolution order can determine the winner. That is an accepted remaster policy, not a claim of strict original parity. Exactly-once reward persistence and postgame settlement remain separate verification obligations; the tests below do not prove them.

Existing native coverage in `mods/iconic_elements/native/tests/original.rs`:

- `original_healing_precedes_attacks_and_first_lethal_result_is_sticky` asserts that later committed healing restores HP but cannot replace the already assigned winner; it also checks ordered health observations.
- `original_burrow_halves_live_strength_and_terminal_volley_tracks_overkill` asserts that committed attacks continue into overkill with the winner retained. It supports the continuation distinction, not a full two-player simultaneous-lethal matrix.

These tests were inspected, not rerun for this documentation-only decision. Their coverage must not be described as exactly-once rewards or comprehensive terminal parity.

## Related

- [Reconstruction](../../../mods/iconic_elements/ENGINE_RECONSTRUCTION.md)
- [Implementation policy ledger](../../../mods/iconic_elements/audit/IMPLEMENTATION_1327.md)
- [Targeted Ruffle evidence and historical options](../../../mods/iconic_elements/audit/RUFFLE_TARGETED_FINAL.md)


## Subsequent settlement verification

The approved reward-settlement follow-up is recorded in [REWARD_SETTLEMENT](../../../mods/iconic_elements/audit/REWARD_SETTLEMENT.md). It adds receipt-based result presentation and stale callback guards, with independent reward/restart regression coverage. The native tests listed above still do not by themselves prove persistence. The existing journal/receipt schema and first-winner decision remain unchanged; pre-journal match recovery is explicitly unsupported.
