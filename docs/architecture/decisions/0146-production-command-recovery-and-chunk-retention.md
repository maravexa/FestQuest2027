# ADR 0146: Production command recovery and chunk retention

Status: accepted — bounded implementation verified; full acceptance remains open

Date: 2026-11-03

## Context

[ADR 0145](0145-asynchronous-session-persistence.md) added asynchronous persistence
and cooperative replay while retaining checkpoint fallback and uncollected chunks.
Production command recovery needs authoritative completion boundaries, not UI
refresh callbacks. Chunk cleanup must retain both committed generations rather
than infer reachability from only the newest session.

## Authoritative command boundaries

The match manager exposes started/completed command envelopes. Completion occurs
only at a safe human PLAY or terminal boundary. `end_turn` includes the entire
AI response and completes only at the next such boundary; recovery retains the
previous committed checkpoint while that work is in progress.

Direct-volley becomes one authoritative operation. Validate the exact unique
friendly selections before any mutation, apply deterministic board-order hits
including all selected post-lethal hits, then perform a single terminal check.
Pacing holds the turn clock and honors pause and generation cancellation. This
boundary must preserve the existing authored attack behavior rather than treating
presentation completion as an authoritative action.

Timed journals record explicit pre-command remaining time, outcome clock and a
timeout command. Replay does not reproduce wall-clock delays or restore coroutine
stacks. Detached replay validates the tape before it may replace live state or
be committed as verified recovery input.

## Production persistence integration

The coordinator imports or starts a verified journal before mutation and captures
completed commands only. Persist the explicit versioned journal payload through
the existing shared atomic session store. An unsupported, unmapped or otherwise
unrepresentable state does not become a false journal entry: retain the existing
authoritative checkpoint fallback and reset the journal at the next safe boundary.

Bound command segments using explicit checkpoint boundaries. This is recoverable
segmented command history, not a promise of full lifetime replay notation. Bare
snapshots remain supported. UI refreshes never substitute for manager completion;
the durable revision advances only when the selected checkpoint/journal commits.
Production segments rebase after 32 commands. Replay verification is synchronous;
instrument and report that cost separately from asynchronous storage submission.
Derived keyword caches use a canonical representation with strict validation.
Dirty aura state settles at authoritative command completion before journal
capture; UI refresh timing cannot define the captured simulation state.

Tutorial recovery preserves authored script position and completion/reward gating
through the snapshot integration below. Tournament work remains prerequisite audit
and codec review; its UI is not enabled by command integration.

## Tutorial director prerequisite

The version-1 director envelope contains lesson ID, a canonical authored-lesson
digest, chronological fired hint IDs, the pending suffix (current popup first,
then queued hints), and `match_over`. Validate before mounting: IDs are unique
and known to the lesson, pending hints form the expected suffix, and terminal
state has no pending hints. The envelope contains no executable/resource paths
to load.

Capture only at human PLAY with an empty AI attack counter, or at a terminal
boundary. A fresh director restores its gate immediately and defers displaying
unread popups. Restoration must not emit rewards or gameplay actions. The controller
owns the lesson envelope, HP continuity, suppression of opening actions and atomic
completion; the match codec uses explicit tutorial flags. A valid director
envelope alone does not enable tutorial recovery without these integrated seams
and their verification.

The tutorial completion transaction includes detailed stats and streak for ordinary
completion/defeat, plus the completed lesson and flat five-coin reward on victory.
Forfeit remains a mercy path with no stats, streak, coins or completion grant.
Tutorials use no Campaign progression or reels. Restore must preserve trainer HP
instead of repeating the initial HP reset.
The implemented scope is local human PLAY and terminal recovery using authoritative
engine plus director snapshots, not tutorial command replay. The isolated
three-process fixture exercises restored trainer HP, unread hints/gates, dismissal
and save, interrupted currency commit, once-only completion/reward/streak and
forfeit mercy. Final integrated verification is recorded separately.

## Tournament prerequisite codec

The tournament codec is a prerequisite, not permission to enable recovery UI.
Support only local built-in 8/16/32-entrant brackets with a single human. Recompute
the built-in graph and replay only validated explicit results without consuming
RNG. Entrant decks retain frozen card IDs and fingerprints; seed and RNG state use
signed decimal 64-bit strings. Verify the next AI result matches uninterrupted
execution. Reject display-only, multi-human and arbitrary graph inputs.

Tournament UI remains blocked until bracket progression, stats and championship
reel entitlements have a coherent atomic recovery guarantee. A successful codec
round trip does not establish that product lifecycle.

## Chunk retention and cooperative materialization

The public store generation-read seam returns both validated committed generations.
Chunk reachability is the union of their references: an older live generation
under a tombstone remains retained until subsequent committed state releases it.
There is no separate replay-archive product contract that authorizes more deletion.

After successful commit or retirement, deferred cleanup uses bounded steps and
strict profile/game/session binding and hash-named regular files. Validate live
references first. Corrupt or unreadable generations/references, unknown versions,
foreign scopes and links preserve data and fail closed. A revision change,
cancellation or profile switch aborts the pass. Unreachable orphan blobs may be
removed only under these validated boundaries; deleting a current generation's
input to satisfy a size target is forbidden.

