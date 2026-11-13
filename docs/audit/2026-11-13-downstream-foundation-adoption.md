# Downstream foundation adoption — 2026-11-13

Mara accepted closing the code42 card-game foundation and authorized parallel
Sol 6.1 implementation of IconsTD and Empire Icon. The six accepted refinements
were fast-forwarded into main, then signed closeout `e6b05cf5` was pushed through
SSH. [ADR 0191](../architecture/decisions/0191-downstream-foundation-admission.md)
records admission; [the closeout report](2026-11-13-mini-game-foundation-closeout.md)
records its 11 passing current-head recovery/conformance selectors.

## Delivered source

Independent worktrees shared the accepted baseline. Signed TD commit `3df419ba`
implements [ADR 0192](../architecture/decisions/0192-td-shared-presentation-adoption.md):
complete shared beam configuration, named flash requests, semantic audio and explicit
silence semantics. A production-screen check found a collapsed deployment palette;
the existing outer HUD scroll now owns its overflow. Combat, RNG and progression
remain TD-owned.

Signed Empire commits `6e7810a0` and `4bd98e16` implement
[ADR 0193](../architecture/decisions/0193-empire-authoritative-world-foundation.md).
Main integrates these through `9f4c7b6e` and `3203bf21`. Empire owns fixed ticks,
stable IDs, separate gameplay RNG, strict full-world checkpoints and profile-bound
once-only settlement. Existing Play handles recovery; no main-menu button was
added. Shared effects/audio and touch selection/rotation extend the existing
owners. Responsive HUD repairs preserve build names and all resource-cost lines.
The production Special chain now has one semantic cue, including explicit silence;
ordinary later hits and independent terminal cues remain audible. Missing optional
models use procedural fallback without a failed resource load.

[ADR 0194](../architecture/decisions/0194-consumer-export-provenance.md) records
build-time provenance augmentation. The shared runtime identity helper is unchanged:
all 117 existing TCG/Original provenance source inputs match accepted `e035fd4e`.
Native binaries and build stamps were not changed. The Testing Editor now lists
222 selectors and correctly enforces typed visible-only declarations.

## Verification and evidence

Pinned Linux Godot 4.7.2; disposable profiles only. Evidence root:
`/home/mara/Documents/Codex/2026-11-11/task/downstream-foundation/evidence/`.

| Evidence directory | Result and scope |
| --- | --- |
| `iconstd-final` | Nine selectors pass: presentation, combat, all 48 Specials, battle, range, waves, progression/restart and parsing. Ordered authoritative events/state/RNG parity checked. |
| `iconstd-rendered`, `iconstd-captures` | Strict rendered pass; actual production field/HUD, High/Off, keyboard and simulated touch at true 1280×720 and 1024×768. |
| `empire-final-v4` | Seven selectors pass, including three-process world continuation and four-process terminal/receipt recovery. |
| `empire-followup` | Five affected selectors pass after real Special-chain and missing-visual fixes; world recovery has 59 passing assertions. |
| `empire-rendered-final` | 77 assertions pass; actual production screens at 1280×720, 1024×768 and 1024×600, touch regions/fingers, selection/rotation, modal suspension and HUD containment. |
| `merged-shared` | All 14 shared/profile/storage/reward/tournament/retained TCG/Original/S25 and Empire integration selectors pass. |
| `merged-td` | Presentation/combat/battle pass after integration. |
| `final-provenance-contracts` | Godot/Python augmented manifests agree; retained TCG compatibility and actual Special presentation pass. |
| `final-parse` | 1,352 scripts checked; zero failures. |
| `ci-bootstrap`, `ci-mini-games-final` | Clean CI snapshot imports successfully; after a recorded nine-file source overlay, all 15 exact mini-game CI selectors pass without native/3D source assets. Model exclusions/stripping are retained. |
| `stripped-provenance-delivered` | Minimal real stripped Linux fixture imports/exports and passes two fresh native replay processes; every packaged consumer source fingerprint resolves. This is not full Empire product execution. |
| `retained-source-compatibility.json` | Zero changes to the 117 existing card-game provenance inputs. |
| `float-roundtrip` | Minimal engine-only witness of decimal reparse drift; Empire uses bit-exact float transport instead of altering shared storage. |

Final runner reports above have zero source drift and strict completion/error checks.
Python checks pass: 10 CI-selection, 11 provenance and eight Testing Editor worker
cases. Documentation verification passes 27 files; catalogue and whitespace checks
pass. The final commit is compared with the frozen executable manifests at handoff.

The first clean CI run exposed missing optional-model loads and an older Mods font
assertion. The latter also failed in the full source checkout: it expected legacy
full-menu sizing despite ADR 0165's responsive shared action owner. Production
styling is retained; the fixture now checks that owner, legible fitting and retained
row dimensions. Superseded failures remain in evidence. The first minimal export
import lacked sandbox-local editor IPC; the permitted local rerun passed.

## Remaining acceptance and performance boundaries

Normal autosaves run every 1,800 simulation ticks (30 seconds), with explicit
admission/pause/focus/terminal barriers. Two six-faction maps produce 1.03/1.18 MiB
payloads and pass independent store reload, reconstruction and the next tick.
Measured desktop identity checks cost 211–236 ms, warm capture 50–54 ms and main
async submission 104–108 ms. These distinct main-thread costs can cause a hitch;
worker completion and synchronous barriers are separate measurements. See the
[Empire verification owner](../games/empire-icon/verification.md) for exact samples.
No smooth/mobile latency budget is claimed.

`adb devices -l` listed no attached device. Physical Android lifecycle/touch/audio,
Windows, two-device LAN and full stripped Empire product acceptance remain open.
The existing Fastest8 foreground landmark can obscure its default close camera;
this unchanged composition was observed rather than redesigned. The initial fog
state is now initialized before revealing the admitted world.

This is a source integration batch. No new Android APK was published, no package
was installed and no earlier LAN build was removed. Code42 remains the prior
published Android checkpoint. Supported recovery is local checkpoint continuation,
not a command replay protocol, multi-process writer or power-loss/fsync guarantee.
