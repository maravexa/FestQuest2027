# FestQuest Overworld

## Scope

The FestQuest overworld domain covers the 3D shell, FF25/FF26 maps, FQ meta-layer maps, player/RPG systems, and CyberGIRL integration. Its primary roots are `ff27/` and `cyber_girl/`.

## Start here

- [../../FESTQUEST_2027.md](../../FESTQUEST_2027.md) — current detailed overworld architecture
- [shell and layers](shell-and-layers.md) — concise shell and transition contract
- [player and world](player-and-world.md) — player, procedural-world, and runtime contract
- [integration and performance](integration-and-performance.md) — CyberGIRL, transitions, jobs, renderer, and assets
- [../../systems/data-spine.md](../../systems/data-spine.md) — shared/global contracts
- [../../architecture/overview.md](../../architecture/overview.md) — project layer and domain map

## Local boundaries

- `ff27/scenes/`, `ff27/scripts/`, `ff27/types/`, `ff27/data/`: overworld runtime, schemas, and content
- `cyber_girl/`: layer shell, panels, menus, and cross-layer entry points
- `shared/3d/`: reusable 3D character, camera, and assembly systems
- `plugin_api/character/`: public character standard and extension contract

## Read before changing

- Characters/animation/skills: [../../systems/character/](../../systems/character/), [../../systems/character/animation.md](../../systems/character/animation.md), [skills.md](skills.md)
- Crafting/scripts: [crafting.md](crafting.md), [script-forge.md](script-forge.md)
- Water/vegetation/scene performance: [water.md](water.md) and relevant vegetation notes
- Player-facing UI: [../../TEXT_LEGIBILITY_AUDIT.md](../../TEXT_LEGIBILITY_AUDIT.md)

## Verification

Select a relevant tool or probe under `tools/`; broad script changes follow [../../systems/verification.md](../../systems/verification.md).

## Rochester

- [Driving slice, GIS sources, and verification](rochester-driving-slice.md)
- [Cooked terrain chunks, exact collision, and native benchmark belts](rochester-cooked-chunks.md)
