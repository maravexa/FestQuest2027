# ADR 0088: Iconic Elements manual action concurrency

Status: accepted

Date: 2026-10-10

## Context

Iconic Elements previously used one completion boundary for input, AI scheduling, automatic combat,
network acknowledgement and cosmetic cleanup. That kept end-turn resolution coherent, but it also
made a player wait for the inter-beat delay and full particle tail after every manual spell or field
activation. A self-buff additionally waited for the travel time of a tracer that was intentionally
hidden.

## Decision

Authoritative presentation events identify whether their action blocks player input. End-turn,
concede and disconnect resolution block input; manual casts do not. Missing metadata retains the
serialized behavior for compatibility.

The causal arrival contract remains unchanged: a targeted manual effect applies its presented
impact when its tracer arrives. Manual beats add no theatrical inter-beat delay and their remaining
particle tails do not disable legal controls. A self-targeted buff with no visible tracer starts its
impact and presented stat reconciliation immediately, while its particles retain their normal
lifetime. The full presentation completion boundary still governs AI scheduling, results and LAN
acknowledgement. Automatic end-turn attacks retain selected-speed pacing and keep the next turn
locked until their sequence finishes.

The local hand is always reconciled from live authoritative state even when the field temporarily
retains a causal pre-impact pose. This keeps hand indices and playability aligned when manual visual
tails overlap later actions. Public play observations include the played card's runtime UID, allowing
that creature, permanent or equipment to enter the retained field immediately without admitting
unrelated effect replacements before their causal impact.

## Consequences

- Local players can activate several legal creatures at their own pace.
- Growth-style self-buffs respond on click rather than after an invisible travel interval.
- Targeted effects still synchronize impact particles, values and presented state at tracer arrival.
- New-turn affordances, results, AI actions and remote presentation acknowledgement remain ordered.

## Related

- [ADR 0076](0076-shared-presentation-lifecycle.md)
- [ADR 0087](0087-iconic-elements-causal-presentation.md)
- [Iconic Elements guide](../../../mods/iconic_elements/README.md)

This decision supersedes ADR 0087's requirement that manual input share the full effect-tail
completion boundary. Its automatic combat and causal-arrival requirements remain in force.
