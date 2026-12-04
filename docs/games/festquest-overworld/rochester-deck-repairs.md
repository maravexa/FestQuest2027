# Rochester grade-separated road repairs

The terrain grid measures bare earth. NYS Streets `FromZlev` / `ToZlev`
distinguish topology; they are not elevations. Treating ordinal levels as
four-metre steps on top of bare earth created steep dips on real overpasses.
No global smoothing, road renaming, ramp rerouting, or inferred intersection
changes are part of this patch.

| Bound course | Fit extent | Sampled old → new maximum absolute grade |
| --- | ---: | ---: |
| NY 104 Veterans Memorial Genesee crossing, both carriageways and St. Paul tie | 704.8 m | 92.34% → 1.09% |
| I‑490 over NY 31F at Fairport Road, both carriageways and exit tie | 591.3 m | 95.51% → 2.05% |
| Lake Avenue over the Boxart-area CSX corridor | 73.0 m | 31.59% → 9.72% |
| I‑490 Brown Street, both carriageways | 511.2 m | 25.28% → 4.42% |
| **Total separate road centerlines** | **1,880.2 m** | **612.5 m above 12% → 0.0 m** |

Grades are finite differences at approximately two-metre intervals in the
production deck callbacks. The 9.72% Lake approach is a short tie to a
retained adjacent road junction, not a surveyed posted grade. Sources are
the [USGS Central NY 3DEP cloud](https://usgs-lidar-public.s3.us-west-2.amazonaws.com/NY_FEMAR2_Central_3_2018/ept.json)
(classes 2 and 17 as applicable), NYS Streets source IDs, and the
[FHWA/NTAD bridge inventory](https://services.arcgis.com/xOi1kZaI0eWDREZv/ArcGIS/rest/services/NTAD_National_Bridge_Inventory/FeatureServer/0).
Initial review checked 64 stations across three corridors; the Brown Street
roadway controls are documented in [ordinary-road curvature](rochester-ordinary-road-curvature.md).
Encoded controls select pavement returns, interpolate intermediate stations
and hold unchanged approaches. The 2019 flight data is sufficient for
this game-grade surface approximation; it is not a certification of
current geometry.

- **1014830**: 296.3-m Veterans structure, 32.4-m inventoried width, seven
  openings, 91.4-m central span and 45.7-m reported navigation clearance.
  The [NYSDOT historical study](https://www.dot.ny.gov/divisions/engineering/environmental-analysis/repository/bridgescontextuastudy-99.pdf#page=75)
  describes the ribbed concrete arch and its solid-looking granite facing.
  The modeled facade follows measured deck levels, with approximate side
  arch placement and terrain-seated ends. It does not reproduce pier drawings.
- **1022111 / 1022112**: Fairport Road has two adjacent 50.3-m single-span
  girder bridges, not central supports under NY 31F. We render fitted
  underdeck girders and only add a bearing where the ground and local road
  envelope permit. The original road collision continues to own the decks.
- **2211370**: the 21.3-m Lake Avenue bridge over CSX at Boxart; not the
  separate `2211360` structure farther north. Structural width in the game
  respects the current road cross-section rather than oversizing its lanes.

The source/version guard checks exact route, coordinate, tier and original
segment ID. An incompatible edge or a fit above its safety bound deactivates
that entire crossing. Nonmatching roads use the original grade behavior.
The baked profiles use no network or additional asset downloads at runtime.

```sh
python3 -B tools/bake_rochester_deck_repairs.py --check
godot --headless --path . res://tools/verify_rochester_deck_repairs.tscn
```

This does not imply city-wide surveyed drivability. The I‑390 Genesee/Scottsville,
I‑490 Ames and NY‑590 Ridge follow-up now uses continuous lidar-supported deck
and approach fits on both carriageways; see the [citywide audit and residual
register](rochester-dot-audit.md). Other I‑490 and NY‑104 spikes and stacked
ramps still require individual investigation. Victor, Canandaigua and Bristol are
outside the current packs.
