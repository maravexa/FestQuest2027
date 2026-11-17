# Core achievements and art acceptance — 2026-11-17

Implementation on Xena `main`, following the approved achievement pass. Shared
menu/reward changes remain in `2c2d1993` and `43669589`; Arena work in `e6563c69`
and `290ca088` was preserved. No networking or placeholder campaigns were added.
All checks below ran locally with Godot 4.7.2. Hosted CI remains disabled.

## Delivered behavior

- 80 first-party achievements: Core 10, TCG 38, TD 17, Empire/Arena/Brawl five each.
  All 61 earlier IDs, aliases, unlocked avatars and hidden/mod progress survive.
- Core separates shared collection, tracked gameplay earnings and cross-game wins.
  Impossible variety goals are hidden in products with too few games. Elements
  remains a separate mod category and currency account.
- The new versioned qualified earnings counter starts at zero for historical
  profiles. Explicit positive TCG/TD standard-Doubloon settlement credits commit
  with their wallet receipts. Starting funds, refunds, generic/developer credits,
  Elements, slot restores and unproven old terminals do not count. Existing payout
  and legacy lifetime behavior are preserved. Archives retain qualified earnings.
- Unlock after-images reach disk before memory/events. Individual unlocks precede
  the summary event as before. Failed/future-schema writes stay silent and preserve
  bytes. Visible/queued outgoing notifications retire on profile lifecycle changes.
- Mini-game goals use implemented qualified result counters; no Campaign or
  Multiplayer placeholders grant progress.
- Responsive role text now drives achievement titles, descriptions, badges and
  filters. Rows/popups reserve wrapped text height while keeping established widths.

See the [current contract](../systems/achievements.md) and
[ADR 0213](../architecture/decisions/0213-core-achievements-and-qualified-earnings.md).

## Art

80 individually generated opaque square illustrations share a charcoal-violet,
antique-gold and jewel-material direction. Runtime WebP files are 512×512, total
4,341,832 bytes; the largest is 72,308 bytes. No new full-resolution source payload
is added to exports. All 33 old PNGs exactly match their pre-pass Git hashes at
`assets/concept_art/s25/achievement_concepts/`.

The [manifest](../../assets/achievements/PROVENANCE.json) records each full prompt,
provider, timestamp, source hash/dimensions, runtime hash/size and transform, plus
original concept paths/hashes. High-resolution sources and contact sheets are
retained under the evidence root below. Visual review covered every new image,
production rows, locked/unlocked states and avatar sizes 32/48/72/90/160/512px.

## Evidence

Retained root: `/home/mara/Documents/Codex/2026-11-16/task-16/achievement-pass/`.
Each runner report records source hashes, commands, isolated profile paths and
strict completion/error results. Final reports had no source drift.

Passed:

- `final-core/`: Core migration/thresholds/eligibility/art, three-process unlock
  write recovery, exact recovery compatibility, TCG match checkpoint, mod
  achievements, currency accounts, profile lifecycle and atomic shop transactions.
- `final-events/`: final event ordering, archive restore, legacy/future wallet
  handling, profile isolation, mod notifications, practice/qualified minigame goals
  and restart idempotency after the last publication adjustment.
- `final-shared/`: core reward policy, interrupted TCG reward batch restart,
  championship rewards, qualified mini-game progress/restart, shop restart and
  Elements Oracle/economy regression checks.
- `final-td/`: all-script parse, production TD rewards/progress and sixteen fresh
  processes covering eight spoils interruption/recovery cases. Exact qualified
  earnings share the recovered jackpot receipt.
- `final-hard-crash/`: the existing harness SIGKILLs Godot mid-spin, then the
  production Campaign recovery pays frozen prizes and counts qualified earnings
  exactly once in a fresh process. The killed process exits -9; recovery exits 0.
- `final-legacy/`: a retained pre-pass TCG checkpoint resumes and advances with
  matching state and RNG. The exact new settlement-metadata implementation aliases
  to existing compatible board rules; unknown implementations still fail closed.
- `final-rendered-events/`: actual Player Profile and popup at 1920×1080,
  1280×720, 1024×768, 1024×600 and 915×412 with real keep-height canvases and
  normal/enlarged role floors. Synthetic controller confirmation, filter focus,
  Core/TCG/Elements separation, row text fit and long popup wrapping pass. The phone
  window renders a 2398×1080 logical canvas; this is not a portrait layout claim.
- `python3 tools/verify_achievement_art.py`, TCG docs, Testing Editor catalogue and
  `git diff --check` pass. Hash comparison confirms all 33 archived originals.

The first focused run exposed legacy malformed-counter read compatibility and
profile-creation notification cleanup defects; both were corrected and retested.
Initial rendered review exposed fixed-size text; responsive labels and wrapped
height were corrected. A rendering run overlapped the compatibility asset update;
its source-drift rejection was honored and replaced by stable final runs.

Desktop rendering and synthetic input do not certify physical Android touch,
physical controllers, APK installation or device texture memory. No export/build or
physical-device acceptance is claimed. Full-resolution art remains task evidence;
runtime source-asset size is verified rather than a new APK download-size claim.
