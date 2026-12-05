# Rochester drivable bridge approaches

The bridge-body verifier ends at the limits of a published structure. It did not test the drive onto or off it. At Woodbury Boulevard → I‑490 east the actual mesh rose or fell **56.05%** over a short segment. On the western I‑490 carriageway road 437631222 the collision grade reached **25.14%**. Neither was caught by the passing inventory body test.

## What now supplies the geometry

1. The existing surveyed bridge fitter still sets the deck. A final **offline**, connected-station pass finds steep approaches in the fitted rows and among roads connected within 180 m of bound physical decks. It follows connected source rows around a defect, settles 2 m stations over a 145 m working collar, and ties into existing heights at the outside. Endpoints shared at the same XY *and tier* use one height. Crossings on different tiers retain their vertical separation (up to the existing 4.8 m modeling floor); they are not flattened into junctions. Sorted, disjoint pair projections cap approach grades while respecting surveyed deck/control stations. The grade target is for the simulation, not a NYSDOT survey or legal design verdict. The compressed output replaces existing profiles only on changed source rows; no solver runs while driving.
2. **Crown** follows distance to a junction mouth across source/tile boundaries. Formerly a 14 cm sliver was forced to recover the entire 7 cm crown on Highland Avenue’s ramp, producing a 45% centerline lip despite level shoulders. The fade follows reciprocal, same-tier pavement, not the nearest polygon in XY.
3. **Crossfall** uses the same stable in/out chords at either end of an artificial split shorter than 5 m. The I‑490 BIN 1062361 seam is only 1.35 m long and formerly reversed bank fast enough to pitch a wheel track to 18%. No banking across unrelated branches or layers.

## Acceptance

Run the current inventory body, bridge approaches, ordinary alignment, survey repairs, structural framing and inventory drive tests. The new approach test samples the deployed native height callback approximately every metre, then measures the finished collision-triangle strip center and left/right driving tracks. It also compares same-tier through-port heights. Completely trimmed source rows are not counted as rendered strips. A missing/nonfinite measurement or a >12% sampled grade blocks the test; so does a >12 cm through-port step. These are spike diagnostics, not claims that every grade below them is ideal. The separate native DOT curvature/grade, underpass-clearance, terrain and driving reviews still matter.

| Representative source | Before: built road center | After |
| --- | ---: | ---: |
| Woodbury Blvd → I‑490 east (437632713) | 56.05% | 9.02% |
| I‑490 west of downtown (437631222) | 25.14% | 7.50% |
| I‑490 BIN 1062361 approaches (515877683) | 20.31% | 8.17% |
| East Ridge → NY 590 north (437617514) | 20.34% | 8.68% |

The sedan regression drives the repaired western I‑490 source in addition to the separate upper North Street and lower I‑490 routes. It checks progress while physically grounded, not merely a sampled altitude or a disabled launch flag.

Rebuild from a fresh native baseline (the export accepts either a scratch path under /tmp or a private test profile). Pass `--output /path/to/scratch.gz` to the baker for independent comparisons without replacing the shipping data. The fitted geometry drives the terrain envelope too; regenerate all supported terrain tiers whenever the shipping profiles or crown geometry change.
