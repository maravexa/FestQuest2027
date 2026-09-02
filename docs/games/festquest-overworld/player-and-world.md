# FestQuest Overworld Player and World

## Scope

This domain covers the player controller, pause/dev controls, procedural world content, NPCs, harvesting, vehicles, dungeons, and renderer-facing world behavior under `ff27/`.

## Contracts

- The player controller composes shared character, camera, input, and world systems; changes must preserve the active map/layer context.
- Procedural content and spawned world objects must respect renderer budgets and distance-culling requirements.
- Harvestables, biomes, NPCs, horses, dungeons, and terminals are game-local systems that may consume shared data but should not become shared infrastructure by default.
- Use [water.md](water.md) for water/boat behavior and [skills.md](skills.md) for progression effects.

## Read when

Changing player movement, world generation, spawned content, interactables, pause/dev controls, renderer behavior, or overworld performance.

## Legacy bridge

See [../../FESTQUEST_2027.md](../../FESTQUEST_2027.md) for detailed current implementation notes during decomposition.
