# TD verification

Run [run_td_contract_checks.py](../../../tools/run_td_contract_checks.py) from the repository root with Godot 4.7:

```sh
python3 tools/run_td_contract_checks.py --checks default_startup rewards cheats range combat waves specials roster named_decks named_decks_restart progress progress_restart campaign ui battle parse
```

Use the narrowest relevant selectors during development. `--godot` selects the executable, `--timeout` limits each process and `--output` names a new evidence directory. The runner gives each check disposable XDG data/config/cache directories, disables mods with `--no-mods` except for `default_startup`, which deliberately loads the shipped packs, and sets the isolation marker required by profile-mutating fixtures. **Do not run profile fixtures against real user data.** Each restart selector shares one disposable profile between its writer and reader processes.

A successful check requires exit zero, its completion marker and no engine/script error or failed assertion. The overall run also rejects source changes during execution. `results.json`, source hashes and individual logs record what ran; read them before claiming a gate passed. A parser pass establishes loadability, not gameplay correctness.

## Contract checks

| Selector | Primary fixture and scope |
| --- | --- |
| `default_startup` | [verify_td_bounties.gd](../../../tools/verify_td_bounties.gd): real bundled-pack startup plus an unrestricted user card pack, actual menu signal launch and a complete 30-wave Harbor fight with normal starting resources, five persisted Harbor wins, exact 5/10/15/25 gates, every authored commander’s deck/spawns, rotation, per-opponent records, legacy unlock migration and other-game mod isolation |
| `rewards` | [verify_td_rewards.gd](../../../tools/verify_td_rewards.gd): commander/deck caption order, large stars, TCG subtitle/red styling, Quick Play preview-to-spawn agreement, stable sidebar geometry, shared tier spin counts, real reel card payout, failed claims, profile isolation and durable one-time entitlement. `TD_REWARDS_CAPTURE_DIR` enables rendered captures. |
| `cheats` | [verify_td_cheats.gd](../../../tools/verify_td_cheats.gd): TD command availability/gating, invalid-input purity, actual console routing, profile/TCG isolation, runtime creature/tower/Special/timing controls, idle-field cooldowns and assisted terminal results |
| `stances` | [verify_td_stances.gd](../../../tools/verify_td_stances.gd): all 77 shipped Icon profiles at levels 1–4, measured coverage/local outcomes, damage conversion, healing exceptions, interruption/recovery, execution, cooldown-preserving switches, utility retention and deterministic schedules |
| `stance_ui` | [verify_td_stance_ui.gd](../../../tools/verify_td_stance_ui.gd): actual battle scene, normal-cost placement, controller inspection, visible stance lock, bounded readable previews, pause and cancel. With `--visible` and `TD_STANCE_CAPTURE_DIR`, captures 1280×720, 1920×1080, 1024×600 and 1024×768 contexts with normal/enlarged text |
| `range` | [verify_td_range.gd](../../../tools/verify_td_range.gd): three types, both stances, body boundaries, cell sizes and adjacent-lane motion at several cadences |
| `combat` | [verify_td_combat.gd](../../../tools/verify_td_combat.gd): typed primary/splash resistance, initial adjacent splash and body boundaries, cadence and wave-durability limits, healing recipients, authored proc derivation, resize/path progress, timing and terminal guards |
| `presentation` | [verify_td_presentation.gd](../../../tools/verify_td_presentation.gd): production named requests and beam controls, cast/spawn/hit semantics, explicit hit/shield silence, missing-ID fallback, live quality/Effects Off readability, and fixed-seed authoritative event/state/RNG parity with mounted presenters. With `TD_PRESENTATION_CAPTURE_DIR` and `--visible`, captures actual battle controllers at asserted 1280×720 and 1024×768 canvas sizes and checks usable palette/focus/scroll behavior. |
| `waves` | [verify_td_wave_flow.gd](../../../tools/verify_td_wave_flow.gd): tier lengths, first-Icon purchase guard and independent 100/150/200/250 purchases, overlapping survivors and rewards, old-wave kill prices, finite termination and Endless beyond wave 100 |
| `season_build` | The season fixture with `--seasons=s25`: missing Season 26 resources cannot expose its maps, opponents, rewards or tab. |
| `seasons` | [verify_td_seasons.gd](../../../tools/verify_td_seasons.gd): all ten Redfang opponent decks/eight Special payloads, wave 68/69 production signals, practice exclusion, season-owned counters, live Shop/loadouts/spoils, poster alignment, profile switching and process restart. `TD_SEASON_CAPTURE_DIR` enables rendered season captures. |
| `specials` | [verify_td_specials.gd](../../../tools/verify_td_specials.gd): all 48 authored S25 Specials, committed effect assertions, unlock/cooldown boundaries, circle targets, falloff/types, duration/economy, utilities and kill attribution |
| `roster` | [verify_td_roster.gd](../../../tools/verify_td_roster.gd): separate four/four limits, ownership/season/class eligibility, persistence, migration reserves, shared roster compatibility and open-editor profile switching |
| `named_decks` | [verify_td_named_decks.gd](../../../tools/verify_td_named_decks.gd): legacy migration and reserves, named save/select/delete, atomic failures, TCG-independent portraits, actual builder controls and profile isolation |
| `named_decks_restart` | Separate writer/reader processes verify named compositions, active selection, portraits, reserves and profile isolation after restart |
| `progress` | [verify_td_progress.gd](../../../tools/verify_td_progress.gd): real profile creation/switch/deletion, terminal/run idempotence, mode/content qualification, Endless record persistence/history migration, atomic write failure, corrupt-file preservation, legacy/foreign/stale slot input and achievement thresholds, retired roster entry, Special-unlock/forfeit exclusion and exactly-once early-dispatch counters |
| `progress_restart` | [writer](../../../tools/verify_td_progress_restart_write.tscn) then [reader](../../../tools/verify_td_progress_restart_read.tscn): roster, stars, rarity wins, per-commander records, achievement unlocks and profile isolation across process restart |
| `ui` | [verify_td_ui.gd](../../../tools/verify_td_ui.gd): map validation/dirty-document protection, actual resource writes/failure, palette/field selection, Recall interaction, visible tower actions, bounded preview, keyboard Campaign activation, custom-map separation and shared header resizing |
| `campaign` | [verify_td_campaign.gd](../../../tools/verify_td_campaign.gd): actual TCG/TD bounty portraits, four finite tiers plus Endless, qualified locks/stars, profile-bar deck access, Quick Play map thumbnails/enemy portraits, profile changes, keyboard activation and responsive focus/scrolling. Set `TD_BOUNTY_CAPTURE_DIR` during a rendered isolated-profile run to capture the production screens. |
| `battle` | [verify_td_battle.gd](../../../tools/verify_td_battle.gd): actual battle scene settlement before overlay, win/loss Retry, forfeit, failed-save recovery, Quick Play exclusion minimum-Icon launch guard, menu-launched Harbor settlement with developer tools visible, Space dispatch, 1–4 input isolation, cooldown portraits, and the TD-context Particle Editor's Icon-only catalogue/tower-square preview |
| `parse` | [verify_scripts_parse.tscn](../../../tools/verify_scripts_parse.tscn): project-wide GDScript loadability |

