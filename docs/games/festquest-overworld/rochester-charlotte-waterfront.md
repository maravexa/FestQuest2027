# Rochester to Charlotte Waterfront
The north extension uses the same NAD83 / UTM Zone 18N coordinates and
256 m tiles as the original game map. It reaches 7.168 km farther north;
its southern elevation row is bit-exact to the old map, with no original
pack changes. The original SHA-256 still keys the road editor, speed overrides,
and South & Broad corridor. Launch remains playable offline. 18,891 added
road fragments include the detailed river-to-lake corridor and routes beyond
it; 3DEP terrain is still a 16 m grid, not surveyed road elevations or
guaranteed clearances for every side street. Only confirmed wet terrain
samples are lowered under the lake plane; road profile sampling keeps the
original (unmodified) 3DEP heights so a shore correction cannot lower a bridge.

- [NYS Streets](https://gis.ny.gov/streets) supplies road centerlines. New
  source IDs can fill approach gaps; the importer will not duplicate
  existing source IDs south of the old edge. Original seam ports are
  reconciled at their exact projected coordinates and levels.
- [USGS 3DEP](https://elevation.nationalmap.gov/arcgis/rest/services/3DEPElevation/ImageServer)
  supplies elevation. [NHDPlus HR Area](https://hydro.nationalmap.gov/arcgis/rest/services/NHDPlus_HR/MapServer/8)
  supplies the bounded lower Genesee polygon (ID 120006542; clipped to the
  harbor and terminal reach upstream of the mouth, not the entire river).
- [2025 Census TIGER/Line area hydrography, Monroe County](https://www2.census.gov/geo/tiger/TIGER2025/AREAWATER/tl_2025_36055_areawater.zip)
  supplies Lake Ontario’s shoreline. County clipping keeps it local.
- [City of Rochester's Port page](https://www.cityofrochester.gov/locations/port-rochester)
  and park references establish names and landmarks. Pier decks and the port
  terminal are generalized game blockouts based on charted geometry, not
  an architectural survey. No swimming, ferry, marina systems, real-time
  lake levels, or car paths out to the pier ends.

In-game: **M → Playtest → Port & Waterfront** starts GPS to North River
Street on the west bank. From the downtown spawn the tested path is 12.29 km
(7.64 mi). The Traffic toggle shows modeled pressure for the game clock
with no live data, drawn traffic, or routing penalty. Increase map detail
with the normal wheel/zoom controls to see local roads and pier silhouettes.

Bake offline assets with `python3 tools/bake_rochester_waterfront.py
ff27/data/rochester/rochester.gis.gz ff27/data/rochester/rochester-waterfront.gis.gz`.
Download only at bake time. Keep the north tile bound aligned with the
height grid and export filter when rebaking. The ship asset pins the base
pack SHA-256; if it no longer matches, the extension is skipped instead of
altering the old network. `verify_rochester_waterfront.tscn` boots through
the real game menu, asserts zero terrain seam delta, checks the directed
GPS path, exercises civil-time data/toggle, and installs a real Port road
tile. With FQ_WATERFRONT_CAPTURE set it captures the game map and waterfront.
