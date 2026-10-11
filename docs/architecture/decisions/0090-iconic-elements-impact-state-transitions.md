# ADR 0090: Iconic Elements impact state transitions

Status: accepted

The reactive-shield timing portion is superseded by
[ADR 0091](0091-iconic-elements-shield-tracer-causality.md); the replacement-card decision remains active.

Date: 2026-10-11

## Context

The retained combat pose reconciled newly created death replacements only after the complete action
tail. Phoenix therefore disappeared at its death impact while Ash remained absent until the next
refresh. Reactive shields also mutate an attacker before the native attack observation is emitted,
but the presenter refreshed only the attack target at tracer arrival. Freeze and Delay overlays
appeared after the remaining combat queue instead of on the shield hit.

## Decision

Native presentation protocol version 6 emits an exact `replace` observation when a creature death
installs a distinct instance into the vacated slot. The observation shares the death's causal group,
identifies both old and new UIDs, and does not alter death, token, or graveyard rules. Presentation
removes the old retained instance and installs the authoritative replacement in the same arrival
callback.

At every automatic attack arrival, presentation also reconciles the attacker's public mutable state.
This exposes shield-applied Freeze and Delay at the hit boundary. The reconciled fields are written
to both the live tile and retained pose so another refresh cannot revert the overlay during the
remaining sequence.

## Consequences

- Phoenix-to-Ash and other death replacements have no empty-board frame.
- Ice Shield and Procrastination status overlays appear when their attack tracer lands.
- Replacement events follow the existing cloak visibility filter and LAN validation.
- Presentation protocol 5 peers and native artifacts are incompatible and must rebuild or reject
  the session.

## Related

- [ADR 0087](0087-iconic-elements-causal-presentation.md)
- [ADR 0089](0089-iconic-elements-presented-turn-boundary.md)
