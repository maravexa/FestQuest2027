# ADR 0027: IconicElements shared match UI and rewards

Status: accepted

Date: 2026-10-04

## Context

The separate IconicElements engine should participate in the familiar IconsTCG match and postgame flow. Its initial bespoke hand, log and detail panels duplicated existing controls, and a terminal match did not open Spoils of War. S27 content is explicitly excluded from this mod for now.

## Decision

Keep the independent rules and network authority from ADRs 0025 and 0026. Use the actual shared combat top bar/dropdown, hand controller, card flash transitions, turn timer and PostGameController through presentation adapters. Shared extension points preserve default TCG behavior. The mod board uses two creature rows per player, black background and translucent gray panels. Public, sequenced engine events identify played cards and individual pillar production; presentation consumes each event once without exposing hidden cards. LAN turn timing belongs to the host and follows the existing 60-second multiplayer default.

Only S25/S26 source cards and generated pillars enter the mod catalogue, editor, decks and card reward pools. Existing overrides for excluded sources remain dormant. Source resources and other games' catalogues stay unchanged.

Supersede ADR 0026's no-collection-reward restriction for local IconicElements victories. Reuse the existing currency manager, slot machine reward tables and Spoils of War presentation, without advancing campaign progress, standard match statistics or history. Normalize remaining HP by the mod's maximum HP and use the standard base currency bands: full health 40–50, above 80% 25–30, above 40% 20–25, otherwise 15–20. Apply the existing reward tiers as follows:

| Challenge | Table | Currency multiplier | Spins |
| --- | --- | --- | --- |
| Level 0 / Level 1 | Common | 0.5 | 1 |
| Level 2 | Odd | 1 | 2 |
| Level 3 | Rare | 1.5 | 3 |
| Level 4 / Top 50 | Exotic | 2.5 | 5 |
| False God | Tournament | 7.5 | 10 |

The Tournament table retains its guaranteed Exotic Icon first spin, constrained to eligible S25/S26 cards. Losses and concessions grant no currency or spins and deduct no currency. PVP preserves the standard multiplayer policy of no currency/spins; spectators never receive rewards.

Each match has a unique ID independent of seeded gameplay. A persistent claim receipt scoped to the profile bound at match start is consumed before payout/presentation, preventing repeated terminal snapshots or scene reopening from creating another grant. Remaining unspent spins are forfeited on closing, consistent with the existing nonrecovering postgame flow.

## Consequences

The mod shares the game's presentation and economy while keeping its rules, difficulty and conversion overrides isolated. Reward pool filtering is optional in the shared slot machine and does not affect ordinary TCG callers. Host snapshots preserve match identity and public event sequence; they continue to omit hidden hands and deck order. S27 can be reintroduced later through an explicit catalogue/pool policy change.

## Related

- [ADR 0025](0025-iconic-elements-mod-engine.md)
- [ADR 0026](0026-iconic-elements-presentation-and-lan.md)
- [IconicElements implementation](../../../mods/iconic_elements/README.md)
