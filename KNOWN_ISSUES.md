# Icons & Minions: current limitations

This page records current behavior and release coverage. Authored cards and their descriptions define intended card behavior; implementation or test disagreements must be investigated against that source.

## Supported scope

- TCG exports currently include Season 25. S26 has a release gate; S27 authoring data does not establish a released season.
- Native multiplayer is host-authoritative LAN play. Human opening hands intentionally auto-keep; active-player reconnection is not implemented. Standard-game peers must declare required gameplay capabilities; build-version consent cannot override this requirement. See [networking limitations](docs/games/icons-tcg/networking.md).
- Browser builds disable LAN and the Mods menu. Device/browser behavior must be verified on the exported artifact.
- Tournaments use one grand final without a reset. Losing that final eliminates even a previously undefeated entrant; see [the approved format](docs/games/icons-tcg/campaign-and-content.md).

## Verification boundaries

Use [TCG verification](docs/games/icons-tcg/verification.md) for automated checks and their limits, and [TCG builds](docs/systems/build/icons-tcg.md) for the pinned engine, export workflow and artifact checks. Source tests do not establish every device, save migration, multiplayer action or visual interaction.

Fresh full-project imports encounter missing textures in unrelated 3D assets. The TCG build workflow uses a separate source tree that omits only asset roots already excluded by its presets and strips model references from copied cards. That scoped product import does not certify the full overworld project.
