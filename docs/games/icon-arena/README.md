# Icon Arena

## Scope

Icon Arena is the Season-25 third-person arena-shooter mini-game in `icon_arena/`, registered through `addons/icon_arena/`. It uses `IconUnitProfile` to translate Icon cards into playable units and shares character locomotion through `shared/3d/character_motor.gd`.

## Quick Play

The title opens Quick Play with an owned S25 roster operative, mode, map and
first-/third-person view through actual shared picker grids. Empty or stale selections remain in setup; no match run
is created until admission succeeds. Squad Roster uses the existing ProfileBar
editor. Start and Back stay outside the scrolling setup body. `ia_choice_picker.gd` extends
the existing `ImagePickerGrid`; its `VirtualAssetGrid` retains artwork loading,
recycling, directional focus and selection. Names wrap inside the cells. All four
choices use this adapter, with no dropdowns. Shared menu geometry lives in
`shared/ui/mini_game_menu_shell.gd`; rules and navigation stay in Arena.

Proving Ground has two AI opponents and an opening attack-weapon orb three metres
in front of the player. Map `weapon_pickups` positions are optional, validated,
editable and supported by JSON map conversion. Their weapon comes from the first
available ranged Icon, falling back to the deployed operative; collecting it does
not grant a collection card. Death drops retain the attack/defense/ammo contract.
Pickup collection is once-only and its lifetime freezes with the world. Visual
radius is 0.20 m and rotation is 0.35 rad/s; the forgiving 0.7 m collection radius
is retained. Ability and ammo glows preserve the source element. Soft billboard
glow reads on Compatibility without postprocess bloom.

## Match contract

- Card abilities are weapons: ATTACK and DEFENSE slots fire on left-click; Q selects the active slot.
- Attack type selects one presentation: sword (2.5 m strike), bow/arrow, or hands holding elemental energy. Bow and spell have the same 55 m actual range; zoom never changes it.
- Left mouse fires. Hold right mouse to zoom: bow FOV 45/37.5/30°, spell 25/20/15/10°. Wheel up/down selects a bounded zoom level while held. Sword has no scope. Release, pause, death and focus loss restore the hip FOV. Controller and touch use the same namespaced actions.
- Weapon and pickup silhouettes are lightweight procedural meshes. Element colours, cores, cones, impacts and registered sounds use existing shared systems.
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
Compatibility FXAA requests fall back to 2x MSAA. Particle Off retains simple arrow/energy flight and hit feedback.

The profile-owned run receipt is captured at launch and settled before showing results. Failed saves
provide Retry Save and an explicit Leave Without Saving. Menu navigation does not settle again.
`tools/verify_arena_brawl_runtime.tscn` checks terminal scoring, touch ownership, held-input reset,
provider validation and once-only navigation. Hardware touch/controller/thermal acceptance remains
required; headless checks are not device certification.

## Presentation and checks

`ia_battle_presenter.gd` observes one event per trigger pull plus resolved impacts,
spawns, deaths, pickups and the terminal result. It uses registered AudioMgr cues,
authored cast/hit/spawn metadata and explicit silence. SFX belong to the scene;
leaving restores prior music. Shared 3D cores/cones/impact palettes use the Arena
quality setting and weapon scale/element. Editable 2D particle preset IDs are not a
3D preset adapter; impact `__none__` is respected. Off retains simple arrow/energy flight and
hit markers. Audio is the existing nonpositional shared mix.

The third-person spring arm extends behind the operative; the camera initializes
at the spawn before easing subsequent movement. Focus loss freezes controls/world
immediately and defers pause UI construction outside the platform notification.
Touch HUD readouts clear the movement/aim/action regions; Arena opts into responsive
labels on the shared touch adapter.

Run `arena_quickplay_smoke` through `tools/run_tcg_contract_checks.py`. It uses
production menu admission, player input, physics pickup/hitscan, respawns, the normal
ten-kill threshold, failed-save retry, result navigation and repeated launch. The
fixture uses controlled lane positions and elevated player HP to isolate the
interaction pipeline from balance; it does not award kills or invoke terminal
handlers to manufacture victory. It also checks cover, focus/pickup pause, duplicate
collection, registered cues and Effects Off feedback.

`arena_rendered --visible` records 51 captures of main, sparse/dense setup, scrolled
options, touch match, pause and first-person weapon silhouettes at four requested
landscape window sizes and normal/enlarged text simulation. It logs actual canvas
sizes and checks actual picker-script inheritance, full-name reflow, narrow-host
column changes, logical focus, GUI selection, reopening, reachable actions, touch/HUD
separation and third-person camera placement. Headless and prepared-source captures
with primitive model fallbacks do not certify authored avatar assets, physical
Android/controller behavior, audible mix, sustained performance or balanced AI.
Bots still use direct pursuit without path planning; general cover navigation and
arena-edge recovery remain prototype limitations. No active-match process recovery
is claimed. See [ADR 0204](../../architecture/decisions/0204-arena-quickplay-foundation.md).

The input/picker follow-up is governed by [ADR 0206](../../architecture/decisions/0206-arena-weapon-input-and-pickers.md).
