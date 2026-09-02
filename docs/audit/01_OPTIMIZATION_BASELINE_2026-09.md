# Optimization Audit Baseline — 2026-09

This is measured audit evidence, not a standing performance contract. Baselines use Godot 4.7.1 and the repository state assessed in September 2026.

## Applied, validated export reductions

Full Windows, Linux and macOS presets exclude the intentionally retained simulation output cache (`tools/tcg_sim/out/*`) and the currently unused ModularOutfitsFantasy asset tree.

| Change | Full Linux PCK reduction | Validation | Risk |
| --- | ---: | --- | --- |
| `tools/tcg_sim/out/*` | 485.9 MB | PCK assertion and packed boot | Low |
| `ff27/assets/gear/ModularOutfitsFantasy/*` | 317.5 MiB beyond cache exclusion | PCK assertion and packed boot | Low |

The resulting full Linux PCK was 641.1 MB. `tools/tcg_sim/out/` remains in the repository deliberately as development cache; it is only excluded from shipping products.

## Closed size ideas

Terrain and fitted-hair PNG sidecars must remain packaged. `ResourceLoader.get_dependencies()` reports all 146 terrain PNGs as imported-model dependencies of the 89 terrain GLBs, and all 56 fitted-hair PNGs as dependencies of their 47 models. Embedded bytes in a GLB are not evidence that Godot can omit its sidecars.

Universal Base `Origin at 0` and Unity alternate folders remain a deferred, high-confidence full-build candidate (~18.2 MiB PCK estimate). It requires a feature-gated export/AssetManifest change plus Character Creator, avatar save/load, and picker regression coverage; do not apply a raw filter.

## CPU baselines

| Workload | Measurement | Scope |
| --- | ---: | --- |
| TCG full-grid AI sweep, no mods | 18.42 ms/match (972 matches) | synchronous real match engine |
| TCG targeted Arcane Academy cells, no mods | 21.75 ms/match (350 matches) | illustrates matchup variance |
| IconsTD deterministic Wave-40 engine case | 67.56 us/tick; 14,800.8 ticks/s | pure simulation, no rendering/tree |
| TCG deterministic phase probe (10 matches) | 16.73 ms mean; PLAY 14.75 ms (89.7%) | phase timing only; includes AI decisions and combat |

The TD result comes from `tools/bench_icons_td_engine.gd`: real Throne Siege Wave-40 payload, fixed eight-tower layout, 1/60 s updates, five matching terminal signatures. It is a CPU simulation baseline, not a desktop frame-time claim. `tools/bench_tcg_phase_timing.gd` is observation-only and proves that the real PLAY phase dominates this representative match; finer separation of AI scoring, action application, and combat needs either targeted production instrumentation or a script-profiler capture.

## Runtime measurement backlog

1. **TCG sweep call tree and allocations** — high value; measure before changing hot loops. The historical aura hotspot was already resolved with a deterministic regression check.
2. **IconsTD preview targeting** — profile at high enemy density before changing the intentional per-frame cursor behavior.
3. **Empire HUD binding** — 5 Hz refresh, not an emergency; measure under populated skirmish before event-driven redesign.
4. **FF27 chunk streaming and ocean renderer** — renderer-dependent and deferred with 3D profiling.

## Dependency-audit backlog

No production script is proven unused solely by a missing text reference. The 18.1 KiB legacy TCG generic-effect cluster (`effect_resolver.gd`, `effect_damage.gd`, `effect_heal.gd`, `effect_repair.gd`, `effect_steal.gd`) and its sole, already-broken test-scene caller were retired after dependency tracing. Live play uses `DamagePipeline` and `TCGMatchManager`.

`EditorShell`, `UIRichText`, and `CurrencyFormatter` are isolated high-confidence cleanup candidates. The FF27 tactical/legacy cluster, datashard opener/loot pair, character bridge, and procedural harvesting scenes remain validation-required. Editor plugins, tools, plugin API, and example mod hooks are dynamically reached or deliberate development surfaces and are not dead-code candidates.

## Profiling harness

The title-screen Profiling menu writes bounded monitor captures to `user://profiling/`: 5 s warmup, 30 s sample period, 4 Hz samples. It records FPS, process/physics time, CPU/GPU render time, draw calls, primitives, objects, nodes, and texture memory. Its first TD report was valid but included scene ramp-up, so it is a pipeline validation rather than a stable late-wave comparison.

## Prioritized backlog

| Rank | Finding | Impact | Expected gain | Risk / effort | Recommendation |
| ---: | --- | --- | --- | --- | --- |
| 1 | Full exports carried sim cache and ModularOutfitsFantasy | distribution size | **803.4 MB PCK removed** | applied | Retain export filters and PCK assertions. |
| 2 | TCG PLAY consumes ~90% of headless match time | simulation throughput | unknown until async-safe attribution | Medium / Small | Capture a real script-profiler trace or add an async-safe observer before optimizing. |
| 3 | TD CPU benchmark lacks per-function attribution | simulation throughput | unknown; 14,800.8 ticks/s baseline | Low / Small | Use the deterministic Wave-40 harness as the regression baseline for any targeted change. |
| 4 | Universal Base alternate export folders | full-build size | ~18.2 MiB PCK | Medium / Medium | Deferred; only implement with feature-gated manifest pruning and avatar regression coverage. |
| 6 | Isolated helper scripts | maintenance | small | Low / Trivial | Runtime-validate `EditorShell`, `UIRichText`, `CurrencyFormatter` before removal. |
| 7 | Terrain/fitted-hair PNG sidecars | none — unsafe idea | do not pursue | High / N/A | Preserve: imported models hard-depend on them. |

Ranking combines measured benefit, execution frequency, confidence, and risk. No unmeasured runtime candidate is an implementation recommendation yet.