Preflight is capped at 4,096 entries. Exceeding that bound aborts the entire pass
without deletion and requires investigation; it does not promise to reclaim an
arbitrarily accumulated history. Unknown files are preserved; an invalid recognized
blob aborts cleanup. Recheck full generation signature and revision immediately
before each unlink with no yield in that check/delete window. Yield per file and
remove only emptied recognized session directories.

Maintenance runs after successful blob-writing saves or retirement. Its
`cleanup_result` diagnostic reports success/error/deleted counts separately;
cleanup failure does not turn a successful durable save into a failure. No new
user-facing repair workflow is implied.

Cooperative chunk materialization precedes existing main-thread replay to reduce
preparation blocking. Individual file/native operations remain non-preemptible;
this does not introduce native checkpoints or constant-time restoration.

## Verification and limits

Test invalid and duplicate volley selections before mutation, post-lethal hit
ordering, pause/rematch cancellation, explicit clock/timeout parity and full AI
completion boundaries. Exercise production save/restart with detached replay and
unsupported-state fallback, not merely an isolated adapter.

Cleanup fixtures must retain old-generation-only chunks, reclaim old unreachable
data after a later session commits, remove validated orphans, preserve corruption,
foreign/unknown/link inputs and cancel safely on revision/profile changes.
Cross-platform export and device results remain separately attributed. Prior
milestones are preserved; no broad task or core gate closes on this design.
IconsTD/EmpireIcon implementation remains blocked until shared-core acceptance.

## Cross-platform evidence boundaries

The offline platform preflight records actual native digest/revision, ELF ABI and
missing template/toolchain prerequisites per platform. An optional isolated Android
proof may export an unsigned package, apply the existing manifest/icon repair,
align to 16 KiB and check packaged bytecode/provenance against staged source/native
bytes, arm64 ABI/library digest and Startup authority. It does not sign, install
or execute on a device; its report must retain `runtime_tested: false`.
Both ZIP native-library alignment and ELF LOAD-segment alignment must meet 16 KiB
requirements for every bundled `.so`, not only the game library. Architecture
and digest checks alone are insufficient.

An installed Windows Rust target does not establish a usable linker or CRT.
Missing prerequisites are reported explicitly; preflight does not install tools
or access the network as a side effect. Neither artifact validation nor a codec
fixture can be reported as platform runtime acceptance.

## Integrated behavior and measured limits

The mounted UI journal fixture retains actual spawn, draw and paced-volley commands
across restart, compares exact state without extra HP/reward changes, rejects a
corrupt tape and exercises unknown-state snapshot fallback followed by a fresh
segment. Final integrated and exported-product evidence is recorded below;
the fixture alone is not a complete acceptance result.

The real 62-card UI fixture measured first-spawn preparation at 185.431 ms and
replay verification at 342.058 ms, totaling 527.489 ms synchronously. Paced-volley
preparation was 53.142 ms and verification 343.377 ms, totaling 396.519 ms. These
costs are separate from asynchronous disk writes and remain material frame stalls.
The performance gate is open: this work does not establish smooth mobile play or
a target-device budget. Segment rebasing bounds retained command count but does
not make validation cheap or provide a lifetime archive.

Tutorial recovery is enabled only for local human PLAY and terminal authoritative
snapshots, with director/lesson state and atomic completion. It is not tutorial
command replay. Tournament remains a standalone prerequisite codec with its
production UI blocked on complete progression and championship settlement.

## Verified milestone and product artifacts

The updated stripped Linux TCG product proof passes 21 stages: three build stages
and 18 runtime phases across nine cases. These include the tutorial three-process
flow, mounted journal restart and tournament prerequisite codec; the latter does
not enable tournament production recovery. The unsigned Android package passes
staged import/export and static provenance, ABI, manifest and 16 KiB alignment
checks. Its `runtime_tested` field remains false: no signing, installation or
device execution occurred. Windows remains blocked by missing native DLL/linker
prerequisites.

The original 39-selector suite passed 37 with unchanged sources during the run.
The paired journal fixture failed after disk quota produced empty fixture files;
a fresh writer/reader rerun passed with unchanged sources. The other failure was
an unchanged legacy tutorial-board test inspecting an unopened virtualized page
and expecting an HBox where the existing layout used a Grid. A test-only correction
navigated to the relevant page and waited for lazy loading; its targeted rerun
passed with unchanged sources. No runtime correction was needed for that fixture.
All 39 distinct behavior selectors therefore pass across the original run and
two targeted retries. The original 37/39 aggregate remains visible and is not
relabeled as an unqualified passing run.

Parser coverage was 1,235 scripts; 15 Python checks and documentation navigation
passed. Reports are retained under task-workspace `verification/session5/` in
`suite/`, `quota-rerun/`, `tutorial-fixture-rerun/`, `linux-export/` and
`android-static/`. Runtime export evidence remains applicable because the final
change corrected only the legacy test.

The four broad tasks remain active and the core gate open. Remaining limitations
include the measured synchronous journal stalls, Android/device execution,
Windows toolchain/native prerequisites, production tournament progression/rewards,
full-lifetime replay/archive behavior, arbitrary stack recovery, and user-facing
corrupt-save repair. IconsTD/EmpireIcon implementation remains blocked. Work stays
reviewable and uncommitted in the isolated checkout, without merge or deployment.
