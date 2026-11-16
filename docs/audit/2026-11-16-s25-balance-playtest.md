# S25 balance implementation and Xena playtest evidence

Date: 2026-11-16. Baseline: `feedab80f585e03d3acf92ab31513f9998bf2bc2`.

## Status and launch

The experimental source playtest is ready on Xena. Run `tools/play_s25_balance.sh`
from the repository root. It checks pinned Godot 4.7.2 and prepares a separate
persistent test profile with the eight named decks, ten copies of S25 cards, and
unlocked campaign tiers. Quick Play has independent player/AI deck selectors;
choose the named decks there. Campaign samples factions uniformly before decks.
Normal profiles are not copied, overwritten or upgraded by this launcher.

This is a playable balance experiment, not a balanced release. Rio and
Trashfighters Fury remain too strong; Ram and Mara remain weak. Human input is
needed before certifying the proposed matchup and control-duration thresholds.
The [current playtest contract](../games/icons-tcg/balance-playtest.md) owns rules,
compatibility and exact launch details; [ADR 0200](../architecture/decisions/0200-s25-authored-balance.md)
records the decisions. The [numeric results](2026-11-16-s25-balance-results.json)
include the measured faction matrices and deck aggregates.

## Implementation

All 197 S25 resources carry authored 1–5 SP prices; zero preserves legacy pricing
for old custom cards and untouched seasons. Positive costs survive the actual
Card Editor form, detached core-resource save/reload, mod JSON save/reopen, actual
ModLoader conversion and match-definition fingerprints. The resistance keyword
and percentage survive those round trips too. No new resistance format was added.

Income remains +3, with unlimited banks. S25 denial shares a one-SP per-refresh
cap, preserving banks and bonus income. Recruit gives at most two SP savings per
owner turn and keeps S25 bodies at one SP minimum. Restless Bones adds its one-SP
surcharge after that price. Successful commits consume savings; queries do not.
Spent budgets survive checkpoints. The economy inspector quotes the applied tax.

Conscription costs two; Blood Ritual grants at most four SP; Necromancy raises
at most three Common bodies and its picker uses the same limit. Mara contributes
at most four Energy Siphon damage; Squatch harvests friendly Skeleton deaths up
to four stored overshield. Generic keywords for other content remain separate.

The forty named rosters cover the eight requested Icons at five campaign tiers.
The original ninety paths remain. Twin drift was reconciled, difficulty became
explicit, and Ruby returned to generated coverage. The separate historical
`giant_skeleton` ID remains available and is explicitly excluded from coverage,
which is 196/197; it was not deleted or merged into `sl_giant_skeleton`.

The first price pass left elite Minions too weak. A second pass strengthened
expensive Minion HP/output, reduced several one-SP attacks, repriced Corsair,
and reduced Giant Skeleton's guaranteed stun. The existing tutorial Wolf ward
was retained; Arty instead received the selected spell ward. Delivery, element
and area footprint remain independent; there is no blanket faction immunity.

The simulator then exposed advanced AI failing to bank for 4–5 SP Icons. Strong
S25 tiers now reserve toward an Icon after establishing a board, commit it before
optional support once affordable, and release savings at 25 HP. Introductory AI,
scripted tutorials and other-season cards retain their old policy. No persistent
AI state or RNG draws were added by the saving query.

## Measured results

All simulations ran locally, with pinned Godot, explicit AI tiers, `--no-mods`
and isolated XDG roots. No hosted CI ran. Each screening cell has only sixty games
per seat order; use the larger aggregates for screening, not precise pair claims.

| Cohort | Games | Result |
|---|---:|---|
| Pre-change eighteen-deck mirrors | 7,200 | Two nominal interval misses; completed outcomes |
| First candidate full grid, tier 2 | 40,560 | Verified 676 ordered cells; extreme cheap-deck dominance |
| First candidate mirrors | 10,400 | One nominal interval miss; automatic duplicate retry stopped |
| Second candidate full grid, tier 2 | 40,560 | Verified 676 ordered cells; seat-one wins 49.86% |
| Second candidate mirrors, disjoint explicit subsets | 10,400 | 25/26 within nominal interval; Mara missed |
| Independent Mara mirror, seed 20251 | 1,600 | 805 wins, 50.31%; self-test passed |
| Named campaign grid, tier 4 with saving | 3,840 | Verified 64 ordered cells; seat-one wins 50.31% |
| Named campaign mirrors, tier 4 | 3,200 | All eight self-test intervals and other gates passed |

There were no incomplete outcomes in the verified screening grids. The completed
runs total 117,760 games; exploratory probes and stopped retry work are excluded.
Mirror validation also exercised legality and the human seat's wait-for-input
regression. Multiple nominal interval misses were investigated rather than hidden.

