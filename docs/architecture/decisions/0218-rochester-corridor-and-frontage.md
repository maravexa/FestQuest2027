# ADR 0218: Version Rochester's road and frontage corrections together

Status: accepted

Date: 2026-12-04

## Context

A state centerline gives plan-view routing and grade ordering, not surveyed
widths and heights. A bare-earth DEM intentionally does not trace decks.
Casting roads over the DEM and adding a fixed crossing offset produced steep
longitudinal steps and raised strips with no structure. Independent randomized
lot placement did not know the road's final cross-section or corners.

## Decision

Keep the imported network as the city baseline. Apply bounded, versioned
corridor overlays, bound to the source pack and exact route/grade ports. Give
each overlay explicit stations, longitudinal controls and supported crossing
types. Preserve the difference between an actual junction, a bridge above a
road and a deck above water. If the controls do not apply to the source pack,
do not guess. Keep the original corridor and report that it needs review.

Keep terrain joins, collision and rendering on the same deck profile. Reserve
the actual compiled street, sidewalk, junction and structure envelope before
placing buildings. Frontage and plot geometry control siting and orientation;
land use determines the kit/density, and neighborhood identity is separate.
Record provenance for controls and plots. When reuse permission is unclear, use
authored plots that fit the evidence, not copied parcel or building boundaries.

Keep the map positions in a common metric reference system. Generate with fixed
seeds/identities and common tile seams; stream the existing terrain cells with
the same visible/collision publication rule. Do not load external GIS at run
time. Radius-wide smoothing, city-wide densification and traffic are outside
the initial South Avenue/East Broad pilot.

## Consequences

A corridor may require an authored missing grade or landmark. Verify the
unchanged tie-ins, road contacts, independently traversable layers, approved
kit footprints, and before/after native Xena captures before publishing it as
corrected. The proof can be repeated independently of the generating tools.
A threshold in the pilot is a game acceptance threshold, not a civil-design
certification. Unmodified roads retain the baseline's known limitations.

## Related implementation and knowledge

- [Longitudinal alignment and verification](../../games/festquest-overworld/rochester-vertical-alignment.md)
- [Building frontage pilot](../../games/festquest-overworld/rochester-building-pilot.md)
- [Decision 0217: FestQuest Overworld and VR routing](0217-festquest-overworld-and-vr-routing.md)
