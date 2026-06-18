# Rebuilding `body_v1.glb` — the correct re-export

The MakeHuman-derived base body (`shared/3d/bodies/body_v1.glb`,
`CharacterStandard.BODY_V1_SCENE`) is the only playable body that carries morph-target
blendshapes, so it is the body the Character Creator's **BUILD** sliders reshape. It is
produced by `tools/blender/export_body_v1.py` and **hand-committed** (there is no Blender in
CI/dev — see CLAUDE.md). This doc is the contract that a committed `body_v1.glb` must satisfy,
why the version currently in the repo does not, and exactly how to regenerate it.

> **TL;DR** The committed `body_v1.glb` is a near-raw MakeHuman/MPFB export: its
> registry-named shape keys are **empty**, it ships **no skin material**, and it kept the **raw
> MakeHuman rig names**. Those three defects are, respectively, why the gender/BUILD sliders do
> nothing, why the skin is pure white and ignores the skin-colour setting, and why attached hair
> drops to the lower belly. All three are fixed by a single correct re-export — no game-code
> change is required.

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

`export_body_v1.py` already encodes (1), (4), (5), (6). It produced an empty result because of a
**runtime gap during the bake**, and it does **not** yet handle (2) or (3):

- **(1) empty shapes:** `_evaluate_target_coords()` returns `None` — and `bake_blendshapes()`
  then writes a flat key — whenever `from mpfb.services.targetservice import TargetService`
  raises (MPFB not enabled, wrong MPFB version, or the MakeHuman **target library** / `shapes/*.target`
  files not installed). The committed file shows exactly this: 20 correctly-named, empty keys. The
  bake **must** run in a Blender where `TargetService` imports **and** the referenced target files
  resolve.
- **(2) material:** the script assigns no material. The skin material + texture must be present on
  the body mesh **in the base `.blend`** (the glTF exporter then exports it automatically), or the
  script must be extended to assign one before `export_glb()`.
- **(3) rig:** the script exports whatever armature is in the base `.blend`. The base must contain
  the **canonical UE-named game rig** (not the MakeHuman "Default" rig), or be retargeted/renamed to
  it before export.

So: fixing only the MPFB bake fixes the sliders, but the body would **still** be white with
belly-hair. Prepare the base `.blend` to also satisfy (2) and (3).

---

## 4. How to regenerate it

### 4.1 Workstation prerequisites (pinned — MPFB and the glTF exporter are version-sensitive)

- **Blender 4.2 LTS** (4.2.x).
- **MPFB2 2.0.0+** enabled, **including its MakeHuman asset/target library** so the
  `shapes/*.target` files in `BLEND_SHAPE_TARGETS` resolve. Sanity-check inside Blender:
  `from mpfb.services.targetservice import TargetService` must import without error.
- The bundled `io_scene_gltf2` exporter.

### 4.2 Prepare the base `.blend` once (the reviewable inputs)

Open MPFB and build the base human, then make it satisfy contract (2)–(4):

1. **New Human** at the neutral macro pose (gender 0.5, etc.) so the Basis is androgynous.
2. Add the **game rig with UE-mannequin bone names** (contract 3). If you start from the MakeHuman
   "Default" rig, rename its bones to the UE names (`head → Head`, `spine0n → spine_0n`,
   `clavicle.L → clavicle_l`, `upperarm01.L → upperarm_l`, `wrist.L → hand_l`, `upperleg01.L →
   thigh_l`, `lowerleg01.L → calf_l`, `foot.L → foot_l`, `toe…/ball → ball_l`, …) and re-parent the
   mesh's vertex groups accordingly. The fastest robust route is to retarget onto the same skeleton
   the `Superhero_*_FullBody.gltf` bodies use.
3. Assign a **skin material named `MH_Skin`** (or any name containing a skin hint) carrying the
   MakeHuman skin **albedo texture** (contract 2).
4. Keep the **paint-grade UV** untouched (contract 4).
5. Save as `tools/blender/body_v1_base.blend`.

### 4.3 Run the export

