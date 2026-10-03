# Cards, Seasons, and Mods

`CardDefinition` is authored data; `TCGCardInstance` is the mutable board runtime representation. Shared card behavior and schemas live in `shared/types/`, card data in `shared/data/`, and global discovery/ownership services in `autoloads/`.

Season filtering occurs at the read boundary: databases and collections retain content, while game/build/profile consumers decide availability. Do not turn a visibility rule into destructive storage filtering.

Mods are folder-based JSON/content packs scanned from bundled and user roots by `ModLoader`. Mod IDs must prevent collisions, and game-specific content registers through the appropriate game library. The public schema is [../../modding/mod_json_schema.md](../../modding/mod_json_schema.md).

For TCG authoring and validation, see [decks and editors](../../games/icons-tcg/decks-editors-and-history.md); for build/release/profile season gates, see [campaign and content](../../games/icons-tcg/campaign-and-content.md). The resource schemas and loader define the executable fields.