Fixtures use production owners and small controlled scenarios. The Special sweep proves an exercised outcome for each registered card; it does not exhaust every combination of buffs, simultaneous effects, authored maps or mod content.

## Stance implementation evidence — 2026-11-16

The [stance report](../../audit/2026-11-16-td-stances.md) records the full-roster contracts,
rendered contexts, campaign comparisons, failed strategies and verification limitations.

## Foundation adoption evidence — 2026-11-13

The [ADR 0192 adoption](../../architecture/decisions/0192-td-shared-presentation-adoption.md)
was checked from the accepted `e6b05cf5` baseline with pinned
`4.7.2.stable.official.ed1daf0bf`. Nine isolated selectors passed: `presentation`,
`combat`, `specials`, `battle`, `range`, `waves`, `progress`, `progress_restart`
and `parse` (1,340 scripts, zero failures). Every process exited zero, emitted
its completion marker and had no engine/script errors; source drift was empty.

Mounted High/decorated and Off/suppressed runs matched 26 ordered authoritative
events and eight complete mutable TD state boundaries, including owned RNG,
private wave timing, Special zones/buffs, cooldowns, reward fractions and economy.
Normalization removes only named cosmetic fields and uses stable definition IDs
and deterministic object-reference ordinals. The compared trace/state SHA256 was
`bb2b5f7071d9f8393a658eed44d5496c48e129a64f653cd3e5e1827a60f82e62`.

A separate compatibility-rendered/Dummy-audio run passed the same focused
presentation fixture. Six whole-screen captures use actual 1280×720 and 1024×768
SubViewports containing the production battle controller, avoiding desktop window
stretch/clipping. They cover High, Off and the touch-scrolled sidebar bottom.
The ordinary owned Trashfighters four-Icon/four-Special roster and Harbor's normal
100 Essence exercise keyboard deployment, visible portrait dimensions, focus
following to the last card and Start Wave, and the shipped shared touch-scroll
owner through simulated input. Touch drags beginning on a card route to the outer
HUD and do not spend Essence or select a card. This caught and fixed the baseline
zero-height nested-scroll palette. Controlled stationary targets and frozen visual
time isolate tracer readability; they do not establish Campaign viability.

The final headless and rendered executable source manifests match. Results, logs,
source hashes and captures are retained under the task workspace's
`downstream-foundation/evidence/iconstd-{final,rendered,captures}`. These are Linux
source/desktop simulations, not physical touch/controller/audio, device lifecycle,
exported-runtime or performance acceptance. Existing narrow portrait captions
retain their prior ellipsis behavior.

## Performance and release limits

`--checks hover_work` measures 500 pinned preview refreshes with 400 live creeps, and checks that
the winning pin avoids redundant whole-field hit tests while live HP, unpinning, removal and hit
tie-breaking remain correct. Timing is diagnostic CPU work on the running machine, not an FPS or
GPU/device acceptance target. Unpinned hover still queries each frame so moving creeps are never
hidden behind a stale cursor cache.

