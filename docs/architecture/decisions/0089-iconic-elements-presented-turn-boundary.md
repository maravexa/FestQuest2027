# ADR 0089: Iconic Elements presented turn boundary

Status: accepted

Date: 2026-10-11

## Context

The Original engine commits an end turn atomically. Its resulting snapshot already contains the
next side's draw and refreshed activated abilities while the previous side's attacks are still being
presented. The retained board previously mixed that future hand and live readiness with the older
field pose, causing cards and gold ability glows to appear before their controls were legal.
Direct destruction also removed native objects without an observation, leaving retained creatures
and permanents visible until cosmetic completion.

## Decision

A blocking presentation retains the complete public pre-action player views, including hands,
deck counts, resources, field state and action affordances. The authoritative snapshot remains the
rules source but the next turn's hand and readiness become visible together only when the causal
sequence releases. Nonblocking manual actions stay on the same turn and continue to reconcile the
local hand immediately.

Ability glow, hand playability, targeting and input admission share the presentation-aware action
gate. A control must not advertise an action which that same gate rejects.

Native presentation protocol version 5 adds exact-UID `remove` observations for successful direct
destroy and non-creature death paths. Stack charge decrements do not emit removal. Removal events
carry the existing causal identifiers and privacy filtering, remove the object from the retained
pose at impact, and use the common destruction effect without manufacturing a creature-death log or
graveyard entry.

## Consequences

- Automatic combat cannot disclose the next draw or refreshed abilities early.
- Creature, permanent and equipment destruction reconciles at its causal impact rather than after
  particle tails.
- Native and mounted-view checks must exercise real end-turn and destruction actions; injecting a
  synthetic death event is insufficient protocol coverage.
- Presentation protocol 4 peers and native artifacts are incompatible and must rebuild or reject
  the session.

## Related

- [ADR 0087](0087-iconic-elements-causal-presentation.md)
- [ADR 0088](0088-iconic-elements-manual-action-concurrency.md)

This decision narrows ADR 0088's live-hand rule to nonblocking same-turn actions. It supersedes that
rule for blocking turn transitions and extends ADR 0087's causal death contract to explicit removals.
