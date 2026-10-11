# ADR 0095: Iconic Elements Oracle wheel presentation

Status: accepted

Presentation composition and pet behavior are extended by [ADR 0096](0096-iconic-elements-oracle-fortunes-and-pets.md).

Date: 2026-10-11

## Context

ADR 0046 adapted the daily Oracle to the shared three-reel Spoils of War machine. Preserved
screenshots of the original Flash Oracle instead show a dedicated composition: twelve zodiac
sectors surrounding their paired quanta orbs and a central Oracle, with a fixed pointer leading to
a face-down reward card and fortune details. The shared reels communicate the reward tuple but lose
the screen's recognizable wheel and the direct spatial pairing of element and zodiac.

The historical screenshot is visual evidence, not an asset grant. Its character, frame and card
back must not be copied into the repository.

## Decision

Supersede ADR 0046 only for Oracle presentation. Use a dedicated responsive wheel with twelve
project-owned zodiac drawings, the existing CC0 quanta orbs, a project-drawn central figure and
card back, and a fixed pointer. On a fresh claim the service atomically commits the element, card
and Electrum before the wheel begins; the ring then turns beneath the pointer and reveals the saved
card. Reopening aligns the wheel to the persisted fortune without rerolling.

The approved element/zodiac mapping and reward policy remain owned by `oracle_service.gd`. The
wheel is presentation-only and cannot choose or mutate a reward. The shared Spoils slot machine
remains unchanged for postgame rewards.

## Consequences

- All twelve element/zodiac pairs remain visible and inspectable together.
- Closing during the animation can skip presentation but cannot lose, duplicate or reroll a claim.
- The dedicated view needs focused layout and animation checks instead of shared-reel assertions.
- The wheel and fortune result remain separate responsive regions.

## Evidence

- [Preserved Oracle screenshot](https://elementsthegame.fandom.com/wiki/File:TheOracle.png)
- [Community Oracle description](https://elementsthegame.fandom.com/wiki/Oracle)
- [Contemporary player tutorial](https://elementscommunity.org/wiki/Furball%27s_tutorial)

## Related

- [ADR 0046](0046-elements-fidelity-and-mod-currencies.md)
- [Iconic Elements presentation](../../games/icons-tcg/presentation-and-input.md)
- [Iconic Elements verification](../../games/icons-tcg/verification.md)
