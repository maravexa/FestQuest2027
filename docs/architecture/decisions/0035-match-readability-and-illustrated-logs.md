# ADR 0035: Match readability and illustrated logs

Status: accepted

Date: 2026-10-04

## Decision

Iconic Elements field squares are approximately two thirds of the player portrait
square. Creature sections span the space between the side panels and keep three
rows, with modest card overlap when necessary. Creature and support section frames
do not overlap. The support band keeps permanents on the left and weapon, shield,
then mark on the right. Dense permanent groups scroll horizontally instead of
shrinking their cards. This refines the geometry in ADR 0034.

Enter invokes the same dynamic END TURN/DISCARD action as the button, respecting
turn ownership, modal dialogs and text entry. Clicking a visible card opens its
detail preview while retaining the existing play, activation and targeting flow.
Unknown cards never open an identifying preview. Poison and freeze use large
counted status circles; negative poison retains its healing meaning.

Rejected actions explain the relevant native availability condition: turn, phase,
silence, remaining activations, frozen/delayed duration or insufficient quanta.
These messages read exported engine state and do not establish new legality rules.
Local and network rejection paths surface the reason through the shared log.

The shared combat log supports taller illustrated rows for Icons TCG and Iconic
Elements. Explicit card-reference spans can render focused square artwork with
card-name tooltips. Names remain in stored text and replay/history sinks. The
renderer must never infer card references from arbitrary text, player names or
hidden identities. Other games retain their compact log presentation.

The mod's two-tone quanta palette is:

| Element | Colors |
| --- | --- |
| Entropy | Purplish pink and pale pink |
| Death | Dark purple and lilac |
| Gravity | Orange and peach |
| Earth | Dark brown and light brown |
| Life | Forest green and lime green |
| Fire | Red and orange |
| Water | Dark blue and light blue |
| Light | White and light gray |
| Air | Light blue and blue |
| Time | Mustard yellow and yellow |
| Darkness | Black and gray |
| Aether | Dark cyan and light cyan |

## Related

- [Onboarding and previews](0034-iconic-elements-onboarding-and-readable-previews.md)
- [Presentation and input](../../games/icons-tcg/presentation-and-input.md)
- [Iconic Elements](../../../mods/iconic_elements/README.md)
