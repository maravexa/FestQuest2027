# Mini-game progression and slot versions

[ADR 0109](../architecture/decisions/0109-cross-mini-game-runtime-contracts.md) defines these
cross-game ownership boundaries. This document describes the executable owners and checks.

## Profile documents for the 3D games

[MiniGameProfileStore](../../shared/progression/mini_game_profile_store.gd) owns separate
`empire_icon.json`, `icon_arena.json` and `icon_brawl.json` files inside the active profile directory.
Their adapters preserve public roster methods, slot IDs and the serialized `hero_deck`/`roster`,
`cleared`, `wins` and `losses` keys. TCG and TD retain their existing progression owners.
[ProfileMgr](../../autoloads/profile_manager.gd) resets/reloads the optional adapters on creation,
switching, deletion and restored-profile adoption after collection/mod resynchronization.

A missing document starts clean. An unreadable, malformed, foreign-owner or unsupported-version
document remains untouched and blocks writes. Writers replace a temporary sibling atomically;
failure retains the previous document and in-memory state and exposes `get_last_error()` plus
`persistence_failed`. Roster setters return persistence success for callers that display save status.
A new profile does not eagerly create an empty document that would prevent conservative migration.

Old plugin slot payloads are recovery input. A missing profile document may import only roster
identities normalized against the active profile's owned eligible cards. Historic counters and clear
flags never become qualified progress. Existing documents remain authoritative; foreign/malformed
payloads are retained under `legacy_imports` without replacing their roster or counters. Recovery
imports are bounded to 128 distinct blobs; reaching the bound reports failure and preserves the
existing document.

The explicit profile-archive import path may rebind a validated current-version document and its
committed receipts to the newly adopted profile ID before the staged directory moves into place.
This copies the archived profile's existing progress; it does not authorize rebinding raw save-slot
payloads. Corrupt or future documents in an archive remain byte-identical and quarantined.

## Roster policy

[CardRosterRules](../../shared/types/card_roster_rules.gd) normalizes distinct owned S25 Icons,
class/size limits and game eligibility at both persistence and launch. Empire additionally requires
Rare/Exotic Icons of its selected known authored or registered faction; AI keeps its existing pool
fallback. Unknown, unavailable, unsupported, wrong-faction and overflow identities stay in reserves
and can become active again when eligible. Removing an active or promoted reserve identity removes
it durably. Editing the active roster retains dormant identities. Explicitly saving an empty roster
remains empty across restart; an unconfigured empty roster derives deterministic defaults from
owned eligible Icons without granting cards.

## Match receipts

`begin_run(content_id, practice)` captures a random run ID, game, initiating profile and initial
qualification. Match controllers retain this receipt. `mark_run_assisted` updates the canonical
attempt before its terminal result. The first `settle_run(run, won)` freezes outcome and qualification,
including a terminal event received while another profile is active. Only the initiating active
profile may commit it; retrying after a write failure retains that first terminal result.

Qualified wins/losses and clear flags commit once. Practice/assisted outcomes use separate practice
counters. Enabled executable hooks, active S25 mod cards that can affect opponent pools, and each
game's custom gameplay predicate disqualify progress. Empire registered buildings/ships/factions and
custom selected player/enemy factions mark practice. Arena/Brawl hosts also mark custom maps,
prototype/custom modes and custom moves. Rendering, particle and input settings do not change
qualification. Mod enable/content-change events latch affected pending runs as assisted, so disabling
the mod before the terminal result does not restore qualification.

Committed receipts validate their identity and boolean outcome/qualification fields before loading.
After a successful commit, transient attempts are released; persistent receipts recognize duplicate
calls after process restart. Achievements evaluate only after a qualified durable commit for the
currently active initiating profile. `mini_game_result` observers receive a detached version-1
payload after the first durable commit; returns cannot change authoritative state. Observer delivery
is best effort, so a process crash between file replacement and callback delivery is not replayed.
Result screens expose Retry Save and an explicit Leave Unsaved confirmation when persistence fails.

## Versioned plugin envelopes

[SaveOrchestrator](../../core/save_orchestrator.gd) routes `{version, data}` through
[IMiniGame.load_save_versioned](../../plugin_api/i_mini_game.gd). Missing envelope versions are historic
version zero. The default accepts versions from `minimum_supported_save_version()` (zero) through
`get_save_version()` using the existing flat-dictionary shape. Plugins changing shape override
`migrate_save`; plugins dropping older formats override the minimum or version-aware loader.

Unknown plugins, unsupported future versions, rejected migrations and malformed envelopes are
preserved verbatim through the next `extract_all()` and never applied. Successful migrations extract
the plugin's current version. Version handling does not change existing TCG/TD slot keys or ownership.

## Verification

Run persistence checks only through the isolated contract runner or disposable XDG data/config/cache
roots with `TCG_CONTRACT_USER_ROOT` pointing at their common parent. Relevant scenes:

- `tools/verify_mini_game_progress.tscn`: roster/reserve rules, profile lifecycle, atomic failure/retry,
  frozen first outcome, observer delivery, custom provenance, corrupt-file protection and explicit
  archive import/rebinding.
- `tools/verify_mini_game_progress_restart.tscn --write`, then the same scene in a fresh process:
  all three adapters restore documents, explicit empty rosters and once-only committed receipts.
- `tools/verify_mini_game_slot_versions.tscn`: supported migration and unknown/future/malformed
  envelope preservation.
- `tools/verify_empire_runtime.tscn`: Empire input, lifecycle, responsive geometry, 16,000-resource/96-source bounded fog work and full-mask parity.

These checks do not certify rendered controller/touchscreen interaction, Android graphics or thermal
performance. Existing profile/TD/TCG checks remain applicable to their own owners.
