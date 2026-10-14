# ADR 0107: Iconic Elements inline damage forecast

Status: accepted

Date: 2026-10-13

## Context

ADR 0092's parallel yellow and orange lanes change the identity HP bar's thickness
whenever mitigation changes. The requested presentation keeps every HP segment on
one line at the same height.

## Decision

Supersede only ADR 0092's parallel-lane presentation. The shared IdentitySquare
draws adjacent, full-height segments: green for HP remaining after raw damage,
yellow for the prevented portion, and orange for predicted player-HP damage.
Yellow and orange together span the raw forecast within current HP. Equal raw
and delivered damage shows only orange; fully prevented damage shows only yellow.
Each boundary clamps to current visible HP, including lethal forecasts.

Forecast computation, caching, privacy and retention during attacks remain as
specified in ADR 0092. Consumers supplying only raw damage retain a yellow forecast.

## Consequences

Mitigation changes segment widths without splitting the bar vertically. If both
raw and delivered damage exceed current HP, orange occupies all visible HP and
yellow has no visible width.

## Related implementation and knowledge

- [IdentitySquare](../../../icons_tcg/ui/identity_square.gd)
- [Classic presentation checks](../../../mods/iconic_elements/tests/verify_classic_presentation.gd)
- [Presentation contract](../../games/icons-tcg/presentation-and-input.md)
- Partially supersedes [ADR 0092](0092-iconic-elements-damage-forecast.md).
