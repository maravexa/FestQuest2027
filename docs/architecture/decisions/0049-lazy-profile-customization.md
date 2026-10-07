# 0049 — Lazy profile customization

Status: Accepted

## Context

Every mini-game opens the shared Player Profile screen. Its former Profile page constructed the
unlocked-picture catalogue and an actual match-board preview as part of first entry. Picture tiles
were virtualized, but catalogue enumeration, visible thumbnail requests, achievement checks and the
board controller still sat on the critical path for a page whose primary job is showing identity.

## Decision

The Profile page is a lightweight landing surface: a fixed-ratio full-width banner above a
player-side board preview. The avatar, username, banner region and board are the navigation into
four full-screen customization overlays. Picture, banner-text, banner and board editors are
constructed only when their region is activated; closing an editor releases its controls and
visible textures.

The landing board is a live color, background-art and identity representation, not a match simulation. Its two equal
rows preserve the production player-side structure: nine front positions over Timer, Graveyard,
four Icon slots around the player identity, Deck and Flash positions. It reuses the production
identity, deck and graveyard controls without constructing match state or card slots. The board
color overlay may construct the real `GameBoardController` because that cost occurs after explicit
player input. The picture overlay keeps its virtual grid and asynchronous texture provider, and filters
its metadata by search, season, faction, element and card type without loading filtered-out art.
`ProfileBar` swaps this landing page in directly; it does not render an intermediate loading shell.
The selected board image is requested through the threaded resource loader after the landing page
is visible. The procedural fallback therefore owns the first frame; unselected image catalogues are
not loaded until the board editor opens.

The banner and player-side board retain their 5.14:1 and 9:2 ratios. A shared layout calculation
uses full width when both fit; otherwise it scales and centers them together. Their rectangles do
not overlap. This follows the [shared responsive geometry standard](../../systems/ui/themes.md#responsive-geometry-standard).

## Consequences

Opening the shared profile is independent of the size of the unlocked picture collection and does
not instantiate a match board. An overlay may take longer to populate after a click. Profile
picture, banner text, banner, board-color and half-board-background persistence remain owned by
`ProfileMgr`. Older markers omit the optional background id and resolve to the procedural default.

The menu standards check instantiates the production profile screen at desktop, landscape and
portrait sizes, verifies both fixed ratios, square board positions, sibling separation and the
production one-sided board structure, and asserts that the
landing opens without a loading-shell frame and that the picture catalogue and real board are
absent until their buttons are pressed.

Owners: [PlayerProfileController](../../../icons_tcg/scripts/player_profile_controller.gd),
[VirtualIconGrid](../../../icons_tcg/ui/virtual_icon_grid.gd),
[menu standards check](../../../tools/verify_menu_standards.gd).
