# ADR 0079: TCG graveyard action wire verbs

Status: accepted

Date: 2026-10-09

## Context

RAISE_DEAD and RECYCLE already had authoritative engine actions and local graveyard pickers, but a
LAN guest could not complete them. Display snapshots mirror either seated player into the local
`true` side, so a display-relative graveyard boolean is ambiguous at the host. Definition IDs also
cannot distinguish duplicate runtime cards or prove that a choice is still in a graveyard.

## Decision

Add the narrow `conjure_minion` and `recycle_gear` action verbs. Their payloads carry stable runtime
instance IDs for the actor and explicitly chosen graveyard card, the committed stance, and the
graveyard source in absolute authoritative-engine coordinates. The authenticated sender determines
the acting side; payloads cannot choose it. The host rejects missing, wrongly typed, unresolved,
stale, wrong-owner, wrong-turn, or otherwise illegal values before mutation, then uses the shared
side-explicit manager admission and commit paths.

The guest picker remains display-only until it sends a complete request, and a newer snapshot
cancels an open actor-bound picker rather than retargeting another copy of the same definition.
Cancellation sends nothing and changes no authoritative state.

These verbs are additive. The protocol version and existing verbs, fields, enum values, save
identities, and snapshot identities stay unchanged. Older guests cannot invoke the actions and
older hosts ignore the verbs, so build acceptance does not imply full gameplay parity.

The existing local RAISE_DEAD picker exposes Minions, although the underlying engine admission can
place eligible Icons in other call paths. This decision preserves that discrepancy; it does not
silently broaden either local or guest picker policy. Resolving that rules/UI question requires a
separate authored-behavior decision.

## Consequences

Both tournament seats and the ordinary seat-B guest can direct exact graveyard actions without
running a client-side engine. Malformed or stale packets have no random/null fallback and cannot
advance authoritative revision or consume an action. LAUNCHER, AMPLIFY, interactive mulligan, and
retired REUSE remain outside this wire addition.

## Related

- [TCG networking](../../games/icons-tcg/networking.md)
- [TCG architecture](../../games/icons-tcg/architecture.md)
