# Empire save performance and full-product acceptance

This continues the [downstream foundation adoption](2026-11-13-downstream-foundation-adoption.md).
The current contracts are [ADR 0195](../architecture/decisions/0195-empire-save-handoff-performance.md)
and [ADR 0196](../architecture/decisions/0196-empire-product-export-acceptance.md).

## Scope and implementation

The Empire coordinator captures live state on the main thread, detaches native POD
packets, and lets its registered worker assemble the existing checkpoint/content
representations before ordinary Store validation and CAS publication. Exact source,
script/layout and runtime guards select the adapter; unknown layouts retain the
canonical path. No live Nodes or Resources cross to the worker. The 30-second
cadence, explicit latest-state barriers, receipts and profile deletion/drain ownership
remain intact. No main-menu controls were added.

The canonical world codec, simulation owners and shared persistence remain unchanged
from `07a70b5c`. Retained saves are exercised in both directions. Same-world packet
and canonical capture comparisons include every field and float bit. A six-faction
cross-reconstruction witness has one pre-existing visual yaw difference, reproduced
using only the unchanged codec: unit 1875, `00000060f2e8c13f` versus
`00000080f2e8c13f` on the third tick. That compatibility comparison excludes only
`units[*].yaw`; all other state/RNG/order remains exact. The failed witness is retained.

The full Mini3D manifest now honors shipped seasons and actual preset exclusions.
A full-product smoke exposed a first-run compositor mount error; one weakly held,
deferred compositor fixes concurrent requests while the root mounts. Focused checks
and a fresh-profile boot then pass without errors or leaks.

## Source measurements

Pinned Godot 4.7.2 on Xena, six factions on Verdant Isle, 1,858 resource nodes:

| Measurement | Observed |
| --- | ---: |
| Prior coordinator capture + submission | 374.732 ms |
| New actual frame-callback autosave, median of five | 93.041 ms |
| New callback range | 89.644–98.394 ms |
| Main content packet collection | 55.6–62.8 ms |
| Main world packet capture | 26.0–28.0 ms |
| Main submission | 0.150–0.167 ms |
| Worker completion observed separately | 553.4–587.8 ms |
| Initial/latest synchronous barriers | 562.9 / 761.9 ms |

This is a substantial autosave improvement, approximately 75% against the prior
capture/submission reference. A roughly 93 ms callback remains a material stall and
exceeds a 60 FPS frame budget. Explicit barriers still block. These desktop figures
do not establish Android frame time or thermal behavior.

## Verification and artifacts

Implementation source: signed `cf370a45`; integrated executable head `ef1acf58`.
Manifest/startup fixes are `7ba5f4a2` and `66203fab`; the full-product harness is
`e5d2cc3b` plus `a765c159`. Subsequent closeout changes only documentation.

| Gate | Result |
| --- | --- |
| Frozen source run | 16 selectors; zero errors/source drift; actual retained 07a continuation in both directions separately passes |
| Clean-import CI-equivalent snapshot | All 19 registered mini-game checks pass; zero errors/source drift |
| Root integration | Testing Editor and recovery-build identity pass; catalogue has 227 selectors |
| Broad parse | All 1,363 scripts pass; zero failures/source drift |
| Harness Python tests | 22 pass |
| Full compiled Mini3D | All 11 stages pass; normal launcher/native close, provenance, real Play/pause/Resume, three-process actual-world restart, four-process FixtureWorld terminal settlement, packet autosave |
| Normal/diagnostic parity | All 919 production `.gdc` files identical; 140 provenance sources; all 1,224 advertised imports resolve; no production-source/artifact drift |
| Android debug package | Export, known packaging repair, v2/v3 signing, ZIP alignment, all seven native ELF 16 KB alignments, provenance/native hashes, all 783 images/441 models and compiled packet owners pass static checks |

The compiled runtime explicitly selects guarded packets in its initial autosave and
all five actual frame callbacks. Median callback is **104.390 ms**, range
103.269–109.692 ms; separately observed worker completion is 490.762–497.724 ms.
Initial/latest synchronous barriers are 519.662/731.383 ms. These remain material
stalls; they are headless compiled diagnostics, not rendered/device frame times.
Source and compiled content identities are checked within their respective runtime;
source-to-export profile portability is not established by these separate proofs.

The Linux bundle includes all 27 executable/native dependency files:
`final-normal/IconsMini3D-Empire-ef1acf58-linux-x86_64.zip` (828,552,326 bytes),
SHA256 `945f52a5a3a596eeb62249d30ea4577763d06d5246d9fc1e225919d1d73592e7`.
The ordinary Android artifact is
`final-android/IconsMini3D-EmpireAcceptance-debug.apk` (723,719,596 bytes), SHA256
`d113a20e31bc42121b29fca87e1f190db8ca87d72a3d03ca4ba0ea57e2f23d52`.
It retains configured Mini3D `0.7.4-Alpha`/code14 metadata and is a local debug
acceptance artifact, not a published versioned upgrade. Release version/signing
reconciliation remains required before distribution. Existing code42 Mini2D and
all older published APKs remain untouched. The diagnostic executable and fixture
plan are retained separately under `final-diagnostic-plan/`.

Specific reports: `final-compiled-acceptance/results.json`,
`final-ci-checks/results.json`, `final-root-contracts/results.json`,
`final-parse/results.json`, `final-android/report.json` and
`final-android/static-payload-audit.json`. The source lane retains its frozen run,
committed-source proof and original failed yaw witness separately.

Evidence is under
`/home/mara/Documents/Codex/2026-11-11/task/empire-performance-export/` and
`/home/mara/Documents/Codex/2026-11-11/task/downstream-foundation/evidence/`.
No old APK, player profile or retained build was deleted. Android acceptance artifacts
use the existing debug signing configuration and are not a published release update.
No Android device was connected. Windows/device/LAN and large-map thermal budgets
remain unverified; the existing Fastest8 foreground landmark composition is unchanged.

One settings inspection accidentally printed the local debug-keystore password to
tool output. No value is reproduced here. A scan of new committed files and evidence
logs/reports found no credential; isolated editor settings remain outside Git with
restricted permissions. The signing key was not changed.
