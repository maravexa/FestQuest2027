# Proving Ground coliseum

## Geometry and play

The starter arena is an octagon with a 30 m apothem (60 m across opposite sides).
Its floor and colliders stop at the octagon; the old square corner extensions are
removed. A continuous 7 m retaining face separates play from the stands. Five
2 m-deep seating rows rise from 7 to 10 m outside the play floor.
The 1.2 m-thick outer octagonal wall begins above the seating and reaches 22 m,
with three broad recessed bays per facet. The bays are decoration over the same
continuous solid wall; they create no collision holes.
One section has a raised box balcony (11.55 m floor), canopy (15.6 m top),
two heavy piers, rail and crimson furnishings. The box and arcade details rise with the seats.

Every side midpoint has a closed slab gate framed by two heavy piers and one lintel,
with its spawn 4 m inside. One-to-eight emissive tally marks identify the gates. Gates are visual
entrances backed by colliders, not exits. The opening ranged pickup remains 3 m
in front of the player. Warm seating strips and cool gate markers provide redundant
shape/depth cues; no dynamic lights are allocated for them. The existing shared
sun/moon cycle and per-game quality settings still govern the scene.

The centre has an 8×8 m, 2.4 m-high platform with two 6 m ramps. It is reachable at
walking speed without jumping. Two optional 5×5 m flank platforms are 0.9 and 1.2 m
high, and four extra low cover walls add routes and elevation changes. The previous
four cover blocks remain. Ramp/cover routes do not force a precision-jump requirement.

`ia_coliseum.gd` owns structural seating/gates/outer walls/central platform and its
static collision. Existing IAMapDef boxes own editable cover/flank platforms and
its eight spawn coordinates. No resource/JSON field was added. The starter ID opts
into this architecture; custom-map geometry and occupancy retain their existing path.

## Spawns and navigation

Eight locations do not increase animated combatants: Quick Play retains two AI.
`IAMapLibrary.opponent_spawns()` is the shared menu/world source for active count.
All eight sites participate in production respawn selection. Capsule queries reject
blocked sites; the remaining site farthest from the nearest living foe wins, with
rotating tie order. This avoids overlap/camped locations without granting immunity
or promising that a respawn is never in a weapon's line of sight. Respawns face
inward and reset camera follow, avoiding a camera sweep through the arena.

Starter bots use a static 2 m clearance grid (31×31 at the default size), with 0.9 m
inflation around cover and no diagonal corner cutting. Paths refresh at most every
0.45 seconds unless the target moves substantially. Actual movement still uses the
shared CharacterMotor. Shooting respects line of sight, and blocked shots cause
movement instead of repeatedly spending ammunition into cover. The grid is floor
routing; it does not claim vertical pursuit or dynamic crowd avoidance. Custom maps
retain their existing pursuit behavior.

## Containment and cost

Play is restricted to the lower arena. The first seating row is a solid vertical
retaining wall from floor to 7 m, including behind all eight closed gate facades;
there are no collision openings or intermediate climbable ledges. The highest
starter cover is 3 m and the conservative shared-motor jump envelope is 4.86 m,
including discrete launch travel and clearance. The wall clears that envelope by
more than 2 m. Edited starter cover raises the retaining wall to at least the
rounded-up envelope plus 2 m; seating, box and outer architecture rise together.
The 22 m outer top remains a second perimeter beyond the inaccessible stands.

Acceptance disables world recovery while the real motor attempts elevated sprint
launches at all eight facets, eight corners and both edges of all eight gate frames.
It also jumps from all four distinct platform/cover elevations. Unexpected states
outside the lower octagon, on/above the retaining top, or below the floor recover
to a clear gate without scoring or refilling health. This recovery catches forced
placements in the stands; it does not replace the physical retaining collision.
Decorative bays remain closed and facet joints meet without openings.

Architecture is grouped into nine material batches, with individual convex static
collision pieces. There are no seat-by-seat nodes, per-seat lights, new texture
sets, transparency layers, displacement or runtime navigation baking. Materials
reuse the [documented mipmapped/compressed 1K CC0 scans](../../../icon_arena/assets/materials/README.md), with their original author/source/license records. Physical Android thermal /
frame-time acceptance remains separate from desktop source evidence.

## Verification

Run `arena_coliseum` through `tools/run_tcg_contract_checks.py`; add `--visible` for
production gameplay, oblique overview, box seating, row/gate, dusk/night and Effects
Off views. The fixture checks floor clipping, eight gates/spawns, clearance,
connected routes, real timed respawn/camera reset, walking the ramp, actual bot
locomotion around cover and elevated escape attempts. It records desktop frame
metrics; these are not device certification. Keep `arena_quickplay_smoke`,
`arena_presentation`, `arena_rendered` and `arena_brawl_runtime` as regressions.
