# FestQuest Overworld Shell and Layers

## Scope

The persistent overworld shell hosts swappable FQ meta-layer and VR RPG maps. Mini-games are parallel experiences entered through CyberGIRL rather than child scenes of a specific overworld map.

`GameLayerMgr` is the runtime seam for nested mini-game layers: it pauses the parent, pushes the child, and restores the parent on return. Cross-layer state must use the shared data spine rather than direct game-to-game dependencies.

## Read when

Changing boot flow, map transitions, CyberGIRL integration, layer lifecycle, or a feature that spans the overworld and a mini-game.

## Related knowledge

- [data spine](../../systems/data-spine.md)
- [architecture overview](../../architecture/overview.md)
- [legacy detailed overworld reference](../../FESTQUEST_2027.md)
