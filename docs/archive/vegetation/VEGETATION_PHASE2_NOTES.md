# Vegetation Phase 2 — Dormant MultiMesh Buffer (notes)

> **Type:** additive infrastructure + a dev harness + a headless test. The live pipeline is NOT
> modified and nothing live references the new code. Builds the **dormant tier**; the cutover to it
> is Phase 3.

## New files

| File | Role |
|---|---|
| `ff27/scripts/vegetation_tint_channel.gd` | `VegetationTintChannel` — A/B/C per-instance tint strategy + selector |
| `ff27/scripts/vegetation_mesh_baker.gd` | `VegetationMeshBaker` — GLB → single `Mesh` for `MultiMesh.mesh` (grab or merge) |
| `ff27/scripts/vegetation_multimesh_pool.gd` | `VegetationMultiMeshPool` — the dormant buffer (bucketed, swap-remove, stable handles) |
| `ff27/dev/veg_dormant_buffer_harness.tscn` / `.gd` | dev harness (scatter, live A/B/C switch, swap-remove stress, readouts) |
| `ff27/dev/veg_pool_invariant_test.gd` | headless `SceneTree` swap-remove invariant test |
| `docs/VEGETATION_PHASE2_NOTES.md` | this doc |

---

## Task 0 — discovery findings

### GLB → single Mesh
`ModelMeshBuilder.dress()` (`model_mesh_builder.gd:60`) instantiates the GLB `PackedScene`, **hides the
prop's placeholder meshes**, and parents the GLB (uniform-scaled to `model_height`) under a `"Model"`
child. The GLB itself instantiates to a `Node3D` tree of one-or-more `MeshInstance3D`s, each with
one-or-more surfaces. `MultiMesh.mesh` wants exactly one `Mesh`, so `VegetationMeshBaker`:

