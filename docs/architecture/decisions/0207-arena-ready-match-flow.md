# ADR 0207: Arena ready-match flow

Status: accepted

## Context

Mara rejected the four-grid setup after hands-on review: artwork was confined to small icons, labels did not read well, Start lacked its requested green treatment, and component reuse had displaced match-flow design. This decision supersedes only the menu-composition part of [ADR 0206](0206-arena-weapon-input-and-pickers.md); its combat/input contract remains unchanged.

Primary-source research (reviewed 2026-11-17):

- [Halo Infinite menu guide](https://support.halowaypoint.com/hc/en-us/articles/4408368163348-Guide-to-Halo-Infinite-Menus) separates playlist selection/details/Play from custom map and mode editing.
- [Halo Infinite Academy](https://support.halowaypoint.com/hc/en-us/articles/30152458997652-Halo-Infinite-Academy) describes bot training and puts detailed custom bot configuration in Mode Editor before returning to the match lobby.
- [Quake Champions August 2018 update](https://bethesda.net/en-US/news/new-champion-new-mode-and-custom-bots-forge-their-way-into-quake-champions) distinguishes choosing desired modes, configurable custom bots and a dedicated bot playlist.
- [Quake Champions June 2018 update](https://bethesda.net/en-US/news/bots-gore-and-more-are-now-live-in-quake-champions) explicitly reduces time between matches through its lobby flow.

These are historical product patterns, not claims about the games' current UI. The application to Arena below is our design judgment: start with an intelligible playable match, then disclose changes at the point the player asks for them.

## Decision

Quick Play opens a ready screen with an owned operative, Deathmatch on Proving Ground by default, actual AI count, ten-kill/five-minute objective and current camera. Green Start has initial focus and a persistent footer. Existing selections survive reopening within the menu instance. Empty rosters disable Start and focus Choose Operative; Squad Roster supplies recovery.

Choose Operative opens the existing ImagePickerGrid/VirtualAssetGrid adapter. Selecting a card returns directly to the summary. Its async shared Artwork service fills a TextureRect using aspect-preserving cover crop; readable wrapped names have a dark backing, with gold selection and visible focus. It does not replace shared navigation, virtualization or lifecycle code. The summary uses the same artwork adapter for its selected card.

Match Options has a two-choice camera control, map actions only when multiple maps exist, Deathmatch and a separately disclosed Practice Modes group. Prototype modes explicitly disclose their missing victory/progression and Pause exit. Nonvisual choices use MenuActionButton, not image grids. Back/cancel returns one level and restores the originating control's focus. Start admits through the existing runtime contract.

Shared menu geometry, action semantics, responsive text roles, profile bar, audio and card artwork remain the owners of their respective behavior. Arena supplies bounded preferred widths and responsive card-cell geometry. No shared picker or action-button implementation changes are required. Titles have no subtitles.

## Acceptance

Check a ready match without scrolling, full tile artwork, physical text compensation, long selected names, dense/sparse/empty rosters, green Start after theme refresh, keyboard Start/Escape, controller direction/confirm/cancel, pointer selection and drag cancellation. Review complete production screens at the supported landscape floor, 4:3, desktop and ultrawide windows with normal/handheld text simulation. Run the existing real pickup/combat/victory smoke and shared picker/action checks locally. Physical phone/controller and audible-mix acceptance remain separate.
