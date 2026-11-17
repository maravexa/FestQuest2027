# Verification

## Scope

Verification artifacts live primarily in `tools/`: Godot verification scenes, probes, static checks, balance simulation, and asset/build utilities.

## Working rules

- Use the narrowest existing check that covers the changed behavior.
- Treat a passing parser/import check as limited evidence, not proof that all affected scenes and behavior work.
- For broad GDScript changes, use `tools/verify_scripts_parse.tscn` when Godot is available; it force-loads scripts beyond the normal editor import path.
- Consult the relevant system or tool README before running a tool. Some tools need a scene entry point, initialized autoloads, generated input, or external workstation software.

## Primary locations

GitHub Actions workflows are disabled for this private repository. Run all checks
applicable to a change locally before committing; retain evidence and disclose any
failed or unavailable stage. Do not rely on a GitHub check to validate a commit.

The retained [shared-contract reference](../../.github/workflows/shared-contracts.yml.disabled)
lists bounded TCG, TD, Elements and mini-game commands. The native integrity and
release templates are also retained with `.disabled` suffixes. They cannot be
triggered by GitHub Actions. Existing `tools/ci/` selectors and preparation tools
remain available for local use; their directory name does not imply hosted CI.
Use `python3 tools/ci/select_contract_jobs.py --base <base> --head <head>` to select
changed dependency groups, then run their existing commands locally with the pinned
engine and disposable profiles. These checks do not replace rendered, device, LAN
or release/export acceptance. See [ADR 0197](../architecture/decisions/0197-local-only-verification.md).

- `tools/verify_*.tscn` and `tools/verify_*.gd`: focused checks
- `tools/probe_*.tscn` and `tools/probe_*.gd`: diagnostic/manual probes
- `tools/tcg_sim/`: headless balance simulation
- `tools/blender/`: workstation asset recipes and validators

## Related knowledge

- [build and export](build-and-export.md)
- [Icons TCG contract verification](../games/icons-tcg/verification.md) — isolated runner, observed results, and gaps
- [Icons TCG landing page](../games/icons-tcg/README.md)
- [IconsTD contract verification](../games/icons-td/verification.md) — isolated TD runner, restart checks and coverage limits
- [Empire Icon contract verification](../games/empire-icon/verification.md) — authoritative world/session/restart and presentation checks
- [FestQuest overworld landing page](../games/festquest-overworld/README.md)

## Testing Editor playlists

In a Linux source checkout using pinned Godot, enable DEV TOOLS in Mods and open
**>_ → EDITORS → TESTING EDITOR**. It lists all shared/TCG and TD selectors plus
retained UI verification scenes; select a test or filter/group and play the actual
fixtures in separate windows. Logs, results, profiles and captures remain in a
new per-playlist evidence directory. Stop/Close cancel only owned child processes.
The shipped mobile/exported product does not advertise this desktop source tool.

`python3 tools/ui_test_catalog.py --check` detects a stale catalogue; regenerate
with `python3 tools/ui_test_catalog.py` after changing a runner. New reusable UI
checks belong in a runner so agents and the editor use the same command/conditions.
Retained `verify_ui*.tscn` cases use `tools/run_ui_contract_checks.py`; rendering-only
fixtures require `--visible`. This opt-in runner flag retains strict results and
isolated profiles while using compatibility rendering with Dummy audio. Always
prepare imports first. A listed case is not evidence that it passes on current
source. See [ADR 0167](../architecture/decisions/0167-testing-editor-playlists.md)
and [feature evidence](../audit/2026-11-10-testing-editor.md).

For S25 preparation, `elements_s25_inventory` inventories complete source cards,
`elements_season_contract` checks sealed admission/frozen installed-content rules,
and `elements_season_pages` checks the actual Original campaign region plus a
layout-only fixture. These selectors do not certify a playable S25 catalogue.
See [the preparation report](../audit/2026-11-10-elements-s25-preparation.md).

`elements_s25_native` requires an isolated `build_native.py --s25-development`
build and exercises real partial native programs through Godot. It is not a
complete-season check. The Testing Editor shows that prerequisite; ordinary
production native builds intentionally reject its development catalogue.

`elements_s25_runtime`, `elements_s25_collection`, `elements_s25_match`,
`elements_s25_session` and `elements_s25_restart` require a separate retained
`build_s25_native.py` artifact on the current platform. They cover the sealed
catalogue, owned progression and typed replay; the restart selector runs four
processes against its single disposable profile, including cancellation,
continuation, terminal settlement and later-profile isolation. These logic checks
do not certify season UI, physical LAN, stripped exports or Android devices.
Original recovery selectors remain separate and must continue to pass.

