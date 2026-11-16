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

## Remaining validation boundaries

Fresh full-field simulations and optional stripped Linux export are recorded in a follow-up
to this evidence. Existing weather executables predate this gameplay pass. Physical Android,
actual touch/controller and exhaustive balance acceptance remain separate. The development-only
Elements native selector was not run with a newly built development artifact; production sealed
runtime checks above are the available native evidence. Active match recovery remains bound to
its existing source/rules identity contract; this change does not promise migration of an older
in-progress match to different combat rules. Saved decks and normal profile files were not rewritten.

The live pre-export disk check on resumption found 83 GiB available on the repository
filesystem and 7 GiB on /tmp. No unrelated data or processes were removed.
