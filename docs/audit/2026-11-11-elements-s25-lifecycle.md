# S25 lifecycle extension

Date: 2026-11-11. Local work after `cac36638`; no commit, push or release.
See [ADR0178](../architecture/decisions/0178-elements-s25-lifecycle-accruals.md).

181/197 explicit programs: 48 Specials, 45 Gear and 88 creatures. Adds Luna
Bloodhound, Minor Vampire, Armored Wolf, Wild Beast Crispy, Mama Trash Cat,
Trashcat Litter, Deer Herd, Earth Witch Kat, Oak Witch Hannah and Bonehunter
Squatch. Sixteen creatures remain unconverted. Readiness remains false; paired
forms remain provisional and Original the only player-facing season.

Evidence lives in `/home/mara/Documents/Codex/2026-11-09/task/s25-lifecycle/`.
Offline Rust 1.94.1/debug and pinned Godot 4.7.2 Linux headless use isolated
profiles/fresh absolute XDG. No performance, cross-binary recovery, export or
physical Android claim. `native-final.log`, `source-goldens-verified/results.json`,
`original-recovery/results.json`, the two immutable-library comparison manifests,
`default-boundary.log` and `integration.json` record actual completed checks.
The native suite includes 17 new lifecycle cases; source goldens exercise actual
Witch damage funnels, not just profile metadata. Installed Original comparisons
cover the same 395 raw/full-uint64 and parsed replies in each ordinary/development
candidate; this is bounded behavior parity, not retained-runtime admission.

The first new-test run exposed incorrect fixture assumptions (initial full hand,
wrong potion ID, live attack modifiers, printed counter damage and DEF armor).
Fixtures now assert the intended preconditions. No authored source cards or
source TCG handlers were changed to hide disagreements. Existing narrow-shop
reachability failure and CI Godot-download HTTP 504 remain as documented in the
prior audits. Local S25 changes have no remote CI result.

Remaining: 16 cards and combined mechanics, sealed production runtime/registration,
retained Original runtime, per-season ownership/decks/progression/reward receipts,
quest>=7 unlock/six tiers and actual carousel, player/AI action choices, portable
frozen recovery/LAN, exports and physical Android acceptance.

Verified totals: 267 wrapper and 31 upstream native tests; 1,803 source/native
assertions and 27 season-contract checks; 129 ordinary native tests; 15 strict
compiler and eight release guards. All five required Original engine/recovery/
reward/inventory selectors pass. Vendor verification covers 37 pinned files and
69 reviewed patch applications. Each immutable-library comparison has 395
identical replies. The ordinary build also passes with partial data absent and
restores that data byte-for-byte. Root integration checks all baseline files and
all 21 protected Original recovery inputs; it installs no native artifact.