`elements_s25_account` covers schema-1/schema-2 S25 wallet and score migration
into common Elements, all atomic replacement boundaries, once-only recovery and
byte preservation when an old receipt is missing.
`elements_s25_player` mounts shared collection/battle components and tests typed
source profiles, code/draft handling, sealed editing, exact native grave choices
and replay. `elements_s25_transport` validates full rules identity, local-catalogue
printed fields, private seat views and allowed payloads.
`elements_s25_flow` exercises the campaign host; `elements_s25_admission` uses the
actual production registry/menu for quest-6/7 gating and disabled-child recovery.
`elements_s25_rendered --visible` captures whole source screens at landscape/4:3
sizes with simulated touch/Select and Effects Off. These require prepared imports
and both independent native slots; they do not require a development Original
binary. Rendered fixtures are excluded from the headless default.

For real local ENet, run `python3 mods/iconic_elements/tests/run_s25_network_checks.py --godot <pinned-godot>`.
It creates disposable profiles and checks actual browser/lobby/deck/battle/results,
spectator privacy, content mismatch, forbidden payloads and disconnect scenarios.
These are local processes, not two physical devices. See [current S25 evidence](../audit/2026-11-11-elements-s25-player-integration.md)
for retained-artifact restart, stripped export and APK structure checks. Do not
install the internal code27 diagnostic over the published code35 build.


`elements_s25_refinement` checks all six playable starter resource sets, the
once-only legacy resource allowance, representative affinities, the shared Classic
collection component and six forced AI-first production openings. Native
`s25_refinement` fixtures verify the adapted status/combat, recruiters, salvage,
Catapult and visibility-sensitive Pickpocket contracts. The transport selector
also checks mixed-hand privacy and typed choice replay; rendered checks include
the actual starter carousel and enlarged text. These do not certify Android
hardware behavior or exhaustive card balance.

`elements_extension` exercises common Electrum/score, the shared campaign poster
and reward table, edge arrows, actual native mage cost/target controls, temporal
quanta/mark presentation and standard/XL poster dimensions at four landscape
sizes. Use `--visible` plus `TCG_CONFORMANCE_CAPTURE_DIR` for rendered evidence.
`elements_oracle_extension` checks a single daily Oracle with S25 loot, no native
engine loading from reward display, pre-starter award retention, disabled-content
reading and exact continuation of an older frozen match after a reward.

`tcg_turn_checkpoint_policy` checks ordinary spawn/draw/attack without synchronous
journal work or mid-turn autosaves, explicit checkpoint/restart parity and
malformed-state rejection. `tcg_turn_checkpoint_performance` runs the actual
33-turn UI/async-save/restart workload under the default cadence. Retained
`tcg_live_journal_*` selectors explicitly opt into the legacy journal diagnostic;
they do not describe the production default. Report cold startup, automatic-save
main-thread work and observed durable completion separately from command time.


`elements_s25_quanta` compares all 197 printed costs and active prices with generated
Classic evidence, checks six legacy mark repairs and real elemental income, explicit
Chroma preservation, the actual shared reel machine, all atomic replacement boundaries,
repeat-payment refusal and Oracle coverage. With `--visible` and
`TCG_CONFORMANCE_CAPTURE_DIR`, it captures the real starter Mark squares and shared
S25 reels. It requires current retained native artifacts and isolated imports.

`elements_inventory_upgrade` exercises nonempty settled S25 JSON receipts through
shared inventory import, schema-one compatibility, once-only ownership, malformed
receipt rejection, failed atomic writes, retry, both campaign seasons and absence
of injected main-menu recovery buttons. `championship_rewards` also checks pending
reward recovery from the existing play flow after a process restart.

`elements_navigation_performance` measures unchanged inventory reads, actual
campaign/Oracle opening and Oracle return, checks no inspection saves, deferred
optional-season construction, isolated metadata copies and content-revision hash
cache invalidation. Timings are desktop/source diagnostics; use the stripped
production-template proof and physical hardware separately. The S25 native
`fresh_refined_creatures_are_targetable_and_attack_without_an_extra_sleep_turn`
fixture checks immediate Fire Bolt targeting, normal attack timing, Classic
activation readiness and genuine protection.


`shared_menu_routes` checks exact menu order, TD's Multiplayer exclusion, primary
actions inside actual scroll bounds at four landscape sizes, truthful placeholders
without peers, contextual Mods/Dev Tools and editor/focus round trips. With `--visible`
and `SHARED_MENUS_CAPTURE_DIR`, it captures the actual title menus.
`core_reward_policy` checks baseline probabilities, adapter parity and real manual/
Spin All reel-lock and completion timing. `CORE_REWARD_LEGACY_PATH` optionally compares
500 seeded plans with a detached historical resolver.
TD `spoils_restart` runs sixteen isolated processes over frozen entitlements and
all transaction participants, unpresented/interrupted animation, the production
Campaign recovery route, profile isolation, future-version preservation and archive
rebinding. These local/synthetic checks do not establish physical-device acceptance.

`python3 tools/run_td_spoils_crash_check.py --godot <pinned-godot> --output <new-evidence-dir>`
performs a real SIGKILL during Spin All and recovers through the production Campaign
route in a new process. It uses disposable profiles and requires prepared imports.

`shared_menu_adverse` adds a 24-pack contextual list, long names, enlarged body text,
synthetic controller Accept/Back and focus when Dev Tools is disabled.
