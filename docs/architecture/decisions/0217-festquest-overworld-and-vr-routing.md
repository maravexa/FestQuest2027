# FestQuest Overworld and VR Routing

Full FestQuest starts in an explicit real-world Overworld map with the established character creator
and avatar settings. The Younger Scrolls and Vampirates are VR activities. Existing map IDs and
standalone mini-game entry points remain stable.

## Decision

Use the existing persistent 3D shell and MapRouter to swap maps, not a second game/router.
The shell keeps the same player node, character appearance, input and display preferences. A hosted
VR session checkpoints the Overworld to its own autosave, never overwrites normal save slots,
and restores the Overworld checkpoint on exit. Continue prefers the Overworld checkpoint, with
the legacy standalone VR/test autosave as a fallback. World-state changes in a hosted VR session
are transient; permanent VR progression and a cross-layer reward policy are separate work.

The existing CyberGIRL/GameLayerMgr remains the mini-game bridge and standalone products keep
their current boot scenes and saves. No Overworld scene is required by mini-game-only products.

## Consequences

* New Game opens the existing character creator and starts when the player selects a character.
* Legacy VR and sandbox maps are not renamed or globally moved. Their development routes remain.
* A pending hosted VR session is not saved. Exiting the process from VR resumes at the Overworld
  checkpoint rather than trying to rebuild an in-memory transition.
* The new save writes use same-directory atomic replacement; existing unreadable files are not overwritten.
