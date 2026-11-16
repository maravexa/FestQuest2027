# IconsTD stance implementation and evidence — 2026-11-16

## Scope and implemented contract

Implemented on Xena `main` after Mara approved the stance plan. The live contract is
[stances.md](../games/icons-td/stances.md); executable tuning belongs to
[tower_defense_constants.gd](../../autoloads/constants/tower_defense_constants.gd).
No shared card resources, TCG combat rules, map/wave budgets, tower prices or XP awards were changed.
The shared Constants facade only re-exports eight new TD tuning values.

Both stances fire. Attack retains coverage and spell splash. Defense has 65% range,
class-specific offensive conversion, a cadence floor relative to attack, and local benefits:
reliable melee interruption, ranged execution, or spell focus. Switching is free with a
2-simulation-second lock and preserved firing progress. Healing and active-slot Lifesteal retain
their recipient/ownership rules. Melee recovery, Mech immunity, shields, typed defenses, crowded
waves and lost reach supply counterplay. Inspection presents resolved TD profiles, both placement
ranges and the switch lock; unsupported printed keywords and personal tower shield are omitted.

Representative level-one outcomes: Fire Mage Mik deals 6 primary + 3 secondary in attack, or 8 to
one target in defense; Imperial Trebuchet has 9 attack / 8 defense damage before its crit/execution
multipliers; Heal Mage Misha's opposite offensive reference stays at 3 rather than inheriting a
healing multiplier. One-point spell conversion rounds to 2, an intentional breakpoint under the
approved formula. Fast melee defense is capped at 1.25 times the current attack interval.

A rendered check exposed a pre-existing focus-loss race while a battle was entering the tree.
The TD controller now freezes immediately and defers mounting its pause overlay. No shared pause
owner changed. The existing battle fixture's stale Particle Editor button lookup was updated to
use the current unified Editor menu.

## Local verification

Pinned engine: `4.7.2.stable.official.ed1daf0bf`. Each behavior runner uses disposable profiles.
Commands, source manifests, strict result records and logs are retained in the task workspace:
`/home/mara/Documents/Codex/2026-11-16/task-2/td-stance-evidence`.

- `final-focused`: strict PASS, zero source drift. All 77 eligible shipped Icons (47 melee,
  6 ranged, 24 spell), 616 profiles across levels 1–4 and both stances. Every Icon has an exercised
  attack coverage advantage and a measured local defense advantage. These are controlled scenarios,
  not proof that every loadout can win a campaign.
- The stance fixture also checks element-specific buff isolation, level/rounding/expiry,
  HEAL exclusions, timed interruption across element-tick phases, recovery shared across four
  sources, Mech immunity, independent Special stun/Frost, execution threshold and shield/overshield,
  crit ordering, splash exclusion, dodge/resistance, Sanguine, cooldown/lock/pause/terminal guards,
  support lifetime, Recall/sacrifice/Regrowth state retention, and 30/60/144 Hz schedules.
- `rendered-third`: strict PASS, zero source drift. Thirty-two whole-battle captures cover
  Arty, Trebuchet, Mik and Liz at 1280×720, 1920×1080, 1024×600 and 1024×768 with ordinary and
  25%-enlarged glyphs. Actual normal-cost placement, pinned inspection, visible stance action/lock,
  bounded scrolling, pause and cancel are exercised. Captures use production SubViewports.
- `shared-compatibility`: strict PASS for `runtime_work_budget` and `gameplay_device_actions`,
  zero source drift. Presentation checks also compare authoritative state/RNG with effects enabled
  and suppressed.
- `stable-regression`: strict PASS, zero source drift, for `range`, `combat`, `specials`,
  `seasons`, `ui`, `battle`, `presentation`, `waves`, `progress` and project-wide `parse`.
- `confirmation-balance`: strict PASS, zero source drift. All eight mixed-roster attempts
  across Harbor/Inner Keep, both seasons and attack/tactical policies won. The S25 Inner Keep
  pair reproduced one attack-policy leak versus zero tactical leaks; all other attempts had zero.
- `python3 tools/verify_tcg_docs.py` passed (28 files, zero issues). A separate relative-link
  check covered all six TD documentation pages plus this report with zero missing targets.
  `python3 tools/ui_test_catalog.py --check` passed; the generated catalogue includes both new
  TD selectors and preserves concurrent other-game entries. Scoped `git diff --check` passed.

Initial failures were retained: the new utility test initially tried changing a loadout after
placement; it now sets up the approved loadout before placement and starts an active wave. Earlier
rendered runs found the focus-loss race, then fixture focus contention from other desktop windows;
the final fixture resumes through the real pause overlay before scripted actions. No failed run is
counted as a clean pass. The rendered run predates two comment-only corrections in `td_tower.gd`;
its TD executable behavior matches the final headless checks.

