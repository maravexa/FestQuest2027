# S25 native grave and resurrection slice

Date: 2026-11-10. Local work after `cac36638`; no commit, push or release.
This extends the [42-program stateful spell slice](2026-11-10-elements-s25-stateful-spells.md).
[ADR0171](../architecture/decisions/0171-elements-s25-authoritative-graves.md)
owns its ordered membership, exact selection, incarnation and readiness contracts.
S25 remains gated and unfinished.

## Scope and implementation

44 of 197 source cards now have gated development spell programs. Regrowth and
Necromancy add real ordered grave membership to the native authoritative state.
Off-board props are not automatically corpses. Death, destruction, discard and
consumed-spell hooks distinguish actual membership from live/deck/orphan objects;
predeath vetoes and duplicate removal cannot manufacture a grave entry.

The same card UID returns on resurrection, with fresh printed/runtime state,
explicit life and ownership. Incarnation tokens distinguish successive lives so
captured effects and pulses cannot hit a new life of the old UID. Raised Minions
use the native center seven slots and Icons the outer sixteen; this is the native
board adaptation, not the TCG's nine/four geometry. Bodies sleep through the
enemy turn, remain protected from enemy single/area effects, accept allied support
and wake at their next owner turn. Target eligibility is captured before damage.

Regrowth requires one exact own-grave creature and space in its native class row.
Necromancy accepts ordered `grave_choices` for Common Minions from either grave;
validate the entire list and capacity before mutation. A subset raises only that
subset; an explicit empty array is not automatic selection. Omission retains the
source strongest-first automatic policy, with opposing-grave/oldest tie order.
AI explicitly scans legal corpse targets and shares the same targeting policy.

The internal identity ledger becomes version 3 with source rarity; all 197 source
traits still resolve against actual CardDatabase definitions. No source card or
TCG production resolver was edited. Regrowth's native Living outcome follows its
authored text; the source helper currently restores the printed definition life,
which can retain Undead. Full printed-Undead comparison awaits creature conversion.
The previously recorded source Feast/Mech discrepancy remains explicit.

Development snapshots add grave membership, sleeping/incarnation state and legal
corpse UIDs. `s25_destroy` is a gated developer sandbox operation for an actual
native destruction event; ordinary unlinking does not qualify as a grave move.
These are native development APIs. Player picker, command/recovery transport of
choice arrays, normal source-creature spawning, LAN and full presentation remain
unfinished. An action's retained choices do not establish portable recovery.

## Verification and reproduction

Evidence: `/home/mara/Documents/Codex/2026-11-09/task/s25-graves/`.
Its `project` symlink continues the preserved private source/import/Cargo workspace.
Pinned Godot4.7.2 runs with fresh absolute XDG directories; Rust1.94.1 uses the
installed toolchain and offline Cargo. No infrastructure installation/repair.

- `build_native.py --s25-development --debug --test --jobs 2` passes 171 wrapper
  cases and 31 upstream cases (`native-incarnation-accepted.log`). Twelve grave
  cases cover exact membership, ownership/placement, sleep, invalid/stale/duplicate
  selections, explicit subsets, Recall, native API, AI, copy-on-write, incarnation
  and observation/RNG invariants. Overlapping ordinary tests are not extra coverage.
- The actual Godot ABI/source-resolver fixture passes 211 assertions
  (`source-goldens-incarnation/results.json`), including
  Regrowth's chosen corpse and Necromancy's ordered cross-grave subset with HP,
  life and sleeping-state agreement. It retains all 197 trait checks and the
  explicitly checked Feast Mech exception. Native row widths, outer pip RNG and
  broader creature/gear interactions are separate boundaries.
- The sealed season contract passes 27 assertions; no partial season is admitted.
- Both native build modes are compared with the installed tested Original library
  over the same 395 responses: catalogue/metadata and three seeded decks with up
  to64 AI actions each. The final probe compares **raw native JSON digests** as
  well as parsed/canonical JSON, preserving full uint64 native hash precision.
  See `original-comparison-final-default/results.json` and
  `original-comparison-final-development/results.json`. Earlier probes canonicalized through Godot JSON and did not provide that raw
  precision check. This is behavior evidence, not timing or cross-binary migration.
- The ordinary build is checked with partial data absent and restored byte-for-byte;
  its developer flag remains false. The ordinary wrapper passes129 cases. The five final
  `original-recovery-final` selectors pass:5,385 Original assertions, separate
  match/session restart,156 reward assertions and source inventory. Eight release
  guards and ten authoring tests pass. These overlapping cases are not extra
  independent coverage. Development artifacts remain rejected by release preparation.
- Vendor verification retains37 pinned files and63 appended reviewed patches,
  including the new local grave module. Source hashes and strict authoring checks
  continue to reject unsupported programs/parameters, stale resources and identity
  drift.

Exploratory failed AI/lifecycle and earlier successful candidate logs remain in the
same evidence directory. The AI enumeration case isolates its target decision
from alternative free pillar plays; it is not a balance-quality claim. Final
accepted source manifests distinguish the later sleep/incarnation corrections.

## Preservation and remaining work

Integration excludes installed native artifacts, verifies the existing repository
baseline and retains all21 previously protected Original recovery/profile/catalogue/
version/artifact inputs. No personal profile, journal, APK, LAN link or prior
phase is changed. Existing exact-byte recovery remains; no hash alias or automatic
old-binary migration is introduced. Before a playable build replaces any installed
runtime, Original recovery continuity must be resolved explicitly.

153 source cards remain:104 creatures,45 Gear and four dependent Specials —
Mass Dispel, Forest Stampede, Steal and Grave Robbing. Attachment/stance and all
operative creature/passive effects must be completed with fidelity coverage,
including pending surge proc interaction. Native slot treatments and an identity
inventory are not completed conversion.

Then add the actual child pack, season ownership/decks/progression/reward receipts,
Original `quest >= 7` unlock and the six named challenge tiers in the level-only
carousel. Frozen content identity must flow through recovery/LAN and stripped
exports, followed by actual-context input/audio/particle/render and physical
Android acceptance. No new export, device acceptance or remote CI run is claimed
for these local changes; readiness remains false.
