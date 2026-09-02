# Icons TCG

## Scope

Icons TCG is the tactical card-game domain and a standalone/web product. Its runtime root is `icons_tcg/`; shared card data, schemas, and combat utilities live primarily under `shared/` and `autoloads/`.

## Start here

- [../../ICONS_AND_MINIONS.md](../../ICONS_AND_MINIONS.md) — current detailed game architecture
- [turns and combat](turns-and-combat.md) — concise turn and combat contract
- [decks, editors, and history](decks-editors-and-history.md) — authoring and persistent-player surfaces
- [campaign and content](campaign-and-content.md) — progression, seasons, tournament, and art surfaces
- [../../systems/data-spine.md](../../systems/data-spine.md) — shared data, saves, mods, and autoloads
- [../../systems/build-and-export.md](../../systems/build-and-export.md) — standalone and web product constraints

## Local boundaries

- `icons_tcg/scripts/`: match, AI, UI, networking, stats, tutorial
- `icons_tcg/scenes/` and `icons_tcg/ui/`: runtime scenes and presentation
- `icons_tcg/data/`: TCG-local authored data and test fixtures
- `tools/tcg_sim/`: balance simulation and associated reports

## Read before changing

- Combat mechanics: `ICONS_AND_MINIONS.md`, [../../systems/combat/damage.md](../../systems/combat/damage.md), and [../../systems/combat/elements.md](../../systems/combat/elements.md)
- AI: [ai.md](ai.md)
- LAN: [networking.md](networking.md)
- Builds: [../../STANDALONE_TCG_BUILD.md](../../STANDALONE_TCG_BUILD.md) and [../../WEB_BUILD.md](../../WEB_BUILD.md)

## Verification

Use the matching `tools/verify_*`, `tools/probe_*`, or `tools/tcg_sim/` artifact for the affected behavior. A build/export change also follows [../../systems/build-and-export.md](../../systems/build-and-export.md).
