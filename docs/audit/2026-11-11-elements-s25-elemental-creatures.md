# S25 elemental and healing creature extension

Date: 2026-11-11. Local work after `cac36638`; no commit, push or release.
This extends the [source-creature foundation](2026-11-11-elements-s25-creatures.md)
under [ADR0173](../architecture/decisions/0173-elements-s25-source-creature-profiles.md).

## Scope and behavior

118/197 source cards have gated native programs: all 48 Specials, 45 Gear and 25
creatures. This slice adds DJ Trebor, Minstrel Austin, Grilldaddy Seth, Griller
Apprentice, the three Novice Mages, Beast Tamer Sky and Chef Ironhide. The remaining
79 creature profiles are inventory only; player S25 remains unavailable.

The additions use explicit source attack/defense/passive profiles. Tests cover
Common-minion proc standards rather than stale authored chance values, first
covering elemental wards plus spell resistance, natural defense SPELL typing,
weapon overrides and conditional Magic Potion bonuses. Imperial recruiting does
not discount other factions. Matching elemental wards also reduce pip ticks with
source truncation, independently of melee/ranged/spell resistance.

Committed HEAL attacks use the actual life/type pipeline: Living restores, Mech
ignores, and Undead reverses to ceiling 150% ordinary damage before defenses and
native per-hit armor. This is distinct from potion/timed healing. Friendly Undead
and ordinary enemy creatures remain valid source-style targets; HEAL never damages
an identity. Automatic healing prioritizes a badly hurt Living ally, then an
eligible enemy Undead, then another injured Living ally. Full Fire immunity and
Poison-to-heal conversion stop the attack before riders, pips or free counters.
The source TCG handlers/resources were not edited.

The compiler now rejects unimplemented nonzero creature health-modifier/explicit
area shapes even if a mapping and its source ledger agree. Keeping an unsupported
shape in metadata cannot accidentally make it playable.

## Evidence and conditions

Evidence root: `/home/mara/Documents/Codex/2026-11-09/task/s25-creatures-more/`;
preserved private source/import workspace: `s25-port/project`. Godot 4.7.2 Linux
headless with new absolute XDG roots per process/check; no personal profile data.
Existing offline Rust 1.94.1/cache, debug artifacts. No performance, export or
physical Android claim.

- `native-final3.log`: 210 wrapper plus 31 upstream tests passed. Creature tests
  cover all 25 real normal placements and include the new healing, typed-ward,
  potion/weapon, immunity/conversion, counter-suppression and pip-tick cases.
- `source-goldens/results.json`: 915 source/native assertions passed, including
  both stances and twelve element/type defense combinations for all 25 creatures.
  Six committed HEAL scenarios run the actual TCGMatchManager combat handler and
  compare HP outcomes across side, Living/Undead/Mech and shield cases. Earlier
  Special/Gear/197-card ledger goldens remain. The pure season contract passed
  (27 assertions); no source drift/errors.
- `original-comparison-final-{default,development}/results.json`: each candidate
  matches 395 old installed-library responses, including full-precision raw native
  JSON/uint64 hashes and canonical parsed replies. Same bounded catalogue/metadata,
  three seeded decks and up to 64 AI actions each; not cross-binary recovery proof.
- `default-boundary.log`: ordinary build passes with partial native data absent,
  restores it byte-identically and marks the ordinary artifact development false.
  `default-tests.log`: 129 ordinary wrapper tests passed.
- `original-recovery/results.json`: Original engine, actual match/session restarts,
  rewards and source inventory passed. The pre-existing narrow-shop reachability
  failure remains recorded in the equipment audit; no shop UI changed.
- `authoring.log`: 14 strict authoring tests passed. Release-manifest guards passed
  (8). Vendor verification remains 37 pinned files/67 reviewed patch applications;
  no additional upstream patch or infrastructure change was needed.

## Boundary

Preserve installed Original Linux/Android binaries and exact recovery bindings,
existing edits, user data and prior releases. Development readiness remains false
and artifacts remain release-ineligible. No migration, hash alias, commit, push,
export or release is included.

Remaining: 79 creatures and their complete combined interactions, AI/player and
presentation coverage, the real S25 child mod, per-season ownership/deck/progression
and reward receipts, frozen runtime/content admission through restart/LAN and the
level-region carousel. Unlock stays Original quest >= 7 with the six requested
tiers. S26 is later; physical Android/current export acceptance is still pending.
