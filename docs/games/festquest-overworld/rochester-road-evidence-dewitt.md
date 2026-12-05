# Rochester road audit: Dewitt Road over NY-104

HeimTasks #195 follow-up. **Confirmed missing source coverage, not an
additional NY-104 grade defect.** This note does not change either road.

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
