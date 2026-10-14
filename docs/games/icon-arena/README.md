# Icon Arena

## Scope

Icon Arena is the Season-25 third-person arena-shooter mini-game in `icon_arena/`, registered through `addons/icon_arena/`. It uses `IconUnitProfile` to translate Icon cards into playable units and shares character locomotion through `shared/3d/character_motor.gd`.

## Match contract

- Card abilities are weapons: ATTACK and DEFENSE slots fire on left-click; Q selects the active slot.
- Attack type selects the weapon style and ammo pool: melee shotgun, ranged rifle, spell sniper.
- Element, proc, and damage come from the source card; abilities and ammo drop as pickup orbs on death.
- The pawn supports first-/third-person camera modes and uses the shared locomotion motor in aim mode.

## Local boundaries

- `icon_arena/scripts/sim/`: pawn, world, game modes, pickups
- `icon_arena/scripts/input/`, `render/`, `ui/`: local presentation/input
- `icon_arena/data/`, `scenes/`, `types/`: authored modes/maps and runtime scenes

## Related knowledge

- Shared card-to-unit contract: `shared/combat/icon_unit_profile.gd`
- Character animation: [../../systems/character/animation.md](../../systems/character/animation.md)
- Historical combined source: [../../archive/games/ICON_BRAWL_ARENA.md](../../archive/games/ICON_BRAWL_ARENA.md)

## Runtime and devices

Deathmatch is bounded to 10 kills or five minutes. Moving and shooting opponents compete in a
free-for-all. At timeout only a sole nonzero player score leader wins. Results freeze, the world
stops, and the shared result screen exposes one navigation callback. CTF and Control remain
explicit prototypes and cannot qualify progression.

Gameplay reads namespaced actions for analog movement, camera look, fire, swap, roll and locomotion.
The shared touch adapter supports independent held movement, aiming and action fingers; pause,
focus loss and removal release touch intent. The pause/menu Help entry describes each input device.
The optional 3D renderer consumes per-game shadow, object shadow, AA and atmospheric fog settings;
Compatibility FXAA requests fall back to 2x MSAA. Particle Off retains simple hit/tracer feedback.

The profile-owned run receipt is captured at launch and settled before showing results. Failed saves
provide Retry Save and an explicit Leave Without Saving. Menu navigation does not settle again.
`tools/verify_arena_brawl_runtime.tscn` checks terminal scoring, touch ownership, held-input reset,
provider validation and once-only navigation. Hardware touch/controller/thermal acceptance remains
required; headless checks are not device certification.
