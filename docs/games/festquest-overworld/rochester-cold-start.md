# Rochester cold start

## What the loading veil reports

The same existing veil covers Start Game, routing/VR, Continue and Dev fast
travel. It names the actual work (survey data, bridge alignment, terrain,
routing, city index, road markings, landmarks, water, vehicles and map setup).
Resource loads show completed requests out of requests started. The downtown
or fast-travel progress bar shows **tiles ready**, with a tile counted only
after its visuals and collision have been published. Resident destination
tiles count immediately. For work without a reliable denominator the veil
shows the current activity and portal animation, not a fake overall percentage
or time estimate. Uncounted phases clear the previous counter.

The initial downtown 3×3 readiness limit is unchanged. For fast travel, the
origin stays resident while the existing paced tile builder stages the
destination. Input and player physics stay off until a real floor/vertical
clearance check succeeds and the veil lifts; rejected destinations leave the
initial position and map workflow intact. This does not claim cold startup or
shader compilation is now faster. The progress contract is checked as part of
`tools/verify_festquest_loading_veil.tscn`, including the real title, VR return,
a cold I-490 upper-deck trip, invalid boot recovery and Continue. Set
`FQ_LOADING_LAYOUT_QA=1` with a native renderer for the landscape-floor, 4:3
and widescreen geometry checks.

## What costs time

Measure the actual Start Game button in a fresh Godot process, not an in-editor map refresh. `tools/verify_festquest_loading_veil.tscn` exercises the production title/creator/map path. `FQ_LOADING_TRACE=1` records scene-thread stage wall time and worker CPU wall time; native runs count actual frames drawn. The veil's p95 and worst frame are different metrics from time to a driveable map. A new XDG profile gives fresh user and shader caches without touching the player's saves. It does not flush the operating system's filesystem cache. Use the same renderer, resolution, settings and concurrent workload in comparisons.

Headless reference before changes: 30.0 s from Start Game to reveal. Roughly 8.6 s was road/terrain/building index preparation, 11.0 s was the on-scene traffic paint/signal phase, and 4.3 s was the nine spawn tiles. Moving the paint job off the scene thread alone brought p95 frame gaps from 34 to 11 ms but still took 29.4 s: more responsive, not meaningfully faster. Worker timings isolated 8.35–9.84 s in bicycle paint tessellation.

### Matched native comparison

One quiet two-run pair on Xena (RX 6700 XT, Godot 4.7.2 Compatibility/OpenGL, Wayland, 1920×1080). Each run used a new user and shader profile. The integrated wardrobe and world work were present in both. `FQ_LOADING_REFERENCE_PIPELINE=1` restores the runtime-paint and original visual warmup paths for an isolated fixture; it is not a game setting.

| Start Game metric | Runtime reference | Cooked production |
|---|---:|---:|
| Driveable spawn data ready | 43.36 s | 35.35 s |
| Veil fully down, controls restored | 45.11 s | 37.07 s |
| Traffic paint and signal main-thread phase | 12.84 s | 2.87 s |
| Frame interval p95 while loading | 84.9 ms | 50.0 ms |
| Worst frame interval | 2,642 ms | 1,293 ms |

The production trace reused 30/30 tiles in 0.232 s and drew 1,218 veil frames. Both tests passed the collision, active input guard and live spinner checks. This is an eight-second (18%) reduction, not a promise of smooth or instant cold starts. Near-tile generation and upload still took 12.6 s and index preparation 8.2 s in that production trace. Scene/rig asset prefetch overlaps work but is not independently demonstrated faster; the shared resource stage actually increased because it now names a larger readiness barrier.

### Signal phase follow-up

A separate headless same-build pair (`FQ_LOADING_REFERENCE_SIGNALS=1` for the first run) moved the still-live signal layout and marking math from the scene thread to the existing data worker. Scene-thread signal time fell from 2,532 ms to 27 ms, and p95 loading-frame gaps from 12.3 to 10.6 ms. It still takes 2.41 s to compile on the worker; overall reveal was 21.24 vs 20.97 s, too close to claim a separate cold-start wall-time improvement. The loader stayed responsive rather than doing that work on drawable frames. The signal verifier matched the exact mesh inputs, plans and approach geometry for all 32 accepted sites and rejected a mismatched GIS source. Controller creation, plan validation and publication are unchanged on the main thread.

## What shipped

