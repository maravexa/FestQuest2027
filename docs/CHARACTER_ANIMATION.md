# Character Animation, IK & Attachments

Reusable skeletal-animation system for humanoid GLB characters, shared by the **FF27 third-person
overworld** and the **3D minigames** (Empire Icon today; any layer that loads a humanoid `.glb`
tomorrow). Read this before touching `shared/3d/humanoid_*`, the player controller's animation
hooks, or the character/animation assets.

---

## 1. The key fact: one shared rig

The ten overworld characters in `ff27/assets/characters/` are the **Quaternius "Ultimate Animated
Characters"** pack. They are not ten unrelated models — they share **one identical rig**:

- Same armature `CharacterArmature` → one `Skeleton3D` of **62 bones** with identical names on every
  model (`Hips`, `Abdomen`, `Torso`, `Chest`, `Neck`, `Head`, `Shoulder.L/R`, `UpperArm.L/R`,
  `LowerArm.L/R`, `Wrist.L/R`, finger chains, `UpperLeg.L/R`, `LowerLeg.L/R`, `Foot.L/R`, `PT.L/R`).
- Same **24 baked animation clips** on every file, imported as `CharacterArmature|<Name>`:
  `Idle`, `Idle_Neutral`, `Idle_Sword`, `Idle_Gun`, `Idle_Gun_Pointing`, `Idle_Gun_Shoot`, `Walk`,
  `Run`, `Run_Back`, `Run_Left`, `Run_Right`, `Run_Shoot`, `Roll`, `Sword_Slash`, `Punch_Left`,
  `Punch_Right`, `Kick_Left`, `Kick_Right`, `Gun_Shoot`, `HitRecieve`, `HitRecieve_2`, `Death`,
  `Wave`, `Interact`.
- **All locomotion is in-place** — the root/`Body` bone stays at X≈0, Z≈0 across `Walk`/`Run`/`Idle`.
  There is **no root motion**, which is exactly what the code-driven `CharacterBody3D` overworld
  controller wants: gameplay moves the body; the animation only cycles the legs.

Because the rig is shared, **one driver animates all of them**, and the same driver works for any
other humanoid GLB a minigame loads (Mixamo, other Quaternius packs, custom exports) as long as the
bones/clips are recognizable — see the clip map and the override hook.

The 24-clip set is missing **jump, fall, crouch, swim, sit**. Those logical states exist in the
driver and degrade gracefully (locomotion keeps showing, body still moves) until you drop in a
supplemental clip pack — see §6.

### A second rig: the Universal Base Characters

The roster also includes the Quaternius **"Universal Base Characters"** (`The Hero` / `The Heroine`),
which use a **different**, UE-Mannequin-style rig — 65 bones named `root`, `pelvis`, `spine_01…03`,
`thigh_l`, `calf_l`, `foot_l`, … (vs the Quaternius `Hips`/`Chest`/`UpperLeg.L`). They ship with
**zero baked clips and therefore no `AnimationPlayer`**, so the driver:

1. **Synthesises an `AnimationPlayer`** in `attach()` when a model has a `Skeleton3D` but no player.
2. **Merges the matching clip packs only.** The merge is **rig-aware** (`_rig_compatible`): a
   supplemental pack is merged into a character only when its skeleton shares ≥ `RIG_MATCH_THRESHOLD`
   (50%) of its bone names with that character's skeleton. So the UE-Mannequin **Universal Animation
   Library** packs (`UAL1_Standard.glb`, `UAL2_Standard.glb`) drive the base characters, and are
   silently skipped on the Quaternius ten (and vice-versa for a `CharacterArmature` pack). Listing
   both rigs' packs in `SUPPLEMENTAL_ANIM_GLBS` is safe.
3. **Retargets merged bone tracks** onto the character's own skeleton (`_retarget_bone_tracks`), so a
   pack authored against another instance of the rig drives this one regardless of node naming.

Net effect: the base characters are animated **entirely** by the merged UAL packs, while the original
ten are byte-for-byte unaffected.

---

## 2. Components (all under `shared/3d/`, autoload-free, reusable)

| Script | Role |
|--------|------|
| `humanoid_clip_map.gd` | `HumanoidClipMap` — maps **logical states** (`IDLE`/`WALK`/`RUN`/`ROLL`/`ATTACK`/…) to the rig's **actual clip names** by fuzzy keyword match + caller overrides + fallback chains. The rig-agnostic layer. |
| `humanoid_animator.gd` | `HumanoidAnimator` — the driver. Discovers the model's `AnimationPlayer`/`Skeleton3D`, plays/crossfades clips from a per-frame `tick()`, fires one-shot actions, holds death, and can hot-merge supplemental clip libraries. **This is the component both the overworld and minigames use.** |
| `character_motor.gd` | `CharacterMotor` — the **shared locomotion core** for any `CharacterBody3D` humanoid (see §below). Walk / sprint / crouch / jump / dodge-roll / asymmetric-gravity + slope/floor-snap + facing (movement- or aim-mode) + `HumanoidAnimator` driving, with injected stamina hooks. Used by the overworld player **and** the Icon Arena shooter pawn. |
| `humanoid_ik.gd` | `HumanoidIK` — optional head look-at + two-bone foot placement, wired by bone name, **off by default**. |
| `humanoid_attachments.gd` | `HumanoidAttachments` — builds `BoneAttachment3D` mount points on the skeleton (hand/head/chest/…) so worn equipment follows the animated bones. |
| `humanoid_body_mask.gd` | `HumanoidBodyMask` — hides the base body's below-neck skin while a full outfit is worn (swaps the single body-skin mesh for one clipped at the rig's neck line) so the body can't poke through the cloth. Replaces the old `OUTFIT_GROW` cloth-inflation hack; pairs with `shared/util/skinned_mesh_util.gd`. |
| `humanoid_cosmetics.gd` | `HumanoidCosmetics` — reskins a GLTF/GLB mesh (hair, brows, **worn outfit parts**) onto the target skeleton by bone name; now also loads `user://` mod files at runtime (GLTFDocument) and applies an optional per-piece fit nudge. See §11. |
| `humanoid_body_shape.gd` | `HumanoidBodyShape` — **migrated to morph targets** (character Phase 0). Surface shape (the old shoulder/chest/hip "gender slider") now routes through `BodyShapeCompat` to `MorphRegistry` channels and applies as **blendshape weights**; **bones/skeleton are retained only for stature scale** — `body_scale` (uniform), `body_arm` / `body_leg` (split limb length) as bone pose-scales, and `body_height` as a vertical-only Skeleton3D-node Y scale. Old cosmetics keys still round-trip. See §14 and `docs/systems/character/README.md`. |

