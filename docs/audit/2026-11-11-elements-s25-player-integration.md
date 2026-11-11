# S25 player integration evidence — 2026-11-11

This continues the authorized complete S25 port after native program completion
and the owned progression/replay services. It is source implementation and
bounded verification, not a published season, exhaustive balance certification or
physical Android acceptance. The working batch remains uncommitted; no push,
installation or publication was performed.

## Result and ownership

All **197 base cards** have explicit native programs: 67 Icons, 37 Minions,
45 Gear and 48 Specials, including the 71 mapped source keywords. The operative
attack/defense/passive slots, equipment and Special effects are covered by the
native fidelity suites described in the preceding [program-completion report](2026-11-11-elements-s25-program-completion.md)
and ADR0169–0179. This is actual compiled behavior and playable integration;
a roster inventory alone does not establish conversion. Provisional upgraded
pairs remain excluded. Costs, AI strategy and broad interaction balance remain
provisional; do not infer exhaustive pairwise coverage.

The data-only `iconic_elements_s25` tuning child appears inside Iconic Elements'
mod list. The parent registry requires enabled parent/child, installed matching
platform support and Original `quest >= 7`: availability of False Gods unlocks
S25 without requiring a victory. Only the campaign level region rotates. Fixed
profile/header/footer actions route to the selected season. The six tiers are
Legend, Demi God, Younger God, Neo God, Elder God and Void Mother.

The actual campaign host owns six-faction starters/opponents, owned decks,
entry-before-start, bounded async AI/presentation, save/return, frozen resume,
forfeit and already-settled shared results. Shared catalogue/deck/shop/library,
profile/account tracker, preview/config/picker and menu components retain their
presentation ownership. S25 codes bind content identity; incomplete drafts are
separate from the owned playable deck. Import never grants ownership. Numeric
editing and sandbox mutations fail closed in the sealed season.

Battle controls submit exact native stance, attack/Sweep, paid Restless Bones,
Raise/Recycle, launch payload/target and worn-Gear Disable choices. Regrowth opens
an exact owned-grave chooser and remains reachable through controller graveyard
navigation. Printed rules retain complete compiled text; class, rarity, life,
armor, speed, stance, pips and active/passive elements are distinct from cost
quanta. Typed effects reuse existing palette/sounds/particles and respect Effects
Off. Native legality, RNG and event ordering remain authoritative.

S25 money now uses the normal shared account `iconic_elements_s25:electrum`,
separate from Original and core money. Collection schema 2 migrates a valid old
embedded wallet exactly once, atomically with account/collection/session state.
Entry and terminal payout use deterministic ledger receipts. Duplicates validate
all participants; account conflicts preserve input files. ADR0183 supersedes
ADR0181's embedded-wallet implementation detail without changing its progression
or once-only authority contract.

## Recovery and native boundaries

Current sealed content digest is
`4e0dcd7c416f89139298aa708c31682b228ae9e32e6a388e16a5867d800800f1`;
source digest is
`74995e5c08442227df6d1cc34caaf0c41c391b2d70b4c91a10e4e71d42170b5d`.
Current release Linux SHA is
`2d5d03d08bb866ea8852baebfc710569f7e42ff8aedf28d69265736e1742d583`,
Android SHA
`f5a9a7b6fcd2384f4e209876e299d89f26543c5002469b41285bb181d3e1728d`.
The separate `s25-bin/` slot retains old content and exact artifacts. Older
`d59546999efc99d4597c8b0652c02d5da5d64e65c5310e1da435ba0be6b6fafb`
content has retained Linux `e5fadb8ad6af…` and Android `b0da3ed79332…` builds.
Matching content/protocol/rules is required; no newer-rules substitution or silent
reset. Exact originating identity survives portable restoration.

Four fresh Godot processes proved an actual earlier schema-1/old-engine run can
migrate its wallet, restore exact native state/match ID, append history, settle
and reject a second payout under current services. Separate four-process current
restart tests cover cancellation, continuation, chunks and later-profile guards.
A frozen run resolves before native class loading and independently of a later
child toggle. Parent-disabled launcher accessibility is not promised: reopen or
re-enable the parent game to reach its recovery UI.

