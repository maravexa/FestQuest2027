# Overworld Character Models

This folder holds the **player character GLB models** offered by the Character Creator
(main menu → "Character Creator"). It is kept separate from prop / scenery / building art so
character models are easy to find and manage.

## The files

Each character points at a `.glb` in this folder via the `file` key of its entry in
`ff27/scripts/character_roster.gd` (`CharacterRoster.CHARACTERS`). The filename is free-form — it
need not match the `id`, so asset-pack models keep their original names. The shipped roster maps its
ten characters to these files:

| #  | File name                       | Shown as       |
|----|---------------------------------|----------------|
| 1  | `Adventurer.glb`                | The Adventurer |
| 2  | `Soldier.glb`                   | The Soldier    |
| 3  | `Medieval.glb`                  | The Knight     |
| 4  | `Punk.glb`                      | The Punk       |
| 5  | `Sci Fi Character.glb`          | The Spacer     |
| 6  | `Suit.glb`                      | The Suit       |
| 7  | `Witch.glb`                     | The Witch      |
| 8  | `Worker.glb`                    | The Worker     |
| 9  | `Animated Woman.glb`            | The Wanderer   |
| 10 | `Animated Woman-nIItLV9nxS.glb` | The Traveller  |
| 11 | `Universal Base Characters[Standard]/Base Characters/Godot - UE/Superhero_Male_FullBody.gltf`   | The Hero    |
| 12 | `Universal Base Characters[Standard]/Base Characters/Godot - UE/Superhero_Female_FullBody.gltf` | The Heroine |

> Characters 11–12 are the Quaternius **"Universal Base Characters"** — a **different (UE-Mannequin)
> rig** from the first ten, and they ship with **no baked clips**. The animation driver synthesises an
> `AnimationPlayer` for them and animates them from the **Universal Animation Library** packs in
> `animations/` (rig-aware merge). See `animations/README.md` and `docs/systems/character/animation.md`.

Rename / re-theme freely by editing `CharacterRoster.CHARACTERS`: point an entry's `file` at any
`.glb` here and edit its `display_name` / `description`; keep `id` stable (it's the saved-selection
key). Until a character's file is present, the game falls back to the procedural low-poly humanoid
for that slot (the Character Creator shows a "Placeholder body" note), so things work before the art
arrives and degrade gracefully if a file is missing.

## How the model is placed

Each instanced GLB is parented under the player model and given a placement transform from its
roster entry. The defaults (in `CharacterRoster`) assume a model that is:

- **~1 unit ≈ 1 metre**, roughly 1.8 m tall (the player capsule is 1.8 m).
- **Feet at the origin** (Y = 0). The model is dropped by `y_offset = -0.9` so the feet meet the
  bottom of the capsule.
- **Facing -Z** (like the procedural humanoid). If a model imports facing the wrong way, set
  `yaw_deg` (usually `180.0`).

If a model floats, sinks, faces backward, or is the wrong size, add the optional `scale`,
`y_offset`, and/or `yaw_deg` keys to that character's entry in `CharacterRoster.CHARACTERS` and
tune until it sits right.

## Recommended Godot import settings

- The default glTF scene import is fine, with **Animation → Import = On** (it is by default) so the
  clips baked into each `.glb` produce an `AnimationPlayer`. Compatibility renderer (GL 3.3), so keep
  materials and textures modest and within the scene-cost budget (see `CLAUDE.md` → Scene Efficiency
  Standards).

## Animation, IK & worn equipment

These models are the **Quaternius "Ultimate Animated Characters"** — every one shares the *same*
62-bone rig (`CharacterArmature`) and the *same* 24 baked clips (`Idle`, `Walk`, `Run`, `Roll`,
`Sword_Slash`, `Wave`, `Death`, …). Because the rig is shared, one reusable driver animates them all:

- **`shared/3d/humanoid_animator.gd`** plays/crossfades the baked clips from movement state. The
  overworld player (`PlayerController` → `PlayerAvatar`) and 3D minigame units (e.g. Empire Icon's
  `EIUnit`) use the *same* component.
- **`shared/3d/humanoid_ik.gd`** adds optional head look-at + foot placement (off by default).
- **`shared/3d/humanoid_attachments.gd`** builds bone-followed mount points so worn equipment now
  tracks the animated bones (this folder's old "equipping is a no-op on GLBs" caveat is resolved;
  held-item grip offsets still want a quick per-rig tune).

The 24-clip set has no **jump / fall / crouch / swim / sit** — drop a supplemental animation `.glb`
on the same rig into **`animations/`** to fill them (see `animations/README.md`). Full architecture
and the open-source download guide: **`docs/systems/character/animation.md`**.