The second broad screen had median 25 alternating game turns and 90th percentile
40 (about 12–13 and 20 owner turns). Its equal-opponent-faction rates were:
Bards 57.64%, Gourmet 45.81%, Imperial 59.55%, Mages 39.18%, Shadow 40.66%,
Trashfighters 57.16%. This does not meet the proposed 45–55% target for every faction.
The observed rock-paper-scissors matrix is in the JSON; desired counters are not
assumed to exist merely because the cards have selected resistances.

Rio won 79.37% and Trashfighters Fury 77.53% of broad-screen non-mirror games.
Ram was 36.63%, Misha 39.53%, Mara 29.10%. In the separate eight-deck campaign
cohort Rio was 85.83%, Charlie 59.76%, Squatch 56.79%, Rachel 54.05%, Mik 43.33%,
Misha 36.19%, Ram 34.29%, Mara 29.76%. The cohorts differ; these are not a causal
before/after AI comparison.

The named leaders appeared in only 0.7–10.4% of their seat-games in the earlier
screen. In the campaign cohort they were deployed in 37.1–46.7%. This establishes
that the saving policy enables expensive Icons; it does not establish that each
Icon's power is right. No guaranteed leader draw was introduced.

Simulation manifests retain source fingerprints and seeds. The broad second pass
preceded the tier-3/4-only saving policy; the campaign screen includes it. Final
post-simulation changes tightened optional tournament metadata validation, corrected
the economy inspector's capped-tax display, and corrected comments. Focused tests
and a whole-project parser ran afterward; these changes do not alter simulated
combat outcomes. Do not relabel the measured source fingerprints as the final tree.

## Local verification and limits

The final authoring, budget, live denial, AI saving/priority/emergency, named-deck
legality, card canon, rules, tutorial, ordinary/tournament checkpoint restart,
recovery compatibility, area targeting and graveyard admission checks pass.
The whole-project parser passes 1,387 scripts. The Testing Editor catalogue is
current with 235 selectors. Documentation and both campaign generators pass.

Rendered card-editor captures exist at 1440×900, 1024×600 and 600×900. The actual
SP control updates and reopens the edited draft. Desktop/compact layouts were
inspected. The portrait capture is densely scaled; it is not touch acceptance.
The real standalone source menu also completed a bounded Xena smoke launch with
no script/engine errors. Audio used the Dummy driver for the smoke/captures.

IconsTD shares combat definitions but uses its own Essence costs. Its combat,
Special and wave checks pass after the stat changes; the direct custom-card tower
check confirms that changing TCG SP price does not change TD damage. Shared combat
tuning can still change TD difficulty; no claim of rebalanced TD difficulty is made.
Its roster fixture has a setup error, and its battle fixture fails an old Particle
Editor menu assertion. Both reproduce on pre-change source. The TCG session
scheduler fixture also reproduces its scheduling failures and missing
`scheduling_frames` key on pre-change source. These remain open; they were not
silently counted as passes. Ordinary and tournament checkpoint restart checks pass.

The retained Iconic Elements S25 inventory and native match checks pass. Release
source preparation correctly rejects the changed core resource hashes sealed by
its independent S25 catalogue. No artifact was relabeled and no guard was bypassed.
No packaged build, export, deployment, or physical-device acceptance is claimed.

Root disk was checked live: about 90 GiB free; `/tmp` about 7.1 GiB free. Task-owned
baseline staging is about 498 MiB and retained evidence under 200 MiB. No unrelated
data or running application was removed. Only owned test/retry processes were stopped.

## Next experiments and human checks

1. Try Rio/Sword/Royal Guard and Trashfighters Fury first. Compare a one-point
   Guard attack reduction and Scraphopper at two SP against the measured baseline.
2. Play Ram/Mara into skeletons and Imperial formations. Trace whether bank
   pressure, support prices, elemental conversion or lack of finishing damage
   causes losses; test cheaper staves or revised support slots independently.
3. Test Misha against living, Undead and Mech opponents; healing conversion and
   raised-Undead allies must remain visible, deliberate decisions.
4. Record consecutive freeze/stun denial, post-wipe recovery and effective
   resistance under gear. These acceptance metrics are not certified by win rates.
5. Test desktop controller/touch behavior and portrait usability physically.
6. Reconcile or explicitly freeze the independent Iconic Elements S25 source
   mapping before packaging. Keep the old artifact and normal profiles intact.

Evidence is retained on Xena at `/home/mara/Documents/Codex/2026-11-16/task/tcg-balance-evidence`.
The folder contains manifests, compressed match data, logs, baseline failure
reproductions, screenshots, synthetic core/mod round-trip witnesses, and source
patch evidence. Logs/profile trees from real personal data were not copied.