The 21 Original recovery/native inputs are protected byte-for-byte during source
integration. Original installed Linux remains `79f33bfdebdf…`, Android
`8cff63677827…`. Ordinary and development rebuilt engines each returned **395
identical raw and parsed Original responses** against the installed engine,
including full unsigned native hashes, on the same three seeded scenarios.
This is bounded rule/RNG equivalence, not performance data or proof that arbitrary
rebuilt binaries can replace strict artifact-bound Original active checkpoints.

## Verification conditions and reproducibility

Pinned Godot **4.7.2.stable.official.ed1daf0bf**, Linux x86_64. Prepared private
imports; fresh absolute XDG data/config/cache per editor/check; no personal
profile copied. Rust 1.94.1, offline locked dependency resolution. Headless checks
use normal installed Original plus the separate sealed S25 adapter. Rendering
uses compatibility rendering and Dummy audio, with simulated input. No latency
comparison is claimed by these durations or check counts.

```sh
python3 mods/iconic_elements/native/build_s25_native.py --test
python3 tools/run_tcg_contract_checks.py --godot <pinned-godot> --checks \
  elements_s25_runtime elements_s25_account elements_s25_collection \
  elements_s25_match elements_s25_session elements_s25_restart \
  elements_s25_player elements_s25_transport elements_s25_flow elements_s25_admission
python3 tools/run_tcg_contract_checks.py --godot <pinned-godot> --visible \
  --checks elements_s25_rendered
python3 mods/iconic_elements/tests/run_s25_network_checks.py --godot <pinned-godot>
python3 -m unittest discover -s tools/tests -p test_s25_artifact_payload.py
python3 -m unittest discover -s tools/ci -p test_select_contract_jobs.py
python3 tools/ui_test_catalog.py --check
```

Every engine invocation, including runner version discovery, also needs fresh
outer XDG roots. The explicit `elements_s25_native` fixture requires a separate
development Original slot; it is excluded from production headless defaults and
still checked separately by CI. Never export a development Original artifact.
The Testing Editor catalogue now lists **204** selectors with native/rendering
prerequisites; a listed selector is not a claim that every case passes.

Native suites passed **289 development**, **129 ordinary wrapper**, **6 sealed**
and **31 standalone upstream** tests. The live player check passed **858** checks,
including all compiled role/class/rarity/life wrappers, strict code/Unicode
validation, shared controls, sealed editing and a real Regrowth grave action.
That action reaches an actual corpse through ordinary seeded play, commits once
through configured Select, restores the same UID as sleeping Living, and replays
to the exact final state/match identity. The wire check passed **26** checks,
including 60 real native actions across seated/spectator views, immutable local
printed profiles and path rejection. Production admission passed **16** checks,
including disabled-child frozen recovery and terminal settlement.

Whole-screen captures cover menus, source Deck/Shop/account tracker and Original
return at **1280×720, 1920×1080, 1024×600 and 1024×768**; battle/exact actions at
1280×720 and 1024×768. Simulated screen touch opens Shop exactly once; configured
Select commits exactly once. Effects Off retains readable actions/status.
These are simulated source checks, not physical touch/controller tests.

Real ENet cases use isolated processes on one Linux host. They cover actual shared
browser → owned Source deck editor → lobby/picker → battle/exact stance → friendly
shared results, with no campaign ownership/currency/session writes. Separate
spectator, forbidden payload/snapshot, opening/current presentation barrier,
wrong-version, mixed-content/season and disconnect cases passed. Full content,
source, rules and protocol identities must agree. Peer definitions cannot replace
local compiled rules; views strip cosmetic paths and restore local artwork only
after validation. Remote presentation is never a recovery authority.

## Export evidence and limits

Clean source staging validates current source/content before model stripping,
then explicitly carries selected release and retained S25 artifacts. Debug and
foreign records are excluded. Linux's pinned no3D production template ran a
private validation boot against current and retained old content (**29/30 checks**),
including native coexistence, packaged child/unlock/art, owned entry, typed
commands, exact saved replay, settlement and unchanged Original account.
The diagnostic boot is removed before normal Android export.

