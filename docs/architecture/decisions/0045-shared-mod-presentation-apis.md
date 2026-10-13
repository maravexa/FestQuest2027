# ADR 0045: Shared mod presentation APIs

Status: accepted

Date: 2026-10-05

## Decision

Mods consume the same animation speed setting as their host game's combat bar.
`MatchAnimation` owns the three existing TCG defaults: Instant, Fast and Slow,
with inter-action delays of 0, 0.5 and 1 seconds. Presentation durations scale
relative to Fast (0, 1 and 2 respectively). Combat bars expose a change signal
and timing accessors; core TCG and Iconic Elements use the shared helper.
Instant animations do not permit an AI loop to monopolize the main thread:
the mod yields between actions and validates match, view and profile ownership.
Local AI waits while the shared pause overlay is open and resumes afterward;
a local pause menu never suspends LAN authority or remote players.
Animation preferences never alter authoritative turn clocks, mechanics or RNG.

Shared results screens expose reward configuration, alternate summary rows and
empty-spoils messaging without requiring mods to reach into private controls.
Card details expose named stat controls and section proportions. Asset pickers
offer pinned filters with a scrolling grid at construction. Core defaults remain
unchanged; the alternate rules adapter supplies content and presentation choices.
Shared bounty portraits accept an optional caller-owned texture so isolated mod
catalogues can retain the common frame without registering cards globally. They
also accept caller-owned border palettes: one color remains flat, two or three
colors form a diagonal gradient, and larger palettes render as a rainbow.
Shared deck-picker entries may likewise attach an adapter-resolved portrait texture
and faction to their display deck. Deck grids and multiplayer equipped-deck squares
consume that common resolver; mod cards remain outside the core card database.

Dormant conversion save formats remain supported as compatibility surfaces.
Unused alternate editors may delegate to the active shared browser; removing
unreachable menu construction does not remove saved decks or mappings.

## Related

- [Card presentation construction and loading](0040-card-preview-detail-factory.md)
- [TCG presentation](../../games/icons-tcg/presentation-and-input.md)
