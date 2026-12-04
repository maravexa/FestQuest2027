# FestQuest Overworld Shell and Layers

## Scope

The persistent 3D shell hosts real-world Overworld maps (starting in Rochester) and swappable VR RPG maps. The Younger Scrolls and Vampirates are hosted VR activities. Mini-games remain parallel experiences entered through CyberGIRL rather than child scenes of a specific Overworld map. See [Rochester](rochester-driving-slice.md) and [ADR 0217](../../architecture/decisions/0217-festquest-overworld-and-vr-routing.md).

`GameLayerMgr` is the runtime seam for nested mini-game layers: it pauses the parent, pushes the child, and restores the parent on return. Cross-layer state must use the shared data spine rather than direct game-to-game dependencies.

## Read when

Changing boot flow, map transitions, CyberGIRL integration, layer lifecycle, or a feature that spans the overworld and a mini-game.

## Related knowledge

- [data spine](../../systems/data-spine.md)
- [architecture overview](../../architecture/overview.md)
- [legacy detailed overworld reference](../../FESTQUEST_2027.md)
