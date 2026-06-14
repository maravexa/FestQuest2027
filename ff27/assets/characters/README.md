# Overworld Character Models

This folder holds the **player character GLB models** offered by the Character Creator
(main menu → "Character Creator"). It is kept separate from prop / scenery / building art so
character models are easy to find and manage.

## Drop your files here

One `.glb` per character, named exactly `<id>.glb`. The ids are defined in
`ff27/scripts/character_roster.gd` (`CharacterRoster.CHARACTERS`). With the shipped roster the
ten expected files are:

| # | File name            | Shown as          |
|---|----------------------|-------------------|
| 1 | `legate.glb`         | The Legate        |
| 2 | `mage.glb`           | The Mage          |
| 3 | `trashfighter.glb`   | The Trashfighter  |
| 4 | `bard.glb`           | The Bard          |
| 5 | `gourmet.glb`        | The Gourmet       |
| 6 | `adventurer.glb`     | The Adventurer    |
| 7 | `knight.glb`         | The Knight        |
| 8 | `rogue.glb`          | The Rogue         |
| 9 | `ranger.glb`         | The Ranger        |
| 10| `mystic.glb`         | The Mystic        |

Rename / re-theme freely by editing `CharacterRoster.CHARACTERS` — just keep each entry's `id`
matching its file name. Until a character's file is present, the game falls back to the procedural
low-poly humanoid for that slot (the Character Creator shows a "Placeholder body" note), so things
work before the art arrives and degrade gracefully if a file is missing.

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

- The default glTF scene import is fine. Compatibility renderer (GL 3.3), so keep materials and
  textures modest and within the scene-cost budget (see `CLAUDE.md` → Scene Efficiency Standards).
- Note: worn equipment meshes currently mount only on the procedural humanoid. A GLB character has
  no procedural attachment points yet, so equipping is a visual no-op on it (a later pass).
