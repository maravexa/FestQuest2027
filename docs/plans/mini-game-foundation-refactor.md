# Mini-game foundation audit and refactor

Status: active; Mara's authorized TCG capture and autosave/barrier latency
batches are implemented and verified within scope. Core acceptance remains open;
IconsTD and Empire Icon adoption remain blocked. The requested product follow-ups
are queued below; their implementation has not started.

Reconciled on 2026-11-09 against committed `main`
`4def3d4881ea384c9087670ea9ad9489475e9141`. The recovery and Android feedback
work is committed and pushed; earlier isolated-checkout/uncommitted descriptions
are historical. The capture and autosave/barrier work is integrated and included
in the performance commit accompanying this plan. Updated on 2026-11-10; dated
reports retain the source state at measurement time. No push, release, export or
tracker publication is part of this commit.

Scope: IconsTCG and IconicElements first, then IconsTD and Empire Icon. The
overworld remains a future embedding consumer, not an implementation dependency.
See the [dated reconciliation and measurements](../audit/2026-11-09-mini-game-foundation-reconciliation.md)
for the committed-state baseline, reproduction, CI status and measurement limits.
The capture batch reduced its headless turn-33 journal median from 402.536 to
336.846 ms. The subsequent autosave/barrier batch uses fresh alternating baseline
runs: main work 163.885 → 91.460 ms, queue wait 314.148 → 243.865 ms and separate
barrier 245.480 → 183.610 ms. These are distinct nested/elapsed scopes, not an
Android latency budget; do not combine historical and fresh baselines.

## Current implementation and acceptance

Implemented means the named bounded contract exists; it does not mean the whole
foundation gate, every mode, or physical Android acceptance is complete.

| Area | Committed baseline outcome | Remaining boundary |
| --- | --- | --- |
| Shared foundation | Provider-owned rules engines, shared editor workspace, catalogue/artwork and presentation services remain the owners. Mod card/art provenance, collision/duplicate rejection and owner-scoped unload are implemented. Back/local pause and missing-hit audio fallback are implemented. | Cross-game asset/editor/presentation acceptance matrix is incomplete. Do not replace the native Elements Original engine or merge its catalogue into standard CardDatabase. |
| Shared session store | Checksummed two-generation, profile/game/version-bound storage; stale revisions, failed writes, terminal tombstones, detached single-job writer and lifecycle barriers. | Corrupt committed generations fail closed and preserve evidence. Explicit repair, multi-process writers and power-loss/fsync guarantees are absent. |
| Local TCG recovery | Quick Play, graded Standard/XL Campaign and tutorial safe checkpoints; exact clocks/RNG; production timed/direct-volley command boundaries with verified 32-command segments and snapshot fallback. Tutorial recovery uses engine/director snapshots. | No arbitrary coroutine restore, LAN recovery or complete lifetime command tape. A bounded segment still contains growing event history; long-match main-thread budgets remain open. |
| Local TCG settlement | Frozen terminal intent, recoverable profile transactions/receipts, Campaign reel outcomes and tutorial completion. Later Android changes batch profile writes at finish/background/exit and preserve retry ownership. | Profile settlement and active-engine checkpointing have different save boundaries. Passing result/reward checks does not certify all interruption points or devices. |
| Standard/championship results | ADR 0153's profile-bound pending plan freezes rewards before presentation; Finish Rewards, partial background flush, restart cursor and once-only championship/stat/currency/inventory settlement are implemented. | Active tournament match/bracket recovery is still unsupported. The live bracket advances in memory; the finished-result entitlement survives separately. |
| Elements recovery | Resolved native command journal, exact build/catalogue identity, bounded chunk publication, cooperative materialization/replay and guarded two-generation orphan cleanup. | Native replay is linear; synchronous preparation and individual native calls are not preemptible. No native authoritative snapshot or Android long-match budget is established. |
| Providers and customization | Versioned data-only Elements overlay/template; deliberately disabled shipped scaffold; independent enabled fixtures and mounted route/editor close, priority/tie/lazy-unload contracts are implemented. | Mounted-host gap is closed within ADR 0151's tested scope. Arbitrary provider rules/assets and bundled private artwork/audio/particle export are not certified. |
| Platform acceptance | Earlier task evidence includes 27 stripped Linux stages and six unsigned Android build/static stages at the session9 source checkpoint. | These are historical source-checkpoint results, not a new proof for `4def3d48`. Physical Android lifecycle/render/performance acceptance and Windows native/toolchain validation remain open. |

