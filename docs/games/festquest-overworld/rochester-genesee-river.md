# Genesee River: the mapped Rochester extent

The water chart is continuous from the south edge of the current Rochester
terrain to the Port and Lake Ontario. It combines
[USGS NHDPlus HR Area](https://hydro.nationalmap.gov/arcgis/rest/services/NHDPlus_HR/MapServer/8)
records 120006547, 42147699, and 120006542 in NAD83 / UTM 18N.
Their even–odd rings retain islands; metres in the source are preserved.
The offline prep simplifies rings by at most 0.72 m and triangulates in small
Z bands. The map paints grouped world-space meshes behind the roads, using
the same geography in the full map and minimap. A bake check found no empty
20 m cross-section from the southern edge to the harbor.

The in-game surface uses horizontal reach profiles with game elevations
informed by the 3DEP terrain. The High Falls water discontinuity shares the
landmark's 1 m 3DEP-derived lip and keeps the city's approximate 96 ft drop
[reported by Rochester](https://www.cityofrochester.gov/locations/pont-de-rennes-bridge).
Other pool levels, rapids and step locations are playtest approximations,
not flood, bathymetric, hydroelectric, or navigating data. Registered wet
terrain samples sit under the surface; road-deck elevation remains separate
so the river does not lower a bridge. The former aqueduct and harbor-only
water pieces remain fallbacks for missing data; they are not drawn under
the new full surface.

The Overworld reuses Vampirates' actual ocean shader with opt-in ribbon
depth, fresnel ripples, animated shore foam, and glints. Flow, foam and spray
are visual; this does not enable boat or swim simulation in the river.
No high-cost reflected scene is created. Bridge crossing stays pedestrian-only
and cars use surrounding street connections.

Rebuild: `python3 tools/bake_rochester_genesee.py
ff27/data/rochester/rochester-genesee.gis.gz`. Network at bake time only.
