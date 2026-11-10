# TCG autosave, queue and checkpoint-barrier batch — 2026-11-10

Status: bounded implementation verified; core/device acceptance remains open.
Mara authorized these remaining performance targets after the capture batch.
This patch builds on the previous uncommitted work at `main`
`4def3d4881ea384c9087670ea9ad9489475e9141`. Earlier code, plans, evidence,
profiles and releases are preserved. No subsequent feature batch, release,
data migration or infrastructure change was performed.

## Implementation and costs

[ADR 0162](../architecture/decisions/0162-session-validation-traversal.md)
owns the shared traversal optimization and immutable-text job boundary.

- The [Store](../../shared/persistence/active_session_store.gd) checks primitives
  inside their parent loops and recurses only into containers. An independent
  copy of the original validator checks identical types, finite/safe numeric
  bounds, String/StringName keys, depth, alias and cyclic-input behavior. The
  proven native-copy depth threshold remains 16 and full-record limit remains 64.
- Optional `commit_json[_receipt]` / `prepare_json_commit` and
  [Writer](../../shared/persistence/async_session_writer.gd)
  `submit_json[_receipt]` seal immutable payload text, detached context text and
  scalar metadata. A worker parses a new private graph, builds its own bound
  envelope and validates the whole record. Generic graph APIs retain validation
  before copying. Malformed text can be admitted to a job but cannot be reported
  as a successful durable save. Threadless fallback consumes the same job
  synchronously; its work remains on the main thread.
- The [journal](../../icons_tcg/scripts/persistence/tcg_command_journal.gd)
  optionally exports frozen text from canonical JSON/checksum work it already
  performs. Public ordinary export shape remains unchanged. The
  [coordinator](../../icons_tcg/scripts/persistence/tcg_session_coordinator.gd)
  retains this private text beside its accepted graph and uses it only after a
  new live snapshot and exact continuity comparison. New segments invalidate
  both together. Tutorial/unmapped/terminal fallback paths retain graph APIs.
- Parsed data already has the legacy numeric/StringName normalization. Avoid
  the second full serialize/parse pass and graph handoff copy. Exact normalized
  schema-1 results, record bytes and checksums match graph commits. Both disk
  generations are still freshly read/hashed; CAS, no-op, corruption preservation,
  tombstones, revision/size bounds, flush/readback/rename, job ownership and
  lifecycle drains remain in place. This adds no OS fsync/multi-process guarantee.
- Costs include a retained serialized journal representation and transient
  parsed graph. Heap use was not profiled; the record still has an 8 MiB final
  UTF-8 limit. Small context validation/serialization remains on the submitting
  thread. The new opt-in transport adds API/test surface and can report payload
  validation errors at completion instead of submission. Existing visible
  coordinator failure/retry behavior remains covered.

## Fresh like-for-like measurements

Pinned Godot `4.7.2.stable.official.ed1daf0bf`; archive SHA-256
`cadd3204e728a35d3f13adb7fd0d7902636b79f6b95c40c265eb73b6c35329e4`.
Linux x86-64, Ryzen 7 1700, 16 logical CPUs, headless, same warm imported assets
and byte-identical UI fixture scripts. Each check gets fresh writer/reader
processes and disposable XDG directories; no personal profile is copied.

After the usage interruption, three fresh before/after pairs ran sequentially
on November 10 from 00:58 UTC, alternating order (before/after, after/before,
before/after). Before is the completed capture-batch source; after is this batch.
The preserved November 9 preliminary run is supporting evidence only. No
concurrent Godot/export job was started by this task during these measurements.
Desktop load, CPU clocks,
power and thermals are uncontrolled; recorded one-minute load was 1.84–2.13 at
pair starts. These are elapsed intervals, including possible descheduling,
not CPU-cycle measurements or physical Android input/frame latency.

