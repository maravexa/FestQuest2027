# ADR 0105: Core TCG faction orbs and shared editor

Status: accepted

Date: 2026-10-12

## Decision

Core Icons TCG exposes a Faction Editor through the developer editor catalogue.
The three-column editor and gradient/sigil renderer are owned by core/shared code;
Iconic Elements supplies a catalogue adapter and retains its existing profile file,
element IDs, enable gates and Mark rendering contract from [ADR 0056](0056-iconic-elements-faction-theme-editor.md).

Core stores presentation overrides in the active profile's `tcg_factions.json`,
keyed by the existing GuildFaction IDs. Every faction starts enabled with its
existing fill/accent palette and a theme-matched CC0 PNG template from the
[shared symbol library](../../../assets/element_symbols/README.md).
Disabling an override restores that faction's bundled default orb. These settings
change symbols only; faction identity, card rules and existing guild colors remain
owned by their current contracts.

Core catalogue faction filters and card-detail footers use the same cached orb
provider and refresh after successful theme saves and profile switches. The card
detail orb sits to the left of the faction name within the existing left footer
column, preserving the centered card type. The card editor's faction selector also
uses these orbs.

## Consequences

- Core has no compile dependency on Iconic Elements for faction presentation.
- Saves and sigil imports reject a changed or missing editor profile scope.
- Each import writes a new PNG in the owning profile, so a discarded draft cannot
  overwrite the sigil referenced by a previously saved theme.
- Placeholder contours, provenance and CC0 license records stay in the shared
  symbol library; the core provider owns their faction mapping.
