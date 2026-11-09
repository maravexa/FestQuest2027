# ADR 0145: Asynchronous session persistence

Status: accepted — bounded implementation verified; full acceptance remains open

Date: 2026-11-03

## Context

[ADR 0144](0144-card-session-recovery-refinements.md) reduced redundant storage
work, but its approximately 83 ms synchronous desktop sample still left the
performance gate open. Moving storage work off the frame path must not transfer
mutable match state to a worker or allow an older save to overwrite retirement.

## Decision

A shared `AsyncSessionWriter` admits exactly one detached job at a time. The job
owns its own `ActiveSessionStore` and receives plain JSON payload/context data.
It does not access an engine, autoload or scene object. The initiating profile
and session scope are immutable for the writer's lifetime. Main-thread code polls
the result and only adopts a new revision after confirmed successful persistence.

The autosave coordinator coalesces requests while a job is pending. Capturing and
copying authoritative state remains main-thread work and must be measured rather
than hidden in a worker timing. The most recent completed checkpoint remains the
recovery point if the process terminates before a pending job completes.

Profile deletion is also a synchronous barrier, before any profile-directory
removal, whether the profile is active or inactive. A shared weak writer registry
supports `drain_profile(id, dir)`: join only matching jobs while retaining their
results for the owning coordinator to consume. A worker must not outlive directory
deletion and recreate the removed profile before a later switch signal arrives.
This is not global cancellation and introduces no worker access to autoloads.
Verify deletion through the actual ProfileMgr path with a scheduled write, then
advance frames and assert that the removed scope remains absent.

Explicit save, pause, terminal capture and retirement are synchronous barriers.
They drain the pending job before performing the existing durable operation.
An unfinished worker must never commit an older active generation after a terminal
tombstone or an explicit newer checkpoint. Failed jobs remain visible to the
coordinator; queued work does not count as a durable save. If threads are unavailable,
fall back to the synchronous path with the same validation and error semantics.

This extends ADR 0144's bounded storage optimization and preserves ADR 0143's
schema, identity/revision checks and fail-closed corruption handling. It does not
establish multi-process writing, power-loss/fsync durability, arbitrary engine
snapshots or asynchronous native replay.

## Elements journal write amplification

Elements has no native authoritative snapshot API. Its performance adapter
therefore reduces journal rewrites without claiming bounded replay or incremental
engine checkpoints. A versioned manifest references immutable, content-hashed
chunks of 32 accepted commands plus a tail shorter than 32 commands.

Chunk files are bound explicitly to profile, game and session, with bounded
names, counts and sizes. Stage and verify a chunk before publishing its reference
through the existing ActiveSessionStore. Restoration validates every referenced
hash and binding before running the existing deterministic replay. Missing or
corrupted content fails closed and remains preserved; do not fall back to an
older manifest and silently lose accepted commands.

The complete `export_recovery` representation remains the portable legacy API.
Unreferenced chunks left by a crash are not committed state. Retirement does not
delete chunks that the previous valid generation may still reference; bounded
orphan cleanup is deferred. Measure growing natural and synthetic journals.
Total native reconstruction remains linear and must be reported separately from
the reduced per-action storage cost.

The synchronous restore API remains available to tools. Production replay instead
runs on the main thread with a frame-time budget, yielding with cancellation and
profile guards. Native execution is not moved to an unsafe background thread.
The detached candidate is published only after complete verification. During
restore, the menu blocks duplicate resume and new launches and permits cancel
without deleting the saved session. Test cancellation and profile changes during
a yield, followed by a successful retry.

The baseline 2,048-command real accepted-configuration fixture measured about
93.9 ms full export plus 144.7 ms storage per checkpoint and 17.81 seconds restore.
Chunk storage and frame yielding address different costs. Reconstruction remains
O(n); improved responsiveness is not constant-time recovery or a native checkpoint.

## Campaign settlement and reward presentation

Graded local Standard/XL Campaign recovery captures season, tier, faction and
multiplier. Freeze terminal outcomes using the existing adjacent-tier tables and
spin counts owned by
[`slot_machine_controller.gd`](../../../icons_tcg/ui/slot_machine_controller.gd)
(`TIER_WIN_CHANCE`, `OUTCOME_SAME_TIER`, `collectable_chance`,
`ADJACENT_OUTCOMES` and `TIER_SPINS`); recovery must not reroll them.
Atomically commit base progression,
currency and the reward-entitlement receipt. Each subsequent spin atomically
claims its frozen prize and cursor together with collection/art/currency changes
before animation, following the existing alternate-provider presentation pattern.

