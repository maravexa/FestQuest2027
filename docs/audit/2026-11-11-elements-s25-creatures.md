# S25 native source-creature foundation

Date: 2026-11-11. Local work after `cac36638`; no commit, push or release.
This continues the [93-program equipment slice](2026-11-11-elements-s25-equipment.md).
[ADR0173](../architecture/decisions/0173-elements-s25-source-creature-profiles.md)
owns the source-profile, class placement, stance and combat contracts.

## Scope

109/197 cards have development programs: 48 Specials, 45 Gear and the first 16
Imperial Legion creatures. All are actual native programs; source-profile records
for the remaining 88 creatures are inventory only. The Trebuchet and its launcher
contract are still among the unfinished cards. Full player S25 remains unavailable.

Creature programs retain separate operative attack, defense and passive profiles,
source stats, faction/subclass, named companions and typed elemental/proc data.
New/reset bodies default to DEFENSE and normal Minion/Icon spawning uses the
native class regions with authoritative pre-payment capacity checks and owner-turn
sleep. Live Valor/Inspire, companions, Formation, recruit pricing, typed/life
resistance, bane/bounty, Parry, proc standards and directional Sweep are represented
explicitly. Source body prices 1/2/3 become faction quanta; quote and charge match.

Manual and remaining automatic actions share a budget. Converted source bodies
respect front screening and resolve legal body combat before an exposed identity;
ordinary Original/native fixtures retain their native volleys. This preserves
meaningful defenses/counters/pips within the native automatic-combat adaptation.
Parry is one free normal counter without a counter chain. Native armor remains
per-hit, rather than claiming the source shield-buffer lifecycle. Sweep uses
captured identities and the native row geometry, with left opcode 9 appended to
unchanged 0–8. Its damage starts from the primary pre-armor effective amount.

Jason's orphan top-level RESIST_MELEE tag is recorded as inactive legacy data.
The source pipeline finds no corresponding active ability and applies no extra
reduction. The source resources and TCG production/replay implementation remain
unchanged. Pure typed-damage previews make the source/native resistance comparison
reproducible without spending RNG or changing state/revision/observations.

## Verification

Evidence root: `/home/mara/Documents/Codex/2026-11-09/task/s25-creatures/`.
Preserved private project: shared `s25-port/project`. Linux headless Godot 4.7.2;
fresh absolute XDG directories per check/process, no personal profile copied.
Existing offline Rust 1.94.1/cache and debug native artifacts. These checks are not
performance measurements, exports or physical Android acceptance.

- `native-accepted.log`: 204 wrapper and 31 upstream tests passed, including 12
  creature tests. Coverage includes all 16 normal placements/sleep intervals,
  class-capacity refusal, live stance/aura/companion effects, exact recruit costs,
  enemy-only protection, typed/scoped defenses, bane/bounty, Parry/no-chain,
  captured directional Sweep, natural/weapon proc standards, shared END actions,
  clone/next-RNG equality and read-only preview/invalid-action rollback.
- `source-goldens-final/results.json`: 804 source/native assertions passed. Each
  of the 16 actual CardDatabase creatures is checked in ATTACK and DEFENSE for
  HP, attack, shield, speed and dodge; twelve element/type defense combinations
  per profile are compared to the actual source damage pipeline. Prior Special,
  Gear/life and 197-card ledger goldens remain included. Pure season-contract
  checks passed (27 assertions); no source drift/errors.
- `original-comparison-final-{default,development}/results.json`: 395 matching
  old installed-library responses per candidate, including full-precision raw
  JSON/native uint64 hashes and canonical parsed replies. Same bounded catalogue,
  metadata, three seeded decks and up to 64 AI actions each. This establishes
  those compared behaviors, not portable cross-binary checkpoint equivalence.
- `default-boundary.log`: ordinary build succeeds with partial native data
  absent; exact data bytes restored and ordinary artifact development flag false.
  `default-tests.log`: 129 ordinary wrapper tests passed.
- `original-recovery/results.json`: Original engine, actual match/session process
  restarts, rewards and full source inventory checks passed. The previous shop
  reachability issue remains recorded in the equipment audit; no shop UI changed.
- `authoring.log`: 13 strict compiler checks passed. Unknown creature handlers,
  hidden legacy-slot/keyword behavior and source mismatches reject. Vendor check:
  37 pinned files plus 67 separately reviewed patch applications.

The private fixture development exposed an empty-cell adjacency read, fixed by
validating live membership before owner lookup. Failed evidence is retained.
The full final accepted runs use that corrected implementation.

## Remaining boundary

The other 88 creatures, complete combined interaction/AI/player/presentation
coverage, the real S25 child pack, independent ownership/decks/progression/reward
receipts, exact frozen runtime admission through restart/LAN and the actual
level-region carousel remain open. Source roster/profile metadata does not count
as those implementations. Unlock remains Original quest >= 7, when False Gods is
available, with the requested six challenge tiers. S26 is later.

Installed Original Linux/Android binaries, descriptors, recovery bindings, user
data and previous releases remain untouched. Readiness stays false; development
artifacts cannot be released. No migration, recovery-hash alias, export, commit
or push is included. Physical Android and current exports need later acceptance.
