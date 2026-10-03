# Autoloads and Save Contract

`project.godot` `[autoload]` is the authoritative registration order and path list. Shared services include job/signal/plugin/save orchestration, constants, card data and collection, currencies, decks, audio, layers, profiles, mods, and per-game save managers.

Save data is multi-slot JSON under `user://saves/`; `SaveManager` delegates manager sections and `SaveOrchestrator` collects plugin state. Treat serialized keys and resource schemas as compatibility contracts. The active layer stack is runtime-only; durable layer state such as decryption persists separately.

For TCG profiles, deck files, save-slot rollback, and replay retention, read [decks, editors, and history](../../games/icons-tcg/decks-editors-and-history.md). These are distinct persistence surfaces; do not infer that one save operation includes them all.

Read [../data-spine.md](../data-spine.md) first, then `project.godot` and the relevant manager implementation.
