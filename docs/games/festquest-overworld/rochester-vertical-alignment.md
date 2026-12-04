# Rochester Vertical Alignment

The GIS pack gives us bare-earth elevations and centerlines with relative crossing levels. The level differentiates upper and lower roads; it is not a measured number of metres to add to the terrain. The old fallback still treats the tag as four metres per level. Where the DEM cuts across a valley or the tag changes in a few metres, that fallback can turn an otherwise ordinary freeway into a jump.

## East Interchange

Both I-490 carriageways now share a longitudinal game profile east of Winton. Two named I-490/I-590 ramps have their own profiles; Winton's nearby approach ties to the shared mouth. Limited cubic Hermite interpolation holds authored crest and sag stations, gradually changes slope between them, and blends back to the imported reference outside the fit. Ramp overrides require their three exact source ports, including grade ID. The deck, collider, lamps and terrain seating query the same vertical reference. Road X/Z, edges, name, speed limits and junction topology do not change.

This follows the intent of the [NYSDOT Highway Design Manual §5.7.4](https://www.dot.ny.gov/divisions/engineering/design/dqab/hdm/hdm-repository/chapt_05.pdf#page=69): changing longitudinal grade gradually matters for sight distance and ride comfort. The station values and thresholds are game design, not road survey measurements or civil-design compliance.

| Route | Imported grades observed | Fitted grades observed |
| --- | ---: | ---: |
| I-490 eastbound near 590 | −29.54% to +39.03% | −1.72% to +3.03% |
| I-490 westbound near 590 | −35.30% to +15.65% | −3.04% to +1.72% |
| I-590 northbound → I-490 eastbound | −43.80% to +33.44% | −5.56% to +8.72% |
| S-590 southbound → I-490 westbound | −30.45% to +29.68% | −3.03% to +9.60% |

These are extrema of runs at most 2 m long on the packaged centerlines. Mainline metrics use the 110 m radius around the east crossing; ramp metrics cover the fitted portions. Incoming/outgoing grade sign follows each GIS row's direction. There were no >12% samples in the measured fitted spans. West Main near the default spawn had no >12% samples in the same audit and retained its grades. The 12% threshold is an audit flag only.

The analytical audit checks all 37 matching grade-separated centerline intersections touched by this fit: zero reversed layers and zero reductions from at least 3.4 m to below 3.4 m of top separation. This threshold detects regressions; it does not promise one minimum usable headroom at every crossing. At the main S-590 crossing the approximate game deck-top separation rose from 4.0 m to 9.9 m.

Run `res://tools/audit_rochester_vertical_alignment.tscn` with the pinned local Godot to reproduce the measurements. The Rochester driving and road lighting scenes exercise the actual collider contacts and sample terrain clearance. All 45 paired center-span rays hit independent upward road faces, with an estimated minimum 9.20 m underside gap (subtracting the modeled 0.65 m deck thickness). The previously buried shoulder now clears by 0.33 m in its test. Both vehicles stayed grounded for every test tick through the fitted I-590 merge.

## East Main Street / Genesee River

The 193 m span between Graves Street and the St Paul Street/South Avenue junction now uses a separate fit. The roadway climbs from west to east without following the low valley cells in the DEM. The original junction centerline elevations remain fixed, and the curve meets each adjoining street with the local approach slope. The fit uses the unchanged valley as the lower surface; no lower roadway is invented across the river.

At ≤2 m station spacing, the old slope range was −23.25% to +35.20%; it is now 0.00% to +5.14%. The 41.2 m over 12% disappears from this span. `res://tools/verify_rochester_east_main_profile.tscn` checks both street ties, road and valley collision, and the real vehicle crossing in both directions.

## Expanding Coverage

Do not globally smooth DEM contours or cap instantaneous vehicle vertical velocity. Audit corridor samples by route and direction, group only exact grade-aware source ends, and choose longitudinal anchors using measured deck heights where available. Require consistent ramp ties, correct stacking, a terrain clearance check under each deck and both directions on road at speed. Leave unresolved steep links visible in the audit (the rest of I-490, the S-104 gorge, some I-390 and SH-940T ramps still need this work). A real crest can unload the vehicle; an isolated DEM or level jump should never be the mechanism.
