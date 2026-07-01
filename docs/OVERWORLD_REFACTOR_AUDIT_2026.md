# Overworld Refactor Audit — 2026

Audit of the **3D overworld layer** (`ff27/`, plus shared overworld systems in `shared/`, `autoloads/`), with attention to the recent FF26 Vampirates sprints. Three lenses: **Performance (GPU budget/quality gates)**, **Maintainability/Ops (god objects, duplication, red flags)**, **Mods (pipeline coverage & quick wins)**. All findings verified against the code at audit time; line numbers are indicative and may drift.

> This is an audit + backlog. No behavior was changed by producing it. Budgets referenced from `CLAUDE.md` → "Scene Efficiency Standards": ≤2,000 draw calls, ≤1.5M tris, one prop ≤8 MeshInstance3D / ≤1,500 tris, scattered ≤~4,000 instances/map, Compatibility/GL3.3, 4GB/integrated-GPU target.

---

## Executive summary

Three structural themes cut across the lenses:

1. **There is no unified quality preset.** VideoSettings exposes only independent knobs (`clouds`, `volumetric_clouds`, `weather`, `volumetric_fog`, `shadow_quality`, `object_shadows`, `terrain_density`, `water_quality`) with no Low/Medium/High master. The result: the effects with the biggest cost gaps (OceanFog, vegetation scatter, water sparkle, glow) are exactly the ones a user can't tune without expert knowledge, and several aren't tunable at all. **This is the single highest-leverage performance fix** and the natural home for the sorting the perf lens produced.

2. **The overworld is essentially not moddable, yet the plumbing is half-built.** 11 content types are moddable (cards, characters, outfits, cosmetics, palettes, TD levels, EI buildings/ships/factions, hooks), but the overworld's crafting/combat economy is not — despite **six `register_mod_*` methods already existing and simply never being wired into ModLoader**. Four are pure drop-in quick wins.

3. **The debt is concentrated in UI/editor scaffolding, not in classic red flags.** The codebase is unusually disciplined (100% typed returns in sampled editors, no bare `print()`, no fragile node paths, no hot-loop `load()`). The real cost is **duplication**: the same 3D-preview rig, save-to-core/mod logic, and panel chrome are hand-rolled 5–7×, and five god objects (up to 3,791 lines) mix UI construction with logic.

---

## Lens 1 — Performance (GPU budget & quality gating)

Auditor role: sort every overworld GPU effect into cheap→always-on/Low, moderate→Medium, expensive→High, and flag mismatches.

### Top risks (ranked)

| # | Risk | Evidence | Cost | Current gate | Should be |
|---|------|----------|------|--------------|-----------|
| **P-1** | **Vegetation scatter is not quality-gated at all** — same 5,400-plant world on Low and High; `terrain_density` never touches veg count | `vegetation_succession.gd:83` `GLOBAL_CAP=5400`; `vegetation_profile_quality.tres` (single profile) | EXPENSIVE (up to 5,400 nodes/draw calls) | none (only distance cull @200u) | tier-scaled cap (~2400/3600/5400) |
| **P-2** | **Streamed-map scatter scales quadratically with `render_distance` with no per-tier cap** — ~26,600 loaded instances at render_distance 5 | `chunk_scatter.gd:28` `CHUNK_CAP=220`; `chunk_manager.gd:11` budget `(2·rd+1)²·CAP` | EXPENSIVE (CPU/stream cost unbounded by tier) | distance cull only | drop CHUNK_CAP on Low |
| **P-3** | **OceanFog: large transparent overdraw with NO quality gate** — 16 billboards scaled 16–34u hugging the camera, alpha-blended, on every ocean map incl. Low | `ocean_fog.gd:47,53,59`; spawned unconditionally `ocean_renderer.gd:146-149` | EXPENSIVE (fill-rate — worst always-on frag cost on iGPU) | water-proximity only | `water_quality >= 1` (Medium+) |
| **P-4** | **Water sparkle + fresnel run per-pixel noise at the DEFAULT tier** — 4-octave fbm + 3 ripple taps (~7 noise taps/pixel) whenever `quality>=1`, and the default is Mid | `ocean.gdshader:207,244`; `video_settings.gd:74` `water_quality=1` | MODERATE–EXPENSIVE (full-screen ocean) | default Mid | consider defaulting water to **Low** for the iGPU target |
| **P-5** | **Glow + color-adjustment are ungated full-screen post passes** — re-forced every frame; a low-end user can't disable the guaranteed bloom+adjust passes | `overworld.tscn:52,64`; `day_night_cycle.gd:458,499` | MODERATE (glow = downsample+blur) | none | expose glow behind a knob / Medium+ |
| **P-6** | Weather particles are on/off only, no density tier (380 rain / 300 snow) | `weather_system.gd:110,133` | MODERATE (CPU transform buffer) | weather toggle | tier-scaled `amount` |
| **P-7** | Three build-mode primitives left at DEFAULT tessellation (CLAUDE.md violation; single-instance UI meshes so low real impact) | `build_mode_controller.gd:1525,1947,1970` | CHEAP (but rule violation) | — | set `radial_segments`/`rings` |

