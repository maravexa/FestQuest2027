# Rebuilding `body_v1.glb` — the correct re-export

The MakeHuman-derived base body (`shared/3d/bodies/body_v1.glb`,
`CharacterStandard.BODY_V1_SCENE`) is the only playable body that carries morph-target
blendshapes, so it is the body the Character Creator's **BUILD** sliders reshape. It is
produced by `tools/blender/build_body_v1_base.py` + `tools/blender/export_body_v1.py` and
**hand-committed** (there is no Blender in CI/dev — see CLAUDE.md). This doc is the contract that a
committed `body_v1.glb` must satisfy, why the original near-raw export did not, and how to regenerate
it — now a **fully automated** two-command headless pipeline (§4), no manual bone editing in Blender.

> **TL;DR** The original `body_v1.glb` was a near-raw MakeHuman/MPFB export: its registry-named shape
> keys were **empty**, it shipped **no skin material**, and it kept the **raw MakeHuman rig names**.
> Those three defects were, respectively, why the gender/BUILD sliders did nothing, why the skin was
> pure white and ignored the skin-colour setting, and why attached hair dropped to the lower belly.
> All three are fixed by regenerating the asset with the automated pipeline in §4 — no game-code
> change is required. Run §4.2 → §4.3 → §5; the §5 gate prints `20/20 shape keys non-empty, skin
> material present, Head bone present` when the asset is correct.

---

## 1. Symptoms → root cause (each is an asset defect, not a creator bug)

| Symptom in the Creator | Root cause in `body_v1.glb` |
|---|---|
| **Gender / Shoulders / Chest / Hips / Weight / Muscle sliders do nothing** | The 20 blendshapes named to `MorphRegistry` (`gender`, `shoulder_width`, `chest`, `hips`, `bust`, `waist`, `weight`, `muscle`, `belly`, + all `face.*`) exist but are **flat (zero delta)**. The code drives them by name correctly (`HumanoidBodyShape` → `MorphComposer`); there is simply no geometry under those names. The real MakeHuman geometry sits in the unused `$md-…` macro targets. |
| **Skin is pure white; skin-colour setting has no effect** | The mesh ships with **no material** (`material = null`, 0 textures). Godot renders it with the default white material. `PlayerAvatar._tint_cosmetics` reads `mesh.surface_get_material(s)` and **skips surfaces whose material is null**, so the skin tint is never applied. |
| **Attached hair appears on the lower belly** | Hairstyles are skinned to the **UE-mannequin rig** and weighted to bone **`Head`** (capital H). `body_v1` kept the **raw MakeHuman rig** whose head bone is **`head`** (lowercase). Godot resolves skin binds by exact, **case-sensitive** name, so `Head` fails to bind and the head-weighted hair collapses to bone 0 (`root`, rest height ≈ 0.87 m — lower-belly height; the head bone is at ≈ 1.61 m). |

### What the committed file actually contains (for reference)

Parsing the glTF JSON chunk of the current `shared/3d/bodies/body_v1.glb`:

- `meshes: 1` (`base`), `materials: 0`, `images: 0`, `textures: 0`.
- `30` morph targets: `10` real MakeHuman macro targets (`$md-$as-$ma-$yn`, … — non-zero deltas)
  **plus** `20` registry-named targets (`gender`, `shoulder_width`, … `lip_fullness`) whose
  `POSITION` accessor `min == max == [0,0,0]` — i.e. **empty**.
- Rig bone names are MakeHuman "Default": `root`, `pelvis.L/.R`, `spine01`–`spine05`,
  `neck01`–`neck03`, `head`, `upperarm01.L`, `upperleg01.L`, … (the head bone is lowercase `head`).

---

## 2. The contract — what a correct `body_v1.glb` MUST contain

A re-export is correct only when **all** of these hold. (1)–(3) are the fixes for the three
symptoms; (4)–(6) are the existing invariants the export already targets — don't regress them.

