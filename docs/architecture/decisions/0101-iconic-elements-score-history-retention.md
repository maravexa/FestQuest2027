# ADR 0101: Bound Iconic Elements score history by fidelity tiers

Status: accepted

Date: 2026-10-11

## Context

Iconic Elements score history is profile-local and grows once for every settled Campaign match. Keeping every opponent identity, portrait and post-game statistic forever makes profile storage unbounded, while deleting old scores removes the long-term progression graph. Candle rendering also needs aggregate extrema rather than only the final score.

## Decision

Score history uses three chronological fidelity tiers:

- The newest 100 matches retain complete inspectable details.
- The preceding 900 matches retain one compact result and score point each.
- Older matches occupy at most 100 rollup buckets containing match and win/loss counts plus score open, high, low and close values.

When adding a bucket would exceed the archive limit, adjacent archive buckets are merged pairwise before collection continues. This is an aggressive round-robin-database-style consolidation: storage remains bounded while progressively older data loses resolution. Rollups never retain opponent or match identity. The current score and represented total match count must remain continuous across all tiers.

## Consequences

Profiles retain detailed recent review and exact medium-term points without unbounded growth. Line, candle and points charts can all consume the same bounded series. Very old individual matches cannot be inspected or reconstructed, and archive buckets can cover unequal match spans immediately after a consolidation pass.

The persistence validator must accept legacy histories that predate these tier fields, while all newly written progression state includes the archive and represented match count.

## Related implementation and knowledge

- Code/configuration: `mods/iconic_elements/scripts/progression_policy.gd`, `mods/iconic_elements/scripts/score_chart.gd`, `mods/iconic_elements/scripts/score_tracker.gd`
- Documentation: `mods/iconic_elements/README.md`
- Supersedes/superseded by: none
