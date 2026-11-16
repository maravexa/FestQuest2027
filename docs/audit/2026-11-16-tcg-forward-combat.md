# TCG line of sight and forward orders — 2026-11-16

The gameplay implementation is in Xena's normal main checkout. It preserves card IDs,
profile paths, ordinary attack verbs and other games' adapters. The durable rule and
interpretation owner is [ADR 0203](../architecture/decisions/0203-tcg-line-of-sight-and-orders.md);
[current combat](../games/icons-tcg/turns-and-combat.md) is the player-facing contract.

Momentum now carries a landed primary hit through an ordinary survivor, straight back
one rank. This is an explicit interpretation of the requested surviving-Recruit cancel,
not a separately confirmed clarification. A formed surviving Recruit stops the carry;
its death allows it. Formation is captured before Splash/reactions and resampled on the
next attack. Forest Stampede's flat wave settles before ready friendly Beast bonus
strikes. Rachel's self-confirmed ATTACK Command orders ready friendly creatures,
including herself. Children attack once in column, without consuming/resetting their
normal allowance or recursively commanding; empty columns do nothing.

## Local verification

Pinned Godot 4.7.2, disposable profiles, no hosted CI. The final resumed batches all
reported stable watched sources and passed. Raw results and commands are retained in
[the results record](2026-11-16-tcg-forward-combat-results.json), with persistent copies
under `/home/mara/Documents/Codex/2026-11-16/task/tcg-balance-evidence/forward/`.

- `forward_combat`: 53 cases, including both-seat diagonal/boundary/cover geometry,
  survival/death/formation timing, repeated paid Stampedes and spent actors, no recursive
  multi-Rachel orders, counters killing queued actors, bonus budgets, public-view defaults,
  real installed-card checkpoint/full-state/RNG continuation and primitive order events.
- `rules`, `area33` (133 cases), `actions_rng`, `s25_balance`, `lessons`,
  `tcg_match_checkpoint`, `tcg_save_transport`, `tcg_turn_checkpoint_policy`,
  `specialized_action_transport`, `grave_action_transport`,
  `tcg_recovery_compatibility`, `gameplay_device_actions`, `environments`: passed.
- TD `parse` checked 1,392 scripts with zero failures. TD `combat`, `specials`, `waves`
  passed. Shared raw Stampede profile retains TD's previous stance effect; TCG overrides
  it. The user-authored SP/resistance/Momentum Cancel mod/core round trip passed, and
  the shared TD consumer retained its independent damage behavior.
- Sealed Elements `elements_s25_runtime`, inventory, match and four-process restart
  passed in the shared batch. Its frozen native program retains its old Momentum rules;
  the development-native source comparison fixture now explicitly distinguishes them.
- `forward_rendered --visible`: 13 assertions, 15 whole-screen captures at 1280×720,
  1920×1080, 1024×600, 1024×768 and supplemental 600×900. Reviewed landscape captures
  show the clear diagonal and Command/Stampede lanes with accessible end-turn controls.
  The controller self-confirm gesture executed exactly one order. Preview/layout queries
  consumed no gameplay RNG. Portrait remains cramped and unsupported. These are Linux
  rendering and simulated-input results, not physical touch/controller acceptance.
- Documentation verification and the Testing Editor catalogue check passed (239 selectors).

The first development fixtures had stale Stampede/center Momentum assertions and an
unregistered synthetic card sent through public decoding; these were corrected and the
final checks above passed. An earlier headless AoE run emitted a dummy-renderer shutdown
texture error; the visible AoE run passed. No claim is made that unrelated baseline TD
roster/ParticleEditor/session-scheduler issues from the prior round were fixed.

## Final AI follow-up and simulation

An additional actual AI reproduction found a negative Command value falling through into
ordinary self-target scoring: the order healed an opposing creature from 1 to 22 HP.
Commit `e9d76e34` holds unavailable/non-positive Commands without that fallback. The same
reproduction now issues zero orders and leaves the enemy at 1 HP. The expanded suite has
55 passing cases; `actions_rng`, `rules`, `s25_balance` and the 1,392-script parser passed again.
The earlier gameplay/UI commit is `d32a0d6e`; the normal main checkout contains both.