## Contract owners

- Preserve [ruleset providers](../architecture/decisions/0078-tcg-ruleset-host-providers.md),
  [shared runtime contracts](../architecture/decisions/0109-cross-mini-game-runtime-contracts.md),
  [editor workspace](../architecture/decisions/0129-shared-card-editor-workspace.md),
  [mini-game progression](../systems/mini-game-progression.md), AudioMgr and shared
  particle/tracer owners. Extract concrete gaps rather than parallel engines.
- [ADR 0142](../architecture/decisions/0142-minigame-foundation-hardening.md) owns
  the narrow hardening boundary; [0143](../architecture/decisions/0143-authoritative-mini-game-sessions.md)
  through [0146](../architecture/decisions/0146-production-command-recovery-and-chunk-retention.md)
  record recovery, settlement, async storage and chunk retention refinements.
- [ADR 0147](../architecture/decisions/0147-incremental-journal-verification.md)
  through [0150](../architecture/decisions/0150-journal-cost-and-history-ownership.md)
  own incremental verification, compact event rows, autosave accounting and private
  baseline caches. All mutable history is still freshly traversed. Event count,
  length or an unreviewed revision shortcut cannot establish immutability.
- [ADR 0151](../architecture/decisions/0151-mounted-provider-screen-contract.md)
  closes the tested mounted-provider lifecycle gap.
  [ADR 0152](../architecture/decisions/0152-android-save-boundaries.md) owns deck
  drafts and recoverable result write boundaries;
  [ADR 0153](../architecture/decisions/0153-standard-and-championship-reward-batches.md)
  supersedes its standard/tournament reward exclusion. It does not supersede the
  active-bracket recovery exclusion.

Accepted ADRs retain their original context and dated measurements. Earlier
session-by-session plan entries are available in Git history; durable decisions
remain with their ADR owners. Historical failures, including the unexplained
headless dummy-texture/RID error, remain recorded there. Later clean runs do not
establish a fix. Old task-workspace evidence and releases are preserved.

The original broad mod-export ambition is only partly met: the strict version-1
overlay rejects unknown fields and references available assets; it is not a
general packaged mod or an extension-data round-trip guarantee. Expanding that
scope requires an explicit schema/asset contract, rather than relabeling the
bounded overlay as completion of the initial ambition.

## Verified capture-latency batch

[ADR 0161](../architecture/decisions/0161-tcg-fused-canonical-verification.md)
owns fused exact comparison/canonical copying, private accepted-graph rollover,
fresh timestamp preservation and detached exports. Every live history is still
freshly captured. The installed compatibility policy binds only the exact verified
implementation to the committed baseline's rules identity; it does not accept
unknown rules/build/content or silently migrate saves. The earlier in-place
experiment is explicitly superseded by the final decision.

Twenty-five focused selectors pass, as do six baseline/new save cases in both
directions, three repeated mounted UI suites, separate resume probes, 1,262-script
parse coverage and 15 Python checks. All twelve baseline/final long writer samples
share the same authoritative final state digest. The [batch report](../audit/2026-11-09-tcg-capture-latency.md)
retains exact scopes, ranges, source hashes, exploratory failures and limitations.
Physical Android and fresh exports remain outside this evidence; no core gate or
remote task was closed.

## Verified autosave and barrier batch

Mara then authorized the remaining autosave main-thread, queue-wait and checkpoint
barrier targets. [ADR 0162](../architecture/decisions/0162-session-validation-traversal.md)
keeps generic graph validation boundaries and adds an opt-in immutable JSON job:
the worker parses/validates its private graph, with unchanged durable checks.
The coordinator still captures live history and proves exact continuity before
using the journal's frozen serialized export. No scheduling shortcut was added.

Three fresh alternating before/after pairs measured step-33 medians of
163.885 → 91.460 ms cumulative autosave main work, 314.148 → 243.865 ms whole-queue
await, and 245.480 → 183.610 ms separate synchronous barrier. Worker elapsed rose
82.852 → 88.266 ms: parsing/validation moved there, while duplicate copying and
serialization were avoided. Journal callback/action time is essentially unchanged.
The [batch report](../audit/2026-11-10-tcg-autosave-barrier-latency.md) retains
individual phases, repeat ranges, compatibility and recovery evidence. This
improves the checked desktop workload but does not establish an Android or core
acceptance budget. Previous capture/reconciliation evidence remains intact.

