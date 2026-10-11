# ADR 0093: Iconic Elements intermediate shield charges

Status: accepted

Date: 2026-10-11

## Context

The native engine resolves an end-turn volley atomically, while the battle view presents each attack
separately. Charge shields such as Bone Wall therefore exposed only their final authoritative count,
causing every spent charge to disappear together after the final attack.

## Decision

Native presentation protocol version 8 adds the target's post-effect charge count to every
observation. Attack events carry that value through the match and LAN adapters. At each shield tracer
impact, the battle presenter writes the observed count into both the retained equipment state and its
visible tile before advancing the volley.

## Consequences

- Bone Wall visibly decrements once per blocked attack.
- Presentation uses captured intermediate state instead of reading the already-final native shield.
- Charge-shield removal still follows its native removal observation at the final impact.
- Protocol 7 native artifacts are rejected and must be rebuilt.

## Related

- [ADR 0087](0087-iconic-elements-causal-presentation.md)
- [ADR 0091](0091-iconic-elements-shield-tracer-causality.md)
