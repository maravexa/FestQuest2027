# 0023 — Profile proportions and the three-tile launcher

Status: Accepted

## Decision

This supersedes the profile action geometry in [0022](0022-menu-colors-and-td-milestones.md). Currency has the same height as the action buttons. Console, Sound and Exit remain square; Deck and Shop are 1.6 times as wide as their height. ProfileBar's Exit glyph and border are red on black; full-text Back/Exit menu actions keep white on red. The banner remains flush, with a 56-pixel top row in the compact 112-pixel header. Console uses a drawn glyph so font bearings cannot add unwanted padding.

Campaign text keeps the currency/Shop gold through focus and hover. Multiplayer uses Deck purple. Icons Mini presents three square shortcode tiles at once. Arrows advance one game, with a gold glow around the center selection. The selected game title is largest, Play is next, and progress text is smaller. Tiles carry 2D/3D tags. Play is green on black; Mods and Back/Exit use large type matching the preview codes. A two-game product wraps the other game into both neighboring slots.

## Consequences

The carousel retains the plugin metadata, build filtering, touch/keyboard navigation and scene-return contracts from 0022. Compact landscape layouts place the selected identity beside Play to preserve room for three tiles. TD achievements and save contracts are unchanged.

Owners: [ProfileBar](../../../icons_tcg/scripts/profile_bar.gd), [MenuStyle](../../../shared/util/menu_style.gd), [Icons Mini](../../../icons_mini/scripts/mini_main_controller.gd).
