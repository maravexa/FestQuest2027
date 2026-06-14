# Supplemental Character Animations

Drop **extra animation clips on the same humanoid rig** here to fill the gaps the shipped character
pack doesn't cover. The ten overworld characters in `../` are the **Quaternius "Ultimate Animated
Characters"** — they share one 62-bone rig (`CharacterArmature`) and ship with **24 baked clips**
(`Idle`, `Walk`, `Run`, `Run_Back/Left/Right`, `Roll`, `Sword_Slash`, `Punch_*`, `Kick_*`,
`Gun_Shoot`, `HitRecieve`, `Death`, `Wave`, `Interact`, …) — but **no jump, fall, crouch, swim, or
sit**. The animation driver (`shared/3d/humanoid_animator.gd`) already references those logical
states; it just needs the clips.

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

`HumanoidAnimator.SUPPLEMENTAL_ANIM_GLBS` lists the paths merged into **every** character's
`AnimationPlayer` at load. The default entry is:

```
res://ff27/assets/characters/animations/extra_animations.glb
```

So the fastest path: **name your download `extra_animations.glb` and drop it in this folder.** On the
next run, its clips merge into every character and the driver maps them automatically through
`HumanoidClipMap` (e.g. a clip whose name contains `Jump` → the `JUMP` state, `Crouch` → crouch,
`Swim` → swim). Want several files or different names? Add their `res://…` paths to that const array,
or call `animator.add_animation_glb(path)` at runtime.

## Requirements for a clip to actually play

1. **Same skeleton bone names.** The clip's tracks address bones by name (`Hips`, `Chest`, `Head`,
   `UpperLeg.L`, `Foot.R`, …). Quaternius packs match out of the box. A Mixamo clip uses
   `mixamorig:Hips` etc. and must be renamed to this rig before it will drive these characters.
2. **Recognizable clip names.** `HumanoidClipMap` matches by keyword (`jump`, `fall`, `crouch`,
   `crouch_walk`, `swim`, `swim_idle`, `sit`, `block`, `cast`, …). If a clip is named oddly, either
   rename it on export or pass an override map to `HumanoidAnimator.attach(model, { JUMP: "MyJump" })`.
3. **Import = On.** Keep the `.glb`'s import setting `Animation → Import` enabled (default).

Until a supplemental file is present, missing states degrade gracefully: the character keeps showing
its locomotion/idle pose and still moves (movement is code-driven, not root-motion). Nothing breaks.

See **`docs/CHARACTER_ANIMATION.md`** for the full architecture, the logical-state list, and IK.
