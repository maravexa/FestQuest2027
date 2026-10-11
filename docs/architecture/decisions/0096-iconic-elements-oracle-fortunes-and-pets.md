# ADR 0096: Iconic Elements Oracle fortunes and pets

Status: accepted

Date: 2026-10-11

## Context

ADR 0095 restored the recognizable zodiac/quanta wheel but left the result presentation and
historical pet reward incomplete. Contemporary documentation says the Oracle includes fortune
text and that an awarded pet enters the last available creature slot for the next three non-PvP
battles. It does not establish a precise historical pet probability or selection table. Older
community wording about pets not carrying between logins conflicts with the explicit three-battle
patch note and tutorial.

## Decision

Keep a vertical half-and-half Oracle screen below the profile bar. The left half is dedicated to
the wheel. The right half contains a blue `ORACLE` title, a fortune-text region with one-third of
the flexible height, and a two-thirds reward region split between the card and the Electrum, pet
and card details. `VIEW CARD` and `BACK` remain at the bottom of the right half.

Each daily claim atomically saves a generated, card-naming fortune and one random eligible base
creature pet together with the card and Electrum reward. This project-local guaranteed-pet policy
replaces an unknown historical probability; the Oracle always labels its identity `???`.

The pet persists for three successfully started Campaign or Quickplay battles, never LAN PvP. It
is placed in native creature slot 22, the final slot, and survives the pre-battle Campaign
difficulty rebuild. A use is recorded only after native match setup succeeds and, for paid
challenges, after the entry transaction succeeds. A pet-use write failure does not cancel a match
that is already ready or charge another use speculatively.

## Consequences

- Reopening the Oracle shows the same saved fortune, card and concealed pet state.
- Fortune prose varies by card and claim while remaining stable after it is committed.
- The board receives the real creature definition, while the Oracle reward summary does not reveal
  its identity.
- Exact historical pet odds remain an evidence gap rather than an inferred rule.

## Evidence

- [Furball's tutorial](https://elementscommunity.org/wiki/Furball%27s_tutorial)
- [Version 1.272 patch notes](https://elementscommunity.org/wiki/Patch_Notes)
- [Community Oracle description](https://elementsthegame.fandom.com/wiki/Oracle)

## Related

- [ADR 0095](0095-iconic-elements-oracle-wheel.md)
- [Iconic Elements presentation](../../games/icons-tcg/presentation-and-input.md)
- [Iconic Elements verification](../../games/icons-tcg/verification.md)
