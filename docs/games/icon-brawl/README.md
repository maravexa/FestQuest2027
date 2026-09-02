# Icon Brawl

## Scope

Icon Brawl is the Season-25 2.5D platform-fighter mini-game in `icon_brawl/`, registered through `addons/icon_brawl/`. It translates Icon cards through `IconUnitProfile` and resolves attacks through frame-data combat.

## Match contract

- A fighter uses startup → active → recovery frames for weak, strong, and special attacks.
- Damage increases zone-scaled knockback; KOs occur only beyond stage blast bounds.
- The combat resolver owns hit arbitration, hit-stop, clash/priority, counter-hits, shielding, grabs, and dodge interaction.
- Fighters support DI, ledges, teching, stale-move handling, combos, charged smashes, special meter, input buffering, and reactive AI.

## Local boundaries

- `icon_brawl/scripts/sim/`: fighter, resolver, stage, AI, damage model
- `icon_brawl/scripts/input/`, `render/`, `ui/`: local presentation/input
- `icon_brawl/data/`, `scenes/`, `types/`: stages, frame data, and runtime scenes

## Related knowledge

- Shared card-to-unit contract: `shared/combat/icon_unit_profile.gd`
- Character animation: [../../systems/character/animation.md](../../systems/character/animation.md)
- Historical combined source: [../../archive/games/ICON_BRAWL_ARENA.md](../../archive/games/ICON_BRAWL_ARENA.md)