- reuses `ModelMeshBuilder.build_fitted(path, model_height, 0.0, 1.0)` so the dormant mesh is sized
  **identically** to the dressed node (`base_scale` is applied per-instance, not baked — mirroring
  `_spawn_vegetation`'s `inst.scale`);
- **direct-grabs** the mesh when there is exactly one surface at an identity bake transform;
- otherwise **merges** every `(MeshInstance3D, surface)` into one `ArrayMesh` via `SurfaceTool`
  (`append_from` bakes each node's transform into the vertices), **one output surface per source
  material** so textures/materials are preserved.

> **Per-species mesh/surface counts are determined at RUNTIME** (I cannot inspect GLB internals or run
> Godot in this environment — constraint 5). The harness prints them on load via
> `VegetationMeshBaker.inspect()` ("`tree_oak: N MeshInstance3D / M surface(s) → merged|direct`"). The
> expected shape for these Quaternius-style low-poly GLBs is 1 `MeshInstance3D` / 1–2 surfaces with a
> non-identity fit scale → **the merge path runs** (the fit scale must be baked in). Confirm the actual
> counts from the harness readout.

### Tint channel default
The Phase-1 A/B/C smoke test has **not been run/recorded**, so the default is a **prediction, not a
verified result**: `VegetationTintChannel.DEFAULT_CHANNEL = STD_VERTEX` (the most standard, safest
predicted-pass). The harness switches A/B/C live so the developer confirms which renders on the target
GPU. **Prefer `SHADER_CUSTOM` if it passes** — `INSTANCE_CUSTOM` is a full `vec4` (tint now, spare
per-instance floats for growth/wind later). Update `DEFAULT_CHANNEL` to the recorded passing channel
once the smoke test is run.

### Bucket key & the seed collapse
Bucket key is `(species, stage, lod)`; **`seed` is reserved but unused**. With the locked no-generator
decision there is exactly **one mesh per `(species, stage, lod)`** and variety comes from per-instance
**transform + tint**, so a `seed` dimension would only create empty duplicate buckets. Correspondingly,
`VegetationProfile.seed_pool_size_by_lod` (Phase 1) is **currently inert** — reserved for a future
multi-variant/parametric-generator path, not consumed here. Keeping `seed` only as a documented
reserved dimension avoids building dead complexity now.

---

## Swap-remove design (the correctness crux)

- **No per-op reallocation.** `multimesh.instance_count` is the allocated **capacity** (grown in
  `GROW_CHUNK` steps); `multimesh.visible_instance_count` is the **live count**, so slots `0..count-1`
  are the contiguous live set. Reassigning `instance_count` clears the buffer, so we only do it on
  growth — and growth **snapshots → reallocates → rewrites** the live instances.
- **`append`** writes into slot `count`, bumps `visible_instance_count`, and records `handle→index` +
  `index→handle`. Per-instance jitter (Y-rotation, scale, tilt) is applied here from the species fields.
- **`remove`** is a **swap-remove**: copy the last live instance's transform + tint into the freed slot,
  repoint that one moved handle, then decrement `visible_instance_count`.
- **Stable handles** survive unrelated removals via the per-bucket `_handle_to_index` (Dictionary) +
  `_index_to_handle` (`Array[int]`) inverse maps, plus a global `_handle_bucket` so `remove(handle)`
  finds its bucket. This is what a Phase-3 promotion step needs to resolve a dormant instance after the
  buffer has shuffled.
  - **`Array[int]`, not `PackedInt32Array`, is deliberate.** Packed arrays are copy-on-write value
    types: `var a := bucket.index_to_handle; a[i] = v` would mutate a *copy*, so the swap-remove write
    would silently not persist (and be O(n) per op). `Array` has reference semantics → in-place O(1)
    mutation. The few-hundred-int cost per bucket is negligible. (Since Godot cannot be run in the
    authoring environment, the provably-correct option was chosen over the literal type suggestion.)
- **Parity & tagging.** Each bucket `MultiMeshInstance3D` gets `visibility_range_end = 200` (+20 margin,
  fade disabled) mirroring `WorldBuilder.VEG_VISIBILITY_RANGE`, and `add_to_group(ProfilerGroups.VEGETATION)`
  so the Performance panel attributes it. No caps are raised.
- **Self-check.** `verify_integrity()` asserts the two maps are exact inverse bijections over `[0,count)`;
  the harness runs it every stress tick and the headless test runs it after every op.

---

## Draw-call delta (the dormant-tier win the harness shows)

The harness scatters `PER_SPECIES = 350 × 3 species = 1,050` dormant instances. Because each species is a
single `(species, stage, lod)` bucket, that is:

> **~1,050 instances rendered from 3 `MultiMeshInstance3D` buckets = 3 draw-call sources.**

The live system renders the equivalent as **~1,050 individual `Node3D`s ≈ 1,050+ draw calls** (Phase 0).
Scaled to the `GLOBAL_CAP = 5,400` plant budget, the dormant tier collapses thousands of draw calls into
**one per `(species, stage, lod)` bucket** — directly relieving the **≤2,000 draw-call** budget. The
readout ("Instances: N / Buckets (draw calls): K") makes this visible; the exact ratio is the headline
evidence the developer reads off the harness.

---

## What the developer must run / confirm

1. **Harness** (`ff27/dev/veg_dormant_buffer_harness.tscn`, F6):
   - Press **1/2/3** to switch tint channel A/B/C; note which renders **distinct** colours (the
     in-context smoke test) → set `DEFAULT_CHANNEL` accordingly.
   - Read **Instances / Buckets** to see the draw-call collapse; read the **GLB decomposition** lines.
   - Press **Space** to toggle the swap-remove **stress** loop; confirm no flicker/ghosts/stuck
     instances and that the status line stays "integrity OK".
2. **Invariant test** (headless): `godot --headless --script res://ff27/dev/veg_pool_invariant_test.gd`
   → exit code `0` / "PASS". (Static reasoning for the invariants is in the test header.)

> No render pass/fail is self-asserted here — those are the developer's to confirm.

---

## Phase-3 prerequisites (the cutover — NOT done here)

1. **`_spawn_vegetation` seam.** Phase 3 routes `WorldBuilder._spawn_vegetation()` (`world_builder.gd:844`)
   to `pool.append(...)` for dormant plants instead of instancing a `Node3D` per plant — the
   `ModelMeshBuilder.dress()` call (~`:883`) is where today's per-node art is replaced by a baked-mesh
   bucket append. Needs a `VegetationSpecies` lookup for each `SceneAssetRegistry` asset id (the Phase-1
   migration), and a decision on the unresolved **`active_scene`** question (Phase-1 audit §2).
2. **Promotion / demotion lifecycle.** A per-frame proximity check promotes a dormant instance to the
   existing `harvesting/` node (active tier) within `VegetationProfile.promotion_radius`, and demotes it
   back on exit — pooling/reusing the node rather than re-instancing. The stable handle is the link
   between a dormant slot and its promoted node.
3. **Growth restaging.** A growth-level change must rebuild just that instance: re-bake/select the stage
   mesh (TREE) and/or rewrite its transform + tint in place (swap to a different `(species, stage, lod)`
   bucket if the stage changed).
4. **Save.** Decisions are deferred to the save phase: world seed + in-game day + sparse diff of
   touched-instance state. The dormant buffer is regenerable from seed; only player-touched deltas persist.

## Open questions for Phase 3
1. **Cutover scope:** does `_spawn_vegetation` write the buffer for **all** layers at once, or per-layer
   incrementally (trees first, where the draw-call win is largest)?
2. **Promotion/demotion bookkeeping:** where does the dormant↔active mapping live — on the pool (handle →
   promoted node) or on a new manager — and how is it kept correct as the buffer swap-removes?
3. **Stage change while promoted:** if a tree grows from sapling→mature while it is an active harvest node,
   how do the active node and the (to-be-restored) dormant bucket entry stay in sync?
