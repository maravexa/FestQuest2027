# ADR 0125: Elements capacity and transition admission

Status: accepted

Date: 2026-10-30

## Decision

Explicit Original creature plays and summoning casts require available destination
capacity before spending resources or consuming the source. Native `canactive`
and `can_target` own this admission, so authoritative requests, AI search and UI
availability agree. Destination ownership matters for Nymph. In-place transforms,
Chimera consolidation and passive death replacements retain their existing rules.
This is the requested remaster legality policy, not a claim about original Flash.

Campaign portrait selection checks asset metadata without decoding all candidates.
Only chosen portraits are loaded. Campaign transitions swallow queued input until
a destination frame has been painted and all held inputs are released, followed
by a 180 ms quiet interval. Native match creation and fee idempotence remain in
the existing owner. Scene retirement invalidates pending transition work.

Elements tracers render above target overlays and geometrically occlude their
source footprint. Request anchors, impact deadlines and rule events are unchanged;
custom effects remain editable. Lightning beam/bolt defaults use spark impacts.
Burrow artwork overlays require an explicit battlefield context, independently of
the authored burrow trait used by mechanics and inspection.

## Validation

Native full-board tests cover rejection snapshots, both owners, Nymph target
capacity, clone targets and legal transformation/consolidation exceptions. The
`iconic_elements_ux29` contract checks menu spam/held input/cancellation, field
context, native hand admission and both-seat render endpoints. Desktop timings
and screenshots are local evidence; Android latency and touch acceptance require
separate device testing.
