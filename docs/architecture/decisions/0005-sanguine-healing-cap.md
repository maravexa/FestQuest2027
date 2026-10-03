# ADR 0005: Sanguine locks healing capacity

Status: accepted

Date: 2026-09-29

## Context

Sanguine previously mutated max HP permanently. The shared combat effect, HP display,
healing paths and AI must instead agree on a temporary, pip-dependent healing restriction.

## Decision

Each Sanguine pip locks one rightmost HP cell, including existing overheal capacity.
Applying pips clamps current HP to the unlocked capacity; it never modifies max HP.
Ticks reconcile this cap without repeated damage. Decay or cleansing unlocks cells but
never restores current HP. Healing fills only unlocked missing cells. While any cells
are locked, HP grants may fill unlocked space but cannot grow overheal to bypass the lock.
Once the lock expires, ordinary overhealing resumes. A fully locked HP bar can reach zero HP.

The segmented HP display retains its full capacity, paints current HP green, leaves
unlocked missing cells empty, and marks locked cells with crimson Sanguine dashes.
Network views transmit existing overheal capacity along with the already-transmitted pips.

## Consequences

The rule applies wherever the shared card/element engine is used, including S25 and S26.
Healing previews and upkeep projections must use the same capacity calculation. Existing
Sanguine event names remain compatible; their magnitude now describes current HP lost,
not permanent max-HP loss. Historical balance reports retain their original rules.

## Related implementation and knowledge

- `icons_tcg/scripts/tcg_card_instance.gd`
- `icons_tcg/scripts/effects/effect_elements.gd`
- `icons_tcg/ui/stat_segment_bar.gd`
- [Combat elements](../../systems/combat/elements.md)
- `tools/verify_sanguine_cap.gd`
