# ADR 0076: Shared queued presentation lifecycle

Status: accepted

Date: 2026-10-09

## Context

Turn-based battle presenters need one explicit definition of idle, completion, and cancellation.
Core TCG face-hit sequencing and Iconic Elements native observation beats previously maintained
separate polling loops, and Elements also inspected a shared overlay's private arrow storage.

## Decision

Queued turn-based presenters use a small shared lifecycle with an ordered pending queue, a completion
signal, generation-based cancellation, and public `is_idle()` / `await_idle()` methods. Consumers
retain ownership of event interpretation, native grouping, network acknowledgements, and gameplay
ordering. Visual effect owners expose their own idle and cancellation surfaces; callers do not inspect
their private collections.

Instant or disabled presentation completes queued work without inserting timer frames. Cancellation,
settings-driven visual removal, and teardown must release lifecycle waiters. Continuous simulations,
including Icons TD, do not enter this turn-based queue.

## Consequences

Core and alternate-rules presenters share cancellation and completion semantics without sharing combat
interpretation. Existing wire fields and event/RNG ordering remain unchanged. Effect APIs may adopt
request objects while compatibility adapters preserve existing callers and relay signal fields.

## Related implementation and knowledge

- Code/configuration: `shared/util/presentation_lifecycle.gd`, `shared/ui/attack_arrows_overlay.gd`,
  `icons_tcg/scripts/battle/battle_results_presenter.gd`,
  `mods/iconic_elements/scripts/action_timeline.gd`
- Documentation: `docs/games/icons-tcg/presentation-and-input.md`
- Supersedes/superseded by: none