Keep the terminal session until every entitlement has been claimed. On resume,
display already claimed rewards and continue remaining spins without regranting
earlier prizes. Custom reward presentation adds only the needed art/jackpot signals;
simulation and receipts remain authoritative. Tutorial and tournament recovery
remain unsupported. This extends the Quick Play-only settlement boundary in
ADR 0144 for the verified Campaign scope; it does not authorize broader modes
without equivalent capture and interruption evidence.

Defeat freezes the rolled penalty. The first settlement clamps it to the actual
balance and persists the effective delta in the receipt; retries do not reroll or
recharge the original amount. Card, art, skin, jackpot and miss claims each advance
the durable per-spin cursor before cosmetic presentation. Supported production
recovery is local Quick Play and graded Standard/XL Campaign, excluding tutorial,
tournament and LAN.

## Verification requirements

Exercise coalescing, detached-input mutation isolation, failed writes, stale
revisions, immutable profile scope, thread-unavailable fallback and draining before
explicit save/terminal/retirement. Prove no old worker generation can resurrect a
retired session. Measure main-thread capture/copy, worker storage and barrier
latency separately on real payloads; a lower frame-path cost does not remove total
work or imply an Android budget.

Campaign capture, base settlement, every spin claim and retirement require
fresh-process interruption checks, including a resume after claim but before
animation. Command coverage and full exported TCG validation are parallel scoped
work. Their concrete designs and verified results will be recorded separately;
this decision alone closes none of their acceptance criteria. Core acceptance
remains open, and IconsTD/EmpireIcon implementation remains blocked.

## Verified implementation measurements

The asynchronous-writer behavior check passes in the integration suite described
below. For the actual 168,551-byte TCG payload across 12 writes,
main-thread submission measured 8,593 microseconds mean, 8,314 p50 and 11,072
maximum. Total worker completion measured 118,512 microseconds mean, 123,131 p50
and 132,323 maximum, while 208 frames were serviced. These describe different
portions of the operation; worker completion time is not submission latency.

Authoritative snapshot capture is excluded and remains approximately 20 ms.
The earlier 83 ms synchronous figure was measured in the preceding session under
different concurrent load, so these observations do not establish a controlled
end-to-end speedup. Android/device budgets and the performance gate remain open.
These measurements do not include device or physical interruption acceptance.

Command-journal coverage has expanded in isolated fixtures to specials, conjure,
recycle, Restless and launch actions. It remains opt-in because production direct
volleys and timing paths are not fully captured. The full stripped Linux TCG
product proof passes the bounded cases described below; Android and broader
cross-platform acceptance remain open.

The strengthened Elements fixture uses 2,048 unique accepted synthetic native
configuration commands. The full portable journal is 401,414 bytes and the manifest
6,348 bytes. Full export plus storage measured 91.224 + 132.387 = 223.611 ms,
versus 8.931 ms incremental saving with an actual new 6,330-byte chunk. The 128-
and 512-command cases wrote new chunks in 5.516 and 6.279 ms. The 32-command
failure/retry case deliberately reused an orphan blob and is excluded from the
new-write claim. Normal saves copy at most 32 commands. Earlier deduplicated
measurements remain background diagnostics, not this milestone's primary evidence.

Cooperative restoration took 18.538 seconds overall, yielding after eight commands
or eight milliseconds. A single native operation and synchronous materialization/
setup validation remain non-preemptible. This synthetic workload does not establish
typical-gameplay latency, constant-time restore or a closed performance gate.

## Verification and remaining scope

All 27 behavior selectors passed. The runner's aggregate source-stability flag
names only `tools/verify_tcg_packaged_recovery.py`, whose proof-marker expression
changed during the run; that Python harness was not invoked by the behavior suite.
No Godot/runtime source changed during it. Preserve that aggregate flag rather than
relabeling its result. A subsequent strengthened unique-chunk fixture passed 34
checks with unchanged sources. The coverage record attributes these checks exactly.

The updated full stripped Linux TCG product proof passed 14 stages: preparation,
import, export and 11 runtime invocations covering the selected recovery and
settlement cases. Parser coverage was 1,227 scripts; seven Python generator tests
and the 27-file documentation check passed. These checks do not certify Android
packages/devices or every product route.

Evidence is retained in the task workspace under `verification/session4/`, including
`suite/results.json`, `unique-chunks/results.json`, `exported-tcg/report.json`,
`parse.log` and `coverage.json`. The existing export, settlement, command and
performance tasks remain active. Open scope includes Android/device acceptance,
production direct-volley/timing journal coverage, unsupported tutorial/tournament/
LAN recovery, native checkpoints/constant-time restore, synchronous preparation
and capture budgets, orphan cleanup and corrupt-input repair. Core acceptance
and downstream IconsTD/EmpireIcon implementation remain blocked. The work is
reviewable in the uncommitted isolated checkout, without merge or deployment.