The unchanged long fixture uses two 30-card Scraphopper decks, seed 9123456,
Instant animation, human first, 10,000 HP and 33 real mounted UI end-turn/AI
handoffs. Steps 32/33 contain 1,137/1,174 events. Every writer/reader verifies
exact authoritative recovery. All twelve fresh before/after long writers share
state digest `02563c0de5c38d20742a117cea37407dab6447046f021ec744255bf2b925313b`.
All 99 final autosave actions each submit/complete one non-no-op job with one
scheduling frame and no error. Startup jobs are drained/accounted separately.

Milliseconds below are the median of each run's step-33 sample; parentheses show
the three after samples' range. Journal preparation and completion are two main-
thread windows within action time. Autosave main work sums capture/handoff/finish
windows; it is not the entire queue await. Whole-queue await includes scheduling,
main work, worker execution and polling. Worker time is elapsed worker commit,
not pure disk time or main-thread time. Manual barriers are separate experiments
that drain and freshly capture/compare/commit. Nested phases must not be added
to their parents or treated as independent work.

| Scope | Before median | After median (range) |
| --- | ---: | ---: |
| UI action wall time | 371.963 | 374.318 (369.434–380.617) |
| Journal callbacks, within action time | 326.626 | 328.756 (324.755–333.953) |
| Cumulative autosave main-thread work | 163.885 | 91.460 (89.431–91.690) |
| Whole-queue await after action | 314.148 | 243.865 (240.321–244.406) |
| Worker commit elapsed | 82.852 | 88.266 (87.142–90.489) |
| Durable completion observed from capture start | 256.568 | 184.479 (181.236–184.796) |
| Scheduling delay before capture | 57.598 | 59.099 (59.097–59.944) |
| Separate synchronous checkpoint barrier | 245.480 | 183.610 (182.023–191.221) |

Observed step-33 reductions are 44.2% in cumulative autosave main work, 22.4% in
whole-queue await and 25.2% in the separate barrier. Scheduling policy is unchanged:
its ~59 ms delay still represents one headless scheduling frame. Journal callback
and action wall time are essentially unchanged; this batch does not claim a
further capture-latency improvement.

At step 33, autosave submission fell from 76.486 ms to 0.401 ms median; fresh
capture/continuity still costs 91.030 ms after (87.369 ms before). The exact
match comparison is nested within capture (~41.848 ms after). Worker elapsed
rose from 82.852 to 88.266 ms median (6.5%). Its new median parse/validation
windows are 25.017/27.113 ms. The old worker's normalization window was 43.113 ms;
the new separate normalization window is zero because parsing already normalizes.
Validation moved into the worker and became cheaper; it was not removed. Final
encoding remains ~27 ms and write/readback/rename ~2 ms. Avoiding the handoff copy
and duplicate full serialization gives an observed queue/barrier saving beyond
just moving work. Read/hash/cache phases and all raw timings remain in evidence.

Across the 33 correlated growth steps, per-run mean main work is
94.270–95.167 ms before and 65.413–65.673 ms after; nearest-rank p95 is
113.475–122.414 before and 85.164–86.080 after. Queue means are
209.910–210.728 before and 179.806–181.788 after. Manual barrier means are
139.905–145.310 before and 119.945–120.390 after. These growth samples are not
an independent latency distribution; initialization and 32/33 rollover remain
included. First-action/journal cost and long fresh history traversal remain.

The earlier capture report's 167.510/335.118/257.352 ms main/queue/barrier medians
are historical, uncontrolled-load observations. They are not the denominators
for this batch's percentage claims. The fresh immediate-before measurements
above are the primary comparison. The component validator probe used a 336,678-
byte real record and seven paired calls (~28.5 ms optimized vs ~68 ms original);
it isolates traversal, not the whole save. Early inline-match variants were
slower and are retained as experiments rather than accepted improvements.

## Recovery, compatibility and verification

