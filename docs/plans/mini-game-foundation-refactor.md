# Mini-game foundation audit and refactor

Status: active; the full refactor and durable in-progress persistence are not complete.

Scope: IconsTCG and IconicElements first, followed by IconsTD and Empire Icon.
The overworld is a future embedding consumer, not an implementation dependency.
The baseline inspected was `3267bfd5` on `main`. Work proceeds in an isolated writable
checkout; changes here are not a merge or deployment to the original checkout.

## Ownership and sequencing

The coordinating agent owns integration, acceptance and HeimTasks reconciliation.
Independent owners audit persistence, card/mod/editor contracts, presentation and
Empire mobile readiness. Each implementation owner has an explicit file scope;
shared-file edits require coordinator handoff. HeimTasks is the work tracker for
ownership, blockers and verification results; this document records the active
technical plan and must not imply that an unverified task is complete.

1. **Baseline and contracts:** compare actual implementations and existing checks,
   preserve in-flight work, and identify compatibility boundaries.
2. **Card foundation:** repair concrete contract defects, define reusable provider
   templates/configuration, unify presentation/editor seams, and implement durable
   card-session recovery with isolated acceptance tests.
3. **Core acceptance gate:** verify both card rulesets, mod unload/identity safety,
   presentation fidelity, editor round trips and interruption recovery. A small
   bug fix passing its check does not satisfy this gate.
4. **IconsTD adoption:** blocked on the core gate. Reuse stable contracts and prove
   simulation parity before replacing existing adapters.
5. **Empire adoption and mobile acceptance:** blocked on the core gate. Reuse its
   existing shared infrastructure, add a world-session adapter and finish device
   workflows. Read-only downstream audits may run before the gate.

Durable new cross-domain decisions belong in an ADR before implementation relies
on them. Supersede accepted decisions explicitly when necessary.

## Existing foundation to preserve

- [Ruleset providers](../architecture/decisions/0078-tcg-ruleset-host-providers.md)
  already separate shared shell/configuration from authoritative rules engines.
  IconicElements has a pinned native Original rules implementation. Consolidation
  must retain that adapter and its mechanics; converting it blindly to standard
  TCG rules would change gameplay. Its Original catalogue remains outside the
  standard CardDatabase.
- [Shared runtime contracts](../architecture/decisions/0109-cross-mini-game-runtime-contracts.md)
  already cover namespaced input, presentation ownership, profile receipts, mod
  validation and bounded catalogue work.
- [Shared editor workspace](../architecture/decisions/0129-shared-card-editor-workspace.md)
  already owns responsive editor navigation and common fields; adapters retain
  schema-specific validation, preview and persistence. DeckShopShell, catalogue
  browsers and CardArtworkService are existing shared components.
- AudioMgr, ParticlePresetLibrary contexts, particle quality budgets and attack
  overlay requests already provide shared presentation services. Extract gaps
  against those owners instead of introducing a second engine.
- [Mini-game progression](../systems/mini-game-progression.md) already protects
  profile identity, rosters, legacy inputs and terminal receipts. These documents
  are not substitutes for a durable in-progress world or match snapshot.

## Card/mod/editor work

The contract audit identified mod identity and provenance hazards. A bounded repair
is verified in the isolated checkout: explicit ownership of imported card/art identities; atomic
rejection of colliding public IDs and duplicate card rows; duplicate manifest
identity rejection before loading. Preserve existing public IDs and unload only
the owning pack. The `mod_extension_contracts` check must cover overlapping pack
names, cross-pack card/art collisions, duplicate rows/manifests and unload isolation.

Initial audit backlog (historical; later milestones and session9 priorities below
record implemented portions and remaining acceptance gaps):

- Publish a reviewed ruleset-provider template and versioned capability contract;
  exercise it with a second-provider fixture rather than hard-coded Elements routing.
- Export Elements customization as a versioned mod overlay, not just per-profile
  edits. Round-trip unknown supported extension data, preserve stable identities,
  and reject unsupported versions without overwriting the input.
- Keep imported character/card assets authoritative and authored definitions
  immutable during matches. Test import, enable, disable and reload across games.
