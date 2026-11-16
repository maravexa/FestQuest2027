# Icon Brawl phases 0–1 — 2026-11-16

## Scope and baseline

Implemented on HEAD `9fdac58a3a4a9e260713541630eb722afb2c6edd` with the pre-existing
owned-overlay/UI changes present. Those changes were preserved. This batch does not own
main-menu Help removal or the Empire/IconsMini/TD workstream. No commit, export, deployment,
hosted CI or personal-profile test was performed.

The original foundation already supported three timed moves, zone-scaled knockback,
shields, dodges, immediate grabs/throws, DI, ledges, techs, AI and scoped particle quality.
The new regression fixture exercises actual fighters/resolver with synthetic cards. Combat
remains seconds-based at the existing 60 Hz physics rate; neither rollback determinism nor
new authored move families is introduced.

## Delivered

- Owned-roster fighter/opponent selection, AI difficulty, Standard/Quick/Training rules.
- Physics-tick KO batching; timeout stock/damage tiebreak; exact ties grant no victory.
  Existing boolean progression records no-victory outcomes as losses, including exact ties.
- Separated respawn positions and 1.5-second protection, ended by offense.
- Independent Jump and Aim Up; hit-stop action/jump buffering, live binding prompts,
  pad disconnect pause, preserved shared rebind/deadzone and modal-reset contracts.
- Scene-owned shared audio/music, owner cleanup; corrected debug-FX timeout ownership
  so leaving a match before a marker timeout cannot invoke a freed lambda capture.
- Training dummy toggle, reset/refill, foe damage controls, active hitboxes/timing.
- Fresh-receipt rematches after successful settlement.
- Eight-button landscape touch trial with movement/aim independent of jump, readable
  labels and HUD clearance. No new shared touch behavior was imposed on other games.

## Local evidence

Pinned engine: `4.7.2.stable.official.ed1daf0bf`. All profiles were disposable XDG directories.

- `/tmp/ib-verification/final-contracts/results.json`: focused combat slice (44 assertions),
  existing arena/brawl runtime, rebinding, gameplay device actions, particle runtime quality,
  pause lifecycle and ability-hit audio.
- `/tmp/ib-verification/final-render/results.json`: production setup at 960×540, 1280×720,
  1024×768; actual match/training, simulated touch, pause, practice settlement, fresh-run
  rematch and synthetic controller disconnect. Six screenshots under
  `/tmp/ib-verification/rendered/`; reviewed setup, training/touch and pause images.
- `/tmp/ib-verification/parse.log`: 1,370 scripts checked; zero failures.
- `python3 tools/ui_test_catalog.py --check`: 231 selectors.
- `git diff --check`: clean.

Earlier iterations exposed fixture shutdown/cache cleanup issues and a stale test asserting
that Jump must also aim up. The final fixtures clean up their own model templates, preserve
strict error detection and assert independent intent. Existing source-card UID/pendant warnings
remain; they did not produce strict test errors.

## Acceptance remaining

No physical USB/Bluetooth controller, Android touch/Back/app-switch run, audio listening
session or mobile thermal benchmark was performed. The rendered run used desktop OpenGL
Compatibility on an AMD RX 6700 XT with Dummy audio. Synthetic input and desktop captures do
not establish phone ergonomics, latency, controller mapping coverage or sustained mobile fps.
The target remains sustained 60 fps on agreed supported devices; 15–20-minute device sessions
and input playtesting are required before calling mobile/controller acceptance complete.

Archetype data, fighter editor, new move families, local versus and online play remain deferred.
