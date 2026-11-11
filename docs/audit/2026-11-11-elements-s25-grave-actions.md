# S25 grave action extension

Date: 2026-11-11. Local work after `cac36638`; no commit, push or release.
See [ADR0177](../architecture/decisions/0177-elements-s25-grave-actions.md).

## Scope

171/197 programs: all 48 Specials, 45 Gear and 78 creatures. Adds both Giant
Skeleton IDs, Skeleton Warrior, Pirate Corsair, Pirate Grunt, Pirate Hudson and
Recycler Crow. The remaining 26 creatures are inventory only. Readiness remains
false, paired forms provisional and Original the only player-facing season.

Restless Bones is a paid, exact owned grave activation at spawn-price-plus-one;
it preserves UID, resets printed life/stats and returns Sleeping. Recycle spends
one shared combat action to retrieve exact Gear from either grave, homing owner
and clearing transient state. Full rows/hands, missing funds, unavailable actors
and stale/worn/ineligible choices reject before mutations. Appended 10/11 wire
values preserve Original 0–6. The pure legal query exposes actual quotes/pairs.
The source TCG resources/handlers were not changed.

## Evidence and conditions

`/home/mara/Documents/Codex/2026-11-09/task/s25-grave-actions/`; private imported
project `s25-port/project`. Offline Rust 1.94.1/debug; pinned Godot 4.7.2 Linux
headless with fresh absolute XDG per check/process. No user data, installed
Original artifact, performance, export or physical Android claim.

- `native-final.log`: 250 wrapper plus 31 upstream tests pass. Nine new grave
  cases cover all three corpses, exact payment/owner/reset/sleep, non-automatic
  behavior, both Recycle graves and shared action use, full-space/hand/funds and
  invalid/worn/stale rejection, pure quote/mode guards, wire goldens, COW and
  observation/RNG parity. Two actual normal-play traces reach grave activation
  through ordinary draws/discards/funding/spawn/sleep and replay to the identical
  native state without sandbox injection. This is same-version command replay,
  not portable S25 process recovery.
- `source-goldens/results.json`: 1,669 source/native assertions plus the 27-case
  season contract pass without errors/source drift. Actual TCG Restless resolver
  compares chosen body, printed stats/life/sleep and spawn-plus-one cost for all
  three Skeletons. Actual Recycle resolver compares exact Gear/owner from both
  graves for all four carriers; native combat-budget checks are separate. All
  78 body profiles, prior Special/Gear/area/upkeep/heal/grave and full-ledger
  source comparisons remain.
- `original-comparison-final-{default,development}/results.json`: 395 installed
  Original replies remain byte-identical (raw JSON/full uint64 hashes and parsed
  canonical data) in the same bounded catalogue/metadata and three seeded AI
  scenarios. This is not cross-binary checkpoint proof.
- `default-boundary.log`: ordinary build passes without partial native data and
  restores it byte-identically, development false. Ordinary native suite: 129
  pass. `original-recovery/results.json`: engine, actual match/session process
  restarts, rewards and source inventory pass.
- Strict compiler: 15 pass. Release guards: 8 pass. Vendor: 37 pinned files,
  68 reviewed patch applications. The appended game action patch and declared
  local module are scoped; no unrelated upstream or infrastructure changes.
- `integration.json` records exact reviewed hashes, checked baseline and all 21
  protected Original recovery inputs. Previous edits, installed Linux/Android
  native libraries, profile data and retained releases remain intact.

Existing narrow-shop reachability failure remains reproduced on the installed
baseline; no shop UI changed. Last pushed CI remains the completed `4def3d4`
engine integrity pass and shared-contract Godot-download HTTP 504 failure before
behavior checks (see the area/scaling audit); no CI covers these local edits.

Remaining: 26 creatures/combined mechanics, production runtime/season and retained
Original recovery runtime, per-season ownership/decks/progression/reward receipts,
quest>=7 unlock/six tiers, actual carousel, player/AI choices, frozen portable
recovery/LAN, exports and physical Android. No full S25 completion claim.
