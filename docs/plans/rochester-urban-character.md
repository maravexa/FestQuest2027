# Rochester Urban Character Rollout

## First playable slice

Keep West Main and Fitzhugh as the immediate test block, with a separate Park
and Oxford example. The [driving slice](../games/festquest-overworld/rochester-driving-slice.md)
records the implementation and limits. The route is a game map, not a legal or
surveyed representation of Rochester.

## Next stages

1. **One continuous, repeatable street corridor.** Extend the local
   road graph with side-specific sidewalk profiles and measured cross-section
   stations. Generate asphalt, curb, walk surface, ramp or berm, and separate
   collision from the same lane edges. Treat city intersections, ramps and
   highway shoulders as different profiles. Bake within a bounded distance of
   travel and verify marked lanes, seams, turn clearance, camber and nighttime
   visibility from the seat before extending coverage.
2. **Zone → district style → lot → elevation.** Use the City's
   [current zoning layer](https://maps.cityofrochester.gov/server/rest/services/Open_Data/Zoning_Districts_Open_Data/FeatureServer/0)
   and distinct historic overlays as authoring inputs. Don't equate a zoning
   class with architectural style or copy the source GIS geometry into releases
   before checking redistribution terms. Build authored zone polygons and
   lot-generation rules in game coordinates; no generic lot can occupy a public
   way, another lot, or a landmark reserve. Check the complete oriented polygon
   and neighbor tiles, not just the center. Fail closed where height, usage or
   geometry is uncertain. Zone profiles should permit different roof and facade
   rules, density, frontage spacing, setback and yards; keep small parks or
   civic forecourts empty rather than overspawning.
3. **Character-specific kits.** Park Avenue: porches, bays, gables, small
   apartments and intermittent storefronts. Distinguish shopfront glazing and
   awnings from residential entries. Downtown: lower masonry podiums, taller
   framed offices, occasional stepped towers. Industrial corridors: loading
   bays, long brick elevations and yards, using a license-verified candidate
   such as [Poly Haven's modular factory facade](https://polyhaven.com/a/modular_factory_facade).
   Keep all assets versioned with provenance, world dimensions, lightweight
   collision proxies and separate LOD/shadow budgets. Retain regional character
   before adding restrained futuristic props or materials.
4. **Landmarks track.** Use the City's
   [individually designated landmark list](https://www.cityofrochester.gov/sites/default/files/2024-08/City%20Designated%20Landmarks%20List%202024.pdf)
   and Wikipedia as discovery indexes, then verify placement and important
   silhouette features from first-party sources. Reserve footprints and public
   grounds ahead of generic lots, covering towers, churches, museums and places
   like Highland Park. Prioritize Times Square, City Hall and the Rundel river
   frontage for the first connected driving view, then the Kodak/High Falls
   silhouette. Distinguish handmade meshes from placeholders in the data.
5. **Scale gate.** Use the same timed route through each revision. Record
   curb and pavement contacts, zero blocked road overlaps, foot and car
   collision with the shell, shadow on/off captures, frame-time spikes, and
   residency/triangle counts at matched viewport settings. Cull ornament first,
   then farther detailed visual meshes; retain collision while reachable and
   a lower-density skyline outside the detail ring. Don't expand the area until
   the geometry and load gates pass. No traffic/streaming or Android claims
   from a stationary desktop screenshot.
