# Junctions: batch audit and safe fit

## Make the geometry once, audit all candidates

1. Export the **effective** Rochester roads after the bundled and municipal
   sources merge, then join the County's published three-color roster by its
   signal ID to the [county point layer](https://maps.monroecounty.gov/server/rest/services/Hosted/DOT_Traffic_Signal_Assets_2026_view/FeatureServer/4).
   Points locate assets, not necessarily the center of a junction. Compare
   street identity, level, nearby alternatives, approach headings, and
   directed lanes before generating an asset.
2. Keep one fitted pavement patch and its approach edges as the reference.
   Signals, stop lines and curb/sidewalk corner endpoints consume that fit.
   At polygon seams, the curb and sidewalk must meet the same approach
   cross-section in render and collision. Admit an automatic fit only when
   mesh, clearance, height and movement checks pass. Keep the last usable
   layout and flag an unresolved fit rather than painting across traffic
   or inventing a stop.
3. Run the batch on every import or authoring edit. Triage by reason (source
   absent, ambiguous point, no mapped approach, unsupported shape, physical
   fit rejected) so the next change handles a whole class of defects.
   Do not confuse a reviewable geographic candidate with an active signal.
   Mark true complex sites separately instead of giving them a guessed
   two-axis phase plan.

## First run and representative sites

The county roster has 413 City three-color records. Its GIS returned 797
points countywide, with **391** of the 413 City IDs present exactly once,
8 duplicated and 14 absent. Against the **effective** road graph, the
read-only geographic report classified 245 as simple geometry candidates,
90 as complex geometry, 32 as close alternatives, and 24 as no plausible
ground-level node inside 24 m. The 22 missing/duplicate source records
are distinct. None of these bucket counts is a claimed active fit.
The stricter shipping matcher reports its own denominators and physical
gates separately in the runtime signal test.

- **Park & Oxford (#380)**: the county point is 3.38 m from the fitted
  junction. The split approach makes five geometry mouths but only four
  entering movements. Do not place a stop bar on the exit-only mouth.
- **Five Corners (#211)**: the County calls the location Lake Avenue and
  Lyell Avenue/State Street/Bausch Street. The nearest bundled vertex is
  9.34 m away and has six raw incident arms, including the Lake route
  alias and Smith Street. Both this and Oxford have fitted road pavement
  patches in the effective graph, so patch existence alone cannot prove
  visual seams or control correctness. Five Corners is a separate
  compound-junction review; do not apply Oxford's two-axis solution.
- Cover bridge/ramp overlap, divided-road approaches, true multi-leg sites,
  and different tile owners in a fixed-camera test rather than reasoning
  from street names alone. The road capture harness now supports
  `FQ_ROAD_AUDIT_OXFORD=1` for Oxford street and overhead views plus
  a Five Corners overhead audit.

## Reproduce

Use the project's pinned Godot with a disposable XDG profile on disk and
`FQ_CONTRACT_USER_ROOT` set to the disposable root. Run
`res://tools/export_rochester_runtime_road_audit.tscn` headless to write
`roads-effective.json`. Then run
`python3 tools/audit_rochester_signal_points.py county.txt county-points.json --pack roads-effective.json --output coverage.json`.
Supply the county PDF extracted with `pdftotext -layout` and request the
point geometry in EPSG:26918 with the numeric `signal_int` field. A
truncated response or wrong projection is refused. The report is
diagnostic only and is not included in the game.
