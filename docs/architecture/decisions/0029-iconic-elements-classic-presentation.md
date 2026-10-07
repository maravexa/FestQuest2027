# ADR 0029: IconicElements classic board and compatible artwork

Status: accepted

Date: 2026-10-04

## Context

The Original validation baseline is playable through the native engine. The requested presentation now follows the classic Elements board: diagonal identity/quanta panels, opposite vertical hands, square field cards and quanta circles. Temporary artwork needs semantic correspondence rather than unrestricted random pairing.

## Decision

Supersede ADR 0027's sliding-hand and floating-match-preview requirements for this mod. Keep the shared combat top bar/dropdown, IdentitySquare, profile/deck portrait resolvers, multiplayer timer and card-flash lifecycle, and Spoils of War. Standard TCG consumers retain their existing hand and preview components.

Use a persistent overlapping square hand at bottom right and an opaque opponent hand at top left. Player identity sits below left quanta; opponent identity sits above right quanta. Equipment and mark float along the right edge of each field; permanents occupy the left edge. Preserve two creature rows, the full native 23 creature/16 permanent capacity, black background and translucent gray panels. Corner timer/flash hosts remain outside occupied creature slots.

Card names occupy the square's top bar. Creature ATK and HP sit at bottom right with separate colors and a white divider; abilities sit below the square. Rule tooltips replace the large floating card preview during matches. Full card inspection in the library retains its existing detail component. Printed, activated and formatted rule costs use colored circle pips; names remain available in tooltips and element selectors.

Resolve the local player's picture through ProfileMgr, including achievement photos and personal framing. Derive each opponent deck's public portrait once through DeckDefinition's existing class/rarity preference and art donors. Retain only the portrait ID across native state refreshes and send it as presentation metadata in private snapshots; do not transmit deck order. Spectators use deck portraits for both sides. Snapshot validation restricts received deck portrait IDs to eligible known art sources.

Select temporary artwork from eligible S25/S26 sources. Normalize base and upgraded names first; an exact compatible match takes priority and both versions share that art. Otherwise choose reproducibly within the compatible type pool: creatures use Icons/Minions, spells use Specials, weapons use Weapon/Sword gear, shields use Shield gear. Resource pillars use object gear. Persistent effects may use a matching Special (Eclipse), otherwise prefer object gear. Missing pools yield no donor rather than crossing type boundaries. Gameplay definitions and personal collection resources remain unchanged.

## Verification

Original catalogue checks cover type compatibility, base/upgrade identity, stable selection under source reordering, Thunderstorm/Fire Storm/Eclipse matches and source immutability. The classic UI fixture exercises native actions through hand/END controls, full-hand discard, opaque hands, guest/spectator perspective, shared portraits/timers, pip text and maximum field capacity. Rendered captures inspect both 1280×720 and 1600×900. LAN checks retain session, privacy and result behavior; these checks do not establish full interaction or platform coverage.

## Related

- [ADR 0027](0027-iconic-elements-match-ui-and-rewards.md)
- [ADR 0028](0028-iconic-elements-original-validation.md)
- [IconicElements](../../../mods/iconic_elements/README.md)