### Why direct-AnimationPlayer crossfade, not a code-built `AnimationTree`

The build environment has **no Godot binary** (see `CLAUDE.md`), so a code-built `AnimationTree`
blend graph can't be validated — and a mis-wired tree fails *silently* (animates nothing) because of
`root_node`/parameter-path subtleties. The driver instead crossfades the importer's `AnimationPlayer`
directly and scales `speed_scale` to movement: this is path-unambiguous, never pops, and matches foot
speed per clip. Upgrading the **ground-locomotion sub-state** to an `AnimationNodeBlendSpace1D` for a
true simultaneous walk⇄run blend is an isolated future enhancement that does **not** change the
`HumanoidAnimator` public API (see §8).

### Shared locomotion (`CharacterMotor`)

`HumanoidAnimator` animates; `CharacterMotor` (`shared/3d/character_motor.gd`, RefCounted) **moves**.
It is the reusable body-locomotion half — extracted from the overworld player so the same feel backs
both the overworld and the Icon Arena shooter pawn. A caller owns one and drives it from its own
`_physics_process`:

```gdscript
# Wiring (once). facing_node = the node turned to face movement/aim; crouch_node = the model to squash
# (null = no squash; never the body when the body is the facing node — scaling it squashes the collider).
motor.setup(body: CharacterBody3D, facing_node: Node3D, animator: HumanoidAnimator, crouch_node := null)
motor.facing_mode = CharacterMotor.FacingMode.MOVEMENT   # overworld: turn toward travel
# motor.facing_mode = CharacterMotor.FacingMode.AIM       # shooter: face aim_yaw + strafe
motor.get_stamina  = func() -> int: ...                   # default: unlimited (arcade)
motor.spend_stamina = func(n: int) -> bool: ...           # overworld → PlayerVitals

# Per frame:
motor.aim_yaw = camera_yaw          # AIM mode only
motor.sitting = mounted             # context flags relayed to the animator
motor.speed_mult = 0.5              # transient caller-modelled slow (e.g. wading)
motor.step(world_move_dir, sprint, crouch, jump_pressed, delta)   # gravity/jump/roll/move/rotate/slide
motor.sync_animator(delta)          # drive the HumanoidAnimator (call after any movement path)
# One-shots: motor.try_roll(dir) (stamina-gated, locks movement for roll_duration); is_rolling().
```

Tuning fields (`move_speed`, `sprint_multiplier`, `gravity`/`fall_gravity_mult`, `jump_velocity`,
`crouch_*`, `roll_*`, `rotation_speed`, floor config) default to the overworld's hand-tuned constants.
`world_move_dir` is the caller's already-resolved camera-relative direction (the overworld uses its
camera gimbal; the shooter the aim yaw), keeping the motor camera-agnostic. Game-specific systems
(water/horse/fly/camera, weapons) stay in the caller. See `ICON_BRAWL_ARENA.md` (shooter) and
`FESTQUEST_2027.md` (overworld) for each integration.

---

## 3. `HumanoidAnimator` API (the contract both layers use)

```gdscript
# Build: discovers AnimationPlayer + Skeleton3D under model_root, merges supplemental clips,
# resolves the clip map, parents itself under model_root, starts idling.
# Returns null when the model has no AnimationPlayer (e.g. the procedural placeholder body).
static func attach(model_root: Node3D, overrides := {}) -> HumanoidAnimator

# Per (physics) frame — picks & crossfades the looping clip for the current mode + speed.
func tick(planar_speed: float, grounded: bool, vertical_vel: float, delta: float) -> void

# Context flags (set before tick; cheap to call every frame). Priority sit > swim > crouch > air.
func set_crouching(on: bool) -> void
func set_swimming(on: bool) -> void
func set_sitting(on: bool) -> void

# One-shot actions (ATTACK / THROW / ROLL / WAVE / CAST / INTERACT / HIT / …). Returns false if the
# rig lacks the clip. lock_time: <0 = clip length, 0 = no lock (cancelable), >0 = explicit seconds.
func request_action(state: StringName, lock_time := -1.0) -> bool
func is_action_playing() -> bool
func set_dead(on: bool) -> void          # plays Death, holds last frame; tick() inert until cleared

# Sustained looping "work" actions (harvest / build): play while the body is stationary on the ground
# in place of the idle pose, and yield to walk/run the moment it moves. Persist until changed/cleared
# (unlike request_action's timed one-shot). set_loop_action returns false if the rig lacks the clip.
func set_loop_action(state: StringName) -> bool
func clear_loop_action() -> void

# Introspection / wiring
func get_skeleton() -> Skeleton3D
func get_player() -> AnimationPlayer
func has_state(state: StringName) -> bool
func add_animation_glb(path: String) -> int   # hot-merge a clip set at runtime, re-resolves map
signal action_finished(state: StringName)
```

