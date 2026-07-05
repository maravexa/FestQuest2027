# Palm Tree Refactor — Audit & Implementation Plan

Covers: fern/palm-head consolidation, tree-felling collision + whole-log phase, the
felling-fidelity performance setting, palm climbing (X), and the 2× coconut buff.

---

## Part 1 — Audit of what exists today

### 1.1 `ff27/assets/terrain/Fern.glb` (the fern bush)

Parsed the GLB binary directly (677 KB, glTF 2.0):

- **One mesh (`Fern_1`)**: 243 verts / 288 tris, single primitive with
  `POSITION / NORMAL / TEXCOORD_0 / COLOR_0` attributes.
- **The geometry is 9 identical fronds.** Connected-component analysis splits the mesh
  into exactly 9 islands of **27 verts / 32 tris each**, radiating from the origin
  (outer ring lies low and long, inner ring sits higher and steeper). Footprint
  ≈ 9.0 × 8.5 m, height ≈ 2.4 m at authored scale.
- **Texture**: the embedded 1024×1024 `Leaves.png` is byte-identical to the standalone
  `ff27/assets/terrain/Fern_Leaves.png` already imported by the project. The fern's UVs
  occupy only a small rect of that atlas (u 0.01–0.29, v 0.44–0.99). Vertex colors carry
  a baked grayscale AO/shading pass.
- **Why it's invisible from below**: the `Leaves` material has **no `doubleSided` flag**,
  and the glTF default is single-sided → Godot imports it with backface culling ON.
  Every leaf normal points up (normal.y ∈ [0.14, 1.0]) and there is no underside
  geometry, so from beneath every triangle is a backface and is culled. It is a material
  flag, not a texture/alpha problem.
- **Extraction verdict: fully reusable, no Blender needed.** One canonical frond
  (27 verts / 32 tris, UVs into `Fern_Leaves.png`, baked vertex color) can be pulled
  from the mesh arrays at runtime and re-fanned procedurally at any count/scale. Our
  own material (cull disabled + alpha scissor) fixes the from-below cull for free —
  the same trick `PalmMeshBuilder._frond_mat()` already uses for the current fronds.
- Current `Fern.glb` consumers that must keep working: registry entries
  `herb_marshroot` and `herb_basil` (model swaps), and the island fern clusters
  (`map_island._build_fern_cluster`, chunk scatter `herb_marshroot` clumps).

### 1.2 Palm proc gen (`ff27/scripts/palm_mesh_builder.gd`)

- Trunk: 5 cached curved unit-height ArrayMesh variants (8 sides × 9 bands; extreme
  lower-third bend, `lean(t) = bend·smoothstep(0, BEND_FRACTION, t)`, bend 0.45–0.8,
  vertical above `BEND_FRACTION = 0.34`). Growth sets `Trunk.scale = (r, h, r)` —
  height up to 39 m, thickness ×0.8–4.0. Per-variant tip offset + bend are cached
  (`_trunk_tip` / `_trunk_bend`).
- Head: 6 cached fan variants of 9–14 **hand-built tapered quad-strip fronds**
  (~12 tris each, flat green vertex color, two-sided StandardMaterial3D). This is the
  part the fern replaces.
- Coconuts: 3 `SphereMesh` nuts (r 0.14) riding under the canopy; shake/attack-shed
  logic in `HarvestableBush`, falling physics in `PalmFallingCoconut`.
- `add_extra_trunks()`: 0–3 clustered split trunks, each its own harvestable
  StaticBody3D **with a correctly growth-sized cylinder collider** (note the contrast
  with the primary trunk below).

### 1.3 Felling pipeline (`WorldHarvest` + `FallingTrunk`)

Current flow:
`chop()` → 0 HP → `_topple()` → `FallingTrunk` rigid-body proxy (ONE straight capsule
spanning base→tip) → node copies proxy pose each frame (palm crown held world-flat) →
`_land()`:
- **palm**: instantly `spawn_felled_segments()` (1–5 capsule RigidBody logs by growth
  level, each pre-stamped with its own HP + wood yield) + `spawn_frond_bush()` at the
  crown, then the palm node is freed.
- **non-palm tree**: keeps the WHOLE log as a second-HP-pool choppable (`_FELLED_META`,
  `_LOG_HP_PER_UNIT`) with the proxy staying alive as a pushable resting body.

Confirmed issues:
1. **The standing palm's hitbox is a fixed 3 m stub.** `palm_tree.tscn` ships a
   CylinderShape3D (r 0.35, h 3.0 at y 1.5) and nothing ever resizes it — palms keep
   root scale 1.0 (growth goes through `apply_growth`, which touches only meshes).
   A grown palm is up to **39 m** tall, so ~92% of the trunk has no collision — this,
   plus the straight proxy under a curved visible trunk, is why "the top part of the
   trunk appears to lack any collisions". (The split trunks size their colliders
   correctly; only the primary is wrong.)
