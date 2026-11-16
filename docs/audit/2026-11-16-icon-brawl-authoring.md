# Icon Brawl commit and fighter authoring — 2026-11-16

## Committed and pushed

Mara approved committing/pushing the working selection/balance slice, followed by the remaining
fighter work. Commit `9ac2d5ee70747a57e70b145e42b5bc953c0a58e0` was pushed to `main` using
`git@github.com:maravexa/FestQuest2027.git`; `git ls-remote` confirmed that exact remote SHA.
The 22-file commit contains IconBrawl, its control binding/regression, and only its runner/catalogue
entries. Uncommitted owned-overlay and other game work was preserved. Verification against an
exact staged source snapshot with the original shared UI passed before commit:

- `/tmp/ib-commit-evidence/contracts/results.json`: slice, arena/brawl runtime, rebinding.
- `/tmp/ib-commit-evidence/rendered2/results.json`: production selection/match/result flow.

No hosted CI was used. No export/deployment was performed.

## New local work

The subsequent archetype/editor implementation is uncommitted. It adds four complete archetypes,
18 contextual move slots, bounded passives/tuning, projectile/pulse/dash/recovery behavior,
scene-owned shared particle/sound presentation, per-profile plain-JSON persistence, paged editor,
import/export, draft testing and saved variants in match setup. Details and contracts are in
`docs/games/icon-brawl/README.md`. This batch changes Brawl and its existing fixtures, without
modifying shared UI, TCG, autoload or runner implementations. Parallel Empire/IconsMini/TD and
owned-overlay changes remain outside this batch.

## Evidence

Pinned Godot 4.7.2, disposable XDG profiles:

- `/tmp/ib-archetypes/final-contracts/results.json`: Brawl slice (44 + 411 + 118 assertions),
  arena/brawl runtime, rebinding, particle runtime quality and ability-hit audio passed.
- `/tmp/ib-archetypes/review-contracts/results.json`: expanded 127 fighter assertions, central
  projectile resolution, arena/brawl runtime and particle quality passed.
- `/tmp/ib-archetypes/accepted-contracts/results.json`: 44 + 411 + 127 assertions passed after
  projectile first-segment/HUD layering review.
- `/tmp/ib-archetypes/accepted-render/results.json`: editor, saved variants and paging passed.
- `/tmp/ib-archetypes/final-authoring/results.json`: final small context selectors, complete
  authoring/runtime and rendered flow verification.
- `/tmp/ib-archetypes/final-parse.log`: whole-project parse check.
- `/tmp/ib-verification/rendered/`: 20 captures, including all four editor pages at three screen
  sizes, the production setup/HUD/pause/results, draft Training and authored particle presentation.

The fighter assertions cover valid complete presets, incompatible/malformed/nonfinite input,
profile saves/reloads, duplicate import IDs, corrupt-file preservation, last-good backup,
profile isolation, detached definitions, one-time configuration, actual projectile contact,
projectile workload cap, authored pulse re-arming, heavy weight/mobility, editor pages/testing,
particle-Off allocation and shared emitter/lightning companions, and bounded save pages.

The two-finger cases were requested as proposed acceptance tests. No pre-existing touch defect
was assumed. Synthetic InputEventScreenTouch ownership checks pass for movement + attack,
either release order, either cancellation, pause reset, focus interruption and teardown.

## Remaining acceptance

Physical touch/Android Back/app switching, real USB/Bluetooth controllers and disconnect/reconnect,
audio listening, extensive matchup balance and 15–20-minute mobile thermal/frame-time runs have
not been performed. These remain the device-dependent part of phase 4. The desktop fixture used
OpenGL Compatibility on an AMD RX 6700 XT with Dummy audio; it does not certify phone performance.
Local versus/online are separate optional future work, with no rollback/determinism claim.

Plain JSON backup recovery currently requires restoring the profile's `.bak` file; there is no
automatic recovery UI. Visual tint applies to supported standard materials; the source Icon's
existing character/cosmetics pipeline remains authoritative. Timing remains seconds-based on the
existing physics clock. Custom builds are practice and are not presented as competitively balanced.

Final verification confirmed `final-authoring/results.json` passes both the expanded slice and
rendered authoring flow with zero strict errors. After the final toolbar label-width correction,
`toolbar-render/results.json` also passes. The final parser reports 1,381 scripts and zero failures.
`git diff --check` passes; catalogue validation reports 232 selectors (including the parallel UI
workstream's additions). The Git index is empty. Commit/push remains limited to `9ac2d5ee`; the
subsequent authoring work is left locally reviewable and uncommitted.