The normal-boot Android packaging diagnostic passed export, signature and 16KiB
ZIP/ELF alignment checks. Its two S25 ABI libraries exactly match their retained
records, descriptors and separate `.bin` hash witnesses; no resource-path `.so`
can activate Godot's copy-to-cache loader path. S25 source verification peers,
captured wallet fixtures and the private validation boot are excluded. Original
Android native bytes remain unchanged. ADR0184 documents the extra packaged
library-copy cost and the limit: this verifies packaged bytes and loaded metadata,
not a post-install ABI file hash or execution on a physical ARM device.

**The diagnostic is code27 / 0.7.4-Alpha. It is not an acceptance upgrade to the
published code35 / 0.7.11 build.** That published build has a different strict
Original native/version identity. A later acceptance update needs appropriate
version/signing and explicit Original active-save compatibility checks before
installation. No diagnostic was installed or published, and all earlier releases
remain untouched. ADB reports no connected device. Windows packaging selection is
implemented but no local Windows artifact/runtime acceptance is claimed.

## Open acceptance and existing failures

Physical Android (touch, pause/background/restart, audio/performance), two-device
LAN and broad interaction/balance acceptance remain open. All 197 programs being
implemented does not establish every combination or a mature six-faction AI.
S26 is later work. No consequential product mapping decision is currently blocked.

Latest remote CI still targets pushed `4def3d4`: [engine integrity passed](https://github.com/maravexa/FestQuest2027/actions/runs/42568719046),
[shared contracts failed](https://github.com/maravexa/FestQuest2027/actions/runs/42568719091).
The earlier log review found HTTP504 while downloading pinned Godot, before
behavior checks, then missing-artifact follow-ons. This unpushed batch has no
GitHub run. Workflow edits only add S25 prerequisites/selection/export support;
no download/infrastructure workaround or workflow dispatch was performed.

The preexisting Original collection check reports 198/199 due to narrow-screen
Buy/Sell/Upgrade reachability; installed baseline and candidate reproduced it
under the same conditions in the equipment-phase comparison. The Original
catalogue check also exposed a preexisting one-frame readiness assumption: it
selected a card before the shared async detail component existed. An isolated
unchanged-baseline reproduction showed the same error. Record any bounded test
readiness correction separately from product behavior; do not hide either
historical failing run.

### Final scoped regression resolution

The final source run passed Original engine/rewards/editing/season/privacy,
match/session/recovery compatibility, mod hierarchy/profile lifecycle, audio and
particle/device actions, standard LAN, shared action buttons/context and Testing
Editor, plus sealed S25 account/collection/session/restart/contract/inventory.
The corrected catalogue fixture waits for its real bounded `menu_ready` boundary
and passes **4,100** checks; no product construction timing was changed. The
cross-ruleset fixture now expects exactly the bundled S25 and local fixture
children, still excluding parent/siblings, and passes **88** checks. The final
selected-Shop rendering run passes **70** checks. The known Original collection
reachability case remains **198/199**, separately visible; no claim of an all-green
full runner or remote CI is made.

Python checks passed: **15** authoring, **9** artifact-payload, **10** CI selection
and **8** Testing Editor worker tests. Vendor verification passes **37 pinned
files / 73 reviewed patches**. Documentation and root integration verification
are recorded alongside the delivered source manifest. Working evidence is retained
under the task's `s25-player/` directory: `grave-final/`, `admission-final/`,
`regression-final/`, `corrected-regression/`, `rendered-selected-final/`,
`legacy-restart/`, `native-full-regression/`, `original-comparison-final-*` and
`exports-post-grave/`. Earlier failed fixture runs remain for comparison.

The final internal APK SHA-256 is
`8f3ed5476707f20dd4d22e47d29a61a4b6161460c5d3bc27c0ebad37f031d5e0`.
Its signature check does not establish the published build's signing identity.
