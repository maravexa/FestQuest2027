# ADR 0080: Responsive card-catalogue regions

Status: Accepted

Date: 2026-10-09

## Context

Card catalogues combine a filter sidebar, a virtualized fixed-ratio card grid and a card-detail or
deck region. Forcing the same card count across every available grid width can shrink the internal
card bands below their readable minimum. Keeping all three regions horizontal at narrow logical
sizes can likewise push actions or detail text outside the viewport.

## Decision

`CardBrowserController` retains exact target columns as its default contract. A catalogue may opt
into responsive target columns with a maximum column count and minimum readable card width. The
browser sheds columns before crossing that width and always preserves its authored 240:340 ratio.
Deck panes whose four/eight-column count carries workflow meaning continue using exact columns.

`DeckShopShell` also keeps its three-column layout by default. A host may opt into narrow catalogue
allocation: the existing collapsible filter panel folds to its restorable slice and the inventory
and detail regions share the remaining width. This keeps ownership stable and avoids reparenting
live virtualized controls during a container sort. Scrollable region containment does not mean all
of its content is simultaneously visible, but primary shop actions and the detail text scroller must
remain reachable within the detail region.

## Consequences

Responsive catalogues show fewer, larger cards at small widths instead of compressing text bands.
Existing core and mini-game consumers do not change until they explicitly opt in. Mounted checks
must cover landscape floor and narrow logical viewports, card aspect ratio, sibling separation,
the restorable filter slice, scroll containment, and action reachability.
