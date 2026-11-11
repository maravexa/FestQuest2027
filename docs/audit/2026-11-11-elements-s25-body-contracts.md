# S25 body contract extension

Date: 2026-11-11. Local, uncommitted work after `cac36638`; no push or release.
See [ADR0175](../architecture/decisions/0175-elements-s25-body-contracts.md).

## Scope

159/197 native programs: 48 Specials, 45 Gear and 66 creatures. Seventeen new
bodies cover half-HP attack, healing mastery, Antidote, melee stun, direct attack,
burrow/haste and ROTBORN. Each keeps its actual attack/defense/passive profiles;
`mods/iconic_elements/data/seasons/s25_native.json` lists exact source treatments.
The remaining 38 creatures are inventory only; production readiness stays false.
Paired forms are provisional. Original is the only player-facing season.

Cheese Artisan's bare HP keyword is operative and explicitly compiled; Jason's
inactive resistance tag stays metadata. Unknown orphan grants still fail.
Healing mastery follows the measured source handlers: outgoing HEAL doubles,
ordinary healing potions and regeneration do not. The broader passive wording
is a known source discrepancy, preserved explicitly rather than silently changed.
All eight mastery carriers are tested with a Heal staff. Normal potion amount and
first-tick-on-native-equip timing are independently compared with the real source
potion helper; the original TCG resources/handlers were not edited.

## Evidence

`/home/mara/Documents/Codex/2026-11-09/task/s25-bodies/`; private imported project
`s25-port/project`. Offline Rust 1.94.1/debug, Godot 4.7.2 Linux headless, fresh
absolute XDG directories per process/check. No personal profile or installed
Original binary writes, performance claim, export or Android acceptance.

- `native-final-corrected.log`: 229 wrapper tests pass. Initial candidate's
  `native-final.log` also ran 31 unchanged upstream tests. New body cases cover
  wounded/odd HP replacement, runtime modifiers, mastery/weapon and potion scope,
  Antidote versus ROTBORN, direct screens, exhausted/sleeping burrow transitions,
  normal/haste class placement, lethal stun and observation/RNG/COW parity.
- `source-goldens2/results.json`: 1,472 source/native assertions plus the 27-case
  season contract pass without errors/source drift. All 66 bodies compare both
  stances and twelve element/type defense combinations. Six life/side/shield
  cases per active HEAL profile use the actual TCG combat handler; mastery
  potions compare immediate/recurring source helper results across all life
  types. Existing full-ledger, gear, Special, grave and upkeep goldens remain.
  The first new golden run exposed the ordinary-potion boundary and non-HEAL
  defense profiles incorrectly used as healing fixtures; both were reconciled.
- `original-comparison-final-{default,development}/results.json`: each compares
  395 installed Original replies, raw full-precision JSON/uint64 hashes and
  canonical parsed data, across like-for-like bounded catalogue/metadata and
  three seeded AI scenarios. This is not cross-binary checkpoint proof.
- `default-boundary.log`: ordinary build works with partial native data absent,
  restores source byte-identically and marks development false. Ordinary wrapper
  suite: 129 pass. `original-recovery/results.json`: Original engine, actual
  match/session process restarts, rewards and inventory pass.
- Strict authoring tests: 15 pass. Release guards: 8 pass. Vendor provenance:
  37 pinned files/67 patch applications; no new upstream patch/infrastructure.
- `integration.json` records exact hashes, checked baseline and the 21 protected
  Original recovery inputs. Previous edits, installed Linux/Android libraries,
  user data and existing releases are retained.

The independently reproduced pre-existing narrow-shop reachability failure is
still open; no shop UI changed. Remaining work: 38 creatures/combined mechanics,
production season/runtime admission, per-season ownership/decks and six-tier
quest>=7 progression/rewards, actual carousel, player/AI choices, frozen recovery
and LAN, retained Original runtime and device/export acceptance. No full S25
conversion or playable-season completion claim is made.
