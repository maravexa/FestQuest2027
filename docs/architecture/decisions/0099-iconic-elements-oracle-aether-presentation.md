# ADR 0099: Iconic Elements Oracle Aether presentation

Status: accepted

Date: 2026-10-11

## Context

ADR 0098 established three peer reward columns, but the screen still mixed blue, gold and plain-text
treatments. The pet reward did not show its artwork, the card name was repeated below the card, and
the daily limit named the UTC boundary without showing how long remained.

## Decision

Use Aether cyan for the Oracle title, panels, actions and all former gold wheel ornament. Present
Electrum, Card and Pet inside the same sized rectangular reward control. Electrum alone has a gold
border; Card and Pet derive their borders from their quanta. Show the pet artwork while keeping its
name `???`, and omit the duplicate label beneath the card.

Replace the static UTC reset caption with a larger, once-per-second countdown to the next 00:00 UTC
boundary. If that boundary passes while the screen remains open, return the view to its claimable
state without requiring the player to reopen it.

This supersedes ADR 0098 only for palette and reward-cell treatment. Its overall composition and
ADR 0096's persistence and pet-use contracts remain unchanged.

## Consequences

- Oracle has one consistent Aether visual identity while Electrum remains recognizable as currency.
- The three rewards occupy directly comparable rectangles.
- Pet art is visible without exposing the persisted pet name in text or accessibility labels.
- The reset timing remains understandable while the menu stays open.

## Related implementation and knowledge

- Code/configuration: `mods/iconic_elements/scripts/oracle_view.gd`, `mods/iconic_elements/scripts/oracle_reward_card.gd`, `mods/iconic_elements/scripts/oracle_wheel.gd`
- Documentation: `mods/iconic_elements/README.md`
- Supersedes: palette and reward-cell treatment in ADR 0098
