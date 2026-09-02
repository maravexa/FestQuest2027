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
