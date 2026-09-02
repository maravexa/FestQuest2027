# Cards, Seasons, and Mods

`CardDefinition` is authored data; `TCGCardInstance` is the mutable board runtime representation. Shared card behavior and schemas live in `shared/types/`, card data in `shared/data/`, and global discovery/ownership services in `autoloads/`.

Season filtering occurs at the read boundary: databases and collections retain content, while game/build/profile consumers decide availability. Do not turn a visibility rule into destructive storage filtering.

Mods are folder-based JSON/content packs scanned from bundled and user roots by `ModLoader`. Mod IDs must prevent collisions, and game-specific content registers through the appropriate game library. The public schema is [../../modding/mod_json_schema.md](../../modding/mod_json_schema.md).

For detailed legacy field inventories and runtime method notes, see [../../CORE_DATA_SPINE.md](../../CORE_DATA_SPINE.md) while decomposition is in progress.
