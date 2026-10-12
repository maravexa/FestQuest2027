# ADR 0098: Iconic Elements Oracle layout

Status: accepted

Date: 2026-10-11

## Context

ADR 0096 kept the Oracle below a profile-bar reservation even though its host hides that bar. It
also placed the title inside the right panel and presented the reward as one card beside a vertical
detail list. The unused top band and framed wheel made the dedicated screen feel nested rather than
part of the main background, while the reward types did not read as peers.

## Decision

Use the former profile-bar band for one full-width, centered `ORACLE` title. Keep the wheel/content
split below it, but mount the wheel directly over the screen background without a containing panel,
border or fill.

Present the right-panel reward region as three columns ordered Electrum, Card and Pet. The Card
column retains the clickable revealed card and its name. Keep the action row below the reward
region, with Back using the shared exit red for both text and border over a black fill.

This supersedes ADR 0096 only for screen composition. Its fortune, reward persistence and pet-use
contracts remain unchanged.

## Consequences

- The title uses space that was previously blank while the profile bar was hidden.
- The wheel reads as part of the main Oracle background rather than a nested panel.
- All three reward types have stable, equally weighted column positions.
- Back remains a full-width action but carries the same red leave-screen semantics as shared exits.

## Related implementation and knowledge

- Code/configuration: `mods/iconic_elements/scripts/oracle_view.gd`
- Documentation: `mods/iconic_elements/README.md`
- Supersedes: the presentation composition in ADR 0096
