# S25 creature upkeep and ward extension

Date: 2026-11-11. Local work after `cac36638`; no commit, push or release.
See [ADR0174](../architecture/decisions/0174-elements-s25-creature-upkeep.md).

## Scope

142/197 source cards now have gated native programs: 48 Specials, 45 Gear and
49 creatures. This adds 24 source creatures sharing melee wards, regeneration,
adjacent/team healing, automatic bracing and Beast Bane. The explicit IDs and
complete role treatments are in `mods/iconic_elements/data/seasons/s25_native.json`.
The remaining 55 creature profiles are inventory only. Readiness remains false;
Original is still the only player-facing season. Paired forms remain provisional.

The first active matching creature/gear source owns regeneration and melee wards;
additional equipment does not stack another payout. Keyword magnitudes and
source slot ordering are preserved. Captured wards still fire on a lethal melee
hit, after PARRY, with guaranteed typed damage and guaranteed elemental pips;
legacy unspecified ward damage means zero. AUTO_BRACE waits until every outgoing
swing completes. MENDING and immediate same-row adjacency heal through the shared
life matrix, including immediate cleanup of a lethally burned Undead recipient.
Native geometry is center-out, not raw array-index adjacency.

Two narrow source helper discrepancies remain explicit rather than copied into
native behavior: regeneration cannot heal Mechs, and Fire-blocked missing HP
cannot be reissued as regeneration overflow. These preserve the shared native
Heal/suppression contracts. The actual TCG resources and handlers are untouched.

## Evidence and limitations

Evidence: `/home/mara/Documents/Codex/2026-11-09/task/s25-upkeep/`; private imported
project `s25-port/project`. Offline Rust 1.94.1, debug libraries, Godot 4.7.2 Linux
headless with fresh absolute XDG roots per check/process. No personal profile data,
performance claim, export or physical Android acceptance.

- `native-final.log`: 218 wrapper and 31 upstream tests passed. `upkeep-final.log`
  adds the ninth upkeep/ward test, covering source-subclass Beast Bane and ceiling
  rounding; all nine pass. Existing body tests exercise all 49 normal placements.
- `source-goldens3/results.json`: 1,216 assertions and the 27-assertion season
  contract passed without source drift/errors. Includes both stance profiles and
  twelve typed defense combinations for all 49 creatures, actual TCG upkeep
  versus native owner handoff (regeneration, adjacency, MENDING; all recipient
  life types), and five actual TCG melee-ward comparisons of HP and pips. Previous
  Special/Gear/grave/197-card ledger goldens remain. Initial new fixture runs
  failed on action spelling, full-hand discard and synthetic default shield;
  the accepted run uses the real protocol and explicit zero-shield fixture.
- `original-comparison-final-{default,development}/results.json`: each candidate
  matches 395 installed Original replies byte-for-byte and canonically, including
  full-precision uint64 hashes, across the same bounded catalogue/metadata and
  three seeded AI scenarios. This is behavior parity, not cross-binary recovery.
- `default-boundary.log`: ordinary build passes with partial native data absent,
  restores it byte-identically and marks development false. `default-tests.log`:
  129 ordinary native wrapper tests passed.
- `original-recovery/results.json`: Original engine, actual match/session process
  restarts, rewards and source inventory pass. Existing collection narrow-shop
  reachability failure remains independently reproduced on the installed baseline;
  no shop UI changed here.
- `authoring.log`: 14 strict compiler tests pass. Release-manifest guards pass (8).
  Vendor verification remains 37 pinned files/67 reviewed patches; the new local
  upkeep module is declared as a local addition. No pinned upstream file changes.
- `integration.json` records exact integrated hashes, baseline verification and
  all 21 preserved Original recovery inputs. Installed Linux/Android native
  libraries, existing edits, user data and previous releases are preserved.

Remaining: 55 creatures and full combined mechanics, production season/runtime
admission and retained Original recovery runtime, per-season ownership/decks,
quest>=7 unlock, six-tier progression/reward receipts, actual carousel, player/AI
controls, frozen recovery/LAN and device/export acceptance. No player-ready S25,
migration, commit, push or release is implied by this batch.