Logical-state constants live on `HumanoidClipMap` (`HumanoidClipMap.RUN`, `.ATTACK`, …). Full list:
`IDLE, WALK, RUN, RUN_BACK, STRAFE_L, STRAFE_R, JUMP, FALL, LAND, CROUCH_IDLE, CROUCH_WALK, ROLL,
SWIM, SWIM_IDLE, SIT, ATTACK, ATTACK_2, KICK, CAST, BLOCK, HIT, DEATH, WAVE, INTERACT`, plus the
3D-minigame work states `THROW` (one-shot ranged attack → `OverhandThrow`), `CHOP` (→ `TreeChopping_Loop`),
`GATHER` (→ `Fixing_Kneeling`) and `BUILD` (→ `Fixing_Kneeling`) — the last three driven as loops via
`set_loop_action`. They resolve to the UAL clips the Universal Base rig carries; a rig lacking them
just skips that action (CHOP/GATHER/BUILD have no fallback; THROW degrades to the rig's ATTACK clip).

The Icon Brawl platform fighter appends five more one-shots: `PUNCH_JAB` / `PUNCH_CROSS` (the alternating
neutral jab), `MELEE_HOOK` / `MELEE_HOOK_REC` (the committed heavy swing + its recovery beat) and
`HIT_CHEST` (the stagger when struck mid-hook). They match a boxing / melee clip pack by base name and
otherwise fall back to the generic attack / hit clips (`MELEE_HOOK_REC` has no fallback, like jump/fall —
the fighter's own timer paces the recovery). See `docs/ICON_BRAWL_ARENA.md` → "Phase 3".

---

## 4. Overworld integration (third-person player)

- `PlayerAvatar.build_player()` / `build_entry()` instance the chosen GLB, then `_setup_rig()` calls
  `HumanoidAnimator.attach()` and `HumanoidAttachments.build_mount_points()`. They **return the
  animator** (null for the procedural placeholder body).
- `PlayerController` stores `_animator` (+ optional `_ik`) and calls `_drive_animator(delta)` from
  **every** movement path (ground / swim / fly / roll). It maps state automatically:
  - planar speed → `Idle` / `Walk` / `Run` (speed-matched cycle).
  - `set_crouching` / `set_swimming` / `set_sitting` from the existing crouch / swim / mount state.
  - airborne → `Jump`/`Fall` when the rig has them, else holds locomotion (current pack lacks them).
- New player actions (registered in `KeybindManager`, rebindable in the pause-menu Controls panel):
  - **Dodge roll** — `dodge_roll` (default **C**): a grounded evade in the input/facing direction,
    costs stamina, locks movement to the roll for `ROLL_DURATION` while the `Roll` clip plays.
  - **Wave emote** — `emote_wave` (default **T**): cosmetic one-shot, on foot.
  - **Cast** — casting an equipped hand spell (mouse) plays a cast gesture on a successful cast.
- IK is attached but **disabled**; toggle with `PlayerController.set_ik_enabled(head, foot)`.

The **Character Creator** preview also gets an animator (it instances bodies through `PlayerAvatar`),
so the (now manually rotated, Q/E) preview shows each character **idling**, not frozen in rest pose.
It keeps the returned `HumanoidAnimator` and feeds its left-panel **"Animation" dropdown** from
`get_player().get_animation_list()`, playing the picked clip with `play_named` (one-shots re-issued on
`animation_finished` so they loop for study). **PageUp / PageDown step that dropdown** (wrapping) so you
can flip through the rig's clips without opening it — see `docs/FESTQUEST_2027.md` → "Character selection".

---

## 5. Minigame reuse (Empire Icon `EIUnit`, and the pattern for others)

`UnitModelFactory.build()` returns a primitive by default, but honors `CardDefinition.model_scene`
(an authored `PackedScene`). `EIUnit` now calls `HumanoidAnimator.attach(_model)` after building:

- **Primitive units (all current cards):** no `AnimationPlayer` → `attach()` returns null → every
  animator hook is skipped. **Current content is byte-for-byte unaffected.**
- **Humanoid units (assign a `.glb` to a card's `model_scene`):** the unit derives locomotion speed
  from its own displacement and drives `Idle/Walk/Run`; `_tick_attack` fires `THROW` (→ `OverhandThrow`);
  the GATHER/BUILD ticks drive a sustained work loop via `set_loop_action` (harvesting wood/stone/metal →
  `CHOP`/`TreeChopping_Loop`, foraging food → `GATHER`/`Fixing_Kneeling`, building/repairing → `BUILD`/
  `Fixing_Kneeling`) while in place, clearing it while walking; `_die` plays `Death` and lingers
  `DEATH_LINGER` before freeing. The model is spun 180° about Y at build time so its +Z front leads the
  `look_at()`-steered travel direction (it would otherwise moon-walk) — the same flip the dock ships use.

To animate a minigame unit: set `model_scene` on its `CardDefinition` to a humanoid `.glb`. The rest
is automatic. The same recipe works for any future 3D layer — call `HumanoidAnimator.attach()` on the
model and feed it `tick()` / `request_action()`.

### Quadruped creatures (the overworld animals)

The same driver animates the **four-legged overworld creatures** (Quaternius "Ultimate Animated
Animals" — `ff27/assets/creatures/{Deer,Fox,Stag,Wolf,HorseWhite,HorseBrown}.glb`), even though they
ride a **different rig** (`AnimalArmature`: `Body`/`Back`/`Torso`/`Neck1‑3`/`Head`/`FrontUpperLeg.L`/
`BackUpperLeg.L`/`Tail1‑N`/…) and are nothing like a biped. Nothing about the *driver* is humanoid —
it just plays clips by logical state — so reuse is clean:

- **Locomotion clips map by keyword.** Each GLB ships baked `Idle` / `Walk` / `Gallop` (plus
  `Eating` / `Death` / `Attack*` one-shots we don't drive yet). `HumanoidClipMap` resolves `IDLE`→
  `Idle` and `WALK`→`Walk` for free; **`gallop`** was added to the `RUN` keyword list so `RUN`→
  `Gallop` (base-name match, robust to the `AnimalArmature|` prefix). **No animations needed
  downloading — walk + run already exist in the assets.**
- **Supplemental packs are auto-skipped.** The merge is rig-aware (`_rig_compatible`, ≥ 50% shared
  bone names); the animal rig shares ~0 bones with the humanoid packs, so the UAL / extra-animation
  GLBs are silently skipped on animals (and the animal clips never leak onto characters).
- **Slow gaits via `configure_locomotion()`.** The player's 9 m/s walk→run threshold would never let
  a ~1.5 m/s wanderer reach `RUN`. `HumanoidAnimator.configure_locomotion(threshold, nominal_walk,
  nominal_run)` (added; defaults preserve the player's exact behaviour) retunes the speed→gait
  mapping per instance, so a creature's walk reads as `Walk` and its run burst as `Gallop` at its own
  speeds with matched foot cadence.
- **Driven by measured speed.** `Creature` / `Horse` feed `tick()` their own world-position delta
  each physics frame (works whether a `WanderMover` or a rider moves them); a `WanderMover` run burst
  (`run_speed` / `run_chance`) makes wildlife actually gallop sometimes. See
  `docs/FESTQUEST_2027.md` → "Wildlife creatures".
- **Facing.** The rig is dressed with `model_yaw = 180` so the head leads the node's +Z (the way
  `WanderMover` steers). This is a best-guess that **wants an in-editor confirm** (no Godot binary
  here): if the animals travel tail-first, flip every creature entry's `model_yaw` to 0 **and**
  restore the `+ PI` in `Horse.set_ridden_transform`.

`Jump`/`crouch`/`swim`/etc. are not in the animal clip set and are not driven (the creatures don't
need them); their gallop/attack/eat/death clips are available for future use via the same API.

---

## 6. Adding the missing clips — what to download (file types)

Put supplemental clips in **`ff27/assets/characters/animations/`** (see its `README.md`).

| You want | Download file type | Source (open source / CC0) |
|----------|--------------------|----------------------------|
| Jump / fall / crouch / swim / sit / climb / block on the **shared rig** | **`.glb`** (preferred — single file, export-safe) | **Quaternius "Universal Animation Library" / Ultimate Animated Character** extra packs (CC0, quaternius.com) — same rig as the shipped characters. |
| More humanoid characters for minigames | **`.glb`** (same rig) | Quaternius / other CC0 packs with matching bone names. |
| Mixamo clips | **`.fbx`** → convert to **`.glb`** | mixamo.com (free). Convert via FBX2glTF/Blender **and rename bones** to this rig; prefer glb-on-rig to skip that. |
| Loose glTF (only if no glb) | **`.gltf` + `.bin` + `.png`** | works in-editor, but glb is strongly preferred (loose sets and folder scans don't survive export). |

**Fastest wiring (zero code):** name a Quaternius-rig animation `.glb` `extra_animations.glb` and
drop it in that folder — it's already in `HumanoidAnimator.SUPPLEMENTAL_ANIM_GLBS` (alongside the
shipped UE-Mannequin `UAL*_Standard.glb` packs), so the rig-aware merge feeds its clips to the
matching characters and `HumanoidClipMap` maps them by name. For other names/multiple files, add
paths to that const or call `animator.add_animation_glb(path)`.

A clip plays only if (1) its rig's bone names match the target character's (a non-matching pack is
**skipped**, not force-fed) and (2) its name is recognizable to the keyword matcher (or you pass an
override). See the animations README for details.

---

## 7. Inverse kinematics

`HumanoidIK` (off by default, like sun shadows — the Compatibility renderer / 4 GB target makes IK
opt-in):

- **Head look-at** — `LookAtModifier3D` (Godot 4.4+) bound to the `Head` bone, follows a target
  `Node3D` (camera focus, NPC, aim point). Cheap; the natural first one to turn on. Guarded so it
  no-ops on engine builds without the class. **The Character Creator is the first live consumer:** it
  `HumanoidIK.attach`es to the preview rig, enables head look-at, and **drives the target from a
  click-drag** so the character looks around; the **default resting gaze sits slightly DOWN** (a relaxed
  look, not angled up at the player). Lower `CharacterCreator.LOOK_REST.y` to look further down. See
  `docs/FESTQUEST_2027.md` → "Character selection".
- **Foot placement** — per-foot `SkeletonIK3D` (thigh→foot) with a downward ray that plants the foot
  on slopes/steps. Heavier; reserve for the hero/player.

Enable on the player via `PlayerController.set_ik_enabled(head, foot)` (e.g. wire to a future pause
Video toggle). Both resolve bones by name with candidates, so they work on other rigs too. **This is
scaffolding:** the wiring and bone resolution are complete; the per-rig fine-tune (look angle limits,
the head bone's forward axis, knee magnet poles, foot offset) wants an editor pass once a Godot binary
is available — so if the Character Creator's gaze reads slightly off, that forward-axis is the knob.

---

## 8. Performance notes (Compatibility / integrated-GPU budget)

- An animated character is **4 skinned `MeshInstance3D`s** + a `Skeleton3D`. Fine for the player and
  a handful of minigame heroes. **Do not** turn thousands of RTS units into skinned humanoids — keep
  the `UnitModelFactory` primitive path for mass units and reserve humanoid models for heroes, or LOD
  to primitives at distance. Tag any new animated spawners with the right `ProfilerGroups` group.
- Crossfade locomotion costs one `AnimationPlayer` per character (cheap). IK costs per-frame CPU only
  while enabled (foot IK does 2 raycasts/char/frame) — hence off by default.
- Re-run Pause → Performance → "Measure Scene Costs" if you add animated content en masse, per
  `CLAUDE.md`.

---

## 9. Known follow-ups (scaffolded, want an in-editor pass)

1. **Jump / fall / crouch / swim / sit clips** — none in the shipped 24-clip pack; drop in a
   supplemental `.glb` (§6). States are already wired.
2. **Locomotion blend** — optional upgrade of the ground sub-state to `AnimationNodeBlendSpace1D` for
   simultaneous walk⇄run blending (current crossfade looks good and is safe; this is polish).
3. **Equipment grip offsets** — `HumanoidAttachments` mount points are placed and **orientation is
   solved**: each mount cancels its bone's rest orientation **and** spins 180° about Y so gear authored
   front-toward-(-Z) faces the model's actual **+Z** front (the shared character art faces +Z — the
   overworld controller, the horse mount and the 3D previews all use that heading) — helmet faces
   front, quiver on the back, amulet at the neck, on any rig. Per-item grip overrides live on the
   `EquipmentData` entry (`model_pos` / `model_rot`): e.g. Mara's amulet carries a `model_rot` of 180°
   about Y so the pendant hangs at the **front** of the neck rather than the back. Remaining tune is the
   per-item grip **position/scale** (e.g. seating a held weapon into the palm), still conservative values.
4. **IK tuning** — enable + tune look limits / knee poles / foot offset in-editor.
5. **Duplicate model** — the roster's `Animated Woman.glb` and `Animated Woman-nIItLV9nxS.glb` are
   the same character; swap one for a distinct model when available.
6. **Cosmetic colour range** — hair/eye/skin recolour is an *albedo multiply* (§11), so it can only
   shade the base texture, not brighten it. Wide recolours want a texture-set swap (the pack ships a
   second `T_Hair_*` set and a `T_Superhero_*_Dark` skin). Tune the palettes + hair grip offset in an
   editor pass.
7. **Worn-outfit cloth fit (resolved).** The Universal Base body is a SINGLE skinned mesh whose one skin
   surface (`MI_Superhero_*`) spans the whole body — head, torso, arms, legs, feet (only hair / eyes /
   eyebrows are separate meshes). The Modular Fantasy outfits are authored to **replace** the below-neck
   body: each set ships Body + Arms + Legs + Feet and carries its own bare-skin (`MI_Regular_*`) where
   skin shows (e.g. the hands). The old code layered the cloth OVER the still-rendered body and fought the
   resulting z-fight / show-through by inflating the cloth outward a fixed `OUTFIT_GROW` (0.018 m) — one
   metre constant for a spatially-varying gap, so it read puffy where the cloth was tight yet still
   clipped at animating joints, and it broke at any non-1.0 character scale or a differently-scaled
   custom garment.

   Now `PlayerAvatar.apply_loadout` **suppresses the base body** under the cloth via `HumanoidBodyMask`
   (`shared/3d/humanoid_body_mask.gd`): it swaps the body-skin mesh for a copy clipped at the rig's **neck
   line** (`SkinnedMeshUtil.clip_below_y` drops the below-neck triangles, keeps the head), and restores it
   when the outfit is removed. The neck line comes from the neck bone's rest height, so it is
   **scale-correct** on any character / custom body with no tuned constant. With no inner surface there is
   nothing to poke through, and `OUTFIT_GROW` is gone. This is the **neck-cutoff** tier — it suppresses the
   whole below-neck body, which is what every shipped outfit and the common full-outfit mod needs; a
   per-region UV-mask (for sleeve-only / mix-and-match clothing) is the listed upgrade, and
   `OutfitDefinition.hides` already carries the `BodyRegion` data for it. See §13 for the data-driven,
   mod-loadable outfit pipeline this plugs into.

## 10. Verification (no Godot binary here — review by hand, then test in-editor)

Per `CLAUDE.md`, this scaffold was hand-traced, not compiled. When you next open the project in Godot:

- [ ] Walk the overworld player: Idle ↔ Walk ↔ Run crossfade with movement; legs don't slide badly.
- [ ] Crouch (Ctrl) / swim / mount → corresponding clips (or graceful fallback) play.
- [ ] Dodge roll (C) moves + plays `Roll`; Wave (T) plays its one-shot; casting (LEFT / RIGHT mouse) plays the cast gesture.
- [ ] Character Creator is **two equal panels**: left preview starts facing the character (front, not
  back), idles, rotates with Q/E, **scrolls to zoom smoothly** (continuous full-body↔face, no locked
  stops), and **left-drag turns the head to look around** (eases back to a slightly-downward resting gaze
  on release).
  (Inventory loadout preview: same Q/E manual rotation + scroll-zoom when hovering it.)
- [ ] Left-panel **Animation dropdown** lists the rig's clips; picking one plays it on the preview
  (and one-shots loop); **PageUp / PageDown step the dropdown** and play the clip without opening it.
  Right-panel **Appearance / Clothing** tabs switch cleanly.
- [ ] Equip each piece on a Universal Base character → sword/bow at the right hand, shield at the
  left, helmet facing front, armor on the chest, **Mara's amulet at the FRONT of the neck** (pendant
  forward, not behind), quiver on the back (orientation correct; fine-tune grip position/scale only).
- [ ] Assign a humanoid `.glb` to a card's `model_scene`, spawn it in Empire Icon → it walks/attacks.
- [ ] Drop `extra_animations.glb` in `animations/` → jump/fall/crouch/swim light up automatically.
- [ ] Character Creator (Hero/Heroine): cycle Hair / Eyebrows → the mesh attaches at the head and
  **follows the head bone while the turntable idle plays** (i.e. the reskin in §11 bound by name).
- [ ] Cycle Hair / Eye / Skin colour preset → surfaces tint live; eyebrows track the hair colour.
- [ ] Open a colour axis's **picker swatch**, type a **hex code** (or drag) → the surface retints live
  to that exact colour; stepping ◀ / ▶ back to a preset clears the custom override.
- [ ] **Clothing tab**: equip each slot's pieces → they show worn on the live preview (rigid gear on
  its bone mount, skinned outfits deforming with the body); "None" clears the slot. The skinned
  outfit's cloth fully covers the torso and the base body does **not** poke through (the below-neck body
  skin is clipped under the outfit, `HumanoidBodyMask`); the cloth reads fitted, not puffy. Removing the
  outfit re-shows the full body; the face / head skin stays intact while an outfit (incl. a hood) is worn.
- [ ] **BUILD sliders**: drag "Feminine ⟷ Masculine" → shoulders/chest/hips reshape live and the
  three region sliders track it; drag a region slider alone → only that region changes and the master
  re-reads as the average. At 0.5 the body is unchanged from the GLB. Equip a skinned outfit → the
  cloth reshapes with the body (it shares the bones); held gear stays in hand. **Verify the shaping
  holds while an animation plays** (idle/walk) — if it only sticks at rest, the scale-track re-assert /
  `process_priority` in `HumanoidBodyShape` is the knob (§14).
- [ ] Select, return to overworld → the live player shows the same hair + colours (incl. a custom hex)
  **and** the chosen worn loadout **and** the chosen build; equip a helmet → it sits over the hair
  without removing it. Re-open the inventory preview → same look.

---

## 11. Character cosmetics (hair, eyebrows, colours)

The Character Creator is a full editor for the two **Universal Base characters** (`The Hero` /
`The Heroine`) — the only built-in `playable` roster entries (`CharacterRoster.is_builtin_playable`);
the other ten are NPC-only bodies. Cosmetics are authored against the UE-Mannequin rig, so they're
gated to those two base rigs.

**Custom characters (modding).** The creator now *creates* characters too: a named **preset** over a
base rig (cosmetics + worn loadout) saved as a `CharacterDef`. It can **Save Mod** (a shareable,
per-profile mod that survives restarts), **Save to Core** (a `.tres` under
`res://shared/data/characters/`, **add-only** — never deleted in-editor), or **Export Mod** (a zip).
`CharacterRegistry` merges these custom characters into the roster alongside the built-ins, so they
appear in the creator's switcher and can be selected as the live player. No GLB is shipped — a custom
character borrows its base rig's body, so the whole feature is runtime-only. See
`docs/CORE_DATA_SPINE.md` → "Character Modding". Cosmetic pieces:

**Saved characters as a card's 3D object.** A Save-to-Core character can be picked as an Icons & Minions
card's 3D model in the **Card Editor → Card3D** box, whose grid lists **only** the Save-to-Core characters
(the shared `AssetPickerGrid` scoped to `AssetCatalog.AssetType.CHARACTER` — never raw GLBs), setting
`CardDefinition.model_character_id`.
`PlayerAvatar.build_card_model(id)` is the builder — it instances the base rig, applies the def's cosmetics
+ loadout, and seats the feet at y=0 — exposed to the shared `UnitModelFactory` through its
`register_character_builder` seam (wired in the `PlayerCharacter` autoload, so `UnitModelFactory`/`GlbLibrary`
stay ff27-free). Empire Icon then renders that card as the animated character (it already
`HumanoidAnimator.attach`es whatever `UnitModelFactory.build` returns). See `docs/games/icons-tcg/presentation-and-input.md` →
"Card3D".

| Script | Role |
|--------|------|
| `ff27/scripts/cosmetics_catalog.gd` | `CosmeticsCatalog` — pure data: the 6 hairstyles + 2 eyebrow styles (the pack's *"Rigged to Head Bone"* GLTFs) and the hair/eye/skin colour palettes. Each colour axis is stored as a palette **index** (index 0 = "Natural" = `Color.WHITE`) **plus an optional custom hex override** (`*_hex`, "" = use the preset) so the Character Creator's colour picker can store any code; `effective_*_color(cos)` resolves the override-or-preset, `normalize` canonicalises the hex. |
| `shared/3d/humanoid_cosmetics.gd` | `HumanoidCosmetics` — `attach(skeleton, scene_path, label)` lifts a cosmetic's `MeshInstance3D` out of its GLTF, **rebuilds its `Skin` with `add_named_bind` (bone-name binds)**, and reparents it under the target `Skeleton3D` (`skeleton = ".."`). Because both meshes are the same rig with the same bone names/bind pose, it then skins to the character's own bones and follows the head — the cosmetic analogue of the animator's name-based track retarget. `clear()` strips a prior loadout (nodes are named `Cosmetic_*`). Falls back to the `Head` BoneAttachment3D mount for a non-skinned cosmetic. |
| `PlayerAvatar.apply_cosmetics(model_root, cosmetics)` | Orchestrates it: clears, attaches the chosen hair + (optional) eyebrow swap, toggles the base mesh's built-in `Eyebrows` surface, then tints by **material name** (`MI_Hair_*`→hair *and* the built-in brows, `MI_Eyes`→eye, `MI_Superhero_*`→skin) via per-surface albedo override, using each axis's **effective colour** (custom hex override or preset). `build_player` calls it automatically from the saved selection, so the live player **and** the inventory preview pick cosmetics up unchanged. `retint_cosmetics(model_root, cosmetics)` re-runs *only* the tint pass (no hair/brow re-attach) — the Character Creator uses it for live colour-picker dragging. |
| `PlayerCharacter` | Persists per-character cosmetics in `user://settings/character.json` (`{ selected, cosmetics: { <id>: {...} } }`) and emits `cosmetics_changed`; `PlayerController` re-applies live on that signal. |

Colour tint is a **multiply**, so index 0 / the "Natural" preset leaves the texture as authored and a
picked colour (preset or custom hex) can only shade it (see §9.6). Adding a hairstyle = drop its
skinned GLTF in the pack folder and add a row to `CosmeticsCatalog.HAIR`; no other code changes.

---

## 12. 3D Object Editor (dev tool) — browse every GLB, preview any compatible animation

`ObjectEditor` (`shared/ui/object_editor/object_editor.{gd,tscn}`) is a **dev-only overlay for rapid
prototyping**: it fetches **every** `.glb` / `.gltf` in the project and lets you inspect and preview
each one without leaving the game. It exists to answer, fast, "what 3D assets do we have, what do they
cost, and what can they animate with?".

- **Reach (overworld + every minigame).** A drop-in overlay like `ThemeEditor`: `ObjectEditor.open_for(host)`
  instantiates it on a dedicated high `CanvasLayer` (layer 200, so it draws above hosts that sit on
  their own CanvasLayer — the overworld pause is layer 100) and runs while the tree is paused
  (`PROCESS_MODE_ALWAYS`). Entry points: the **title screen** right column (bottom), the shared
  **`PauseOverlay`** ("3D Objects", so every minigame's pause screen has it), and the **overworld pause
  menu**. Esc / Close frees the wrapper layer with it.
- **Three regions.** A category-filterable + searchable **file list**; a **detail pane** (the file's
  metadata + *game data*: mesh / surface / **triangle counts measured against the CLAUDE.md per-prop
  budget** — green within, red over — plus materials, bounds, rig family + bone names, and the clips
  **baked into the file**); and a **viewer pane** — the model in a live `SubViewport` you orbit (drag),
  zoom (wheel), pan (right-drag), turntable, and reset.
- **Animations dropdown (bottom of the viewer).** Fetches **all animations in the project** and, for
  the selected model's rig, offers the playable ones: its own clips first, then every project source
  whose rig matches (with the **% match** shown); a "Show incompatible" toggle lists the rest disabled.
  Picking a compatible clip **merges + retargets it onto the model and plays it on the model itself** —
  the exact rig-aware path gameplay uses — so what you preview is what a unit would do.

### How it reuses the rig system (no duplicated logic)

The editor is a thin consumer; the animation knowledge stays in `HumanoidAnimator`. Four small public
hooks were added there (and `_rig_compatible` / `_target_bone_set` refactored to use them, unchanged in
behaviour):

| API | Role |
|-----|------|
| `HumanoidAnimator.inspect_glb(path)` | Peeks a GLB's bone names + clip names/lengths **without** instancing it live, via the same cached parse the supplemental merge uses. Backs the project-wide animation index. |
| `HumanoidAnimator.rig_match_fraction(src_bones, target_bones)` | The bone-overlap score the merge gate ranks by (≥ `RIG_MATCH_THRESHOLD` = compatible). The editor uses it to filter/rank sources per selected model. |
| `HumanoidAnimator.skeleton_bone_set(skel)` | A skeleton's bone names as a membership set (the `target_bones` above). |
| `HumanoidAnimator.play_named(clip)` | Plays an arbitrary clip by its real name (not a logical state), **without** mutating the shared `Animation.loop_mode` — so previewing a one-shot never leaks a loop into gameplay. The editor re-issues a finished one-shot on the player's `animation_finished` so previews repeat for study. |
| `add_animation_glb(path)` (existing) | Merges + retargets a compatible source's clips onto the model so `play_named` can play them. |

`GlbLibrary` (`shared/util/glb_library.gd`) is the project-wide model index that backs the editor:
`scan_models()` (cheap `res://` directory walk, cached), `animation_sources()` (the one-time, lazily
built, session-cached list of every clip-bearing GLB, delegating each parse to `inspect_glb`), and
`describe_model(root)` (the detail-pane structure + scene-cost from a live instance). It is
self-contained within `shared/` (it does **not** reach into `ff27/`), so the "delete `ff27/` and the
shared layers still work" invariant holds.

**Cost note:** building the animation index loads every GLB once (a one-time, session-cached hitch the
editor shows an "Indexing…" hint for); the per-model viewer load is one instance. This is a dev/editor
tool — it relies on a readable `res://` asset tree.

---

## 13. Worn outfits & custom clothing (modding)

A worn **outfit** is a set of skinned glTF parts (body / arms / legs / feet, plus hoods / pauldrons)
that rebind to the character's own skeleton and deform with it — the skinned counterpart of the rigid
bone-mounted gear in `EquipmentData.EQUIPMENT`. Outfits are **data-driven and mod-loadable**, mirroring
the custom-character pipeline (`CharacterDef` / `CharacterRegistry`).

### Data model

| Type | Role |
|------|------|
| `shared/types/outfit_definition.gd` (`OutfitDefinition`) | One outfit: `id`, `display_name`, `slot` (EquipmentData.Slot, ARMOR), `parts` (glTF/glb paths), `hides` (a `BodyRegion` mask — which base-body regions the cloth replaces), and the fit knobs `fit_scale` / `fit_offset` / `neck_clip_offset`. `extends Resource`, so it serialises as a core `.tres` and round-trips to/from mod JSON. |
| `shared/types/body_region.gd` (`BodyRegion`) | Bit flags (`HEAD`/`TORSO`/`ARMS`/`HANDS`/`LEGS`/`FEET`, + `BELOW_NECK`) and string-array parse/format for mod JSON. |
| `shared/types/outfit_registry.gd` (`OutfitRegistry`) | Single source of truth, merging **builtin** (the shipped Modular Fantasy sets, seeded in code) → **core** (`res://shared/data/outfits/*.tres`, add-only) → **mod** (per-mod, from `outfits.json`). Same lazy-static shape as `CharacterRegistry`. |

`EquipmentData` is now a thin facade: `is_skinned` / `parts_for` / `hides_for` / `fit_for` / `slot_for` /
`all_ids` / `is_equipment` delegate to `OutfitRegistry`, and `ItemDatabase.get_item` synthesises an
EQUIPMENT inventory row for any registered outfit lacking a hand-authored one. So a registered outfit
**equips, lists and renders exactly like a built-in** — including in the Character Creator's Clothing
tab (it enumerates `EquipmentData.all_ids()`).

### How a worn outfit fits the base model

1. **Bone-name skin rebind** (`HumanoidCosmetics.attach`) — each part's `Skin` is rebuilt with
   `add_named_bind`, so it skins to the target character's own bones. Because the skinning uses the
   target's bone poses with the part's bind-inverse, a garment authored on the shared rig **scale-
   normalises to the target automatically** — it fits every character on the rig, at any export scale,
   with no per-character work. This is the real "scales to the base model" guarantee.
2. **Body suppression** (`HumanoidBodyMask`) — the base body skin under the cloth is clipped at the neck
   line so it can't poke through (see §9.7). Scale-correct (neck line from the rig), no magic constant.
3. **Optional fit nudge** — `fit_scale` / `fit_offset` transform the cloth vertices for a custom garment
   authored at slightly off proportions, and `neck_clip_offset` tunes the body clip line. All default to
   identity (no-op), so shipped content is untouched and the knobs are a pure escape hatch.

### Loading custom clothes (a clothing mod)

Drop a folder in `user://mods/<mod>/` with `mod.json` and an `outfits.json` array; `ModLoader`
(`_load_mod_outfits`) registers each with `OutfitRegistry`. Each entry:

```json
{
  "id": "my_robe",
  "display_name": "Wizard Robe",
  "parts": ["robe_body.glb", "robe_arms.glb", "robe_legs.glb", "res://.../boots.gltf"],
  "hides": ["below_neck"],
  "fit_scale": 1.0,
  "neck_clip_offset": 0.0
}
```

- `parts` may be bare filenames (resolved against the mod folder) or `res://` / `user://` paths.
- `user://` glTF/glb parts are **loaded at runtime** (`GLTFDocument`) — no editor import step needed.
- `hides` defaults to `below_neck` (a full-body outfit). Author it to match what the parts actually
  cover; with the current neck-cutoff tier, any below-neck coverage clips the whole below-neck body
  (so ship a full set), while the region data is carried for the future per-region UV-mask.

Mod outfits are dropped cleanly on `disable_mod` / `unregister_mod` (`OutfitRegistry.unregister_mod`).

---

## 14. Body shape — the granular gender slider (`HumanoidBodyShape`)

> **⚠️ SUPERSEDED by the morph-target system (character Phase 0 froze it; Phase 1 made it real).** Surface
> shape — the gender silhouette, weight, muscle, chest, hips, and all face shape — is now **morph targets**,
> not bone scaling. `HumanoidBodyShape` keeps **only** stature **skeletal scale**: `body_scale` (uniform),
> `body_arm` / `body_leg` (split limb length) as bone pose-scales, and `body_height` as a **vertical-only Y
> scale on the Skeleton3D node** (taller, not wider — width is the `weight` morph). All 0.5 neutral; the
> pre-split `body_limb` still migrates. Body-shape cosmetics keys (`body_masc` / `body_shoulders` /
> `body_chest` / `body_hips` / `body_weight` / `body_muscle` / …) route through `BodyShapeCompat` to
> `MorphRegistry` channels (0–1, 0.5 neutral) and are **composed** by `MorphComposer` into signed blendshape
> weights — the master gender sets region defaults, granular sliders offset on top, weight/muscle compose
> additively. Old four-slider saves migrate as identity. See `docs/systems/character/README.md` §10. The text below
> describes the **interim bone-scaling** approach for historical context only; its `_REGIONS` table is gone
> (replaced by the `_SKELETAL_NORM` overall/arm/leg table + the node-scale Height).

The Character Creator's **Appearance → BUILD** section has a master **"Feminine ⟷ Masculine"** slider
plus three granular sliders — **Shoulders / Chest / Hips** — each `[0, 1]` with **0.5 = neutral /
androgynous**. They drive `HumanoidBodyShape` (`shared/3d/humanoid_body_shape.gd`), which reshapes the
body by **scaling a few bone poses**, not by swapping meshes or morphing.

### Why bone scaling (Option B), not blend shapes

The two shipped bodies (`Superhero_Male/Female_FullBody`) are **separate sculpts on one shared rig**
with **no morph targets**, and there's no Godot binary here to author/validate morphs (`CLAUDE.md`).
Bone scaling needs **zero new assets** and — the key win — **skinned content follows for free**: the
body skin *and* any worn skinned outfit rebind to these same bones (`HumanoidCosmetics`), so they
reshape together. The trade-off vs blend shapes: it biases *proportions* relative to the chosen base
silhouette (it can't sculpt true soft-tissue shape, e.g. a chest morph), and the scale magnitudes are
conservative starting values that **want an in-editor tuning pass** (the `_REGIONS` table).

### How it works

- **Regions → bones.** `shoulders` scales both clavicles, `chest` the upper spine, `hips` the pelvis;
  bones resolve by name with candidates (UE-Mannequin `clavicle_l`/`spine_03`/`pelvis`, Quaternius
  `Shoulder.L`/`Chest`/`Hips`, Mixamo). Each region's `fem`/`masc` `Vector3` endpoints are **symmetric
  about `Vector3.ONE`**, so **0.5 leaves the base body exactly as authored** (default characters are
  byte-for-byte unaffected — a fully-neutral body even disables `_process`, zero per-frame cost).
- **Persistence node.** glTF often bakes a scale track on every bone; an **identity scale track would
  wipe** a one-shot `set_bone_pose_scale`. So `HumanoidBodyShape` runs as a `Node` under the model root
  with a high `process_priority`, **re-asserting** the non-neutral scales every frame *after* the
  `AnimationPlayer` writes its pose. ⚠️ This frame-ordering / track-overwrite interaction is the **#1
  in-editor verification item** — if shaping flickers or only "sticks" while idle, that's the knob.
- **Data path.** Stored in the cosmetics dict as `body_shoulders` / `body_chest` / `body_hips`
  (`CosmeticsCatalog.normalize` + `default_for`, so old saves read as neutral). `CosmeticsCatalog
  .body_shape(cos)` maps them to the region keys the component consumes. `PlayerAvatar.apply_cosmetics`
  applies it on build / cosmetic-change (so the live player, inventory preview, and card-rendered
  characters all pick it up via `cosmetics_changed`); `PlayerAvatar.apply_body_shape` is the light
  re-apply the creator uses for live slider dragging.

### Worn clothing & gear interaction

- **Skinned outfits** (`HumanoidCosmetics` rebind) — follow the bone scaling automatically; the
  `HumanoidBodyMask` neck clip reads the rig, so it stays correct.
- **Rigid bone-mounted gear** (`HumanoidAttachments`) — the `BoneAttachment3D` mounts follow the moved
  bones, so held weapons stay in hand and the helmet on the head. At the extremes the per-item **grip
  offset / scale** (chest & back pieces especially) may want the same editor tune already noted for
  attachments in §9.3 — a listed follow-up, not a blocker.
