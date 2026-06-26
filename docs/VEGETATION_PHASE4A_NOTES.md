# Vegetation Phase 4a — Spatial Sub-Bucketing of the Dormant Pool (notes)

> Additive extension of the Phase-2 `VegetationMultiMeshPool`; **no live-pipeline edits**, still inert.
> Fixes the Phase-3 §2 finding: the Phase-2 pool keyed buckets by `(species, stage, lod)` → one
> `MultiMeshInstance3D` per species spanning the whole map, which (a MultiMesh has no per-instance
> distance cull) rendered **every** instance every frame. Now each spatial **cell** is its own MMI, so
> `visibility_range` culls distant cells as units.

## Files changed (additive / extension; zero live-pipeline files)

| File | Change |
|---|---|
| `ff27/scripts/vegetation_multimesh_pool.gd` | bucket key `(species, stage, lod, cell)`; MMI-at-cell + cell-local instances + `custom_aabb`; `update_transform`/`update_tint`; `count_visible`; `cell_of_handle`; ctor `cell_size` |
| `ff27/types/vegetation_profile.gd` | `+ @export var spatial_cell_size: float = 96.0` |
| `ff27/data/vegetation/vegetation_profile_{performance,quality}.tres` | `+ spatial_cell_size = 96.0` |
| `ff27/scripts/vegetation_tint_channel.gd` | `DEFAULT_CHANNEL` locked to `STD_VERTEX` **blind** (rationale comment block) |
| `ff27/dev/veg_dormant_buffer_harness.gd` | multi-cell scatter (600 m region), movable observer, total-vs-visible readout, live cell-size cycle |
| `ff27/dev/veg_pool_invariant_test.gd` | many-cell append + `update_transform`/`update_tint`; per-cell integrity + cross-cell isolation |

## Task-0 sizing findings

| Constant | Value | Source |
|---|---|---|
| Finite festival map | 1200×1200 (`x∈[0,1200]`, `z∈[-1200,0]`) | `terrain_generator.gd:10` (`WORLD_SIZE = 120×10`) |
| Infinite-map chunk | **`CHUNK_SIZE = 192`** | `chunk_manager.gd:28` |
| Veg cull range / margin | 200 / 20 | `world_builder.gd:72/74` |
| Succession bucket / global cap | 16 / 5400 | `vegetation_succession.gd:71/83` |
| `custom_aabb` precedent | none (pioneered here) | grep |
| Max plant height | ~7 base, ~35 fully grown (×5) | registry `model_height` + growth scale |

## Cell design

- **Key:** `"species|stage|lod|cx,cz"`, `cell = (floori(pos.x/cs), floori(pos.z/cs))`.
- **MMI positioned at the cell origin** `(cx·cs, 0, cz·cs)`; instances stored **cell-local** (`world − cell_origin`).
  Keeps coords small on the infinite map (vine_link precedent) and makes `visibility_range` correct whether
  Godot measures from node-origin or AABB.
- **`custom_aabb` (required, not optional):** local `AABB((0, −2, 0), (cs, 42, cs))` per cell-bucket. Unused
  pre-allocated MultiMesh slots sit at the local origin (which is inside the cell), but the **auto-AABB is
  unreliable across renderers** and the explicit AABB makes `visibility_range` culling deterministic. No
  in-repo precedent existed; this is the pioneering use.
- **Public API stays world-space:** `append(world_pos, …)` decomposes the cell offset at store time;
  `get_transform`/`update_transform` compose/decompose it, so callers and the test think in world space.
- **`visibility_range_end = 200 (+20, fade disabled)` + `ProfilerGroups.VEGETATION`** per cell-bucket
  (Phase-2 parity, now per cell).

## Corrected draw-call / triangle story

Cell size `96` (half the 192 chunk → a chunk = 2×2 cells, a clean future streaming/save tie-in):
- **Total cells** on the finite map: `ceil(1200/96)=13` → ≤ **169** per `(species, stage, lod)`.
- **Visible cells** within `200+20`: ≈ `ceil(440/96)+1 ≈ 6` per axis → ~**25–36** cell-buckets render in view.
- So draw calls scale with the **local neighbourhood (~25–36 buckets/species)**, not the whole map — vs
  Phase-2's single map-wide bucket that rendered **all 169 cells' worth** of instances every frame. The
  harness readout makes this concrete ("Buckets/Instances: total vs visible").
