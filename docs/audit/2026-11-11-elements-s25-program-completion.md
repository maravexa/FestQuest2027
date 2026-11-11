# S25 native program completion

Date: 2026-11-11. Local work after `cac36638`; no commit, push or release.
See [ADR0179](../architecture/decisions/0179-elements-s25-final-creature-actions.md).

All 197 source cards now have explicit native programs: 48 Specials, 45 Gear and
104 creatures. Adds Skydancer, Imperial Trebuchet, Conjurer Michael, Enchanter Luke,
Luna Starpaw, Spellweaver Jess, Bandits Chris/Morel/Neal, Gray Fox Cadi, Mushroom
Spirit Taylor, Pirate Frankie, Recyclers Angie/Julia, Sliding Christian and
Slippin Cyd. Every meaningful source ability slot is treated. This completes
program conversion coverage, not the season: development readiness stays false,
paired forms remain provisional and production runtime/progression/UI/recovery
work remains. Original is still the only player-facing season.

## Evidence and limits

`/home/mara/Documents/Codex/2026-11-09/task/s25-completion/`. Offline Rust 1.94.1
and pinned Godot 4.7.2 Linux headless, isolated imported project and fresh absolute
XDG per process. No real profile copied. No performance, cross-binary checkpoint,
export or physical Android claim.

`native-final.log`: 289 wrapper and 31 upstream tests pass, including 22 new
complete-program/action tests. Actual ordinary command traces reach Raise Dead
and Launcher through draws, funding, spawn, sleep and explicit choices and replay
to identical native state without sandbox injection. A normal exposed-identity
Launcher trace found and fixed a creature-only target path; the final action now
uses the shared legal attack path and pays recoil for identity hits too.
Source test managers are explicitly freed: the first source-golden run passed all
assertions but failed strict exit checks for leaked test-owned Nodes; those are
not treated as a passing run.

Final `source-goldens-final/results.json` records actual source/native outcomes,
all 104 body profiles, full authoring ledger and prior effects/equipment/graves.
Raise Dead compares exact body, life, sleep, quoted source fee and native payment
from both graves. Launcher compares one ordinary payload, damage and total recoil.
Momentum compares one matched front/back-column follow-through. Cleanse compares
no-heal/no-damage across three life types; exact stripping is separately checked
against the source insertion order and committed native token cases, not claimed
as an identical full match fixture. Native armor remains per-hit versus the
source shield pool; geometry, currency, automatic END and income-boundary
adaptations are explicit. Cross-engine RNG streams are not claimed identical.

The immutable-library comparison manifests, default-without-data build,
`original-recovery/results.json`, compiler/release guards and `integration.json`
record completed Original preservation checks. Same bounded 395 raw/full-uint64
and canonical replies are compared in ordinary and development candidates; this
is not cross-binary checkpoint compatibility. All protected Original recovery
inputs and installed Linux/Android artifacts remain exact. Prior UI, Testing
Editor and performance edits, user data and retained releases are preserved.
Existing narrow-shop reachability failure and pushed CI download failure remain
as recorded in earlier audits; no unrelated UI/infrastructure repair is included.

## Remaining work

Seal and install a separate S25 runtime while retaining Original artifact identity;
register the child mod; add per-season ownership, decks, progression and once-only
receipts; gate on Original quest>=7 and six tiers; implement the level-only
carousel and complete player/AI action choices; prove frozen process restart/LAN
independent of profile/mod toggles; verify production presentation/input/export
and physical Android. Full native coverage alone does not unlock the season.

Verified totals: 2,041 source/native assertions plus 27 season-contract checks,
without engine/script errors or source drift; 129 ordinary native tests; all five
required Original engine/recovery/rewards/inventory selectors; 15 strict compiler
and eight release guards; 37 pinned vendor files and 70 reviewed patch
applications. Both immutable candidate-library comparisons have 395 identical
Original raw/full-uint64 and parsed replies. The ordinary build passes without
S25 native data, restores it byte-identically and records development false.
`integration.json` is the source-only integration manifest, including baseline and
all 21 protected Original recovery-input hashes.
