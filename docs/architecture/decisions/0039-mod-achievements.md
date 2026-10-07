# 0039: Mod-defined achievements in the shared profile

Status: Accepted

## Context

AchievementMgr owns per-profile unlock persistence and the profile achievement UI,
but its fixed roster and game taxonomy cannot represent achievements authored by mods.

## Decision

Enabled mods may ship declarative `achievements.json` definitions. AchievementMgr
loads these from ModLoader's installed-pack metadata and exposes a separate game
category named after each pack. IDs use `mod:<mod_id>:<local_id>`; event counters
use the same namespace and remain in the existing per-profile achievement file.
Definitions declare an event and positive integer target. Mod gameplay calls
`record_mod_event` with the profile that owns the action; only an active, enabled
definition and matching active profile can advance progress. Gameplay owns event
deduplication at its persisted mutation boundary.

Disabling or removing a pack hides its category without deleting saved progress.
Re-enabling restores it. Core IDs, migrations and icon paths retain their contract.
Mods may use relative icon paths confined to their own folder. Missing icons use
the existing achievement placeholder. No mod scripts execute during roster loading.

## Consequences

The shared panel follows live roster changes instead of taking a startup-only
snapshot. Counts only include visible definitions, including in full builds.
Iconic Elements reports campaign wins after its existing reward receipt commits;
PVP, spectators, duplicate settlements and profile-switched results cannot advance
them. Existing saves without mod counters remain valid. Earlier campaign wins are
not backfilled because old receipts do not reliably record the player's seat.
