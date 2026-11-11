# S25 area and mage-scaling extension

Date: 2026-11-11. Local work after `cac36638`; no commit, push or release.
See [ADR0176](../architecture/decisions/0176-elements-s25-area-and-scaling.md).

## Scope

164/197 source programs: 48 Specials, 45 Gear and 71 creatures. This adds DJ Ghot,
Arch Mage Mara, Fire Mage Mik, Heal Mage Misha and Ice Mage Ram. The remaining
33 creatures are inventory only. Production readiness stays false and paired
forms stay provisional; Original remains the only player-facing season.

Explicit source roles now resolve real Splash and live mage/caster counts.
Body Double blocks direct selection, while collateral still reaches it; hard
hiding and enemy spawn protection remain. Sweep and existing banded Specials
share this distinction. Sweep gets source-style guaranteed secondary elemental
pips without duplicate dodge rolls. A Mech primary ends the healing hit before any Splash. Native Special collateral keeps spell
prevention. Source TCG handlers/resources are unchanged.

Native three-row damage geometry is an explicit adaptation; healing Splash is
same-row. Its Undead burn differs from ordinary HEAL primary damage, matching
the separate source branch. Native friendly support uses actual actor allegiance,
rather than the source healing helper's default-enemy-view anomaly.

## Evidence and conditions

`/home/mara/Documents/Codex/2026-11-09/task/s25-area/`; private imported project
`s25-port/project`. Offline Rust 1.94.1/debug artifacts; Godot 4.7.2 Linux headless
and fresh absolute XDG roots per process/check. No user data, installed Original
artifact, performance, export or physical Android claim.

- `native-final3.log`: 241 wrapper plus 31 upstream tests pass. `area-final.log`
  additionally verifies ordinary collateral spell prevention in the final test
  fixture, alongside existing direct/ordinary prevention regressions. All 71
  source body placements remain tested.
- `source-goldens4/results.json`: 1,548 source/native assertions plus the 27-case
  season contract pass with no errors or source drift. All 71 bodies compare both
  stances/twelve typed defenses on actual singleton source boards. Seven actual
  TCG area scenarios compare primary, same-row neighbours and aligned cross-row
  HP, including Misha's healing, Undead-primary and Mech-primary branches. Prior real combat,
  potion, upkeep, Special, Gear, grave and full-roster ledger goldens remain.
  The first area run's only failures asserted raw source radius one; source raw
  zero clamps to one, while HP results already agreed. Accepted checks assert
  the effective radius.
- `original-comparison-final-{default,development}/results.json`: each preserves
  395 installed Original replies, byte-for-byte raw JSON/full uint64 hashes and
  canonical parsed data, in the same bounded catalogue/metadata and three seeded
  AI scenarios. This is behavior parity, not cross-binary checkpoint proof.
- `default-boundary.log`: ordinary build succeeds without partial S25 data,
  restores it byte-identically and marks development false. `default-tests.log`:
  129 ordinary wrapper tests pass. `original-recovery/results.json`: engine,
  actual match/session restarts, rewards and source inventory pass.
- Strict compiler tests: 15 pass. Release guards: 8 pass. Vendor provenance:
  37 pinned files/67 reviewed patch applications; area module is a declared local
  addition. No pinned upstream or infrastructure edit.
- `integration.json`: exact reviewed hashes, baseline checks and all 21 preserved
  Original recovery inputs. Prior edits, installed Linux/Android libraries,
  personal data and previous releases remain intact.

Known pre-existing narrow-shop reachability failure remains independently
reproduced on the installed baseline; no shop UI changed. Remaining: 33 creatures,
combined action/lifecycle conformance, production season/runtime and retained
Original recovery runtime, per-season ownership/decks/progression/reward receipts,
quest>=7 unlock/six tiers, actual carousel, player/AI grave choices, frozen recovery
and LAN, exports and physical Android. This is not full S25 completion.


CI was rechecked read-only in this task. The last pushed `4def3d4` has completed
[engine integrity success](https://github.com/maravexa/FestQuest2027/actions/runs/42568719046)
and [shared-contract failure](https://github.com/maravexa/FestQuest2027/actions/runs/42568719091).
The failure log shows repeated HTTP 504 while installing pinned Godot in all four
jobs, before behavior checks, followed by absent evidence-upload files. No workflow
rerun or infrastructure repair was attempted. These runs do not cover the local
uncommitted S25 candidate; its evidence above is local.
