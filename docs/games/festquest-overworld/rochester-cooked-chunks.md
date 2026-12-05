# Native Rochester cooked ground pilot

The native Godot checkout prebuilds ground for three repeatable test belts: the
nine downtown spawn tiles, nine around Park/Oxford, and nine around the I-490
Light Pilot. The Dev map can fast travel to all three. Road decks and their
separate colliders are not part of this terrain cache. Outside those belts, normal terrain is built from the same
survey and road constraints, not approximated with a lower-resolution floor.

- **Sources are authoritative.** The bounded gzip caches contain portable
  little-endian float32 normal/height frames, not scenes, meshes, or plugins.
  They bind to the engine, quality tier, original GIS/DEM, terrain refinement,
  road fitting/clearance sources and the active Core revision. The reader also
  verifies the payload digest, exact size and tile IDs. No Cache file may
  become the authority for authored roads or change colliders on its own.
- **Workers prepare, the map publishes.** The existing JobSystem streaming
  lane serves predictive requests within an eight-payload budget. The current
  tile and its safety ring retain priority. A change in heading reorders
  new requests; results no longer needed after travel or eviction are
  discarded. Runtime fallback re-evaluates the authoritative grade with its
  own height and normal memoization, not the main thread's sampler.
- **Physics stays exact.** Both source and cache flow through the same lattice,
  triangle order, mixed-resolution welds, renderer, and concave physics
  slices. A live tile publishes its mandatory roads, sidewalks, building
  collision and terrain together. Warm-streamed draw-only plant scatter
  waits until after that publication; the spawn/travel veil retains required
  surfaces. This is not a switch to a different approximate terrain collider.
- **No format lock-in.** The pilot is built-in Rochester terrain, not an
  implementation requirement for world authors. Mods and Core edits keep
  their source data; a stale or missing pack transparently falls back rather
  than requiring a matching cache to play. Source-stripped exports initially
  use fallback because they cannot attest the GDScript recipe inputs.

## Reproduction

Use the repository-pinned Godot and a fresh, disk-backed user-data root. Do
not bake from a player's profile or an unreviewed Core/terrain edit. Rebuild
after a recipe/data/artifact dependency changes.

```sh
qa=$(mktemp -d "$HOME/.cache/fq-cooked-ground.XXXXXX")
mkdir -p "$qa"/{xdg,out}
export XDG_DATA_HOME="$qa/xdg" XDG_CONFIG_HOME="$qa/xdg" XDG_CACHE_HOME="$qa/xdg"
export FQ_CONTRACT_USER_ROOT="$qa"
godot --headless --path . res://tools/verify_rochester_cooked_ground.tscn -- --bake "$qa/out"
# Review outputs and install all three together in ff27/data/rochester/.
godot --headless --path . res://tools/verify_rochester_cooked_ground.tscn
```

The contract compares every baked tile to regenerated ground vertices,
normals, tint, mesh triangle indices, and collider faces; checks interpolated
seams, stale and corrupted packs, and exercises the shared streaming lane,
reversal priority, and cancellation/eviction behavior. Tile traces
(`FQ_ROCHESTER_TILE_TIMES=1`) show the terrain source, CPU work and the overall
ground stage separately. An isolated run with
`FQ_ROCHESTER_REFERENCE_UNCOOKED=1` provides a matched no-pack comparison.

The pilot does not cook roads/buildings or warm shader pipelines. Worker
CPU savings are not the same as title-to-reveal savings. Use the native
startup benchmark for loading frames and first playable view, repeat at
least three fresh profile/shader-cache runs with the same video settings,
and report CPU/renderer/Steam Deck measurements separately.

## Native source pilot acceptance

On Xena, Godot 4.7.2, isolated headless comparison of the same 27 tiles on
each tier (single pass; CPU geometry work elapsed, not whole-game startup):

| Terrain tier | Exact collision vertices checked | Mixed-density shared edges | Regenerated | Cooked |
| --- | ---: | ---: | ---: | ---: |
| Low | 299,520 | 14 | 2,304 ms | 105 ms |
| Balanced | 336,384 | 15 | 4,495 ms | 164 ms |
| High | 649,728 | 14 | 5,442 ms | 223 ms |

The High comparison also checked 2,340 shared-edge height samples. All
tiers passed cache corruption/source mismatch, displacement on a full
queue, cancellation, and stale result checks. No Steam Deck or exported
renderer claim follows from these CPU tests.

One matched High headless title-to-Rochester pair also verified the actual
load and all nine spawn tiles, both vehicles, progress counts, and input
guards. It used the same Xena High video snapshot in separate scratch profiles.
The sum of worker ground-job elapsed times fell from 2,764 to 129 ms, but
these jobs overlap each other and unrelated initialization. Actual ground
attach was around 0.12 s on both sides, and title-to-reveal was 24.20 s
without the pack versus 23.91 s with it. This does not establish a large
startup speedup. The full survey/road-network preparation and roughly 4.6 s
of near-spawn road stages still dominate identifiable loading work.

`tools/verify_rochester_cooked_bench_pins.tscn` exercises the real map
markers and travel confirmation. From a cold destination, it reached nine
baked tiles at Park/Oxford (5.96 s from opening the map to stable controls)
and the I-490 Light Pilot (4.66 s). The latter verified the upper road
collider separately from the lower S-590 surface. The timed fixture isolates
the unrelated full-city DOT scan; a run with it left enabled passed both
landings but took substantially longer to close because the scan was still
running. The current shutdown lifetime diagnostics are not certified clean.