1. **Non-empty registry-named shape keys.** Every blendshape listed in
   `tools/blender/export_body_v1.py --print-contract` (which must equal the `blend_shape` fields
   in `plugin_api/character/morph_registry.gd`) must carry a **real, non-zero** position delta.
   The `$md-…` macro targets are irrelevant to the runtime and may be left out or left in — the
   runtime never reads them.
2. **A skin material with a skin-hinted name.** The body surface must have a material whose name
   contains one of `skin` / `body` / `superhero` / `face` / `head` (the hints in
   `PlayerAvatar._tint_cosmetics` and `HumanoidSkin._SKIN_HINTS`). The colour tint is an albedo
   **multiply**, so ship the MakeHuman skin **albedo texture** on that material (a plain white
   material also works but loses skin detail). Naming it e.g. `MH_Skin` is enough for the tint to
   bind.
3. **Rig bone names that match the cosmetic / animation rig.** The hairstyles, eyebrows, worn
   outfits and the universal animation library are all authored against the **UE-mannequin
   skeleton** that the playable Hero / Heroine bodies use:
   `root, pelvis, spine_01, spine_02, spine_03, neck_01, Head, clavicle_l/r, upperarm_l/r,
   lowerarm_l/r, hand_l/r (+ finger bones), thigh_l/r, calf_l/r, foot_l/r, ball_l/r`.
   Export `body_v1` with **those names** (retarget / rename the MakeHuman rig). The decisive bone
   is **`Head`** (capital) — hair is ~100 % weighted to it; without it, hair falls to `root`. (If
   you instead retarget to the formal `SkeletonProfileHumanoid` per `CharacterBoneMap`, note its
   head bone is also `Head`, so hair still lands — but worn outfits/animation expect the UE names,
   so the UE rig is the path that makes everything line up with the existing playable bodies.)
4. **Paint-grade UV preserved.** `body_v1`'s UV is frozen (`CharacterStandard.BODY_V1_UV_ASSUMPTION`
   — the tattoo layer resolves strokes in it). Never re-unwrap; a re-unwrap is a new body version.
5. **Region vertex-colour attribute + `region.<name>` vertex groups** (Phase 2 hide masks), as
   the export script already writes in `tag_regions()`.
6. **Deterministic, morph-preserving export flags** (`export_apply=False`, `export_morph=True`,
   shape keys sorted by name) — already set in `GLTF_EXPORT_FLAGS`.

---

## 3. Why the current export came out wrong

The original one-script export came out wrong for three independent reasons; the **current two-script
pipeline (§4) fixes each**. Recorded here so the failure modes are understood, not repeated:

- **(1) empty shapes — was:** the old bake imported `mpfb.services.targetservice` and called
  `set_macro_detail` / `reset_all_targets`. On the installed MPFB those don't exist (the module is
  `bl_ext.blender_org.mpfb` and the API is `load_target` / `set_target_value` / `reapply_macro_details`),
  so the import raised, the bake wrote flat keys, and the committed file showed exactly that: 20
  correctly-named, **empty** keys. **Now:** `export_body_v1.py` auto-detects the MPFB module path and
  bakes each morph's delta on a pristine `create_human()` against the real API + the bundled target
  library, applying it by vertex index — every morph prints a non-zero `max delta`.
- **(2) material — was:** the bake assigned no material, so the mesh exported material-less and Godot
  rendered it white. **Now:** `build_body_v1_base.py` assigns the skin-hinted `MH_Skin` material in
  the base `.blend`, which the glTF exporter carries through.
- **(3) rig — was:** the base `.blend` kept the raw MakeHuman "Default" rig (head bone `head`), so hair
  weighted to `Head` fell to the root. **Now:** `build_body_v1_base.py` binds the body to the actual
  65-bone UE skeleton (head bone `Head`) via weight transfer, matching the playable bodies.

---

## 4. How to regenerate it

