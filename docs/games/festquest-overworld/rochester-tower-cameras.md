# Rochester radio sites and live game cameras

Open **M → Cameras** while standing on foot. Select **Previous** or **Next**
(or the bracket keys) to cycle viewpoints; use **Exit**, **Esc**, or **M** to
return to gameplay. The sequence starts overlooking I‑490. Each lens
aims at a measured nearby road, with the viewed road named in the status bar.
The cameras show the game's current clock, streets and
moving traffic, not live video from real cameras. Camera positions and aim
are fictional observation points attached to documented sites.

## Source coverage and accuracy

- [DHS HIFLD Cellular Towers](https://catalog.data.gov/dataset/cellular-towers)
  identifies seven site points in the playable map. Its catalog snapshot is
  dated October 2022. Its active-license field is historical, not a current
  operating-status statement. It reports a guyed tower in Webster (48.2 m).
  Other sites report support heights but not support type; their simple
  monopole silhouettes are illustrative, not a claim that the real supports
  are free-standing.
- Rochester municipal permits and the FAA obstacle records provide a second,
  stricter inventory: completed explicit cellular-tower permits with exact
  correlated public obstacle geometry. The permit and obstacle source IDs,
  reported height and type are retained in the checked-in data. FAA obstacle
  classification alone does not establish a cellular tenant.
- Data coordinates use the same EPSG:26918 metre system as the road and
  terrain packs. Sources are frozen offline for play. Co-located records
  within 10 m are merged, preferring City/FAA evidence; no owner, contact
  information, external camera URL, or assertions about current service
  are required. Short unlisted poles, rooftop equipment and facilities
  outside the loaded map can be absent.

## Runtime and regression check

`RochesterTowerCameras` makes exactly one Camera3D current in the normal
World3D and uses shared overlay and focus ownership. The game clock never
pauses for the feeds. The normal map streaming queue prioritizes the player
and their safety ring before a bounded 3×3 viewing area. Closing or cycling
cancels old interest and cannot move, unload or teleport the player. While
streaming, the feed shows a preparation panel instead of a misleading
empty road view. The same traffic engine seeds at most twelve supplementary
actors for the one observed area; no reset of the player's fleet, traffic
contacts, or crash state occurs when the view changes. This is not a
guarantee that traffic is simulated across the whole map at once.

Rebuild the federal snapshot with
`python3 -B tools/bake_rochester_radio_sites.py --check`. The importer
accepts `--source-json` to replay an unmodified saved ArcGIS response.
Check the eight independently verified City/FAA pairs with
`python3 -B tools/bake_rochester_cell_tower_permits.py --check` (optional
`--city-json` and `--faa-json` replay a saved response).
For real entry, placement, controlled camera switching and return,
live actor identity/movement, and player-area continuity, run
`res://tools/verify_rochester_tower_cameras.tscn` with the pinned Godot and
an isolated on-disk save. On Xena, the private
`tools/capture_rochester_road_audit.sh --radio-cameras` helper provides
native evidence without changing the player's profile or desktop.

On Xena, the current 15-site catalog passed 17 headless checks and 20
native High Forward+ checks (including three 1080p frames). Nine tagged
actors moved in the native first feed, and an actual Exit 18 car was
in-frame with a clear sightline. The coastward Greece camera retains
world fog like every other camera; in heavy haze its 381 m sightline can
be obscured. Existing vehicle instances, player position and the clock survived
cycling; Xena's player profile was not modified. Physical controller and
touch hardware were not tested.
