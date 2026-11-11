# S25 native equipment and remaining Specials

Date: 2026-11-11. Local work after `cac36638`; no commit, push or release.
This continues the [grave slice](2026-11-10-elements-s25-graves.md).
[ADR0172](../architecture/decisions/0172-elements-s25-equipment-and-actions.md)
owns the equipment, action-budget and explicit source-discrepancy decisions.

## Delivered scope

93 of 197 source cards have gated development programs: all 48 Specials and all
45 Gear. All 104 creature cards still require conversion. This count describes
actual native programs, not just inventory identities; it does not certify the
remaining creature interactions, player controls or a playable season.

Equipment retains exact UIDs and owners in hashed, copy-on-write attachments.
Replacement/death drop gear once; Recall returns all five slots, reserves body
space and routes overflow to actual owners. Potions proc twice across owner
upkeeps and reverse only their static bonuses. Living/Undead/Mech healing, Fire
suppression, overheal, stack immunity, weapon overrides, per-hit armor, spell
resistance, dodge, regeneration, on-hit pips/stun and lethal melee wards are
represented directly. Armor remains the previously documented native adaptation.

Mass Dispel removes enemy permanent equipment only. Steal stuns and takes one
random permanent piece with ownership transfer and capped hand routing. Forest
Stampede damages before forcing surviving targets into ATTACK stance. Grave
Robbing accepts exact ordered choices from either grave, or source rarity/stat
ranking when omitted. Invalid whole selections reject before any payment/state
mutation; explicit empty and omitted choices remain distinct.

Native stance/attack opcodes append to Original 0–6. Manual attacks and automatic
volleys share spent actions, so speed gear grants only additional earned actions.
These primitives remain development APIs. Source-creature stance profiles, full
combat/AI/player behavior and portable choice/action transport are unfinished.

Temporary dodge now adds and renews the longest duration, correcting ADR0170's
strongest-value rule. Elemental surge auras follow operative weapon elements and
feed matching proc bonuses. Natural creature-element consumers remain pending.
Typed ordinary Special damage still triggers native spell prevention; direct
damage bypass remains separate. A full regression caught and corrected an early
candidate that accidentally bypassed that guard.

Jagged Armor/Scrap Shield's missing source Poison-ward keyword and Murkwater Wine's
source potion-keyword omission are explicit intent-preserving native corrections.
Native tests check them separately from source parity. TCG production resolvers
and their replay rules were not edited.

## Verification conditions and evidence

Evidence root: `/home/mara/Documents/Codex/2026-11-09/task/s25-equipment/`.
The preserved private project is the shared `s25-port/project` source/import
workspace. Godot 4.7.2, Linux headless, fresh absolute XDG roots per process/check;
no personal profiles copied. Existing offline Rust 1.94.1 toolchain/cache; debug
artifacts, not a performance measurement or an exported-platform acceptance run.

- `native-accepted2.log`: 192 wrapper tests and 31 upstream tests passed. The
  equipment group includes 17 tests, including all 45 real programs, lifetime,
  ownership, replacement, Recall capacity, lethal retaliation, live surge/weapon
  state, shared action budget, source discrepancies and clone/next-RNG equality.
- `source-goldens-final/results.json`: 628 native/source assertions passed,
  including all 45 actual source Gear across Living/Undead/Mech holders, all
  operative Special damage profiles and the 197-card source identity ledger.
  The existing source Feast/Mech exception remains independently checked.
  Pure season-contract checks passed (27 assertions). No source drift/errors.
- Initial equipment goldens exposed a fixture mismatch: a new source
  CardDefinition defaulted to one shield while its native fixture had zero.
  Both now explicitly start at zero; the failed evidence is retained.
- `original-comparison-final-{default,development}/results.json`: each runtime
  matched 395 old installed-library responses, including raw native JSON and
  full-precision uint64 hashes, plus canonical parsed responses. Scope is the
  same bounded three seeded decks, catalogue/metadata and up to 64 AI actions per
  deck. This is behavioral evidence, not cross-binary checkpoint compatibility.
- `default-boundary.log`: ordinary build passed with `s25_native.json` absent;
  data restored byte-identically and ordinary artifact marked development false.
  `default-tests.log`: 129 ordinary wrapper tests passed.
- `original-recovery/results.json`: Original engine, two-stage match restart,
  two-stage session restart and reward checks passed. The additional collection
  check passed 198/199 assertions and failed narrow-shop tab/action reachability.
  `collection-baseline/results.json` reproduces the exact same failure with the
  installed baseline library under identical isolated conditions, establishing
  an existing UI acceptance issue. This batch does not modify the shop layout.
- `authoring-final.log`: 12 strict compiler checks passed. Source mismatches,
  unsupported gear/profile values and hidden legacy-slot activation reject.
  Release-manifest tests passed (8); development artifacts remain ineligible.
- Vendor verification: 37 pinned files plus 65 reviewed patch applications.
  Existing accepted patch layers remain intact; equipment adds separate Game
  and Skill patches and recorded local modules.

## Preserved boundary and remaining work

Installed Original Linux/Android libraries and their recovery bindings remain
unchanged. No aliases, profile migration, release, export, commit or push.
The 93-program development catalogue cannot request the sealed player season;
readiness stays false regardless of its increasing program count.

Next: all 104 creatures, complete stance/active/passive behavior, class-aware
normal placement and full interaction checks. Then integrate the real S25 child
mod, per-season collection/deck/progression/reward receipts, exact frozen
runtime/content identity through restart/LAN and the level-region-only carousel.
Unlock at Original quest >= 7 with six requested challenge tiers. Preserve the
faithful base and existing profiles. S26 remains later. Physical Android and
current exports still require acceptance after these contracts are implemented.