- Cook the authored paint offline into per-tile payloads. The 1.7 MiB bundle preserves all 125 layouts, symbols and exact projected triangles across 30 tiles. The worker hashes the production sample inputs for each tile (widths, actual position/height, stationing, crossings and source ownership). A missing/invalid pack or changed tile rebuilds the exact paint instead. The pack is read-only and shipped in the full game desktop exports, not written into player storage.
- Prepare static signal geometry on the exclusive data worker; share its output with the existing controller install and rendering paths.
- Request Rochester's known PackedScene alongside the shell and avatar and retain it through the handoff. Continue and unrelated maps still resolve their requested target normally. The explicit loading screen remains live across the swap.
- On Compatibility, present the first real avatar geometry in existing material-family batches. This spreads some driver work, but cannot make a single GL shader compilation interruptible.
- Preserve the 3×3 spawn safety ring: the first reveal still waits for the actual terrain colliders and both rides. Traveling away while a tile is building may free its unattached node; the continuation now exits before handing a freed object to a typed method.

Paint-cache replay verified byte-for-byte geometry, 30/30 matched tile digests, no runtime compile and stale section rejection. For regeneration run the bake fixture with a disposable `FQ_CONTRACT_USER_ROOT` and pass the output path after `--`; rerun with no path to check parity. Bump the bake schema if changing paint geometry itself (e.g. icon outlines, offsets, tessellation), then regenerate `ff27/data/rochester/rochester-bicycle-paint.bin.gz`.

## Expanded street network: parallel CPU preparation

The expanded city compiles 45,924 directed road segments. Previously the existing background job made its topology, junction cuts, stationing, signal layouts, and bicycle paint serially with the terrain/route indexes and cartography. Split those independent groups across the existing job and one joined helper. The two groups only share the road rows, DEM, and fully prepared alignment and cut tables for reads. The main-thread publication gate, terrain/road coverage, visuals and spawn ring are unchanged. Devices with fewer than four logical processors, the web build, and a failed thread start use the same serial compiler. Parallel branch timings overlap and should not be added to estimate elapsed time.

A same-process Xena test with identical source assets measured **14.20 → 9.94 s** data-prep wall time (4.26 s, 30%). The test compared 15 SHA-256 fingerprints of exact outputs including topology, junction meshes/cuts, stationing, grade and guard samples, terrain seating, directed route graph input, coverage, cartography, paint and signal plans. All matched across the full network. To compare the old scheduling on the actual cold-start fixture, set `FQ_LOADING_REFERENCE_NETWORK_SERIAL=1` under a disposable `FQ_CONTRACT_USER_ROOT` only. For exact output parity run `tools/verify_rochester_parallel_boot.tscn`.

A separate frozen-source native pair on Xena (Godot 4.7.2, RX 6700 XT, Compatibility/OpenGL, fresh Wayland/user/shader profiles) exercised actual Start Game through fully interactive spawn with the contemporary bridge and expanded street assets. Both variants hit 16 bicycle-cache tiles and rebuilt the same 14 after newer deck geometry invalidated their input digests. Both passed input lockout, live veil, nine collision-ready tiles, and both vehicle checks.

| Expanded-world native metric | Serial | Parallel |
|---|---:|---:|
| CPU data preparation | 18.17 s | 14.26 s |
| Spawn ready | 42.81 s | 38.10 s |
| Full reveal and player control | 45.64 s | 40.80 s |
| Loading frame interval p95 | 29.2 ms | 27.6 ms |
| Worst loading frame interval | 1,600 ms | 1,532 ms |

The fresh render pair cut 4.84 s (10.6%) from the full reveal. A pre-ready sample for the parallel game reported 1.45 GiB peak resident memory so far; there is no matched end-of-run peak to compare. The native benchmark copied 50 MB of changing source, reused fixed import assets as read-only inputs, and removed its temporary project copy. The 14 correct paint-cache rebuilds took about 4.4 s in either run; recook the derived paint only once bridge data is settled. It is not a reason to bypass digest checking.

## Next changes in order

1. **Cook persistent world data**: extend the pattern to frozen junction mouths, terrain collision buffers and signal marking plans. Give edited chunks the same digest-divergence fallback. Keep authored terrain and route semantics, and compare baked-versus-live arrays before replacing any critical data.
2. **Stage the reachable world before detail**: collision and immediate visibility have deadlines; skyline, distant water, foliage, crowds and material variants have separate priorities. Keep the spawn ring atomic, then prefetch ahead of vehicle motion and bound the per-frame main-thread upload. A GPU experiment should first split first-visible-frame, collision-ready and CPU/GPU frame pacing, not simply mask a hitch with a spinner.
3. **Evaluate another renderer as a measured option**, using actual Steam Deck/Xena routes and content. Godot documents renderer-specific pipeline precompilation and monitor counters; do not assume settings switches reproduce another engine's performance or change the default for players before A/B testing.
4. **Gate releases with matched traces**: fresh-profile cold, warm repeat, VR return, and sustained first-drive frame pacing. Track wall time, p95/p99 and max frame gap, first input, memory, worker queue and stale tile cancellation. Averages hide the frame misses the player feels.

