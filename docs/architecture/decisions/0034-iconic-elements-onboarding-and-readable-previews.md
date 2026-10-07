# ADR 0034: Iconic Elements onboarding and readable previews

Status: accepted

Date: 2026-10-04

## Decision

A profile entering Iconic Elements for the first time chooses one of the twelve
Original starter decks through the shared starter-menu component. Confirmation
grants that starter's copies and saves its deck/mark as the active mod deck;
opening or canceling the picker grants nothing. The choice belongs to the current
profile and is not repeated after confirmation. Existing mod collections and
decks remain intact and count as established profiles. This supersedes ADR 0032's
automatic grant of all twelve starters for newly initialized profiles.

Collection schema version 2 stores `starter_selected`. New collections remain
in memory until confirmation or another explicit grant. Valid version-1 saves
migrate as established without removing any cards or decks; malformed saves are
preserved. Pending grants are retained when the starter is added. Campaign,
Quickplay, PVP, Deck and Shop share the entry gate; direct mod-menu entry applies
it too. The original profile creator still owns core username and tutorial flow.
Pending entry requests share a picker and retain their continuations. Changing
profiles retires a stale picker without treating it as a user cancellation;
children recheck the destination profile and mod state. PVP closes through its
normal disconnect cleanup on profile switches or mod disable instead of retaining
the previous profile's network loadout.

Iconic Elements detail previews use twice the previous text size and show the
whole source illustration, preserving its aspect ratio without the battle-art
focal crop. Long rules can scroll instead of being reduced to tiny text. Field
and inventory card shapes retain their own framing. Element filter controls
use three columns and four rows for the twelve elements, with larger symbols and
at least twice the previous button height. Chroma remains a separate filter.

Each side's support cards form one horizontal band: permanents on the left and
mark, weapon and shield on the right. The player's band is below the creature
field; the opponent mirrors it above. Logical board sections use translucent
gray borders without nested empty card-cell backplates. The existing dynamic
END/DISCARD action is centered in the unified match top bar, beside the left log
area. Its legality, discard selection and multiplayer turn semantics are unchanged.

## Related

- [Shared shell and symbols](0033-shared-card-tooling-and-element-symbols.md)
- [Iconic Elements](../../../mods/iconic_elements/README.md)
- [Deck and profile boundaries](../../games/icons-tcg/decks-editors-and-history.md)