- Route shared editor workflows through the existing workspace/components while
  retaining each ruleset's validators and serialization. Verify edit/save/reload
  parity and cancellation without unintended mutations.

## Persistence work: highest-priority gate

The persistence audit found no authoritative match restore in either card game.
TCG replay snapshots are redacted spectator views, not complete simulation state.
The Elements native API exposes start/configure/action/ai/state, but no state
import/export. Its AI resolves an action internally, so journaling an instruction
to run AI is insufficient: recovery must record the actual resolved command.

Define a shared session lifecycle and versioned envelope with game/ruleset identity,
initiating profile, content fingerprint, checkpoint version and recovery metadata.
Before changing save ownership, inventory and test existing slot/profile formats,
live match snapshots and replay notation for both card engines.

Required acceptance:

- Android Back opens a safe pause/cancel path; backgrounding and layer suspension
  retain recoverable progress. Durable checkpoints cannot depend solely on a final
  shutdown callback, which a crash or OS termination may skip.
- Use atomic replacement and a last-known-good recovery path. Test interrupted or
  failed writes, corrupted/truncated data, future versions and missing content.
  Preserve incompatible inputs; never silently start a different ruleset.
- Capture complete authoritative state, including RNG state, pending decisions,
  authoritative event position and initiating run identity. Do not serialize UI
  nodes or presentation state as authoritative simulation state.
- Prove deterministic card replay with real engine fixtures and state hashes before
  relying on event logs as recovery. Specify event/schema/rules/content versions,
  checkpoint boundaries and replay side-effect suppression. Replaying a match must
  not grant rewards twice or repeat external effects.
- Bound checkpoint size, main-thread work and write frequency; measure real matches.
  Restore in a fresh process and compare legal actions and next-action outcomes,
  not only serialized dictionaries. Keep personal profiles outside test runs.

No complete shared in-progress recovery implementation or device acceptance is
claimed by this plan. Existing profile and replay behavior must be assessed by its
own executable owners before selecting a migration.

The current narrow tranche improves Android Back/local pause, mod identity
ownership and sound fallback. [ADR 0142](../architecture/decisions/0142-minigame-foundation-hardening.md)
records that boundary. A safe in-memory pause is useful but does not establish
restart or crash recovery.

Authoritative recovery implementation is now active in the existing isolated
checkout. The coordinator owns the shared store, the persistence agent owns TCG
state capture/restore, and the card/mod agent owns Elements native recovery.
Presentation/mobile audit owners handle integration without starting downstream
game migrations. [ADR 0143](../architecture/decisions/0143-authoritative-mini-game-sessions.md)
records the contract under development. The corresponding existing HeimTasks
session-store, TCG-restore and Elements-restore tasks are active; none is complete.

The first recovery tranche uses a shared, checksummed two-generation session store
with profile/game/version guards and retained corruption evidence. Any invalid
committed slot fails closed: automatic fallback could resurrect an active session
behind an unreadable terminal tombstone. Explicit repair is future work. TCG initially
captures local human PLAY checkpoints, preserving full runtime/RNG state; Quick
Play recovery comes first, and the prior checkpoint remains authoritative during
AI work. This is not full command replay. Elements journals resolved native
actions and validates replay in a temporary engine against exact build/catalogue
fingerprints; its state hash alone is insufficient because it excludes RNG.
Fresh-process next-action checks are therefore required. No power-loss/fsync,
multi-process, arbitrary-mode or device guarantee is implied by this design.

Concrete acceptance blockers remain within the existing core gate:

- Verify portable build/content fingerprints in stripped TCG and Elements exports.
  TCG has a remap fallback, but its exported-build recovery remains unverified.
  Package a portable Elements fingerprint.
  Current missing-fingerprint new play requires explicit **Play Without Recovery**;
  preserve existing sessions rather than silently overwriting them.
- Make TCG terminal stats/currency/reel settlement transactional. Retiring before
  rewards prevents duplicate recovery payouts but can lose payout after a crash.
- Bound long-match capture and restoration using incremental checkpoints. The
  observed 65-command Elements sample (12,321 bytes) exports in about 2.4 ms and
  restores in about 384 ms on the workstation; synchronous linear replay does not
  establish Android performance or a bounded long-match budget.