- Trade-off (tunable via the harness `[C]` key): smaller cells track the 200 m boundary tighter (less
  triangle over-render) at the cost of more buckets/draw-calls; 64 / 96 / 192 bracket it.

## Invariants

- **Static-cell:** an instance never changes cell during its life. Growth rescales in place
  (`update_transform`, origin unchanged); promotion (4c) removes/re-appends to the **same** cell-bucket.
- **Phase-2 semantics preserved per cell-bucket:** swap-remove, `visible_instance_count` (no per-op
  realloc; chunked grow snapshots cell-local transforms), `Array[int]` reference-semantics back-reference,
  jitter-at-append, handle indirection (`_handle_bucket` maps handle→key, so resolution is unchanged — just
  more keys). `verify_integrity()` checks per-bucket inverse bijection; the headless test adds **cross-cell
  isolation** (an op in one cell never perturbs another) and the **update ops**.

## New pool ops (4c/4d primitives; not wired live)

- `update_transform(handle, world_xform) -> bool` / `update_tint(handle, color) -> bool` — rewrite a live
  instance in place; null-safe on stale handle.

---

## Deferred this sprint (harness unavailable)

The developer cannot run the editor/harness this sprint, so two harness-tuned values are **locked blind**
and accepted as patchable cosmetic risk (overworld is alpha). This does **not** relax the headless test.

- **Tint-channel default = `STD_VERTEX` (chosen blind).** It's the most battle-tested per-instance MultiMesh
  colour path on GL-Compatibility, minimising the catastrophic failure mode (all-black / white / one flat
  colour). **Look-fidelity and promotion-pop are unverified** and accepted as alpha cosmetic risk. **Upgrade
  path:** a one-line `DEFAULT_CHANNEL` flip after the harness confirms a channel — prefer `SHADER_CUSTOM` (C)
  for richer per-instance data, or a toon-shader-backed `COLOR` (B variant) building on the existing
  `toon.gdshader` `use_vertex_color` branch for the best cel-shaded match. `SHADER_COLOR`/`SHADER_CUSTOM`
  remain fully implemented and runtime-selectable; only the default changed.
- **Visual cull confirmation is deferred** (observer moves → distant cell-buckets stop rendering). The
  design makes it analyzable without the editor: `custom_aabb` + `visibility_range_end` pin the cull bounds,
  and `count_visible(cam_pos)` computes the same predicate for the readout — only the *visual* check is
  outstanding.
- **NOT deferred:** the headless invariant test (`--headless`) — per-cell integrity, cross-cell isolation,
  and the update ops — must PASS before the gate.

## What the developer runs / confirms

1. **Headless invariant test (required):**
   `godot --headless --script res://ff27/dev/veg_pool_invariant_test.gd` → exit `0` / "PASS".
2. **Harness (deferred — editor required):** open `ff27/dev/veg_dormant_buffer_harness.tscn`, F6; fly the
   observer (W/A/S/D + Q/E) and confirm distant cell-buckets stop rendering; read total-vs-visible counts;
   cycle cell size `[C]` (64/96/192); confirm a tint channel `[1/2/3]`; stress swap-remove `[Space]`.

## Prerequisites for 4b/4c

- **4b — registry→species adapter:** build a `VegetationSpecies` from a `SceneAssetRegistry` entry on the
  fly (only 3 of ~86 species `.tres` exist); infer `layer`/`growth_archetype`, auto-fill art/harvest fields.
- **4c — promotion/demotion:** a dormant↔active registry mapping each cell-bucket handle to a promoted
  `harvesting/` node; promotion removes the dormant instance and instances the node, demotion re-appends to
  the **same** cell-bucket. The new `update_transform`/`update_tint` ops support node-less growth restaging.

## Open questions for 4b/4c
1. The registry→species adapter shape (where it lives; how it infers `layer`/`archetype`).
2. Where the dormant↔active registry lives, and how promotion removes/re-appends within a cell-bucket
   without disturbing the swap-remove bijection.
3. The final `spatial_cell_size` to lock (harness-tuned once the editor is available; 96 is the blind default).
