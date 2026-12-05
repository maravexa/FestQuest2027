# Rochester residential fence boundaries

The [Monroe County Parcels Public geometry layer](https://maps.monroecounty.gov/server/rest/services/Hosted/Parcels_Public/FeatureServer/0)
is used only to find shared edges between separate parcels with qualifying
[NYS residential assessment classes](https://www.tax.ny.gov/research/property/assess/manuals/prclas.htm).
No addresses, names, owner records, property values, or private sources are
queried. The game package retains only sparse local X/Z line fragments, a
style number, a render group, and chainage. Source object IDs and parcel rings
are never shipped in the game pack. Attribution: Monroe County Department of
Environmental Services GIS and the Monroe County Real Property Department.

The county's public map supplies the geometry as-is and cautions about data
accuracy and third-party rights. This pack is an offline derived game model,
not an assessment dataset, survey map, cadastral replacement, or evidence that
a real fence exists at a given site. No explicit CC0 dedication is asserted.
Verify redistribution terms before distributing a public build that contains
the derived county geometry.

## Generation contract

- Everything uses the same EPSG:26918 projection/origin and the same local
  256 m tile seams as the street/terrain packs. No all-city horizontal scaling
  or coordinate offsets.
- Two opposite-wound exterior parcel edges from different residential
  properties must match at centimetre precision. Discard duplicate owner
  geometries, holes, slivers, exterior parcel boundaries lacking a second
  qualifying side, and short/stale topology. An unmatched sliver is never
  worth putting a fence in the public realm. Different subdivisions of the
  same line can therefore be omitted.
- Keep a stable 37 percent of qualifying neighboring lot pairs, selecting
  chain-link (52 percent weight), wood (35 percent), or wrought iron
  (13 percent). These are deterministic gameplay weights, not observations
  of fence frequency or style. Materials are consistent across tile splits.
- Source validation does not know the version of a driveway or door in a
  streamed game district. Runtime fitting to the published streetscape,
  buildings and access routes is a separate gate; source candidate counts
  are not placed fence counts.
- Data without trusted neighboring geometry stays unfenced. Adjacent
  commercial, common-area, vacant, and unmapped lots intentionally do not
  produce this type of fence. Outdoor parcel geometry can be approximated
  but does not establish permissions or current parcel ownership.

The payload is gzip UTF-8 JSON:
`{schema:1, epsg:26918, origin:[287550,4781100], tiles:{"tx,tz":
[[start_x,start_z,end_x,end_z,style,group,chainage_m],...]}}`.
Raw source-size guard is 14 MiB; runtime readers should use a finite bound.
Each source point is projected by the county service and serialized in
metres. Positive Z goes south. Full extent shares the normal world envelope;
the limited pilot covers Park/Oxford, Orchard Creek Circle and Southland.

## Reproduction

Use a private scratch directory for source polygon caches. Replaying a
checked, frozen geometry-only snapshot avoids changed source geometry:

```sh
p=$(mktemp -d "$HOME/.cache/fq-residential-boundaries.XXXXXX")
python3 -B tools/bake_rochester_residential_boundaries.py --cache "$p/source.json.gz" --refresh pilot --out-dir "$p/pilot"
python3 -B tools/bake_rochester_residential_boundaries.py --cache "$p/source.json.gz" --out-dir "$p/pilot" --check
# Full map source is opt-in; derive to a staging folder before replacing the live pack.
python3 -B tools/bake_rochester_residential_boundaries.py --cache "$p/map-source.json.gz" --refresh map --out-dir "$p/map"
python3 -B -m unittest discover -s tools -p 'test_rochester_residential_boundaries.py'
```

The separate inventory JSON records the snapshot and generated pack hashes,
source/accepted counts, conservative filters, and style totals. The fetch
retrieves only the qualifying geometry and validates every requested object
ID and projected page before building. It never writes in-progress
downloads to the game data.
