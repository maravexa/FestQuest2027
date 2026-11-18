# Icon Arena

## Scope

Icon Arena is the Season-25 third-person arena-shooter mini-game in `icon_arena/`, registered through `addons/icon_arena/`. It uses `IconUnitProfile` to translate Icon cards into playable units and shares character locomotion through `shared/3d/character_motor.gd`.

## Quick Play

Quick Play opens a ready match: the selected owned S25 operative, arena, actual AI
count, objective and camera are visible together. Start is green and initially focused.
Start and Back sit below the ready screen in a fixed footer. Default play is
Deathmatch on Proving Ground.
Choose Operative fits the eight available roster slots into two rows using the
shared ImagePickerGrid/VirtualAssetGrid. Selecting
art returns to the summary. Artwork fills each tile with an aspect-preserving cover
crop, while responsive names wrap over a dark backing. Empty rosters disable Start
and focus the route to Squad Roster; no run is created until admission succeeds.

Match Options shows camera and arena choices beside the match modes.
Large custom map catalogs use the shared arena selector.
Practice Modes separately discloses prototypes without victory/progression. These
nonvisual choices use shared MenuActionButton controls. Escape/controller Back moves
up one level and restores focus; selections survive reopening in the current menu.
The shared shell owns layout geometry; Arena owns the flow and bounded screen widths.
See [ADR 0207](../../architecture/decisions/0207-arena-ready-match-flow.md) for research
and the rationale superseding the earlier four-grid menu composition.

Proving Ground has two AI opponents and an opening attack-weapon orb three metres
in front of the player. Map `weapon_pickups` positions are optional, validated,
editable and supported by JSON map conversion. Their weapon comes from the first
available ranged Icon, falling back to the deployed operative; collecting it does
not grant a collection card. Death drops retain the attack/defense/ammo contract.
Pickup collection is once-only and its lifetime freezes with the world. Visual
radius is 0.15 m and rotation is 0.35 rad/s; the forgiving 0.7 m collection radius
is retained. Ability and ammo glows preserve the source element. Soft billboard
glow reads on Compatibility without postprocess bloom.

## Match contract

- Card abilities are weapons: ATTACK and DEFENSE slots fire on left-click; Q selects the active slot.
- Attack type selects one presentation: sword (2.5 m strike), bow/arrow, or hands holding elemental energy. Bow and spell have the same 55 m actual range; zoom never changes it.
- Left mouse fires. Hold right mouse to zoom: bow FOV 45/37.5/30°, spell 25/20/15/10°. Wheel up/down selects a bounded zoom level while held. Sword has no scope. Release, pause, death and focus loss restore the hip FOV. Controller and touch use the same namespaced actions.
- Swords reuse the overworld Iron Cutlass assembly; other weapon and pickup silhouettes remain lightweight procedural meshes. Element colours, cores, cones, impacts and registered sounds use existing shared systems.
- Spell energy follows the operative's own left and right palms in both perspectives. The casting stance uses the character's rig while locomotion runs. Primitive operatives show elemental energy alone.
- Player and AI HP start at 10× the card HP. Arena attack and defense weapon damage use 2× the card-derived damage. Shield, cadence and reach retain their card and weapon rules.
- Element and proc come from the source card. Abilities and ammo drop as pickup orbs on death.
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

`arena_rendered --visible` records the ready screen, full-art operative chooser,
match/practice options, touch match, pause and weapon views at 1280×720, 1920×1080,
1024×600, 1024×768 and 2560×1080, with normal/enlarged handheld text simulation. It
checks the actual shared picker classes, artwork coverage, responsive label metrics,
long-name wrapping, no-scroll ready summary, real keyboard/controller event routing,
pointer release cancellation, persistent green Start, empty-roster recovery and
reopening. Captures log actual canvas dimensions; nonmatching aspects may letterbox.
Prepared-source captures with primitive avatar fallbacks do not certify authored
avatar assets, physical Android/controller behavior, audible mix, sustained performance
or balanced AI.
Starter bots now route around cover on a bounded clearance grid; custom maps
retain direct pursuit. Vertical pursuit and dynamic crowd avoidance remain limited. No active-match process recovery
is claimed. See [ADR 0204](../../architecture/decisions/0204-arena-quickplay-foundation.md).

The input contract remains [ADR 0206](../../architecture/decisions/0206-arena-weapon-input-and-pickers.md); the current menu flow follows [ADR 0207](../../architecture/decisions/0207-arena-ready-match-flow.md).

## Arena lighting, materials and containment