A fixed-seed (20250), tier-four 26-deck grid completed 13,520 matches across 676 ordered
cells at 20 games each before the final AI guard. All eight named Icon mirrors completed
3,200 games, with deck legality/completion/seat-bias selftests passing. The final guard only
changes canonical Rachel AI handling. All 147 ordered cells involving any of the three
Rachel-containing decks were rerun on `e9d76e34` (2,940 games), plus Rachel's 400-game mirror
selftest. All artifacts passed checksum/provenance/coverage verification; no retries were used.
119 rerun cells changed in at least wins, mean turns or final HP. This is not 119 changed win rates.

The final composite retains 529 unaffected cells (10,580 games) and substitutes all 147
rerun cells. It is explicitly a composite, not a fresh final-commit full-grid claim. It has
zero timeouts, 26.28 mean turns and 49.89% first-seat wins. The matrix below equally weights
deck-pair samples within each faction pair; diagonal faction mirrors are omitted.

| Faction | Bards | Gourmet | Imperial | Mages | Shadow | Trashfighters |
| --- | --- | --- | --- | --- | --- | --- |
| Bards | — | 66.39% | 51.39% | 47.02% | 70.42% | 41.11% |
| Gourmet | 33.61% | — | 34.58% | 46.07% | 52.5% | 31.67% |
| Imperial | 48.61% | 65.42% | — | 59.17% | 67.08% | 61.25% |
| Mages | 52.98% | 53.93% | 40.83% | — | 37.95% | 37.62% |
| Shadow | 29.58% | 47.5% | 32.92% | 62.05% | — | 44.38% |
| Trashfighters | 58.89% | 68.33% | 38.75% | 62.38% | 55.62% | — |

Each named deck has 1,000 non-mirror games against the field in the composite: Rio 77.2%,
Charlie 66.7%, Rachel 57.9%, Ram 49.6%, Mik 49.5%, Squatch 45.6%, Misha 43.4%, Mara 41.6%.
These single-seed, 20-game-cell samples are smoke evidence, not balance acceptance or a
causal estimate against the prior 60-game-cell round. Rio/Charlie strength, Mara/Gourmet
weakness and intended RPS gaps remain; this mechanics pass did not silently retune their stats.

## Playable build and validation boundaries

The current playable Linux candidate is
`/home/mara/Documents/Codex/2026-11-16/task/s25-forward-final-linux/play-balance.sh`.
Its binary SHA-256 is `3b02980de73984234b9618ea7b1abb1f45d324760052ac3a652563e84775d51a`.
It uses the existing separate persistent balance profile and seeds the export's distinct
application-data directory only if absent. A fresh owned smoke profile contained nine decks
(eight named plus the starter), with Ram active. Existing saved/custom decks remain intact.
The normal source launcher is `tools/play_s25_balance.sh`; Mara can also reload her normal
Godot editor directly on main. No push or hosted CI was used.

The final production-template diagnostic passed all 55 combat cases, including real-card
checkpoint/full-state/RNG continuation. It was built separately from the playable executable;
private diagnostic scenes/scripts/UID files were removed from staging and the normal main
scene restored. The visible normal-menu smoke exited cleanly with Dummy audio. One combined
headless launcher run logged four leaked instances and two resources still in use at shutdown;
separate preparation and direct verbose executable runs were clean. That intermittent shutdown
diagnostic is retained as unresolved, rather than claimed fixed. Linux export's ADB-daemon
connection message did not fail export and does not establish Android acceptance.

Physical Android, actual touch/controller and exhaustive balance acceptance remain separate.
The development-only Elements native selector was not run with a newly built development
artifact; production sealed runtime checks above are the available native evidence. Active match
recovery remains bound to its source/rules identity contract; this change does not promise
migration of an older in-progress match to different combat rules. Normal profiles were not rewritten.

Live disk checks found 83 GiB available before export and 81 GiB afterward, with 7 GiB on /tmp.
No unrelated data or processes were removed. Complete manifests, raw compressed shards,
source/packaged logs, screenshots, the AI before/after reproduction and checksums are retained
under the evidence directory above.