The whole regeneration is **automated by two headless scripts** — you do not open Blender's UI or
edit bones by hand. `build_body_v1_base.py` produces the base `.blend` (contract 2–4);
`export_body_v1.py` bakes the morphs onto it and writes the `.glb` (contract 1). A third script,
`check_body_v1_glb.py`, gates the result with no Blender at all.

### 4.1 Workstation prerequisites (one-time)

- **Blender 4.2 LTS or newer** (developed/verified on **Blender 5.1** — the scripts auto-detect the
  MPFB module path on both the 4.2 `mpfb` addon and the 4.3/5.x `bl_ext.<repo>.mpfb` extension).
- **MPFB2** installed and enabled. Its **bundled MakeHuman data library is sufficient** — the
  `data/targets/**` and `data/rigs/**` that ship with the extension are all the scripts need; you do
  **not** have to download a separate MakeHuman asset pack. To install MPFB: Blender → *Edit →
  Preferences → Get Extensions*, search **MPFB**, *Install*, and tick it on. (Sanity check: a fresh
  `blender --background` prints `MPFB initialization has finished` in its log.)
- The bundled `io_scene_gltf2` exporter (ships with Blender).
- A checkout of this repo (the donor UE skeleton is read from
  `ff27/assets/characters/…/Godot - UE/Superhero_Male_FullBody.gltf`).

### 4.2 Build the base `.blend` (fully automated — contract 2–4)

```bash
blender --background --python tools/blender/build_body_v1_base.py -- \
    --donor "ff27/assets/characters/Universal Base Characters[Standard]/Base Characters/Godot - UE/Superhero_Male_FullBody.gltf" \
    --out   tools/blender/body_v1_base.blend \
    --render-check /tmp/body_v1_base_check.png      # optional QA render (front + side)
```

What it does, with no manual Blender work:

1. **New Human** via MPFB at the neutral macro (gender/age/… = 0.5) → the androgynous Basis with the
   frozen paint-grade UV (contract 4, untouched).
2. **Real UE skeleton, not a renamed MakeHuman rig.** MakeHuman's "Default" rig and the UE-mannequin
   rig are *different skeletons* (5-segment spine + twist/helper bones vs. the UE 3-segment spine),
   so a literal bone rename can't produce contract (3). Instead the script imports the **exact 65-bone
   UE armature** the `Superhero_*_FullBody` bodies use and transfers skin weights onto the MakeHuman
   mesh — so body_v1 ends up *identical-rig* to the playable bodies (same bone names **and** the
   T-pose rest the name-based `HumanoidAnimator` retarget assumes; see `shared/3d/humanoid_animator.gd`).
   To make the weight transfer clean it first reposes the MakeHuman A-pose arms to the UE T-pose using
   MakeHuman's own (high-quality) rig, then transfers in matched pose, then **smooths** the transferred
   weights so joints (esp. the hands) deform cleanly.
   - **Built at the skeleton's NATIVE scale.** The MakeHuman mesh is scaled UP to fill the native UE
     skeleton (≈1.82 m), rather than scaling the skeleton down to the mesh. This is essential: every
     hairstyle and worn outfit is skinned to that skeleton with a **native bind pose**
     (`HumanoidCosmetics._rebind_skin_by_name`), so a scaled-down skeleton makes hair float as an
     ill-fitting wig and feet clothing offset. The mesh's `body_v1_morph_scale` custom prop records the
     scale so the export sizes its morph deltas to match.
3. **`MH_Skin` material** (skin-hinted name → the runtime tint binds; contract 2). Pass
   `--skin-texture <albedo.png>` to plug a MakeHuman skin albedo (the tint multiplies it); without it
   the material is a neutral skin tone, which still satisfies the contract.

> **The one place a human may want to look:** the auto-transferred + smoothed weights are clean over
> the torso, arms, and legs; the **fingers** are the only zone that may still want a touch-up. Eyeball
> the `--render-check` PNGs; if you want crisper hands, open the base `.blend` and adjust the finger
> weights before running the export. Everything else is hands-off.

