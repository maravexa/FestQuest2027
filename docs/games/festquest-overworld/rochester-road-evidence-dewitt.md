# Rochester road audit: Dewitt Road over NY-104

HeimTasks #195 follow-up. **Confirmed missing source coverage, not an
additional NY-104 grade defect.** This initial finding preceded the restoration documented below.

- The [NYS ITS orthoimage](https://orthos.its.ny.gov/arcgis/rest/services/wms/Latest/MapServer/export?bbox=294960,4787520,295250,4787760&bboxSR=26918&imageSR=26918&size=1160,960&format=jpg&f=image)
  shows a two-lane local road crossing over the divided highway in Webster,
  with no connecting ramps at this crossing.
- Query the [NYS Streets line layer](https://nysgeohub.ny.gov/arcgis/rest/services/Transportation/NYS_Streets/MapServer/5)
  for `NYSStreetID IN ('442394325','442394290','437615336','437615277','437615459')`
  with `returnGeometry=true&outSR=26918`. All five features are Dewitt Road.
  None of those source IDs or the street name occurs in the shipped
  Rochester base, waterfront, or municipal road packs.
- Source geometry is NAD83 / UTM 18N; convert metres to the game's horizontal
  coordinates with `X=E−287550; Z=4781100−N`. Dewitt's crossing row
  `442394290` runs (7559.05, −6559.07) → (7556.23, −6551.71) →
  (7552.88, −6543.25). Its endpoints coincide in plan with NY-104 westbound
  IDs `437615372/442394285` and eastbound IDs `437615726/442394299`.
  **Coincidence in XY does not establish a legal junction.**
- [2018 USGS 3DEP lidar](https://usgs-lidar-public.s3.us-west-2.amazonaws.com/NY_FEMAR2_Central_3_2018/ept.json),
  sampled in a 3.4 m Web Mercator radius (about 2.5 m on the ground):
  class-17 medians are 123.58 m at (7552.88, −6543.25; 135 returns) and
  123.50 m at (7559.05, −6559.07; 128 returns). At the adjacent
  (7563.84, −6559.04) both surfaces are observed in the same neighborhood:
  123.44 m class-17 (59 returns) and 116.25 m class-2 (15 returns). Elevations
  are NAVD88. The 7.19 m difference is surface-to-surface, not overhead clearance.

When imported, pair the upper deck with its own approaches and keep both lower
highway lanes independent. Use the existing source-bound alignment and
bridge-framing pipeline. Verify both road colliders, clearance under the
modeled deck, and that routing does not turn between road levels. Do not use the
upper lidar returns as height anchors for NY-104 itself.

## Implemented route and structure

The inventory record is **BIN 1052080**, one 169 ft (51.51 m) steel stringer/girder span. The approximate footprint uses the state aerial's concrete deck seams and that published span length, not just the short distance between the two NY‑104 centerlines. The standard Rochester steel bridge kit mounts the deck trim and visual girder body, approach bearings where supported by the terrain, and solid steel edge rails. It does not treat the highway below as an abutment. This is game geometry, not an engineering replica or a posted clearance.

The five local Dewitt features were not enough to make a reachable road. Two omitted Inspiration Point Road features reach an exact existing southwest port. The other approach uses publicly mapped Dewitt → Volk → Bay Road links into the existing westbound Bay Road interchange arrival and departure ramps. The supplement adds 57 exact split rows across 16 public source IDs, retains the state directions and Z-level tags, and leaves both source parent packs unchanged. The two NY‑104 carriageways still use their original independent vertical profiles. No ramp or legal turn is added at the crossing itself.

`tools/bake_rochester_dewitt.py --check` reproduces the topology, fitted survey profile and framing inputs from the bounded public-source cache. It uses the full northward tile bounds, not a downtown-only clip. The upper road is fitted to 27 local class-17 deck stations and the independent class-2 approaches, with the fitted bands blending to the existing road raster at the two same-grade source endpoints. Exact peak game grades, route proof and physical collision use separate native tools, `tools/verify_rochester_dewitt.tscn` and `tools/verify_rochester_dewitt_physics.tscn`.

Native source/network checks measured a 2.68% maximum grade on the nine fitted Dewitt rows, zero same-level endpoint step, and 6.61 / 6.98 m upper-to-lower roadway separation over the westbound/eastbound centerlines. The measured upper samples are 123.50 / 123.58 m. The lower game surfaces are unchanged at 116.89 / 116.60 m. The framing planner builds 14 beam sections, 28 rail spans and two approach bearings. Native route checks traversed the mapped Bay Road ramps, both approaches and the deck in both directions; a through route on lower NY‑104 remained entirely on its own carriageway.

The fresh High/Forward+ game boot on Xena passed all 38 physical pavement probes after the shared cut-and-fill bake: 32 upper deck/approach contacts and six lower highway contacts. The scene mounted a 51.60 m girder span, two approach bearings, and 99.39 m of collidable steel rail across both edges. The isolated `--dewitt` capture records the aerial and the highway-height views; the horizontal highway remains independently drivable. Existing intermittent NY‑104 road paint is visible in the screenshots but wasn't changed as part of this crossing.

## Lower NY-104 lane continuity

The follow-up geometry binds ten complete NYS Streets fragments across 456.20
directional metres to [NYSDOT RIS](https://gis.dot.ny.gov/hostingny/rest/services/Roadways/RoadwayData/MapServer/0)
records 34671 and 616. Both directions use three actual 12 ft (3.6576 m)
travel lanes and the reported 10 ft (3.048 m) outside shoulder where the
ramp envelope permits it; an unreported inside shoulder is not added. The
extension ends at exact source ports, westbound (7715.36, −6555.25) and
eastbound (7766.31, −6537.93). Beyond the westbound port, connector 437615324
uses the real Bay Road ramp envelope, so the compiler leaves the unmatched
fragments and wider network alone rather than widening across the ramp.

The shared lane renderer declines to paint three lanes on terminal strips
that are too narrow for them. `tools/verify_rochester_dewitt_lanes.tscn` uses
the live sections: 76 full-width marked strips, 23 tapered strips left
unpainted, and continuous painted/paved edges at both lower bridge ports.
The surveyed upper deck and both lower route profiles remain unchanged.