```bash
# Verify the name contract first (no Blender needed) — must match MorphRegistry:
python3 tools/blender/export_body_v1.py --print-contract

# Bake + export on the workstation:
blender --background --python tools/blender/export_body_v1.py -- \
    --base tools/blender/body_v1_base.blend \
    --out  shared/3d/bodies/body_v1.glb
```

Watch the log: if you see `! MPFB TargetService unavailable — emitting an empty (flat) '<name>'`,
**stop** — the morphs will be empty again. Fix the MPFB install/target library and re-run.

---

## 5. Pre-commit verification (headless, no Blender)

Before committing the regenerated `.glb`, gate it with this check — it catches all three defects by
reading the glTF JSON chunk directly. Save as `tools/check_body_v1_glb.py`:

```python
#!/usr/bin/env python3
"""Fails (exit 1) if shared/3d/bodies/body_v1.glb violates the body_v1 contract:
empty named shape keys, no skin material, or a missing `Head` bone."""
import struct, json, sys

PATH = "shared/3d/bodies/body_v1.glb"
# The runtime-driven names = MorphRegistry blend_shape fields (body.* + face.*).
REQUIRED = {
    "gender","shoulder_width","chest","bust","hips","waist","weight","muscle","belly",
    "brow_height","brow_width","eye_size","eye_spacing","cheek_fullness","nose_length",
    "nose_width","jaw_width","chin_length","mouth_width","lip_fullness",
}
SKIN_HINTS = ("skin","body","superhero","face","head")

with open(PATH, "rb") as f:
    data = f.read()
clen, _ = struct.unpack_from("<I4s", data, 12)
g = json.loads(data[20:20 + clen].decode("utf-8", "replace"))
acc, problems = g["accessors"], []

# (1) every required shape key present AND non-empty
mesh = g["meshes"][0]
names = mesh.get("extras", {}).get("targetNames", [])
targets = mesh["primitives"][0].get("targets", [])
nonempty = set()
for i, t in enumerate(targets):
    nm = names[i] if i < len(names) else ""
    a = acc[t["POSITION"]] if "POSITION" in t else {}
    mn, mx = a.get("min"), a.get("max")
    delta = max((abs(c) for c in (mn or []) + (mx or [])), default=0.0)
    if nm in REQUIRED and delta > 1e-5:
        nonempty.add(nm)
missing = REQUIRED - nonempty
if missing:
    problems.append("empty/missing shape keys: " + ", ".join(sorted(missing)))

# (2) at least one skin-hinted material
mats = [m.get("name", "").lower() for m in g.get("materials", [])]
if not any(any(h in n for h in SKIN_HINTS) for n in mats):
    problems.append("no skin-hinted material (materials=%s)" % mats)

# (3) a `Head` bone (case-sensitive — that is what the hairstyles bind to)
bone_names = {g["nodes"][j].get("name", "") for j in g.get("skins", [{}])[0].get("joints", [])}
if "Head" not in bone_names:
    problems.append("rig has no exact `Head` bone (hair binds to `Head`)")

if problems:
    print("body_v1.glb FAILED contract:")
    for p in problems: print("  - " + p)
    sys.exit(1)
print("body_v1.glb OK: %d/%d shape keys non-empty, skin material present, Head bone present"
      % (len(nonempty), len(REQUIRED)))
```

```bash
python3 tools/check_body_v1_glb.py   # exit 0 = safe to commit
```

Then confirm in-engine: open the Character Creator, pick **MakeHuman Base**, and check that the
BUILD sliders reshape the body, the **Skin** colour axis tints it, and a hairstyle sits on the head.

---

## 6. Commit

Commit **both** the binary and its import sidecar so the asset imports deterministically:

```
shared/3d/bodies/body_v1.glb
shared/3d/bodies/body_v1.glb.import
```

(If you add `tools/check_body_v1_glb.py`, commit that too and run it in the SessionStart hook.)

---

*See also: `docs/CHARACTER_SYSTEM.md` (§5 the bone map, §10 the Blender export + morph channels),
`plugin_api/character/morph_registry.gd` (the name contract), and `tools/blender/export_body_v1.py`
(the recipe).*