The installed [compatibility policy](../../icons_tcg/data/recovery_compatibility.tres)
retains the earlier exact capture implementation binding and adds only this
verified complete TCG source identity:
`d4f9b1a46b5c3810234bbd21dd3d4bc02812ab54b9e3f597b722daf0a2d29621`
→ compatible rules
`ca2aa9bceadd1863f7bb3f7fbb810b01bb47d37bd6152c28aedb23cd3199335c`.
Actual build/source provenance remains the actual hashes; unknown or changed
implementations cannot inherit the alias. Checkpoint v3, journal v2 and Store v1
remain unchanged. This establishes bounded equivalence to the verified baseline,
not compatibility with arbitrary engine/build/rules/content changes.

- 32 distinct selectors pass across the final 28-selector regression suite,
  two short mounted restart checks and six alternating long two-selector suites.
  All have zero strict-log errors and stable executable sources. The new tests
  include 332 base validator checks (341 with the real-record probe), 56 JSON
  writer checks and 10 coordinator transport
  assertions. Existing recovery coverage includes timed/direct-volley, Campaign,
  tutorial, terminal/reward batching, RNG/order, actual failed-write UI, profile
  lifecycle, and shared Elements recovery/chunk cleanup.
- Ten immediate-before/new cross-version cases pass in both directions for
  shared Store, TCG checkpoint, command journal, actual menu restart and native
  Elements authoritative recovery. Four additional committed-`4def3d48`/new cases
  pass in both directions for checkpoint and actual mounted UI restart. These
  compare subsequent real combat/AI and strict state without duplicate effects.
- Parser: 1265 scripts checked, 0 new failures, 0 known-broken.
  Python build-manifest/platform checks: 15 pass.
- The November 9 preliminary four-selector UI suite passed and is retained in
  `ui-run-1`; it is not pooled into the fresh alternating comparison. The first
  validator fixture timed out on a mixed-indentation parse error; corrected tests
  pass. Slower/limited initial traversal variants remain in `validation-*`.
  These failed/experimental invocations are not relabeled as passing.
- Existing UID text-path fallback/item warnings remain in logs. Current accepted
  suites have no strict script/error/failure lines; this does not claim warning
  cleanup or close historical rendering issues.

The [plan](../plans/mini-game-foundation-refactor.md) and
[selector matrix](../games/icons-tcg/verification.md) reflect this bounded batch.
Finished championship reward recovery remains separate from unsupported active
bracket recovery. Physical Android lifecycle/render/performance, fresh stripped
exports, Windows prerequisites and complete core conformance remain open. The
functional threadless test does not establish a threadless performance budget.
No new resume/startup performance claim is made; mounted fresh-process recovery
is checked for correctness. The historical dummy-texture/RID failure remains
unexplained by these clean runs.

CI was checked again: [Elements integrity](https://github.com/maravexa/FestQuest2027/actions/runs/42568719046)
succeeded; [shared contracts](https://github.com/maravexa/FestQuest2027/actions/runs/42568719091)
failed at pinned Godot installation before behavior jobs, with evidence-upload
failures. Earlier logs recorded HTTP 504. Local checks do not turn that remote
run green. No CI rerun or infrastructure repair was performed.

Evidence, commands, source hashes, raw timings and disposable profiles are at
`/home/mara/Documents/Codex/2026-11-09/task/save-latency/`.
`measurements.json` preserves every action/stage; `paired-conditions.json` records
run order, time and load. `repeat_pairs.py` reproduces the six alternating paired
runs against the retained source projects. `regression/results.json`,
`cross-compatibility/results.json`, `parse/results.json`, `python-tests.log` and
`verification-summary.json` join checked outcomes. `integration.json` records
scoped source-hash verification against the original prior-work manifest.

Reproduce the mounted checks on an unchanged, normally imported source snapshot:

```sh
python3 tools/run_tcg_contract_checks.py --godot /path/to/godot-4.7.2 \
  --checks tcg_live_journal_performance tcg_live_journal_autosave \
  --timeout 180 --output /disposable/evidence/run-1
```

Repeat three times per retained source version, alternating order and keeping
conditions comparable. The runner creates isolated profiles but does not import
assets. Use `session_plain_data session_json_writer tcg_save_transport` for the
new boundary checks and the documented recovery selectors for affected flows.