2. **Straight proxy vs curved trunk**: the falling collider is a single straight
   capsule; the visible trunk bends up to 0.8 (unit space) in the lower third.
3. **Palms skip the whole-log phase** that non-palm trees already have — segments pop
   into existence the instant the trunk lands.
4. `PalmMeshBuilder.add_fallen_head_collision()` is **dead code** (no callers —
   superseded by `spawn_frond_bush`). Delete during the refactor.
5. Fronds never collide with anything (during or after the fall).

### 1.4 Coconuts (`palm_falling_coconut.gd`)

- Faller: collider r **0.16**, visual sphere 0.14 × 0.28, `HEAD_DAMAGE = 15`,
  `STUN_SECONDS = 1.0`, gravity ×1.6, converts to a `NutPickup` on rest.
- Canopy visuals duplicated in `PalmMeshBuilder._coconut()` (0.14/0.28) and
  `palm_tree.tscn` `coconut_mesh` (0.14/0.28) — all three must change together.

### 1.5 Climbing

Does not exist anywhere. Closest machinery: the player's **mantle** (short ledge
vault, kinematic lerp that suspends the motor) and the swim/fly/boat **movement-state
ownership** pattern (`MovementState` enum, `player_controller.gd:167`). Input is
managed by `KeybindManager` (rebindable actions mirrored into InputMap). **KEY_X is
free in normal play** — its only current use is `build_rotate_right` (Build Mode
category), a mode-scoped conflict that never overlaps overworld movement; both stay
rebindable.

---

## Part 2 — Refactor plan

Ordered so each phase lands independently testable.

### Phase 0 — Coconut buff (trivial, independent)

2× diameter, 2× damage, 2× stun:
- `PalmFallingCoconut`: `RADIUS 0.16 → 0.32`, `_build_mesh()` sphere `0.14/0.28 →
  0.28/0.56`, `HEAD_DAMAGE 15 → 30`, `STUN_SECONDS 1.0 → 2.0`.
- Match the canopy visuals: `PalmMeshBuilder._coconut()` and `palm_tree.tscn`
  `coconut_mesh` → radius 0.28, height 0.56.
- Widen `PalmMeshBuilder.COCONUT_OFFSETS` (~×1.5) so the doubled nuts don't
  interpenetrate, and nudge `COCONUT_DROP` down accordingly.

### Phase 1 — `FrondFanBuilder`: one frond source for ferns AND palm heads

New `ff27/scripts/frond_fan_builder.gd` (static RefCounted, mirroring the
Rock/Palm builder economy):

- `_canonical_frond()` — load `Fern.glb` once, take the `MeshInstance3D` surface
  arrays, isolate ONE connected component (27 v / 32 t), re-centre its root at the
  origin with +Z as the frond direction, cache the packed arrays. Runtime extraction
  keeps the GLB as the single source of truth (no baked copies to drift).
- `build_fan(count, scale_min, scale_max, tilt_jitter, seed) -> ArrayMesh` — N
  rotated/scaled/tilted copies of the canonical frond around Y. **Leaf count and leaf
  scale are the parameters**, exactly as requested: small counts/scales = ground fern
  bushes, big counts/scales = palm crowns.
- `frond_material()` — one shared `StandardMaterial3D`:
  `albedo_texture = Fern_Leaves.png`, `vertex_color_use_as_albedo = true`,
  `cull_mode = CULL_DISABLED` (**the from-below fix**), and
  `transparency = ALPHA_SCISSOR` (threshold ≈ 0.5) instead of the GLB's alpha BLEND —
  scissor avoids transparent-queue sorting/overdraw on the Compatibility renderer.

Consumers:
- `PalmMeshBuilder._build_head()` delegates to `build_fan` (keep the 6 cached
  variants, counts 9–14, per-frond scale jitter; tune the base frond scale so reach ≈
  the current `FROND_LENGTH 5.7`). The old `_build_frond`/`_add_blade` quad-strip code
  is deleted.
- New dressable ground **fern bush** (`fern_mesh` registry flag, dressed with a
  smaller randomly-scaled fan) used by the island fern clusters; `frond_bush.tscn`'s
  placeholder SphereMesh crown is replaced with a flattened fan too.
- Herb entries (`herb_marshroot`, `herb_basil`) can stay on the raw GLB for now
  (visual-only, swap later if wanted).

Budget: 32 tris/frond → a 9–14-frond crown is 288–448 tris (vs ~110–170 today);
well inside the ≤1,500-tri prop budget, and the shared ArrayMesh cache keeps draw
calls at 1 per crown as before.

### Phase 2 — Trunk collision correctness + the felling-fidelity setting

**Standing collider fix** (prerequisite for both better felling and climbing):
`PalmMeshBuilder.apply_growth()` also sizes the palm's scene collider — radius
`TRUNK_BOTTOM_R × r` (+ small margin), height `h`, seated along the trunk. On High
fidelity use 2–3 stacked cylinders following `lean(t)` so the bent lower third is
covered; expose a `PalmMeshBuilder.curve_point(variant, t) -> Vector3` helper (the
curve function + cached bend already exist).

