# ADR 0056: Iconic Elements faction-theme editor

Status: accepted

Date: 2026-10-08

## Decision

When Iconic Elements is enabled, the Icons TCG title identifies the active
ruleset as **ICONIC ELEMENTS** using one continuous gradient across the twelve
Original element colors and the reversed sequence on its outline. The Mods menu retains the pack's ON/OFF row and does
not add a second launch action; the normal Campaign, Quickplay and Multiplayer
routes already delegate to the active ruleset.

Iconic Elements card and faction editing use the shared three-column Deck/Shop
shell as full menus. The card editor links to the faction editor without
returning through the Mods or Campaign menus. Card authoring remains separate
from faction presentation settings.

Faction themes are profile-local. Each of the twelve elements stores four
available gradient colors, the selected color stops (Primary and Alt by
default), direction, an optional imported sigil, sigil tint and separate
circle-orb/rectangular-Mark scale. Existing version-1 theme documents migrate
to that two-stop default when loaded. A global enable switch and a per-element
enable switch both must be on before the theme replaces bundled artwork. This
two-level gate lets players develop elements incrementally and guarantees that
disabled or incomplete entries retain the shipped quanta and Mark symbols.

## Consequences

- `iconic_elements_factions.json` is presentation data and does not enter native
  match rules or network legality.
- Runtime symbol consumers resolve through the adapter, so quanta tables,
  costs, deck identity and Mark cards agree without duplicating editor state.
- Uploaded SVG/PNG sigils are normalized into the active profile's mod folder.
- Disabling the mod immediately restores the core title and normal TCG routes.

## Related

- [Shared card-tooling shell and element symbols](0033-shared-card-tooling-and-element-symbols.md)
- [Iconic Elements](../../../mods/iconic_elements/README.md)
