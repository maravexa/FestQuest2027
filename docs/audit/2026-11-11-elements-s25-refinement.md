# S25 Elements refinement — 2026-11-11

This batch follows the user’s device feedback on the initial sealed port. The
current design contract is [ADR 0185](../architecture/decisions/0185-elements-s25-refined-identities.md).
The original source-fidelity audit describes the retained engines, not these new
Elements adaptations.

## Delivered behavior

- All six starters contain 30 faction cards and eighteen resources: twelve
  matching pillars covering every printed cost affinity, plus six Quantum
  Pillars. The catalogue admits only the thirteen base Original resources in
  addition to the 197 S25 identities. Existing resource-free starter accounts
  receive one atomic allowance without changing their season money, score,
  ownership of existing cards or receipts. Old frozen matches retain their exact
  catalogue. The old generated Grill Guild starter name becomes Gourmet Guild;
  custom deck names remain untouched.
- The S25 starter uses the existing Classic carousel with season artwork. Deck
  and Shop extend Classic’s actual collection component through a season
  service adapter. Original’s default routes and service remain intact.
- Faction elements and explicit card overrides follow the requested mapping.
  Source faction provenance remains separate. Mage Fire/Frost/Storm identities
  use native Fire Bolt/Ice Bolt/Lightning activations and normal quanta costs.
  Healing identities remain healing. Repetitive defensive stances are removed.
- Ordinary attacks use native combat. Momentum bypasses shields; poison, freeze
  and delay use native counters; Recycle uses Salvage. Burn deals the full red
  stack count and loses one per owner start. Imperial Trebuchet uses native
  Catapult’s formula and 2 Earth cost; Launchable Lucy persists. Bonehunter
  Squatch recruits Skeleton Warriors; Empress Rachel recruits Legion Recruits.
- Pickpocket normally steals randomly from the entire enemy hand. A visible
  selected card is exact; a hidden selected card becomes a random choice.
  Visibility is rechecked at resolution. Tests cover mixed visibility,
  Precognition, Cloak, stale cards, full hands, replay and recipient privacy.
  Opponent and spectator snapshots omit pending choices.
- Real paired ENet UI testing found a native mage player-target conversion bug;
  the S25 adapter now supplies the target side required by the existing match
  interface.

## Checked behavior and limits

The reported opponent-first stall was not reproduced in the old Linux baseline.
With the refined runtime, all six production starter openings forced to opponent
first completed before the 8.5-second bound, including the host busy/turn state.
This establishes the checked Linux path; the reported physical Android stall
still requires device confirmation. No phone install, physical controller,
Android lifecycle/audio or two-device LAN acceptance is claimed.

Evidence is in `/home/mara/Documents/Codex/2026-11-11/task/s25-refinement-release`
and the disposable paths below; no personal game profile was copied or mutated.

- Native release build: seventeen refinement tests and six runtime tests pass.
  Root log `/tmp/s25-refinement-tests.log`; release logs and payload identities
  are retained in the release workspace.
- Focused gameplay/recovery pass:
  `/tmp/festquest-tcg-contracts-9li19y1z/results.json`. Sixteen selectors passed;
  account expectations initially failed because the intended zero-cost resource
  allowance adds one receipt and pillars. Assertions were corrected to verify
  preservation plus exactly that allowance.
- Final account/refinement/player/transport/Original onboarding/compatibility
  pass: `/tmp/festquest-tcg-contracts-b2t1jbvj/results.json`, six pass, no source
  drift. A preceding non-elevated onboarding attempt hit the sandbox’s loopback
  restriction; the elevated rerun passes.
- Real local ENet: first ten scenarios pass in
  `/tmp/iconic-elements-network-7sli29w7/results.json`; UI flow initially found
  the mage target bug above. Both actual UI peers pass after the production fix
  in `/tmp/iconic-elements-network-vslre3uq/results.json`.
- Rendered source acceptance: eighty-four assertions pass in
  `/tmp/festquest-tcg-contracts-g_hi7d8t/results.json`; captures in
  `/tmp/s25-refinement-rendered-final`. Four viewports, enlarged text, simulated
  touch/controller, starter artwork, Deck, Shop and battle reviewed. A missing
  starter portrait was fixed using the shared carousel’s optional art provider.
- Final forced parser: 1,326 scripts, zero new failures (`final-root-parse.log`).
  Documentation checks, the 205-selector catalogue, vendor integrity and
  whitespace checks pass.

## Versioned Android package

The isolated code37 release uses Android version `0.7.12-Alpha-S25r1` and keeps
runtime rules `0.7.12-Alpha`. It reuses the exact published code36 Original native
binaries. Its complete Original recovery manifest is identical to code36
(`original-code36-binding.json`, checksum
`394b50c432d51c2c1ae0fcce6fdab97d08617847dcbe0277a285447a07976257`).
A separate process writes an actual Original checkpoint using code36; code37
restores it and executes the same next randomized command
(`original-paired-recovery.json`). No compatibility identity is fabricated.

New S25 release content digest:
`0ce4d3067479c8d81fddf1a3458d77b6bbcb3fa6bc6df187f6a8bdb773e65cca`.
Linux native SHA256:
`e030c88e2b6e9169626d54d4279038e824adebfec496a23b15ad6c1cab7011d8`.
Android ARM64 native SHA256:
`5ecdca9834470fb179546f1fd0539a72a9152100513147b0b466f3dca26c7b2a`.

Production-template Linux exports pass against the current refined runtime,
retained old content and retained old rules. Android payload checks compare all
compiled scripts with the tested Linux executable, verify all four retained
Android S25 libraries/descriptors/witnesses, exact Original library, private audio,
16 KiB ELF/ZIP alignment, permissions and normal boot entry points. The existing
Android manifest authority/icon repair preserves other game payloads.

Published and verified on the [private LAN download page](http://gystlab.vexa.heim/apk/):
[`IconsMini2D-0.7.12-Alpha-S25r1-PRIVATE-code37.apk`](http://gystlab.vexa.heim/apk/IconsMini2D-0.7.12-Alpha-S25r1-PRIVATE-code37.apk).
Signed APK SHA256: `4df5b258c2c9731b078888553d12843857ba206e00065156085034b165c94b64`; size 316,723,654 bytes.
Existing Cyberdeck certificate SHA256:
`0a4137a95af5be0107843d954f84571359c2e49efb0374006831883f9d66e7ba`.
The private key remained on Cyberdeck; signing changed zero personal profile
files. Full HTTP downloads through both the immutable name and `latest.apk`
match. All eighteen earlier APKs retain their hashes and remain accessible;
CSS, site link and nginx configuration are unchanged. There are nineteen
versioned packages. `PUBLICATION_REPORT.json` and
`signed-android-validation.json` retain the detailed evidence.

Automatic approval review initially rejected signing/transfer and publication
because it could not verify the relevant destination authorization. Each action
was retried once only after reading materially relevant user-authored history:
Cyberdeck matching-key instructions and the explicit standing approval for
versioned Android publication with earlier builds retained. Both retries were
accepted and completed. `signing-approval-review.json` records the evidence IDs.
No unresolved approval block remains.

Physical Android installation and acceptance remain pending, including the
originally reported opponent-first stall. Existing S25 runs keep their old
frozen engine; start a new S25 run to use the refined roster.