TCG recovery is Quick Play human-PLAY checkpoint recovery only, retains the previous
checkpoint during AI work, and does not reconstruct the replay-history prefix.
These limits accompany passing focused checks rather than establishing completed
broad recovery acceptance.

### Verified recovery milestone

The frozen integration source passed 17 focused selectors plus a separate
socket-enabled Elements flow check. A subsequent two-file recovery-dialog binding
fix was verified by a final stable three-selector run: `elements_session_recovery`,
`iconic_elements_flow` and `profile_lifecycle`. Each suite reported unchanged
sources during its own run. The parser checkpoint loaded 1,208 scripts with zero
failures; that checkpoint precedes the final dialog change, whose affected paths
were exercised by the targeted suite. Documentation navigation also passes.

Evidence is retained outside the repository under
`verification/recovery/{suite,flow,parse,dialog-final}/` in the task workspace.
The earlier runtime-passing run with source changes is not the acceptance evidence.
The cumulative `festquest-recovery.patch` is prepared against baseline `3267bfd5`
and includes the earlier foundation fixes. Work remains reviewable and uncommitted
in the isolated checkout; the original checkout is unchanged, with no merge,
publication or deployment. The three recovery tasks remain active and the full
core gate remains open because their broader acceptance is not satisfied.

## Presentation work and IconsTD migration

A bounded core sound repair is verified in the isolated checkout: unknown `cc0_*` ability IDs
must not silently disappear because timing was classified by prefix. Use a shared
AudioMgr hit fallback, preserve valid arrival timing, and retain `__none__` as an
explicit opt-out. Cover behavior with `verify_ability_hit_audio` and existing
presentation checks before accepting the change.

IconsTD remains read-only until the core gate. Its authored presentation adapter
currently forwards tracer/impact/sound IDs but drops CardAbility beam flow,
velocity, core, orbit and density settings and cast/spawn sound semantics. Its
legacy `add_flash_arrow` path cannot carry the complete tracer options. Migrate
through the shared TracerConfiguration/FlashRequest contracts. Verify primary,
splash, heal and Special payload fidelity, readable feedback with effects Off,
and unchanged simulation/RNG ordering. Resolve the differing shield-break policy
for `__none__` explicitly; do not silently normalize gameplay-adjacent feedback.

## Empire audit and dependent work

Empire already has shared profile documents/receipts, CardDefinition imports,
roster eligibility/reserves, model factories, PauseOverlay, MatchResultOverlay,
editor-host integration, shared touch controls and responsive HUD tabs. Its mod
building/ship registration uses the shared content validator with provenance.

| Priority / owner | Evidence and gap | Acceptance after the core gate |
| --- | --- | --- |
| P0 / Empire session owner | `addons/empire_icon/empire_icon_entry.gd` leaves suspend/resume to the live layer stack. `empire_icon/scripts/empire_icon_save_manager.gd` persists progression/rosters. `EIMatchController._notification` pauses on focus loss in memory only. No durable world snapshot was found. | Fresh-process recovery of units, buildings, queues, economy, resources, fog knowledge, AI state, projectiles, cooldowns and initiating receipt; interrupted-write recovery and once-only settlement. |
| P1 / Empire simulation owner | `EIUnit` uses global `randf()` for unloading and aggro scheduling; `EIBuilding` uses it for unloading. | Begin with complete authoritative snapshots. Do not claim command replay until owned RNG streams, simulation ticks and repeated-run state hashes are verified. |
| P1 / presentation owner | `EIWorld.spawn_hit_spark` and `_spawn_blast_fx` share ParticleQuality but construct private meshes/materials/tweens. `EIProjectile._physics_process` owns authoritative hit timing/damage. | Adopt shared decorative effect definitions while retaining target invalidation, source attribution, hit timing and pooling. Effects Off cannot suppress damage. |
| P1 / audio owner | No game-specific audio playback calls were found under Empire scripts/addon files; global menu audio is separate. | Shared semantic command/combat/build/research/result audio with mute, throttling and voice caps; no simulation effects from audio settings. |
| P1 / mobile input owner | `EIMatchController` touch setup offers pan/cursor/Select/Command/Cancel/Next/zoom. `_on_world_gui_input` handles touch presses but no native touch-drag group selection. Rotation has no explicit touch affordance. | Deliberate touch group-selection and rotation workflows; simultaneous pan/aim/action fingers; modal cancellation and no duplicated synthetic-mouse commands on Android. |
| P2 / device acceptance owner | `GameplayTouchControls` uses normalized hit regions without a physical minimum. Existing Empire checks use 1024×600, 600×900 and 1920×1080. | Narrow phone/safe-area layouts and minimum targets; Android portrait/landscape, Back, background/foreground, controller and crash-resume checks; large explored-map frame-time and thermal measurements. |

