# ADR 0094: Iconic Elements committed hand removals and Gravity Pull

Status: accepted

Date: 2026-10-11

## Context

A blocking turn presentation intentionally retains the prior public hand so the next draw is not
shown before automatic effects finish. Retaining the whole array can also preserve a card already
removed by authoritative state. Separately, the native Original resolver restricted its Gravity
Pull branch to creature attackers, allowing equipped weapons to damage the player directly.

## Decision

Retained hands are intersected by runtime UID with the current authoritative hand. Removed cards
leave immediately; newly drawn cards remain withheld until the blocking presentation releases.

Gravity Pull applies to ordinary weapon attacks as well as ordinary creature attacks. Momentum and
psionic attacks keep their existing earlier bypass behavior. Attack observations use the resolved
guard as the visible endpoint when no shield owns that endpoint.

## Consequences

- Playing or discarding a card cannot leave a stale hand tile during a retained presentation.
- The next turn's draw and refreshed affordances remain hidden until their causal boundary.
- Swords and other ordinary weapons damage the active Gravity Pull creature instead of the player.
- Native rules and presentation tests cover both the damage target and tracer endpoint.

## Related

- [ADR 0088](0088-iconic-elements-manual-action-concurrency.md)
- [ADR 0089](0089-iconic-elements-presented-turn-boundary.md)
- [Iconic Elements presentation](../../games/icons-tcg/presentation-and-input.md)

This decision supersedes ADR 0089 only where it described retaining a complete old hand: committed
removals now reconcile immediately, while additions and next-turn affordances remain retained.