[bench_icons_td_engine.gd](../../../tools/bench_icons_td_engine.gd) measures the real engine's update path with a fixed four-Icon layout and generated wave-40 payload on the Endless map, bounded to that one benchmark wave. It supplies benchmark-only base HP and Essence, excludes UI/persistence/audio, and is not evidence that a normal player can clear the campaign.

Campaign viability needs separate full-run evidence with actual starting resources, four/four loadouts, placement/casting choices and no fixture advantages. Treat a failed tactical probe as evidence about that strategy, not proof that the map is impossible. Headless UI contracts do not replace rendered inspection at representative sizes, and desktop screenshots do not certify touch hardware, browser or exported-device behavior. Report the device/build, resolution and tested interaction when making those claims.

[run_td_balance_probe.py](../../../tools/run_td_balance_probe.py) runs [the campaign probe](../../../tools/probe_td_campaign_balance.gd) through the same disposable-profile and strict-log runner:

```sh
python3 tools/run_td_balance_probe.py --timeout 900 --output /tmp/td-balance
python3 tools/run_td_balance_probe.py --maps 1 --seeds 1729,2027,3301 --cohorts imperial_legion,mixed_rare --output /tmp/td-balance-focused
python3 tools/run_td_balance_probe.py --maps 1 --seeds 1729 --cohorts prior_optimal --opponents il_empress_rachel,il_blademaster_rio --output /tmp/td-balance-opponents
```

The default uses the library maps' ordinary faction pools. Supply `--opponents` with catalogue Icon IDs to exercise the new Campaign decks; every selected map/seed/loadout is run against each selected opponent. The default is 120 full attempts: six authored starter loadouts, one mixed Rare loadout and one strong spell loadout, across four finite maps plus Endless and three fixed seeds. Starter loadouts use their four Icons and up to four distinct authored Specials. Placement chooses coverage, prioritizes an available offensive opener and positions healers near the base; casting buys reusable Specials after the Icon layout is complete (or HP is low) and uses a fixed, inspectable heuristic. This baseline waits for wave clears instead of using early dispatch. Output records placements, starting-wave checkpoints at 10/20/30/31/33/36/40/50/60/80/100, terminal wave, leaks, kills and HP. No starting Essence, HP, XP or damage is injected. Completion means the attempts ran without errors; it does not require every strategy to win or establish that all loadouts are balanced.

The stance-aware probe also accepts `--policies attack,defense,wave,tactical`, `--seasons 25,26`,
`--cohorts roster` and `--early-dispatch`. The `roster` cohort partitions every eligible Icon into
four-Icon groups (the final group may be smaller), with the same four supported S25 Specials.
`redfang` uses four owned-in-starter Redfang Icons and four Redfang Specials. These diagnostic
loadouts assume ownership/unlock eligibility; the probe does not grant a collection or alter starting
combat resources. All policies retain the same attack-coverage-based placement heuristic, so an
always-defense loss does not establish that defense-aware placement cannot work.

```sh
python3 tools/run_td_balance_probe.py --godot /path/to/godot --maps 1,4 --seeds 1729,2027,3301 --cohorts mixed_rare --policies attack,tactical --output /tmp/td-stance-balance
python3 tools/run_td_balance_probe.py --godot /path/to/godot --maps 1 --cohorts roster --policies attack,tactical --output /tmp/td-stance-roster
TD_STANCE_ROSTER_PATH=/tmp/td-profiles.json python3 tools/run_td_contract_checks.py --godot /path/to/godot --checks stances --output /tmp/td-stance-contract
TD_STANCE_CAPTURE_DIR=/tmp/td-captures python3 tools/run_td_contract_checks.py --godot /path/to/godot --checks stance_ui --visible --output /tmp/td-stance-ui
```

Tactical policy reads live range, durability, resistance, healing need and nearby allies. It uses a
simple direct-damage estimate and allows at most four mid-wave switches across the whole board;
it does not optimize future DoT, dodge, placement or Special selection. Wave policy changes roles
at a wave boundary, favoring melee/ranged defense on Icon waves. The output includes seed/policy,
stance seconds, switches, maximum mid-wave switches, resolved hit damage, triangle interruption
seconds and per-tower XP/levels/kills. `base_hp_gained` counts positive base HP changes, including
healing and temporary buffers; it is not a pure healing metric. Hit damage excludes separate DoT
and passive pool clamps. Report these limits when interpreting comparisons.

The cross-game `runtime_work_budget` selector in `tools/run_tcg_contract_checks.py` checks retained
TD fixed-step time and identical ordered state under a one-microsecond test budget. Mobile defaults
to 2 ms / 24 steps per update; desktop keeps the existing 240-step cap. Both retain pending time.
Stable in-place enemy cleanup also supplies living-wave counts to reward collection without a
second scan; direct reward checks still count fresh state. `--measure-mini-games` enables bounded
CPU diagnostic samples via `RuntimeWorkMetrics`, including TD steps and pending seconds.

Wave expansion validates aggregate bounds before allocation and rejects invalid dispatch without
advancing the director. Trusted zero-spawn precursor waves remain supported for engine fixtures;
editor/import validators separately require positive authored spawn counts.