### 4.3 Bake the morphs + export the `.glb` (contract 1)

```bash
# Verify the morph-name contract first (no Blender needed) — must equal MorphRegistry:
python3 tools/blender/export_body_v1.py --print-contract

# Bake + export:
blender --background --python tools/blender/export_body_v1.py -- \
    --base tools/blender/body_v1_base.blend \
    --out  shared/3d/bodies/body_v1.glb
```

`export_body_v1.py` bakes each of the 20 `MorphRegistry` morphs as a **real, non-zero** shape key. It
does so robustly: it computes each morph's per-vertex delta on a *pristine* `create_human()` (where
MPFB's `TargetService` is guaranteed to work), then adds them to the base mesh by vertex index (the
base shares MakeHuman's vertex count + order) — so the maths never runs on the reposed/rebound body.
Each delta is scaled by `body_v1_morph_scale` (the base is built at native UE scale) and **zeroed on
hand/finger verts** — MakeHuman's shoulder-width target nudges the whole arm+hand, and that delta,
baked in A-pose and applied to the T-pose hand, would curl the fingers when the shoulder slider moves.
It then strips the MakeHuman helper geometry (the skirt/tights/eyelash fit volumes, deleted via bmesh
so shape keys survive), tags the body regions, and exports. Watch the log: any `! EMPTY` next to a
morph means a target file did not resolve (check the MPFB install).

> **Runtime note (skin tint):** body_v1 carries a `region` `COLOR_0` attribute (Phase 2 hide masks).
> Godot's glTF importer auto-enables `vertex_color_use_as_albedo` when `COLOR_0` is present, which
> multiplies the skin by the near-black region colour → a pitch-black body that ignores the skin tint.
> `PlayerAvatar._set_albedo` forces `vertex_color_use_as_albedo = false` on the tinted skin material to
> neutralise this — keep that line if you touch the cosmetics tint path.

> *Known simplification:* the holistic **gender** morph is baked from the MakeHuman gender macro, which
> includes a little torso movement, so it is not perfectly region-exclusive vs. shoulders/chest/hips
> (`MorphComposer` rule 4). The BUILD sliders all work; gender just double-applies slightly on the
> torso. Refining this (subtracting the region morphs) is a future polish item.

---

## 5. Pre-commit verification (headless, no Blender)

Gate the regenerated `.glb` with `tools/check_body_v1_glb.py` (committed) — it catches all three
defects by reading the glTF JSON chunk directly:

```bash
python3 tools/check_body_v1_glb.py            # defaults to shared/3d/bodies/body_v1.glb
python3 tools/check_body_v1_glb.py /tmp/x.glb # or gate an arbitrary build
# exit 0 = safe to commit; it prints e.g.
#   body_v1.glb OK: 20/20 shape keys non-empty, skin material present, Head bone present
```

Then confirm in-engine: open the Character Creator, pick **MakeHuman Base**, and check that the
BUILD sliders reshape the body, the **Skin** colour axis tints it, and a hairstyle sits on the head.

---

## 6. Commit

Commit the regenerated binary and its import sidecar so the asset imports deterministically:

```
shared/3d/bodies/body_v1.glb
shared/3d/bodies/body_v1.glb.import
```

The toolchain that produces it is committed alongside (so the asset is reproducible):

```
tools/blender/build_body_v1_base.py   # base .blend builder (contract 2–4)
tools/blender/body_v1_base.blend      # the reviewable base input
tools/blender/export_body_v1.py       # morph bake + export (contract 1)
tools/check_body_v1_glb.py            # headless contract gate (run in the SessionStart hook)
```

---

*See also: `docs/systems/character/README.md` (§5 the bone map, §10 the Blender export + morph channels),
`plugin_api/character/morph_registry.gd` (the name contract), and `tools/blender/export_body_v1.py`
(the recipe).*
