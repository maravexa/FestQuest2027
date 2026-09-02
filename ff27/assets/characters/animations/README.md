# Supplemental Character Animations

Drop **extra animation clips on a humanoid rig used by a roster character** here to fill the gaps a
character's own baked clips don't cover. The driver (`shared/3d/humanoid_animator.gd`) merges these
into a character's `AnimationPlayer` at load — and the merge is **rig-aware**: each character only
absorbs the packs whose skeleton matches its own bone names (so a pack for one rig is silently
skipped on characters of the other). That means files for **both** shipped rigs can live here safely.

The project ships two rigs:

- **Quaternius "Ultimate Animated Characters"** (the first ten roster characters in `../`) — one
  62-bone rig (`CharacterArmature`) with **24 baked clips** (`Idle`, `Walk`, `Run`,
  `Run_Back/Left/Right`, `Roll`, `Sword_Slash`, `Punch_*`, `Kick_*`, `Gun_Shoot`, `HitRecieve`,
  `Death`, `Wave`, `Interact`, …) but **no jump, fall, crouch, swim, or sit**. Drop a same-rig pack
  named `extra_animations.glb` here to fill those (none ships by default).
- **UE-Mannequin rig** (the "Universal Base Characters" — `The Hero` / `The Heroine`) — 65 bones
  (`root`, `pelvis`, `spine_01…03`, `thigh_l`, `calf_l`, `foot_l`, …). These base characters ship
  with **zero baked clips**, so they're animated **entirely** by the Quaternius **Universal Animation
  Library** packs already in this folder and wired in the driver:
  - `UAL1_Standard.glb` — idle/walk/jog/sprint, jump (start/loop/land), crouch, swim, sit, roll,
    sword/punch/pistol/spell, hit, death, interact, …
  - `UAL2_Standard.glb` — blocks, dashes, climbs, throws, melee combos, zombie set, farming, …
  - `UAL2_Mannequin_F.glb` — a rig-reference mannequin with **no clips** (nothing to merge).

## What to put here (file type)

| Need | File type | Where to get it (open source / free) |
|------|-----------|--------------------------------------|
| **Extra clips on the shared rig** (jump, fall, crouch, swim, sit, climb, block, …) | **`.glb`** (binary glTF — preferred, single file) | **Quaternius "Universal Animation Library"** / "Ultimate Animated Character" extra-animation packs (CC0) at quaternius.com — these target the *same* rig used here. |
| Same, alternative source | **`.glb`** | itch.io / Sketchfab CC0 packs that use the Quaternius rig, or any rig with identical bone names. |
| Mixamo route (if you must) | **`.fbx`** → convert to **`.glb`** | mixamo.com clips. Godot prefers glb; convert with the FBX2glTF tool or Blender. The bones must be renamed to match this rig, so glb-on-the-same-rig is far less work. |

> Prefer **`.glb`**. It's one self-contained file (mesh optional + skeleton + animations + textures),
> imports cleanly on the Compatibility renderer, and — crucially — **load()ing it works in exported
> builds**, where loose `.gltf`+`.bin`+`.png` sets and runtime folder scans do not.
>
> An **animation-only** `.glb` (no mesh, just the armature + clips) is ideal and tiny. A full
> character `.glb` also works — only its clips are merged; its mesh is ignored.

## How clips here get used (zero code)

`HumanoidAnimator.SUPPLEMENTAL_ANIM_GLBS` lists the paths the driver tries to merge into each
character's `AnimationPlayer` at load. It already contains the optional `extra_animations.glb`
drop-in slot plus the two shipped UAL packs:

```
res://ff27/assets/characters/animations/extra_animations.glb   # optional, Quaternius rig
res://ff27/assets/characters/animations/UAL1_Standard.glb       # UE-Mannequin rig (base chars)
res://ff27/assets/characters/animations/UAL2_Standard.glb       # UE-Mannequin rig (base chars)
```

The merge is **rig-aware**: a pack is only merged into a character whose skeleton shares its bone
names (≥ 50%), so each rig's packs reach only that rig's characters. The driver then maps the clips
automatically through `HumanoidClipMap` (`Jump_Loop` → `JUMP`, `Crouch_Idle_Loop` → crouch,
`Swim_Fwd_Loop` → swim, …). A full character `.glb`'s mesh is ignored — only its clips are taken.

Fastest same-rig add: **name your download `extra_animations.glb` and drop it in this folder.** Want
several files or different names? Add their `res://…` paths to that const array, or call
`animator.add_animation_glb(path)` at runtime — both go through the same rig-aware merge.

## Requirements for a clip to actually play

1. **Matching skeleton bone names.** A pack's clips drive a character only when its skeleton matches
   that character's bone names — Quaternius "Ultimate" clips use `Hips`/`Chest`/`UpperLeg.L`/…; the
   UE-Mannequin / UAL clips use `pelvis`/`spine_01`/`thigh_l`/…. A non-matching pack is **skipped**
   (it won't be force-fed and freeze a character). A Mixamo clip (`mixamorig:Hips`) must be renamed to
   one of these rigs first.
2. **Recognizable clip names.** `HumanoidClipMap` matches by keyword (`jump`, `fall`, `crouch`,
   `crouch_walk`, `swim`, `swim_idle`, `sit`, `block`, `cast`, … plus the UAL `*_loop` variants). If a
   clip is named oddly, rename it on export or pass an override to
   `HumanoidAnimator.attach(model, { JUMP: "MyJump" })`.
3. **Import = On.** Keep the `.glb`'s import setting `Animation → Import` enabled (default).

Until a matching pack is present, missing states degrade gracefully: the character keeps showing its
locomotion/idle pose and still moves (movement is code-driven, not root-motion). Nothing breaks.

See **`docs/systems/character/animation.md`** for the full architecture, the logical-state list, and IK.