The existing `tools/verify_empire_runtime.tscn` covers registered-building reachability,
HUD/pop-up containment, command routing, namespaced camera input, focus-loss pause
and bounded fog work. It does not certify physical touch/controller behavior,
Android rendering or thermal performance. Preserve those distinctions in task results.

## Verification and completion rules

Follow [verification guidance](../systems/verification.md) and the owning game's
focused checks. Use the pinned Godot version and disposable XDG/profile roots.
Report exact commands, results, unsupported claims and device blockers in HeimTasks.
Do not mark the foundation complete based on parser/import success, a written test,
or a narrow regression fix. The requested persistence, configurable provider/mod
exports and downstream migrations remain explicit pending work until their gates
pass. Remove this active plan only after preserving accepted contracts and outcomes
in their durable owners.

## Verified first tranche — 2026-11-03

[HeimTasks epic](https://tasks.maravexa.com/items/dde31549-c34c-4965-b22e-e5d5b39ec661)
contains 22 work items and 18 relationships. The
[core acceptance gate](https://tasks.maravexa.com/items/2e6272c3-9d1e-4ac8-93b0-6f65aa788659)
remains open and blocks downstream implementation.

Godot 4.7.2 isolated checks passed: `mod_extension_contracts`, `ability_hit_audio`,
`minigame_pause_lifecycle`, `actions_rng`, `iconic_elements_resume`,
`audio_lifecycle`, `modpacks`, `profile_lifecycle`, `ruleset_host`,
`presentation_lifecycle`, `docs`, and `rules`. The first combined run's only
failure was a completion-marker mismatch for the new pause check; its process
exited zero with 15 passing assertions. Correcting the runner expression and
rerunning that check passed the strict runner. No runtime failure is concealed.

Evidence is in `/tmp/festquest-foundation-final-check/results.json` and
`/tmp/festquest-foundation-pause-final/results.json`. The broader parser checked
1,197 scripts with zero failures and zero known-broken scripts; its log is in
`/tmp/festquest-foundation-parse-fvkbb6vm/`. TCG documentation checks passed.
Existing missing-card/resource warnings remain in logs and do not constitute
Android rendering or device acceptance. Sources were stable during each run.

At that first checkpoint, only the narrow mod ownership, audio fallback and
Back/local-pause tasks were complete. The later verified recovery milestone is
recorded in the persistence section above; it adds bounded session-store and
engine-recovery implementations without closing their broader acceptance.

## Active recovery follow-up

The next approved tranche continues in the same isolated checkout. Existing
HeimTasks items are active with these execution owners:

- Transactional TCG settlement: presentation owner.
- Portable fingerprint validation in both stripped card-game exports: shared-core owner.
- Bounded checkpoint capture/restoration: coordinator.
- Broader TCG timed-state and replay recovery: persistence owner.
- Configurable provider templates and editor adoption: mobile/editor audit owner.

Prior milestone evidence remains valid for its recorded source checkpoint and
scope. New results must be recorded separately. The core gate stays open and
IconsTD/EmpireIcon implementation remains blocked. This start record does not
claim that the listed follow-up acceptance is complete.

[ADR 0144](../architecture/decisions/0144-card-session-recovery-refinements.md)
records this tranche's refinements without changing accepted ADR 0143. The shared
store retains schema 1 and fresh-file validation while avoiding redundant parsing
and rereads; semantic no-op writes still validate identity/revision first. This
is a per-action optimization, not incremental-journal or asynchronous recovery.
Quick Play terminal recovery is being moved to a frozen terminal intent plus
profile transaction/settlement receipt, retiring only after successful payout.
At tranche start, results and exported-build acceptance were pending. The bounded
verified outcome and remaining export limitations are recorded below.

The [Elements customization overlay contract](../modding/elements-customization-overlays.md)
now owns the bounded data-only import/export workflow and example templates.
The reviewed-provider scaffold is disabled and requires deliberate registration;
it does not create an automatically playable new ruleset.

## Verified refinement milestone — 2026-11-03

The stable 22-selector run passed 21 checks; only an Elements-session test expected
an unchanged save to advance its revision. Correcting that test to preserve the
binding on semantic no-op, and invalidate it after a real accepted turn/save,
produced a passing stable targeted rerun. All 22 intended checks pass across
those two runs. The aggregate's original failed result is retained, not relabeled.
Parser coverage was 1,219 scripts before the final test-only edit; the targeted
run parsed the changed fixture. Seven Python generator tests and documentation
navigation passed.

The milestone verifies narrower Quick Play transactional settlement, timed
snapshots and an opt-in command adapter, guarded storage optimization, portable
identity helpers and data-only customization overlays. Real stripped Linux
minimal fixtures prove helper/Elements-native recovery, including from a prepared
copy; they do not prove full exported TCG or Android execution. Linux-only staging
copied 6,005 files and stripped 238 model references in copies.

The same 168,551-byte TCG storage sample improved from about 389 ms mean to 83 ms
mean across 12 unique commits. That remaining synchronous desktop cost leaves
bounded/incremental/device performance acceptance open. See ADR 0144 for exact
measurements and limits. Durable evidence is under the task workspace's
`verification/refinements/` directory, including the two runner results, parser,
benchmarks, packaged reports and preparation manifest.

All five follow-up tasks remain active. Full stripped TCG/Android recovery,
incremental long-match restoration, production command-journal coverage, broader
mode settlement, corrupt-input repair and physical device acceptance remain open.
Core acceptance and downstream IconsTD/EmpireIcon implementation remain blocked.
Work is reviewable in the uncommitted isolated checkout; no merge, publication or
deployment is implied by this milestone.

## Active asynchronous and coverage follow-up

The next approved session reuses the existing hierarchy: shared-core owns full
exported TCG validation; presentation owns Campaign recovery/settlement design;
persistence owns command coverage; the mobile audit owner handles growing
Elements-journal performance; the coordinator owns shared asynchronous storage.
This assigns no downstream Empire implementation.

[ADR 0145](../architecture/decisions/0145-asynchronous-session-persistence.md)
records the detached single-job writer and synchronous lifecycle barriers before
implementation. Prior milestones remain evidence for their recorded checkpoints;
new asynchronous, campaign, replay and export acceptance requires fresh checks.
Core and downstream gates remain unchanged.

## Verified asynchronous and Campaign milestone — 2026-11-03

All 27 behavior selectors passed. The aggregate source-stability flag identifies
only a proof-marker expression edit in `tools/verify_tcg_packaged_recovery.py`,
which the suite did not invoke; no Godot/runtime sources changed during the run.
The original aggregate flag is retained. A strengthened unique-chunk performance
fixture separately passed 34 checks with unchanged sources. Parser coverage was
1,227 scripts; Python generator tests and documentation checks passed.

The full stripped Linux TCG product passed 14 proof stages, including 11 runtime
invocations after preparation/import/export. This expands the earlier minimal
helper/Elements proof but does not certify Android or all product routes.
Graded Standard/XL Campaign now has recoverable launch context, atomic base
settlement and per-spin card/art/skin/jackpot/miss receipts, including effective
defeat penalties that do not reroll or recharge on retry. Tutorial, tournament and
LAN remain unsupported. Expanded command replay remains opt-in.

Async storage submission measured 8.593 ms mean, excluding about 20 ms capture;
worker completion averaged 118.512 ms under that run's load. Those figures are not
a controlled comparison with the preceding session's 83 ms synchronous figure.
Elements' 2,048 unique accepted synthetic configuration commands measured 8.931 ms
incremental save with an actual new 6,330-byte chunk versus 223.611 ms full export
plus storage; manifest/full sizes were 6,348/401,414 bytes. Cooperative replay
still took 18.538 seconds, with non-preemptible native calls and synchronous setup.
The earlier deduplicated-chunk number is background evidence, not the final claim.

Durable evidence is in the task workspace's `verification/session4/` directory;
`coverage.json` preserves suite/proof/strengthened-fixture attribution. Existing
export, settlement, command and performance tasks remain active. Android/device
acceptance, production timing/direct-volley journaling, unsupported modes, bounded
native restoration, capture/setup budgets, orphan cleanup and corrupt-input repair
remain open. Core and downstream gates remain blocked. This is uncommitted,
reviewable isolated work, with no merge, publication or deployment.

## Active command and retention follow-up

The next approved session reuses existing work: persistence owns atomic direct
volley/timed journals; presentation owns production journal/controller integration
and tutorial feasibility; the mobile audit owner handles safe chunk cleanup and
bounded restore work; shared-core owns cross-platform preflight/export validation;
the coordinator audits tournament recovery prerequisites and integration.

[ADR 0146](../architecture/decisions/0146-production-command-recovery-and-chunk-retention.md)
records command completion, snapshot fallback and two-generation chunk retention
before implementation. No new tutorial/tournament UI or complete lifetime replay
claim follows from this design. Previous evidence remains intact; existing tasks
are active and the core/downstream gates remain unchanged.

## Verified production command and retention milestone — 2026-11-03

All 39 distinct behavior selectors pass across the original stable 37/39 run and
two targeted retries. The paired journal failure came from quota-created empty
fixture files; a fresh writer/reader pair passed. An unchanged legacy tutorial
board fixture inspected an unopened virtualized page and the wrong container type;
a test-only navigation/lazy-load correction passed separately. Original aggregate
results and source-stability evidence are retained, not relabeled.

Production command segments now cover authoritative direct volleys and timed
boundaries, with checkpoint fallback and 32-command rebasing. Tutorial human-PLAY
and terminal recovery uses engine/director snapshots and atomic completion, not
tutorial command replay. Tournament remains a validated prerequisite codec without
production UI. Chunk cleanup retains both valid generations and fails closed on
unsafe inputs or an excessive scan, while cooperative materialization improves
responsiveness without native checkpoints.

The stripped Linux product passes 21 stages (three build and 18 runtime phases
across nine cases). Actual unsigned Android packaging passes static provenance,
ABI and ZIP/ELF 16 KiB alignment checks; no device execution occurred. Windows
remains blocked by native/linker prerequisites. Parser coverage was 1,235 scripts;
15 Python checks and documentation navigation passed.

Real UI journal preparation plus verification still stalls synchronously: the
62-card fixture measured 527.489 ms for first spawn and 396.519 ms for volley.
Performance acceptance remains open. Evidence is in task-workspace
`verification/session5/{suite,quota-rerun,tutorial-fixture-rerun,linux-export,android-static}/`.
Existing four broad tasks remain active; core acceptance and TD/Empire implementation
remain blocked. This is reviewable uncommitted isolated work, not a merge,
publication or deployment.

## Active journal verification performance follow-up

Approved session6 reuses the existing performance and authoritative recovery tasks.
The coordinator owns integration, with persistence and presentation agents reviewing
and implementing the journal path. [ADR 0147](../architecture/decisions/0147-incremental-journal-verification.md)
records incremental verifier reuse, immutable accepted prefixes and fresh snapshot
requirements at lifecycle barriers before optimization relies on them. Measure
actual UI start/completion and flush together, including 32-command rebasing.
Prior evidence and cumulative patch remain preserved; core/downstream gates stay
unchanged until new acceptance evidence supports a narrower claim.

## Verified journal verification milestone — 2026-11-03

All 34 distinct selectors passed with unchanged sources: the root 31-selector
suite and three paired actual-UI selectors run after other task engine/export jobs
finished. Parser coverage was 1,241 scripts; 15 Python tests and documentation
navigation passed. Full stripped Linux proof passed 23 stages including 20 runtime
phases; Android passed six unsigned build/static stages with no device execution.

Incremental verifier reuse, verified segment rebasing, full-precision journal v2,
exact bounded comparison and shared bounded-copy fixes preserve strict recovery
validation. The comparable enriched 32-action steady preparation/capture/export
sample improved from about 389 to 195 ms, excluding flush. Corrected current UI
fixture size is 61 cards; its untimed spawn/volley callbacks measured 238/193 ms.
The 60-card long fixture reached 520 ms at step 32 and 810 ms at rebased step 33,
plus separate durability barriers of 421/841 ms. These synchronous costs mean
performance remains unsolved; the sample is not mobile/frame-budget acceptance.

See ADR 0147 and task-workspace `verification/session6/ui-performance.json` for
precise scope, percentile method and tradeoffs. Root suite, isolated UI logs,
synthetic benchmarks and platform reports remain alongside it. A future versioned
history-ownership/chunk architecture requires its own design; no unsafe event-count
cache is accepted. Existing performance, recovery and shared-store tasks remain
active; core/downstream gates stay blocked. Work remains uncommitted and reviewable.

## Verified compact-row and durability milestone — 2026-11-03

Codec v3 compact event rows retain complete freshly encoded history and strict
reference/type/budget validation. Private validated-cache and receipt paths reduce
copy work; autosave tokens discard only earlier requests after a successful fresh
barrier. ADR 0148 records the contract and explicit old-codec rejection.

The original stable root suite passed 32/33. All tutorial assertions passed but
the middle phase logged a null dummy texture and leaked RID, failing the strict
aggregate. A fresh unchanged-source isolated three-phase retry passed. No fix was
made; the cause is unknown and the original error remains recorded. Together with
four stable paired UI selectors, all 37 distinct selectors have passing evidence
across runs. Parser coverage was 1,243 scripts, Python tests 15, Linux proof 24
stages/21 runtime phases and Android unsigned build/static proof six stages.
Android device runtime and Windows prerequisites remain unverified/blocked.

Step-33 recovery/durability measured 488.273/267.359 ms versus the prior
810.481/841.375 ms. Autosave whole-queue wait was 689.932 ms; last-job blocked/
observed values of 188.948/334.920 ms are not cumulative multi-job work. That
cumulative main-thread cost remains unmeasured. Performance remains open.
Detailed evidence is under task-workspace `verification/session7/`.

Session7 tracking updates are prepared locally for three existing active tasks and
the open gate; publication was denied and awaits explicit approval for the concrete
payload/destination. No remote tracker update, merge, publication or deployment is
claimed. Core acceptance and downstream TD/Empire implementation remain blocked.

## Verified autosave accounting milestone — 2026-11-03

Approved session8 profiles cumulative autosave work and implements the designs in
[ADR 0149](../architecture/decisions/0149-autosave-accounting-and-headless-investigation.md):
one-frame request coalescing before fresh capture, cosmetic face-hit repaint/save-intent
separation and Store-owned prepared jobs. The clean isolated baseline submitted/
completed two jobs with one no-op every turn. Corrected final UI verification
confirms one durable non-no-op job on all 33 turns and exact fresh-process recovery.
Turn-33 cumulative main-thread autosave work falls from 370.688 to 173.168 ms;
whole-queue wait falls from 675.618 to 352.936 ms, including scheduling latency.
Journal callbacks still take 496.297 ms and the overall action 538.437 ms, so
performance acceptance remains open. The failed intermediate 66-assertion run is preserved.

All 33 broad selectors and four isolated paired UI selectors pass with no engine
errors or source changes. Parser coverage is 1,243 scripts, Python checks 15,
Linux proof 24 stages including 21 runtime phases, and Android unsigned build/
static proof six stages. Android device runtime and Windows prerequisites remain
unverified/blocked. Evidence is under task-workspace `verification/session8/`,
including `combined-verification.json` and `ui-performance.json`.

An immutable-source five-cycle/15-process headless texture investigation passed without errors,
RID leaks or source changes across 1,244 hashes. It did not reproduce the earlier
failure; no fix was made and the original cause remains unresolved. Do not treat
this bounded non-reproduction as defect closure.

Session8 task records remain local-only. Both prior publication denials remain
preserved; no upload, write, retry or alternate publication route is authorized.
Core acceptance stays open and TD/Empire implementation remains blocked.

## Session9 investigation and current acceptance priorities

Session9 begins with journal phase accounting and an ownership audit under
[ADR 0150](../architecture/decisions/0150-journal-cost-and-history-ownership.md).
ADR stage 1 now approves schema-specific comparison/canonical-copy traversal of
compact event rows, preserving exact semantics, budgets and fresh history capture.
Stage 2 permits only a privately owned detached segment-baseline JSON/depth-proof
cache; mutable live history is still freshly captured. Both stages are verified
within the limits below. Further designs require explicit review before changes.
Earlier tranche descriptions above are historical; later verified milestones
supersede their narrower implementation coverage without closing the core gate.

Nonperformance acceptance work should prioritize these concrete gaps:

1. Exercise Android Back, background/OS termination, profile switching and resume
   on a real device for supported modes. Unsigned package/static validation is
   already established; it is not device lifecycle evidence.
2. Extend existing provider tests to mounted host/editor routing, close lifecycle,
   priority ties and lazy-path unload. Enabled scaffold routing and an independent
   provider's context/identity/create-editor/free/unregister already have tests;
   the actual gap is mounted behavior, not absence of an enabled fixture. The
   current plain Control fixture lacks the closed signal needed by the mounted
   ProfileBar contract. The shipped scaffold remains disabled by default.
3. Build an explicit card-asset/editor/presentation acceptance matrix: import,
   enable/disable/reload identities; edit/save/cancel/profile-switch parity;
   particle/audio availability, mute/quality and lifecycle ownership. Extend
   existing shared owners rather than creating parallel systems. Overlay export
   does not package private artwork/audio/particle assets.
4. Specify unsupported recovery-mode boundaries and terminal guarantees. Tournament
   has a verified standalone codec, not production atomic bracket/championship
   settlement; LAN remains unsupported. Do not imply these modes inherit local
   Quickplay/Campaign/tutorial guarantees.
5. Define explicit retained-corruption repair without resurrecting terminal saves;
   preserve fail-closed behavior until reviewed. Continue the bounded texture
   investigation without claiming a fix from clean runs; Windows validation still
   requires its unavailable native/toolchain prerequisites.

This prioritization proposes subsequent core work, not downstream implementation
or new task completion. Existing performance/recovery/store tasks remain active,
core gate open and TD/Empire blocked. Session9 ownership/start records are local
only, with no publication retry or alternate route.

### Verified session9 milestone

All 39 broad selectors and four isolated paired UI selectors pass without engine
errors or source changes (43 distinct selectors). Parser coverage is 1,247 scripts,
Python checks 15 and documentation checks 27 files. Actual stripped Linux passes
27 stages, including 24 runtime phases; Android passes six unsigned build/static
stages. Android device runtime and Windows prerequisites remain unverified/blocked.
Evidence and exact measurement scopes are in task-workspace `verification/session9/`.

The fresh baseline/stage1/final turn-33 journal costs are 498.983/419.275/385.156 ms;
means 286.070/257.185/230.564 ms. Final preparation includes 23.928 ms canonical
cache creation and 11.301 ms depth proof within 167.292 ms total. Export alone is
11.468 ms, not the total optimization cost. Autosave queue wait/main-thread work
are separately 309.163/160.181 ms; manual journal/barrier costs 384.034/237.481 ms.
These remaining synchronous costs keep performance acceptance open. Every tested
autosave turn preserves one durable non-no-op job and exact fresh-process recovery.

ADR0151 closes the tested mounted provider host gap, including malformed returns,
ready-time and stale/freed-screen close callbacks, priority/tie/lazy registration
and unload fallback. Compiled fixture/template presence and runtime behavior are
verified in Linux. This does not certify arbitrary provider assets or rules.
The earlier cache test fixture failure is preserved; corrected coverage passes
69 assertions. Tournament lifecycle planning remains unimplemented, the historical
texture cause unresolved, and core acceptance/TD/Empire gating unchanged.

Four final task records are prepared locally in
`heimtasks-session9-milestone-final.json` in the task workspace. Existing statuses
remain unchanged. No remote upload, write, retry or alternate publication occurred;
prior denial records remain preserved. Documentation is frozen for patch assembly.