### Ops / attribution gaps
- **No PARTICLES or LIGHTS ProfilerGroup** (`profiler_groups.gd` has only VEGETATION/PROPS/NPCS/TERRAIN/BUILDINGS); transient spell/magelight lights are untagged, so the Performance panel can't isolate their cost.
- **Dead field:** `VegetationProfile.vegetation_casts_shadows` (`vegetation_profile.gd:34`) is unconsumed.
- Finite-map veg doesn't call `apply_object_shadows_to` at spawn (relies on the tree-wide walk) — works but inconsistent with the streamed path.

### Patterns to KEEP (already correct)
Planar reflection correctly quarantined to High (`ocean_renderer.gd:303`); ocean foam spray exemplary (`water_quality>=2` + proximity + 60u cull); foam churn fbm scoped to the shore band only; sky stars/clouds/haze skip `AT_CUBEMAP_PASS`; volumetric clouds correctly opt-in/High; VFX (impact_burst/projectile_fx) are pooled, density-scaled, culled, shadow-off model citizens. **FF26 vampirate props reuse the shared low-tessellation builders — no bespoke per-prop budget violation found** (a full "Measure Scene Costs" pass in-editor is still owed).

### Proposed unified Low / Medium / High preset
A single selector writes these keys (a "Custom" state appears if the user diverges). Prereqs: gate OceanFog by `water_quality`, expose glow, route veg caps through the tier.

| Knob | Low | Medium | High |
|------|-----|--------|------|
| `water_quality` | 0 | 1 | 2 |
| Veg `GLOBAL_CAP` | ~2400 | ~3600 | 5400 |
| `CHUNK_CAP` | ~110 | ~165 | 220 |
| `render_distance` | 1–2 | 2–3 | 3–5 |
| Weather particles | off / ~150 | ~250/200 | 380/300 |
| OceanFog (new gate) | off | on | on |
| Ocean foam spray | off | off | on (already wq≥2) |
| `volumetric_fog` (cheap haze — currently wasted on Low) | on | on | on |
| `clouds` | on | on | on |
| `volumetric_clouds` | off | off | on |
| Glow (new gate) | off | on | on |
| `shadow_quality` / `object_shadows` | off | off | opt-in |
| `terrain_density` | 0 | 1 | 2 |

---

## Lens 2 — Maintainability / Ops

### God objects (churn = commits touching the file, a change-frequency proxy)