## Campaign probes and tuning

The probe uses ordinary starting HP/Essence, production purchase/cast/switch actions, explicit seeds
and at most four mid-wave tactical switches across the whole board. Ownership/unlocks are assumed
for diagnostic loadouts. Placement remains the same attack-coverage heuristic for all policies.
The tactical heuristic was refined to retain useful Lifesteal, avoid spending control on easy kills,
require an ally for melee holding, and estimate direct damage through the target's typed defenses.
No campaign-wide stat boost was used to force a win.

| Evidence set | Attempts and result | Strict source status |
| --- | --- | --- |
| Before-change baseline, S25 Harbor/Inner Keep, seed 1729 | 5/6 wins; Imperial starter loses at wave 56; mixed Inner Keep leaks once | PASS |
| Whole-roster Harbor partitions, 20 loadouts, attack/tactical, seed 1729 | 32/40 wins, 16/20 per policy; outcomes include high-leak healing wins | Diagnostic: concurrent Arena/Brawl source drift |
| S26 mixed and strong-spell loadouts, Harbor/Inner Keep, three seeds, attack/tactical | 24/24 wins; one tactical Harbor attempt leaks once | Diagnostic: concurrent Arena/Brawl source drift |
| S25 Market Row/Guild Gate, Imperial/mixed, three seeds, attack/tactical | 15/24 wins; tactical is not uniformly better for the Imperial starter | Diagnostic: concurrent Arena/Brawl source drift |
| S25 Inner Keep, three loadouts, seed 1729, attack/tactical | 4/6 wins; mixed improves from one leak to zero; Imperial still loses at wave 56 | Diagnostic: concurrent Arena/Brawl source drift |
| S26 Redfang-only, Harbor/Inner Keep, three seeds, refined tactical policy | 0/6 wins; Harbor reaches waves 15/15/16, Inner Keep 17/18/30 | PASS |
| Aggressive overlapping dispatch, S25 Harbor mixed, three seeds, attack/tactical | 0/6 wins; failure at waves 20–22 | PASS |
| Mech/Trebuchet, Rotborn/Taylor and Mara commander probes, Harbor mixed, attack/tactical | 6/6 wins, zero leaks | Diagnostic: concurrent Brawl source drift |
| Endless strong-spell loadout, both seasons, seed 1729, attack/tactical | Both policies reach wave 69 in S25 and 74 in S26; all eventually lose, as expected for Endless | Diagnostic: concurrent Brawl source drift |

The final eight-attempt confirmation was clean and reproduced the mixed-roster comparison above.
A final probe-only correction keeps Redfang opt-in, preserving the original default 120-attempt matrix.
`probe-compatibility` then passed cleanly for an explicit Redfang attempt, reproducing its Harbor
wave-15 loss. The evidence bundle retains 155 attempts including baseline and intermediate policies.

The original pilot also exercised always-defense and wave-boundary policies. On Harbor, the mixed
loadout failed at wave 16 when always defending; the strong-spell loadout won with 198 leaks and only
one star. Always-defense with attack-oriented placement is not a recommended strategy. Healing cannot
restore a three-star result after leaks. Wave/tactical policies did not create a universal improvement.

`campaign-results.json` preserves each attempt, including seeds, placements, checkpoints, stance
seconds, switches, interruption seconds, resolved damage and tower progression. Positive base-HP
changes include temporary buffers, not just healing. Hit damage excludes later DoT and passive HP
clamps. Concurrent-source runs completed without engine/assertion errors but are explicitly not
strict whole-repository passes. Their unrelated drift lists remain in the raw result records.

## Limits and remaining playtest work

Every shipped Icon has tested reasons to use both stances; that does not establish equal usage,
equal power, or successful campaigns for all compositions. The Redfang-only result and weaker
Imperial results remain visible balance limitations. Future tuning should separate roster synergy,
placement and Special selection from raw stance coefficients. The tested policy estimates direct
shots, not future DoT/dodge/control combinations or optimal human decisions.

Healing/control still earn no new XP. Frost freeze and Special stun can combine with interruption;
the recovery guarantee only prevents triangle-stun locking. Storm and Hex retain their existing TD
limitations, and unsupported tower keywords remain out of scope. Modded/future cards are not an
exhaustive acceptance set.

These are Linux source checks, scripted input and rendered layout simulations. They do not certify
physical touch/controller behavior, audio, handheld text settings, exports, device lifecycle or GPU
performance. Enlarged glyph captures are layout stress, not physical-device accessibility acceptance.
No hosted CI or exports ran. Local staging and commit were authorized after the Arena/Brawl commits completed;
no push is authorized from this TD chat.