**New setting** — `felling_fidelity` in `VideoSettings` (labels `["Low", "High"]`),
a row in the pause menu's Video panel, wired into the `PRESETS` (Low/Medium presets
→ 0, High preset → 1). Consumed by `FallingTrunk`:
- **Low (Valheim-style)**: on fell, the visible trunk **straightens** — swap the Trunk
  mesh to a straight cylinder of the same radius/height and reseat the head on-axis —
  and the proxy keeps today's single full-length capsule. Cheapest possible solve.
- **High**: the visible trunk keeps its curve, and the proxy carries a **chain of 3–5
  capsule CollisionShape3D children sampled along `curve_point(t)`** (scaled by
  `(r, h, r)`), so the curve genuinely affects how it tumbles and settles.

Also: delete the dead `add_fallen_head_collision()`.

### Phase 3 — Whole-log second HP phase for felled palms

Make felled palms follow the whole-log path non-palms already use, then segment on
the SECOND kill:

- `FallingTrunk._land()` palm branch: **stop spawning segments immediately**. Keep the
  proxy alive as the pushable resting body (same as the non-palm branch), move the node
  to the damageable layer, let the existing `_FELLED_META` + `_phase_max_hp` machinery
  give the downed trunk its fresh log HP pool and health bar. The fern crown **stays
  anchored to the trunk tip** (still oriented world-flat via `orient_head_flat`).
- `WorldHarvest._harvest()`: when the dead node is a **felled palm** (has
  `PALM_MESH_META` + `_FELLED_META`, not a segment), instead of granting wood:
  `spawn_felled_segments()` all at once along the trunk's lie (on High fidelity,
  offset the segment row along the curve projection so the split visibly matches the
  trunk it replaces), `spawn_frond_bush()` at the crown's resting spot (**the fern
  detaches and rests where it fell**), persist removal, free the node + proxy.
- Each segment then has its own HP/yield exactly as already implemented. Total wood
  still comes only from segments (no double-dipping from the whole-log phase).
- Known caveat (unchanged from trees): the felled-but-not-yet-split state is not
  persisted across chunk reloads; `finish_topple` already persists removal at fell time.

### Phase 4 — Climbing (X), palms first

- `KeybindManager`: new `climb` action, category "Movement", default `KEY_X`
  (documented mode-scoped overlap with `build_rotate_right`; both rebindable).
- `PlayerController`: new `MovementState.CLIMBING`, owning the body like swim/fly:
  - **Enter**: X pressed near a standing (not felled/felling) palm — a short shape
    query on the damageable layer for a body with `PALM_MESH_META`. Show an
    "[X] Climb" prompt via the palm's existing label. Splits carry the same meta and
    are climbable for free.
  - **Motion**: park the player on curve param `t`; W/S ascend/descend at ~0.5×
    `MOVE_SPEED` ("slower ascent than walking"), A/D orbit around the trunk. Position
    = palm transform × (`curve_point(variant, t)` · `(r, h, r)` + radial surface
    offset); face the trunk. Gravity off, kinematic placement (the mantle pattern),
    stamina drain optional.
  - **Exit**: X again → detach and fall (AIRBORNE). Climbing past `t = 1` → seat onto
    the crown platform. The palm being felled/chopped away force-exits the climb.
- **Crown one-way platform**: `dress()` adds a thin disc collider under the Head,
  **disabled by default** (Godot 3D has no native one-way bodies, so it's gated
  manually): the player controller enables the nearest palm's crown disc only while
  the player's feet are above the crown plane and they aren't climbing — climb up
  through it, land on it from above. Pressing X while standing on the crown disables
  the disc and re-enters CLIMBING at `t ≈ 1`, letting the player descend back through
  the fronds.
- Felled palms are never climbable (`is_felled_or_felling` check).

### Phase 5 — Docs + verification

- Update `docs/FESTQUEST_2027.md` (felling/palm/vegetation sections) with the
  whole-log phase, fidelity setting, FrondFanBuilder, and climbing.
- Godot cannot run in the CI/agent environment — per CLAUDE.md, hand-review every
  edit; run Pause → Performance → "Measure Scene Costs" locally before merging the
  Phase 1 (new crown geometry) and Phase 2 (collider counts) PRs and record numbers.

### Open tuning questions (flag, don't block)

1. Whole-trunk log HP: reuse `_LOG_HP_PER_UNIT = 6` or a palm-specific curve? (Total
   chops to fully clear a palm goes up now that segments come *after* a log phase.)
2. Should ground fern bushes also replace the two herb GLB usages, or keep herbs on
   the raw GLB?
3. Crown-platform radius vs. the 2.5 m `CROWN_COLLISION_RADIUS` legacy constant —
   reuse or retune for the fern fan's real footprint?
