# Arena coliseum acceptance — 2026-11-17

## Delivered

Proving Ground is an octagonal play floor (30 m apothem), surrounded by five raised
seating rows, a taller outer wall with two arcade levels, and one canopy/box-seat
section. Eight closed gates back eight side-midpoint spawn sites. The 22 m outer
wall contains seating access and forced launches from box-roof height. The centre
adds a walkable ramped platform, two lower flank platforms and four cover walls.

[The current coliseum contract](../games/icon-arena/coliseum.md) owns dimensions,
spawn/routing rules and cost constraints. Existing 1K CC0 materials and their
[author/source/license records](../../icon_arena/assets/materials/README.md) are
reused. No additional external assets or texture sets were introduced.

Architecture uses nine material batches and 6,152 triangles, with convex static
collision pieces. Seating strips and gate markers are emissive geometry; they add
no dynamic lights and remain visible with bloom/particles/shadows off. Quick Play
retains two active AI; eight locations are a spawn pool, not eight animated units.

Respawns reject obstructed capsules, select a gate farthest from the nearest living
foe, face inward and reset the camera. A bounded clearance grid routes starter bots
around cover. Other maps retain their existing geometry and occupancy path. There
is no navigation baking, new map schema or new editor.

The actual editor's text converters round-trip all eight spawn sites and the cover /
flank-platform lists; native resource save/reload preserves those arrays exactly.
Existing editor entry points and live UI theming remain in place. Structural shell
geometry is owned by the starter renderer; this does not add a Forge-style editor.

## Local verification

Godot `4.7.2.stable.official.ed1daf0bf`, full source avatars, Compatibility renderer,
RX 6700 XT, Dummy audio and disposable profiles. Evidence lives under
`/home/mara/Documents/Codex/2026-11-16/task-9/`.

| Evidence | Result |
| --- | --- |
| `coliseum-release-headless` | PASS: coliseum (29.72 s), Quick Play gameplay smoke (28.89 s), Arena presentation (19.67 s), Arena/Brawl runtime (4.98 s), shared mini-game UI (4.07 s); zero runner errors and unchanged source manifests |
| `coliseum-confirmed-headless` | PASS: final coliseum physics/editor fixture (28.08 s); zero runner errors; unchanged source manifest |
| `coliseum-confirmed-rendered` | PASS: 8 production gameplay/architecture captures, zero fixture failures / runner errors; 48.77 s; unchanged source manifest |
| `coliseum-release-rendered/arena_rendered` | PASS: existing 94-context menu/input/touch/pause/weapon matrix, zero runner errors; 100.51 s. The preceding coliseum stage in this older run was invalidated by external focus loss; the confirmed run above replaces it. |
| `coliseum-parse-final.log` | PASS: 1,408 scripts, zero new failures / known-broken |
| Static checks | Docs/link checks, 245-selector Testing Editor catalogue and staged whitespace checks |

The coliseum fixture checks eight midpoint sites, gate colliders and capsule
clearance; octagonal corner removal; connected opposite-gate routes; actual timed
safe respawn/camera reset; walking up the central ramp without jumping; a bot's
actual shared-motor route around cover; and elevated sprint/jumps at all eight
outer sides and eight corners. Whole-screen views cover the spawn camera, oblique
and frontal overview, box seating, tiers/gates, dusk, midnight and low settings.

The existing rendered matrix covers 1024×600, 1024×768, 1280×720, 1920×1080 and
2560×1080 with normal/enlarged text and the project's actual canvas/letterbox policy.
Synthetic keyboard/controller/pointer navigation and touch-region separation pass.
The gameplay smoke still uses real input, movement pickup, AI, raycasts, normal
10-kill victory, failed-save retry and repeated launch. Its clear firing lane and
respawn pool are controlled fixtures; full eight-site spawning is tested separately.
These are pipeline checks, not a normal-balance certification.

Low-settings, uncaptured 1080p sample with both AI active: median 16.558 ms / p95
17.871 ms over 120 warmed frames, 101 draw calls / 259 objects at the sampled frame,
and 155,901,167 global texture bytes including avatar/UI assets. Desktop VSync and
scene state influence these diagnostics; they are not GPU-capacity or Android
thermal measurements. No hosted CI, export, APK installation or personal-profile
write was used.

## Investigation and limits

Image review caught gate bars projecting ahead of the original gate-panel collider
and obscuring the shoulder camera. The collider now covers the projecting frame;
forward/peripheral spawn rays and whole-screen captures verify the clear view.
An old camera assertion measured world Z; it now measures the actual camera-heading
axis. Test lanes were moved inside the octagon, and full gate respawns remain
separately checked rather than manufacturing kills or terminal outcomes.

External desktop focus changes can remove disabled-world bodies during a long
manual physics fixture. Invalidated attempts retain their logs. The final coliseum
fixture explicitly resumes its owned verification view after such focus changes;
production focus-loss pause behavior is unchanged and checked by the existing
runtime/smoke fixtures. A clean fixture result requires zero engine errors.

Physical Android/controller/touch ergonomics, audio, exported builds and sustained
mobile/integrated-GPU performance remain pending. Ground routing does not implement
vertical pursuit or dynamic crowd avoidance; general balance and all player tactics
are not exhaustively tested. Earlier character bone-map / overworld material
findings remain documented and were not changed by this map work.

## Shared-checkout integration

The isolated coliseum commit was rebased onto `33b70c7c`, preserving the concurrent
Empire capture and TCG teardown work. The only shared registry overlap was resolved
by retaining every selector and regenerating the catalogue (247 final selectors).
On this combined baseline, `coliseum-rebased-headless` passes coliseum physics /
editor checks (28.08 s), the production gameplay smoke (27.99 s) and mini-game UI
(4.28 s). `coliseum-rebased-rendered` passes all eight coliseum captures (47.83 s).
Both runners report zero errors and unchanged source manifests. The integrated
parser passes 1,410 scripts with zero failures. The final report-only edit does not
change executable behavior.