## Remaining foundation work and dependencies

The next acceptance work should establish a current product/device baseline and
close the bounded asset/editor/presentation matrix. The shared ruleset host,
editor, storage and mounted-screen seams already exist; do not propose another
parallel foundation or reopen ADR 0151's checked host lifecycle as missing work.

| Priority / area | Concrete remaining work | Dependency and completion evidence |
| --- | --- | --- |
| 1 — Current product and Android acceptance | Exercise Quick Play, timed play, Standard/XL Campaign, tutorial, Elements and finished championship rewards through Back, background/foreground, OS termination/relaunch, profile switch and failed-write retry. Measure representative long matches and input/save latency. | Fresh stripped-product checks must correspond to the current source; physical Android needs device access. Record rendered/simulated, package/static and real-device results separately. Earlier session9 exports and current headless tests do not establish this acceptance. |
| 2 — Asset/editor/presentation conformance | Complete a cross-ruleset matrix for card/art/audio/particle ownership, import/enable/disable/reload, edit/save/cancel/profile switch, mute/quality and effect lifecycle. Audit concrete failures against existing schema/presentation owners. | Use the current provider/template and both editor adapters. Verify unknown-field retention where supported, deliberate rejection where strict, owner-scoped unload, same-card semantics, touch/controller behavior and package asset availability. Existing partial fixtures are starting evidence, not a complete matrix. |
| 3 — Mod/template scope closure | State and test what a compatible reviewed ruleset adapter and data overlay can actually import/export. Decide the schema/version/ownership contract before expanding to general mod packages, extension fields or bundled private assets. | The reviewed provider template is deliberately disabled and has no automatic executable discovery. Elements overlay v1 is strict and references existing assets. Its current round trip is implemented; broader export and the requested hierarchy/seasons are additional design work. |
| 4 — Remaining measured performance | Define a target budget from representative product/device workloads. Fresh TCG capture/continuity is still about 91 ms at the long fixture's turn 33; journal callbacks total about 329 ms across two windows. Elements restoration still replays linearly. | The TCG worker handoff is now about 0.4 ms in that sample. A further history-ownership/chunk/native-snapshot design needs explicit mutation, ordering, compatibility and versioning contracts. Keep old-event/nested mutation detection, rollback, fallback, 32/33 rebasing and fresh-process parity. Do not infer a mobile budget from these desktop intervals. |

Active tournament match/bracket recovery remains a separate recovery capability
gap. The existing 8/16/32 bracket codec is a prerequisite; production live
recovery explicitly excludes `_tournament_active`. Implementing it requires a
reviewed run/match/bracket identity and atomic progression boundary, with
between-round restart, forfeit/elimination, championship and duplicate/failed
settlement checks. ADR 0153 already protects the finished result entitlement and
must be preserved. Reward recovery does not establish active-bracket recovery.

Explicit corruption repair, Windows native/toolchain verification and broader
native snapshot/versioning work remain separately scoped. LAN, arbitrary
coroutine restoration, multi-process writes and stronger power-loss guarantees
are documented unsupported contracts, not outcomes of this performance batch.
A new capability choice does not automatically close the core acceptance gate.

## Verification status and blockers

The performance code/resources exactly match the successful final regression
source manifest: 32 distinct selectors, 14 old/new cases in both directions,
1,265 parsed scripts and 15 Python manifest/platform checks. The three fresh
alternating before/after pairs retain the same authoritative state digest.
See the batch reports for exact commands and checked boundaries. Provider and
editor conformance also has earlier focused evidence; that is not a rerun of a
complete current asset/UI/export matrix.

