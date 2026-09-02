# Data Spine

## Scope

The data spine is the project-wide set of autoload services, shared resource schemas, persistence paths, and mod-facing data flows. It is the main boundary between shared infrastructure and game-specific behavior.

## Authoritative sources

- `project.godot` `[autoload]` is the complete registration order and path list.
- `autoloads/`, `core/`, and `shared/types/` contain the implementation and schemas.
- [../CORE_DATA_SPINE.md](../CORE_DATA_SPINE.md) is the current detailed reference.
- [../modding/mod_json_schema.md](../modding/mod_json_schema.md) is the current public mod-data contract.

## Durable constraints

- Shared data and global service changes must be assessed for every consuming game/build target.
- Treat save, mod, and resource schemas as compatibility surfaces.
- Prefer signals and explicit contracts for cross-system communication; do not introduce a game-specific dependency into shared infrastructure without documenting the reason and consumers.
- Keep executable inventories in configuration/code. Documentation should explain roles and relationships, not hand-maintain counts.

## Read when

Changing autoloads, shared resource types, cards/collections, save orchestration, currencies, mods, profiles, or any feature used by multiple game domains.

## Related knowledge

- [autoloads and save](data-spine/autoloads-and-save.md)
- [cards, seasons, and mods](data-spine/cards-seasons-and-mods.md)
- [architecture overview](../architecture/overview.md)
- [Icons TCG landing page](../games/icons-tcg/README.md)
- [FestQuest overworld landing page](../games/festquest-overworld/README.md)
