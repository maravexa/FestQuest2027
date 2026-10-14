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

## Runtime and devices

Movement is analog; dodge, grab and shield consume rebindable namespaced actions. Controller combat
buttons are consumed before menu back handling. The shared touch adapter supports simultaneous
movement, jump/attack and held shield/charge. Local pause and focus loss clear buffered actions;
terminal results freeze fighters before showing the shared result screen. Help is accessible from
the menu and pause descriptor.

The optional 3D renderer consumes per-game shadow, object shadow, AA and atmospheric fog settings.
Compatibility FXAA requests use 2x MSAA. Scoped decorative particle quality preserves simple impact
and shield feedback at Off. The launch receipt retains the initiating profile; AI-disabled matches,
custom stages and custom move sessions remain practice. Save failures expose Retry Save and explicit
Leave Without Saving. Main-menu navigation never settles the same result again.

Trusted providers can use `IBMoveLibrary.register_card_move(card_id, move, mod_id)` to supply a
validated `IBAttackDef` for one fighter slot. Registration stores a detached copy, rejects nonfinite
or unbounded workload fields, and is consumed when the fighter is constructed. `unregister_mod`
removes owned overrides; live fighters retain their starting definitions. Core default moves stay
unchanged for other cards.

`tools/verify_arena_brawl_runtime.tscn` exercises scoring, simultaneous touch ownership, reset behavior,
move validation and once-only navigation. Rendered Android/controller/thermal acceptance is still
required separately.