For baseline `4def3d48`, [Elements integrity](https://github.com/maravexa/FestQuest2027/actions/runs/42568719046)
passed; [shared contracts](https://github.com/maravexa/FestQuest2027/actions/runs/42568719091)
failed installing pinned Godot before behavior checks (HTTP 504 in retained
logs), followed by evidence-upload failures. This is an incomplete CI check,
not a demonstrated behavior failure or a green result. A local commit without a
push does not launch fresh remote CI. Rerunning that workflow or changing its
installation/evidence handling requires a separately scoped action; no repair
was bundled here. Physical Android/device access, fresh current-product exports
and Windows prerequisites remain acceptance blockers. The historical headless
dummy-texture/RID failure remains unexplained despite clean current runs.

## Requested follow-ups — queued after performance

These are recorded requests, not implemented or verified by this commit. Keep
them separate from completed recovery/performance work. Before implementation,
use Mara's requested examples and the current screens to settle concrete
behavior; do not invent missing hierarchy, layout or reward semantics.

| Follow-up | Starting point and next action | Dependencies and acceptance |
| --- | --- | --- |
| Shared button template | Audit [MenuStyle](../../shared/util/menu_style.gd) button variants, responsive text roles and existing shared controls; define the requested reusable template and migrate a bounded set of real IconsTCG/Elements screens. | Preserve useful dimensions, focus/disabled/pressed states, touch/controller actions and title-only menus. Follow the shared UI acceptance standard and review whole screens. Settle this before using the template in the queued layout work. |
| Mod hierarchy and seasons | Inspect the [manifest/loader](../../autoloads/11_mod_loader.gd), editor round trips and build/release/profile season gates. Specify the requested hierarchy, identities, precedence and season visibility before changing the schema. | Current TCG mod IDs are owner-namespaced and loaded cards use `Season.MOD`; season visibility belongs at read boundaries. Preserve IDs, content/save compatibility and owner-scoped unload. Add versioned schema/migration rules only where required, then test collisions, enable/disable/reload, both editors and season filtering. This is broader than Elements overlay v1. |
| Battle Radio layout | Review the requested layout in the [radio sheet](../../shared/ui/radio_dropdown.gd) and the compact-radio branch of the [jukebox panel](../../icons_tcg/ui/jukebox_panel.gd); agree the arrangement and adjust those owners. | Reuse the button/text standard. Check whole-screen narrow/wide and handheld layouts, transport/focus/navigation, mixer controls, scrolling/obscured content and dismissal while music continues. Current radio functionality is not evidence that the requested layout has been delivered. |
| Reward text investigation | Reproduce the reported text in its actual result/mode, trace its display inputs through the [results presenter](../../icons_tcg/scripts/battle/battle_results_presenter.gd) and [frozen reward plan](../../icons_tcg/scripts/persistence/tcg_campaign_rewards.gd), and compare it with the authored reward policy. | Distinguish wording/display data from payout logic. Preserve ADR 0153 and frozen RNG/receipt/cursor behavior; check affected modes and interrupted/resumed results. The reported mismatch remains unverified here; no payout-policy change is implied. |

The button template is the clearest shared dependency for subsequent UI changes.
The reward investigation can be bounded independently. Hierarchy/seasons needs a
schema decision before loader/editor implementation; Battle Radio needs its
requested layout and responsive review. These priorities are an outline, not
implementation performed by the performance commit.

## Downstream gates

IconsTD adoption waits for core acceptance. Its pending presentation audit concerns
beam flow/velocity/core/orbit/density, cast/spawn semantics and the legacy flash-arrow
adapter. Adopt shared TracerConfiguration/FlashRequest while proving primary,
splash/heal/Special fidelity, Effects Off readability and unchanged simulation/RNG.
Resolve the shield-break `__none__` policy explicitly.

Empire already reuses profile receipts, CardDefinition imports, rosters, models,
pause/result overlays, editor hosting and touch controls. Its remaining work is
durable world recovery (units/buildings/queues/economy/fog/AI/projectiles/cooldowns),
owned RNG/ticks before replay claims, shared decorative effects and semantic audio,
touch selection/rotation, and physical-device/large-map acceptance. Do not replace
authoritative projectile timing/damage while adopting decoration. Read-only audits
may continue; implementation remains behind the core gate.

## Verification and tracking

Follow [shared verification](../systems/verification.md) and the
[TCG selector matrix](../games/icons-tcg/verification.md). Use pinned Godot 4.7.2,
disposable XDG profiles, unchanged sources and the smallest relevant checks.
Keep callback main-thread time, cumulative autosave work, worker elapsed time,
queue wait, synchronous barriers and rendered/device latency separately labeled.

The [existing epic](https://tasks.maravexa.com/items/dde31549-c34c-4965-b22e-e5d5b39ec661)
and [core gate](https://tasks.maravexa.com/items/2e6272c3-9d1e-4ac8-93b0-6f65aa788659)
are historical tracker references; remote statuses were not refreshed or changed
by this reconciliation. Prior tracker publication denials/local drafts are
preserved. Do not infer task closure from committed code or this plan update.