References: [Guerrilla Games: Streaming the World of Horizon Zero Dawn](https://www.guerrilla-games.com/read/Streaming-the-World-of-Horizon-Zero-Dawn), [Godot background loading](https://docs.godotengine.org/en/stable/tutorials/io/background_loading.html), [Godot pipeline precompilation](https://docs.godotengine.org/en/stable/tutorials/performance/pipeline_compilations.html), and [Godot thread-safe APIs](https://docs.godotengine.org/en/stable/tutorials/performance/thread_safe_apis.html). [Guerrilla Games: deterministically packaging Horizon Forbidden West content](https://www.guerrilla-games.com/read/space-efficient-content-packaging-for-horizon-forbidden-west) also describes the tradeoff between a larger install and less runtime I/O. The comparable design principle is precomputing expensive static data and only making nearby world content resident; the implementation here remains Godot-native.

### Actual Xena High profile, two renderers

Fresh private profiles, copied High video preferences only, actual title to
Rochester, 1080p. The project selects Compatibility normally. The final 30
vetted bicycle tiles replayed with no live rebuilds.

| Setup | Controls restored | Longest frame gap | Navigation-to-ready gap |
|---|---:|---:|---:|
| Default Compatibility, High | 37.83 s | 1.53 s | navigation CPU steps 0.14 s |
| Forced Forward+, High, late graphics profile | 61.17 s | 23.64 s | 23.64 s |
| Forced Forward+, same High, early graphics profile | 49.20 s | 9.25 s | 1.96 s |

The 23.64 s gap reproduced after the UI and water work, when applying High
effects to a fully populated viewport; 65 demand-draw pipelines were compiled
in that interval. The fixed run compiled 3 at readiness and passed the
explicit 10 s maximum-gap fixture. It retained 2× MSAA, SSAO, SSIL, AgX,
the actual 3×3 spawn colliders and both rides. The shared clock can refresh
its default tonemap without resetting the viewport profile or recompiling
the complete quality state. The remaining 9.25 s gap is on the first spawn
tile, alongside 24 demand-draw pipelines, so this is not yet a smooth cold
start. Separate tile CPU build, install and render measurements before
changing content budgets or moving all the cost to the first interactive
frame. See [Godot's pipeline counters](https://docs.godotengine.org/en/stable/tutorials/performance/pipeline_compilations.html)
for what the counters do and do not prove.

### First-tile Forward+ High rendering

A matched 1080p native comparison used the final roadside source at
`84a3871a`, fresh caches in each run, and the same High video settings.
CPU measurements time around the synchronous node publication (which
includes registering existing collision); frame gaps and pipeline monitor
deltas capture the following draw. They do not distinguish individual GPU
shaders or measure GPU time.

| Metric | Same-frame publication | Material families across veil frames |
|---|---:|---:|
| Synchronous first tile node/collision publication | 1.40 ms | 1.52 ms |
| Worst first spawn-tile frame | 10,460 ms | 2,443 ms |
| Demand-draw pipelines on that frame | 26 | 2 |
| Worst loading frame anywhere | 10,460 ms | 5,714 ms |
| Fully restored player controls | 51.46 s | 51.14 s |
| Worst frame in first five seconds after reveal | 286 ms | 278 ms |

The staged run rendered all first tile material families before clearing the
veil. Both sides reached the same nine real spawn colliders and both rides;
2× MSAA, SSAO, SSIL and AgX stayed enabled. Both logged zero demand-draw
compilations in the first five seconds of play and exited normally afterward.
This reduces freeze length, not overall load time. The remaining longest
gap was the pre-map shell, outside the first-tile change. No change to
default Compatibility, graphics preferences, or saves is needed.

For focused reruns set `FQ_ROCHESTER_TILE_TIMES=1`,
`FQ_LOADING_TRACE=1` and `FQ_LOADING_POST_SECONDS=5` through the isolated
`--cold-release` runner. Record process exit as well as the frame metrics.

A separate native test exercised the normal Forward+ High branch (no
experimental switch) and immediate exit. It passed the same input guard,
render settings and physical spawn checks, the 9 s maximum-gap budget,
and exited normally.
