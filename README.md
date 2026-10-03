# Icons & Minions

A tactical card game with creatures, equipment, Attack and Defense stances, and elemental effects. Build a board, manage spawn points, and reduce the opposing player's HP to zero.

The game is part of the FestQuest 2027 Godot project and has standalone export presets. Campaign, Quickplay against AI, and native LAN multiplayer share the match engine. Browser builds disable LAN multiplayer. See [current limitations](KNOWN_ISSUES.md) before reporting a problem.

## Playing

- **Campaign:** tutorials, bounty-board progression, rewards, and tournaments.
- **Quickplay:** a configurable match against AI.
- **Multiplayer:** native LAN matches, spectators, and host-run tournaments. See [supported actions and limitations](docs/games/icons-tcg/networking.md).
- **Deck Builder:** Standard, XL, and Rainbow decks, subject to their format's rules.
- **Card Browser:** card details and abilities within the current content filters.

Creature healing depends on living type. Stances affect abilities, stats, and readiness; not every element applies stacks. The [turn and combat rules](docs/games/icons-tcg/turns-and-combat.md) describe these distinctions and configurable defaults.

The current TCG export presets include Season 25. Content present in the repository is not necessarily released or included in an export; see [campaign and content](docs/games/icons-tcg/campaign-and-content.md).

## Running from source

Use a Godot version compatible with the project's `4.7` feature declaration and import the assets first:

```sh
godot --headless --editor --path . --quit
godot --path . -- --tcg-only --seasons=s25
```

The command-line override selects the TCG experience in a source checkout. It does not prove that exported resource filters or custom templates work. [Build instructions](docs/systems/build/icons-tcg.md) cover those separately. The version displayed by the game comes from `Constants.BUILD_VERSION`.

## Contributing

Start with [AGENTS.md](AGENTS.md), then the [TCG documentation](docs/games/icons-tcg/README.md). Open only the topic relevant to the change.

| Path | Purpose |
| --- | --- |
| `icons_tcg/` | Match engine, AI, scenes, and presentation |
| `shared/`, `autoloads/`, `core/` | Shared schemas, data, services, and persistence |
| `tools/` | Focused verification and diagnostics |
| `tools/tcg_sim/` | Headless match simulation and balance analysis |
| `docs/` | Current project knowledge |

Other games remain in this repository. Runtime feature gates do not imply that their source directories can be deleted from a working TCG checkout.

## Mods and license

Native builds can load content packs through the mod loader. Start with the [mod schema](docs/modding/mod_json_schema.md); build capability and profile filters still apply.

Project-original work uses [WTFPL v2](LICENSE). Third-party material retains its own terms; see [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md) and the asset-local provenance records. [CHANGELOG.md](CHANGELOG.md) records release history.
