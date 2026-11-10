# TCG and Elements foundation conformance — 2026-11-10

Source baseline: local `main` commit
`68d1b78537ce5256297202531838a04a154e434c`, following pushed `4def3d48`.
This selected batch is separate uncommitted work; no push, release or publication
is implied. The performance commit, existing data and earlier evidence/releases
are preserved. Final verification/integration status is recorded below.

Mara selected cross-ruleset conformance, the mod/template hierarchy and active
local bracket recovery, followed by Android acceptance. Decisions are
[ADR 0163](../architecture/decisions/0163-mod-hierarchy-and-ruleset-conformance.md)
and [ADR 0164](../architecture/decisions/0164-active-tournament-recovery.md).
The active [plan](../plans/mini-game-foundation-refactor.md) and
[claim-to-check matrix](../games/icons-tcg/verification.md#cross-ruleset-foundation-conformance)
retain later boundaries.

## Delivered behavior

The optional version-1 hierarchy supports overworld packs, minigames extending
core games, and tuning children of a core or modded minigame. Strict identities,
parent targets, dependency blocking/restoration and scoped authoring preserve
legacy IDs/preferences and ownership. Icons Mini lists Iconic Elements; Elements
lists only its tuning children. Explicitly reviewed non-Elements TCG providers
also work through the launcher; manifests never discover executable code.
Four validated data scaffolds and a supported import/export guide are included.
Other core engines still require their own reviewed host integration.

Elements tuning composes strict native overlays in stable ID order. A conflicting
owned field rejects the whole later overlay; profile edits take precedence.
Disable/reload/profile changes invalidate provider caches without mutating live
matches. Recovery retains the frozen effective tuning after pack unload. Save to
Pack validates profile, schema, existing destination and loader-owned path;
unknown/corrupt files are preserved. Its inspector distinguishes native overlay
data from generic TCG cards. Original native engine/catalogue/recovery sources
are unchanged. Original remains the available faithful base; S25/S26 are planned
unlockable metadata, without new full season content or automatic unlocks.

Actual editor/presentation conformance found and repaired a stale asset-grid
ownership bug and Elements hover-wheel routing. Shared workspace actions now use
the existing responsive text roles. This does not implement the separately queued
new button-template request. Production Mods scopes and the recovered bracket
have whole-screen rendered checks. The bracket profile bar is brought above its
background; title guidance lives beside the forward action. Back keeps the run
resumable and explicit abandonment remains separate.

Local tournament runs persist exact entrant decks, bracket/RNG, run ID and
monotonic revision. Match admission freezes match/session identity, seed and AI
mode before scene construction. Before a safe checkpoint, restart reconstructs
that same admitted setup; after one, the existing authoritative journal/snapshot
restores the match. Terminal capture freezes one bracket after-image and rewards
before presentation. Existing recoverable profile transactions commit progression,
statistics, currency/inventory and receipts together. Failure retains retry
ownership; duplicate/stale results cannot advance twice or replace later admission.
Intermediate wins pay no championship reward. Existing ten-reel, Exotic-guarantee
and Losers policies are reused. Forfeit/ineligible play cannot win a qualified run.
Legacy finished-result plans under ADR 0153 remain separately supported.

## Verification and reproduction

Evidence root on this workstation:
`/home/mara/Documents/Codex/2026-11-09/task/foundation-batch/`.
Each runner result retains commands, logs and source SHA-256s. Disposable XDG
profiles are used throughout. Godot is pinned `4.7.2.stable.official.ed1daf0bf` at
`/home/mara/.local/opt/godot-4.7.2/godot`; this is Linux desktop/source testing.
No personal save profile or release destination is used.

| Evidence directory | Result and exact scope |
| --- | --- |
| `verified-recovery` | 33 selectors pass with no source changes during execution: existing Store/writer, mutation/rollback/precision, checkpoint/journal/timer, Campaign/tutorial/settlement, legacy reward plans, native Elements and new tournament progress/transactions/five-process UI. Tournament transactions check 173 assertions, including 8/16/32 completion and malformed terminal guards. |
| `verified-conformance` | All 29 selectors pass on a stable source: ownership/import/profile/provider/editor/presentation/audio/particles/input and inspection. |
| `verified-hierarchy-identity` | Three affected selectors pass after the final strict hierarchical-ID guard; `mod_hierarchy` has 49 checks. Legacy manifests retain their previous identity behavior. |
| `verified-production-mods`, `verified-campaign-bracket`, `final-production-ui` | Corrected final actual-context checks pass: 88 editor/Mods assertions after native starter selection, five-process recovery through real Campaign entry, plus ordinary tournament/menu regressions. There are 64 distinct passing selectors across these suites, with scoped reruns described here. |
| `verified-cross-compatibility` | All 16 paired old/new cases pass, eight in each direction. Baseline is the preserved performance source matching commit `68d1b785` runtime. |
| `old-tournament-reader-rejection` | Older terminal/mode validators explicitly reject the new protocol. |
| `verified-parse-final`, `verified-python.log` | 1,273 scripts parse with zero failures; 24 Python manifest/platform/CI-selector tests pass. |
| `verified-product` | All 22 stages pass: fresh source preparation/import/stripped Linux export plus nine packaged cases. Includes real native hierarchy/overlay/template checks and five-process tournament recovery, transactions, provider lifecycle and ordinary checkpoint/live-journal/Campaign/tutorial/settlement. Pack checks require the new compiled helpers and every scaffold JSON. |
| `verified-rendered`, `verified-bracket-campaign` | Strict rendered checks pass. The final review set has 33 editor/production Mods captures plus four bracket captures through actual Campaign entry. Test-only starter/setup corrections supersede the earlier obscured/isolated captures. |

The last edits after the broad suites affect only the strict hierarchy helper and
verification tools. Its affected selectors were rerun; authoritative recovery
sources are unchanged. Final packaged production-source hashes are compared with
the integrated candidate separately from copied test fixtures. The final five-
process source fixture enters Campaign and adds explicit currency-bar visibility;
the preceding package fixture exercises the same recovery behavior from the main
controller. These fixture distinctions do not imply new production behavior.

The focused source commands use:

```sh
python3 tools/run_tcg_contract_checks.py --godot /path/to/godot \
  --checks mod_hierarchy cross_ruleset_conformance tcg_tournament_progress \
  tcg_tournament_transactions tcg_tournament_recovery
```

The existing package harness now supports `mod-hierarchy`, `active-tournament`
(five processes) and `tournament-transactions` alongside its previous cases:

```sh
python3 tools/verify_tcg_packaged_recovery.py --source /path/to/source \
  --output /absolute/new/evidence --godot /path/to/godot \
  --template /path/to/godot.linuxbsd.template_release.x86_64 \
  --cases mod-hierarchy active-tournament tournament-transactions provider-lifecycle \
  checkpoint live-journal campaign tutorial settlement
```

It copies only checks into an included fixture directory, changes the disposable
boot scene/template path, imports clean assets and exports the existing stripped
Linux preset. Those fixture transformations and original hashes are recorded.
This is packaged recovery/dependency testing, not a published product or a full
manual gameplay playthrough. No build/export infrastructure repair is included.

The final raw TCG implementation is
`a9e4a7ff23ce3dcaa766ba0fc380720e07ce26513b0b695ae68baa824af0208e`.
The exact installed compatibility binding is regenerated from only the final
reviewed recovery sources, retaining previous `8328…` and `d4f9…` bindings to
`ca2aa9bceadd1863f7bb3f7fbb810b01bb47d37bd6152c28aedb23cd3199335c`.
Unknown implementations/content/builds remain rejected. Ordinary Store,
checkpoint/journal, Campaign/tutorial/settlement and native Elements saves are
paired across old/current processes in both directions. New tournament launch
mode and terminal v2 deliberately reject in the older reader; ordinary and
legacy finished-result terminals remain v1. This does not claim downgrade
support for the new tournament capability.

## Findings and retained failures

- The exploratory old editor35 UI probe fails on the preserved baseline too,
  including obsolete faction/portrait assumptions. Its logs remain; the actual
  stale asset-cell bug was fixed and current production-grid rebuilds are checked.
  The bounded existing data round trip and new actual editor fixture establish
  their own claims, not a relabelled pass of that old probe.
- Elements customization initially had two baseline failures: a hard-coded font
  expectation conflicted with the inspection CAPTION-role owner, and hover-wheel
  routing had a real defect. The test now checks the role contract and the actual
  routing is fixed. Current checks retain touch/click distinctions.
- `presentation_model` had two identical baseline/current stale expectations for
  Active/Triggered labels in compact rules. The existing inspection contract
  explicitly labels only Passive. Tests now check that contract and preserve
  separate native classification assertions; gameplay/prose policy is unchanged.
- A four-frame assumption in `profile_lifecycle` raced production frame-budgeted
  construction. The test now waits for bounded `menu_ready` and fails explicitly
  if readiness is not reached. No production loading shortcut was introduced.
- Restricted local socket/display checks and a rendered harness using relative
  XDG paths failed their strict logs. Absolute disposable paths and permitted
  local display/socket access resolve those test conditions. An obsolete external
  package wrapper duplicated the newly integrated boot mappings and failed import;
  the repository mapping is unchanged and the corrected wrapper rerun is separate.
  Native Mods captures initially had starter onboarding above the mounted list;
  the corrected fixture first chooses a starter and verifies its actual tuning row.
  The bracket capture now enters the real Campaign flow and checks currency-bar
  visibility in addition to Back/navigation geometry. These failed or superseded
  runs are preserved rather than counted as final acceptance.

The historical dummy-texture/RID failure remains unexplained; clean current runs
do not establish its repair. Existing invalid resource UID warnings use path
fallbacks and remain visible in evidence.

## Limits and next acceptance

The conformance contract is bounded to registered existing assets and reviewed
adapters. It does not bundle private assets or install arbitrary rules engines.
Rendered checks use the production 1920×1080 canvas at 1280×720, 1920×1080,
1024×600 and 1024×768; scoped Mods also use the three smaller landscape contexts.
They use X11, software GL and dummy audio. Whole screens are inspected in addition
to geometry assertions. Dense bracket text still needs physical-device review.
Synthetic touch/controller input does not certify real hardware or audible output.

Eight/16/32 transaction fixtures complete brackets from engine terminal fixtures;
the five-process production UI fixture exercises one eight-entrant run's admission,
active play, intermediate settlement, retry, next-round resume and forfeit. This
is not every physical interruption point or a full 32-entrant device playthrough.
Durability remains the existing recoverable single-process replacement/journal
contract, without fsync/power-loss or multi-process writer guarantees. Corrupt and
future documents fail closed; explicit repair is outside scope. LAN and arbitrary
coroutine recovery remain unsupported.

No new performance improvement is claimed. The earlier committed measurements
remain historical; the new tournament path has additional run-binding validation
that needs representative device measurement. Source timings under simultaneous
validation workloads are not compared with the earlier latency baselines.

Android acceptance follows this batch: a corresponding APK and physical device
must check real touch/controller/audio, background/foreground, termination,
profile changes, failure/retry and representative long-match latency/thermal cost.
At handoff, `/home/mara/Android/Sdk/platform-tools/adb devices -l` succeeds but
lists no connected device. No APK was installed or device state changed. Physical
acceptance is blocked until a device is connected and authorized.
Windows native/toolchain validation and IconsTD/Empire adoption remain separate.
Button-template, Battle Radio layout, reward-text investigation and full future
season content remain queued. This batch closes no whole-core or device gate.

Remote CI has not run for this unpushed work. At `4def3d48`, Elements integrity
[passed](https://github.com/maravexa/FestQuest2027/actions/runs/42568719046);
shared contracts [failed](https://github.com/maravexa/FestQuest2027/actions/runs/42568719091)
while installing Godot (HTTP 504), followed by evidence-upload failures. Behavior
checks there were incomplete. Only related selector/path coverage is extended
in this batch; the installer/infrastructure is unchanged.