| File | Lines | Churn | Crammed responsibilities | Proposed extractions | Effort |
|------|------:|------:|--------------------------|----------------------|:------:|
| `player_controller.gd` | 2,608 | **69 (hottest)** | movement dispatch, mantle, camera+lock-on, harvest, combat/aim/block, stance/anim, magic, swim, fly, boat, mount | `SwimController`, `BoatController`, `FlyController`, `MountController`, `CameraRig`, `PlayerCombat`, `MagicKit` | L |
| `build_mode_controller.gd` | 3,791 | 49 | input, terrain brushes, undo, ghost preview, placement, 3D thumbnails, **~590 lines UI-in-code**, **dual save/restore ~670 lines** | `BuildUIPanels`, `BuildThumbnailFactory`, `BuildLayoutSerializer`, `BuildUndoHistory`, `TerrainBrushTool` | L |
| `world_builder.gd` | 1,913 | 51 | terrain/water/landmarks/props, vegetation scatter+pooling, **7× station `_build_X`+`_apply_X_materials` pairs**, paths, NPCs | `VegetationScatter`, data-driven `StationBuilder`, `PathBuilder`, `LandmarkBuilder` | L |
| `character_creator.gd` | 2,521 | 25 | **~40% UI boilerplate** (134 `.new()`), model assembly, tattoo painter (~238 lines), save/export/**zip** (~320 lines), 4 near-dup row factories | `.tscn` shell, `TattooPainterPanel`, `CharacterExporter`, `PreviewStage`, one `RowFactory` | L |
| `chunk_manager.gd` | 1,288 | 31 | streaming loop, LOD config, **worker-vs-main-thread straddle**, coord math, finalize, populate (portals/structures/creatures/NPC) | `ChunkComputeJob` (pure, off-thread), `ChunkPopulator`, `ScatterStreamer`, `ChunkStreamConfig` | M–L |

**Flag-soup state** recurs in all five (e.g. `player_controller` tracks ~15 loose bools — `_swimming`/`_in_water`/`_fly_mode`/`_mounted_boat`… — that duplicate and override the formal `MovementState` enum which should be the single source of truth). `build_mode_controller` has 5 `*_stroke_active` bools; `chunk_manager` 3 feature bools.

### Cross-cutting duplication (the real debt)

| Pattern | Files | Proposed shared component | Effort |
|---------|:-----:|---------------------------|:------:|
| **3D model-preview rig** (SubViewport + Camera3D + key/fill lights + env + frame-camera) built inline | **7** | extract `outfit_thumbnail_renderer.gd`'s clean version into a shared `ModelPreviewViewport` | M |
| **Save-to-Core vs Save-to-Mod dual-path** (`ResourceSaver.save` + `DirAccess` + `user://` path building, ~2× per editor) | **~7** | `EditorPersistence.save_core()/save_mod()` | M |
| **Editor shell** (`_build_ui`/`_build_top_bar`/`_build_bottom_bar`/`_build_preview_panel`) re-implemented; `_make_field_row` is **byte-identical** across `theme_editor.gd`/`cutscene_editor.gd` | **8+** | `EditorShell` base + `FormBuilder` helper → est. shrinks ~11k lines of editor code | M–L |
| Raw `StyleBoxFlat.new()` despite `MenuStyle` existing (26 consumers already) | 15+ | route through `MenuStyle` | S (incremental) |
| `EditorTabHost` used only by the 4 minigame controllers, not the 7 overworld editors | 7 | migrate overworld editors onto it | M |
| `WorldBuilder.apply_distance_culling(...)` copy-pasted ~15× (world_builder + chunk_manager) | 2 | centralize in the spawn helper | S |

**The single highest-leverage maintainability fix is a shared `EditorShell` + `FormBuilder` + `ModelPreviewViewport`** — the 11 editor/dev-tool scripts total ~14,300 lines and re-implement the same chrome, preview rig, and persistence.

### Red flags — mostly CLEAN
Verified compliant: **100% typed returns** in sampled editors, **no bare `print()`** (only `debug_log.gd`), **no `get_node("../../..")`/`/root/`**, **no `load()`/`preload()` in `_process`/`_physics_process`**, no reserved-name Resource fields, no per-frame allocations, all audited scripts have `class_name`. Remaining minor items:
- **R1 (Low–Med):** `character_level_menu.gd:58-62` connects 3 autoload signals in `_ready()` via lambdas with no `is_connected` guard / no `_exit_tree` cleanup → duplicate-connect errors if the node re-enters the tree.
- **R2 (Low):** repo-wide signal hygiene — 446 `.connect(` vs 6 `.disconnect(`; adopt an `is_connected()` guard convention for autoload subscriptions in reusable UI.

### Duplicate assets
- **25 byte-identical twin deck `.tres` files** (md5-confirmed): `decks/exotic/*` == `decks/tournament/*`, `decks/s26/exotic/*` == `decks/s26/tournament/*`, `decks/common/*` == `decks/s25_starter_decks/*`. **Silent-divergence hazard** — editing one twin won't update the other. Fix: single source + context loader, or document the split if intentional.
- Card-art same-named PNGs are **by-design theme variants** (beach/halloween) — not a problem. No duplicate `.glb`/`.tscn`/other `.png`.

---

## Lens 3 — Mods

### Moddability matrix (summary)

**Wired (11):** cards + card-art (TCG), characters, outfits, cosmetics, clothing palettes (creator), TD levels (IconsTD), EI buildings/ships/factions (Empire Icon), hook.gd (all). Pattern: `register_mod_X(def, mod_id)` + `mod.json` key + prefix `mod_<id>_<raw>` + unregister on disable.

**Built but NEVER wired — orphaned `register_mod_*` (6):**

| Registry | Method | Layer | State |
|----------|--------|-------|-------|
| `AmmoRegistry` | `register_mod_ammo(def, mod_id)` | Overworld (ranged) | ✅ standard signature, zero callers |
| `ShipRegistry` | `register_mod_blueprint(bp, mod_id)` | Overworld (shipyard) | ✅ standard, zero callers |
| `WeaponBlueprintRegistry` | `register_mod_blueprint(bp, mod_id)` | Overworld (blacksmith) | ✅ standard, zero callers |
| `WeaponComponentRegistry` | `register_mod_component(item, mod_id)` | Overworld (blacksmith) | ✅ standard, zero callers |
| `IAMapLibrary` | `register_mod_map(def)` | Icon Arena | ⚠️ no `mod_id`, no unregister ("stub") |
| `IBStageLibrary` | `register_mod_stage(def)` | Icon Brawl | ⚠️ no `mod_id`, no unregister ("stub") |

**Not moddable (no registry seam):** props (`scene_asset_registry.gd` const array), biomes, maps/island templates (`procedural_map_registry.gd`, `island_gen_config.gd`), recipes (`recipe_database.gd`), items (`item_database.gd`), skill trees, cutscenes, snippets, UI themes, TCG art variants — all hardcoded `const`/dicts with no `from_json`.

### Consistency issues
1. **Six orphaned hooks** — half-built plumbing; `disable_mod`/`unregister_mod` (`11_mod_loader.gd:766-811`) also don't call the orphaned `unregister_mod`s, so wiring them naively would leak on disable.
2. **Two divergent signatures** — Arena/Brawl libs take no `mod_id`, key by `def.id`, and have no unregister; can't cleanly drop per-mod.
3. **No mod.json schema doc and no manifest validation** — `_load_mod` only checks the file parses; every field is a silent `.get(key, default)`. No required-field enforcement, no `games`-value validation.
4. **Inconsistent Resource construction** — cards/EI/TD converted by bespoke `_convert_*` inside ModLoader; characters/outfits have `from_json` on the type; ammo/ship/weapon have neither.

### Quick wins (ranked value/effort)
- **Tier 1 (drop-in): overworld weapons / ships / ammo / weapon-components.** Their registries already implement the exact `register_mod_X(def, mod_id)` + `unregister_mod(mod_id)` contract. Each needs only a `_convert_*` (copy `_convert_ei_ship`), a `_load_mod_*` + count in `_load_mod`, a `mod.json` key, and one line each in `disable_mod`/`unregister_mod`. ~30–40 mechanical lines per type. **This directly closes the "overworld isn't moddable" gap** for the crafting/combat economy the recent sprints already built.
- **Tier 2: Arena maps + Brawl stages** — first bring the two libs up to the standard signature (add `mod_id`, key by it, add unregister), then wire `arena_maps.json`/`brawl_stages.json`.
- **Tier 3: mod.json schema doc + light `_validate_manifest()`** — enumerate every JSON key per content type in `docs/modding/`, require `mod_id`/`name`/`version`, warn on unknown `games`.
- **Not quick (needs new registry seams first):** props, recipes, items, biomes, maps — highest overworld value long-term but genuine feature work.

---

## Prioritized fix backlog

Ranked by value ÷ risk. "Quick win" = high value, low risk, mechanical.

### P0 — high value, low risk (do first)
1. **Wire the 4 overworld mod hooks** (ammo/ships/weapon-blueprints/weapon-components) into ModLoader + `disable_mod`/`unregister_mod`. *Mods · quick win · pure plumbing.*
2. **Gate OceanFog behind `water_quality >= 1`** (tie spawn/`amount` to the tier in `ocean_renderer.gd`). *Perf · biggest always-on fill cost, sheds it on Low.*
3. **Route vegetation caps through a density tier** — `GLOBAL_CAP` + `CHUNK_CAP` read from `terrain_density`/a new tier. *Perf · largest un-tiered cost.*
4. **Fix the 3 default-tessellation build-mode spheres** + delete the dead `vegetation_casts_shadows` field. *Perf · trivial CLAUDE.md compliance.*
5. **Guard `character_level_menu.gd` signal connects** with `is_connected`. *Ops · R1.*

### P1 — high value, moderate effort
6. **Introduce a unified Low/Medium/High quality preset** driving all VideoSettings knobs (per the table above), with expose-glow + the OceanFog/veg gates as prerequisites; consider defaulting water to Low. *Perf · the structural fix that makes everything else user-reachable.*
7. **Extract shared `ModelPreviewViewport` + `EditorPersistence`** from the 7 editors. *Ops · ~800–1,200 lines removed, kills "fix the bug in 6 places".*
8. **Add PARTICLES + LIGHTS ProfilerGroups** and tag transient lights/particles. *Ops/Perf · restores cost attribution.*
9. **Dedup (or document) the 25 twin deck `.tres` files.** *Ops · silent-divergence hazard.*
10. **mod.json schema doc + `_validate_manifest()`.** *Mods · correctness/UX.*

### P2 — large, high-value refactors (schedule deliberately)
11. **`EditorShell` + `FormBuilder` base** for the 11 editor/dev tools (~14,300 lines) — the biggest single maintainability win.
12. **Decompose `player_controller.gd`** (hottest file) into per-mode controllers behind the `MovementState` enum as single source of truth.
13. **Decompose `build_mode_controller.gd`** (UI / serializer / thumbnail factory) and **`world_builder.gd`** (data-driven `StationBuilder` + `VegetationScatter`).
14. **Enforce `chunk_manager.gd`'s thread boundary** by extracting a pure `ChunkComputeJob` + `ChunkPopulator`.
15. **Bring Arena/Brawl mod registries to the standard signature**, then wire them + build overworld registry seams (props/recipes) for deeper mod support.
