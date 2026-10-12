# ADR 0100: Iconic Elements Oracle live symbols and responsive rewards

Status: accepted

Date: 2026-10-11

## Context

ADR 0099 unified the Oracle palette and reward shapes, but its fixed-size reward controls stopped
growing with the available panel. The wheel also loaded an older private quanta set instead of the
textures already presented on cards and the match quanta table, while its zodiac glyphs lost their
distinctive gold treatment. Electrum redrew an approximation of the shared currency symbol.

## Decision

Resolve every wheel quanta texture through `card_adapter.gd`, the same presentation path used by
cards and the match quanta table. Keep wheel structure Aether cyan and render zodiac glyphs gold.

Let all three reward slots expand with their columns, then fit one shared 5:7 rectangle to the
smallest available slot so the borders remain exactly equal at every size. Keep column headings at
the reward region's top and center the responsive rectangles in the space below.

Render Electrum through `shared/ui/currency_symbol.gd` with the registered Electrum definition,
matching the profile bar. Its border and value, and the daily reset countdown, remain gold.

This supersedes ADR 0099 for wheel symbols, zodiac color and reward sizing. Its Aether chrome,
pet visibility and concealed-name contracts remain unchanged.

## Consequences

- Faction symbol customization reaches the Oracle through the same adapter as other game surfaces.
- Reward rectangles grow on larger screens without accumulating per-column rounding differences.
- Currency identity is owned by one reusable component instead of duplicate Oracle drawing code.

## Related implementation and knowledge

- Code/configuration: `mods/iconic_elements/scripts/oracle_view.gd`, `mods/iconic_elements/scripts/oracle_reward_card.gd`, `mods/iconic_elements/scripts/oracle_wheel.gd`
- Documentation: `mods/iconic_elements/README.md`
- Supersedes: wheel symbols, zodiac color and reward sizing in ADR 0099