The scene-owned [shared day/night renderer](../../../shared/3d/day_night_lighting.gd)
receives explicit sun/environment references; Arena owns a 600-second pausable clock,
starting at 0.35. Its local orbit aligns sunrise/noon/sunset to 0.25/0.5/0.75,
with default procedural clouds, reduced sky fog and a scene-owned cloud clock.
The overworld retains its legacy orbit. Environment and sky materials are local to its SubViewport. The
night profile retains cool ambient illumination and switches the single light to
the visible moon for combat; overworld exploration
keeps its existing darker curve, clock signals, map/interior and zone-fog policy.
Arena fog/glow remain governed by MiniGameSettings, including after each cycle tick.
See [ADR 0208](../../architecture/decisions/0208-scene-owned-day-night-lighting.md).

Proving Ground uses two shared 1K CC0 Poly Haven materials on the floor, cover and
perimeter. [Asset provenance](../../../icon_arena/assets/materials/README.md) records
sources, authors, licenses, exact download hashes and import/performance policy.
Proving Ground is now an octagonal coliseum: five raised seating rows, eight
closed gates with midpoint spawns, one box-seat section and a 22 m outer wall.
A 7 m continuous retaining wall keeps play on the lower floor, below the stands.
The centre has a walkable ramped platform, two lower flank platforms and added
cover. Batched emissive strips give seating depth with bloom disabled and without
dynamic lights. Quick Play retains two AI; safe respawns use all eight gates.
See [the coliseum contract](coliseum.md) for geometry, routing, containment and checks.

Black pickup reproduction identified the original 512 px black-ink ammo glyph at
1.28 m wide, hiding the 0.4 m orb. The glyph now uses an explicit alpha-only shader
with element tint and a 0.225 m quad. Orbs have a 0.15 m radius and a 0.45 m halo;
collection remains a forgiving 0.7 m radius. Bloom and particles may be disabled
without losing the visible elemental cue. No per-pickup dynamic lights are added.

## Operative and HUD integration

Arena opts into the overworld's body_v1 builder for the two legacy stock Superhero
scene references. Explicit character mappings and custom scenes retain their own
routing; cards retain their identity, art, collider, stats and abilities. Generic
stock replacements use deterministic source-body presets and element-coloured
clothing, rather than the player's selected avatar. One animator drives each body,
with named hand/back mounts and real crouch animation where available. Other games
retain their model selection. See [ADR 0209](../../architecture/decisions/0209-arena-operative-avatar-adapter.md).

Shield sits above health, with current/max values on 32-pixel-or-taller bars using
25% of the actual HUD canvas width. Desktop vitals remain bottom-left; touch vitals
sit just above the lower-left movement region. The scoreboard bounds portraits to
80×80 regardless of source texture dimensions, wraps identifying names and scrolls
dense rosters beneath persistent title/columns. Hold Tab / Scores to show, release
to dismiss; wheel or camera-look up/down scrolls an overflowing roster.

`arena_presentation` checks imported rigs, named identity, single animator/mount
ownership, shared lighting isolation, clock pause, measured jumping, elevated
sprint/corner containment and non-scoring recovery. With `--visible` it captures
HUD/real-art dense scoreboards/touch at 1024×600, 1024×768, 1280×720, 1920×1080,
2048×1080, 2560×1440, 2560×1080 and 3840×2160 with normal/enlarged text; all elements
are shown at dawn/noon/dusk/night with glow and particles off. Captured canvas
sizes and steady frame measurements are desktop source evidence. Physical phone,
controller, integrated-GPU endurance and exported-runtime acceptance remain separate.

The imported body passes the runtime rig/clip checks, but the historical
`CharacterBoneMap.for_body_v1()` full live mapping does not match its exported UE
bone names. [The pre-existing mismatch](../../findings/2026-11-17-body-v1-bone-map.md)
is recorded separately; this work does not claim complete skeleton_v1 conformance.

See the [HUD/lighting report](../../audit/2026-11-17-arena-environment-and-hud.md) and [coliseum acceptance report](../../audit/2026-11-17-arena-coliseum.md) and [lower-arena containment correction](../../audit/2026-11-17-arena-lower-containment.md) for actual results, baseline diagnostics and device limits.

## Sky, cutlass combat and player identity

[Sky, combat and HUD](sky-combat-and-hud.md) owns the current attack phases,
controller settings, shared square account identity and optional Black Sun experiment.
`arena_sky_combat` checks these contracts; use `--visible` for production captures
and normal/experimental renderer comparisons. Normal blue day and starry night remain
the default. The experiment is an authored false-infrared approximation, not a
spectral renderer. See [ADR 0212](../../architecture/decisions/0212-arena-sky-combat-and-identity.md).
