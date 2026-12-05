# Review a topology-locked I-490 westbound candidate

This is **offline review only**, not a live pack. The shipped exact-port
loader must not accept this schema. A later integration must independently
verify every proposed degree-two XY adjustment before allowing the surface,
collision, paint and terrain caches to share it. Do not publish this under a
normal road asset filename. No runtime, installed build, or player saves
are changed by this workflow.

## Reproduce

From the repository root, choose the native executable matching
`.godot-version`. The distro Snap may reject private dot-directories even
when `FileAccess.file_exists` succeeds.

```sh
qa=$(mktemp -d)
mkdir -p "$qa"/{data,config,cache}
python3 -B tools/build_i490_mainline_review_candidate.py --prepare "$qa/native.json"
FQ_CONTRACT_USER_ROOT="$qa" XDG_DATA_HOME="$qa/data" XDG_CONFIG_HOME="$qa/config" \
  XDG_CACHE_HOME="$qa/cache" godot --headless --audio-driver Dummy --path . \
  res://tools/audit_i490_mainline_controls.tscn -- "$qa/native.json" "$qa/effective.json"
FQ_I490_REVIEW_AUDIT="$qa/effective.json" python3 -B tools/test_i490_mainline_review_candidate.py -v
python3 -B tools/build_i490_mainline_review_candidate.py \
  --effective-audit "$qa/effective.json" --output "$qa/review.json.gz"
python3 -B tools/build_i490_mainline_review_candidate.py \
  --effective-audit "$qa/effective.json" --verify "$qa/review.json.gz"
```

To add imagery metadata and render a review overlay, supply
`--ortho crop.png --ortho-metadata export.json --overlay output.png`.
Use the same ortho/metadata (no second output image is necessary) for
`--verify` if drawing informed the published review payload. Capture
from the [NYS ITS spring 2023 map service](https://orthos.its.ny.gov/arcgis/rest/services/wms/2023/MapServer)
with output CRS EPSG:26918, recording its returned extent and dimensions.
Do not redistribute aerial pixels as game assets. The close review used
bounds (288810, 4779795)–(289140, 4779935), 2640×1120 output pixels (0.125 m
per output pixel, not a claim about survey accuracy or native resolution).
The complete corridor comparison used (288475, 4779770)–(291030, 4780330),
3577×784 output pixels.

## Interpretation

Immutable binding remains in legacy row orientation. Samples use canonical
travel arc distance and preserve the original native `source_t`, which is
what existing grade/paint logic references. Moved control records name
both native incident rows, original XY and tier, proposed point, and delta.
Authored approaches, grade ambiguities, unsafe widths and branch mouths
are excluded; the remaining partitions inherit exact boundary positions
and tangents measured from active topology. The pack retains hashes of
input road bytes, effective audit rows and all authored fork source files.
Stable reconstruction verifies the payload without having to trust a file
generated a day or branch ago.

On Xena's Dec 5 effective 54-row graph, 36 rows are owned by six authored
fork recipes, four have ambiguous/cross-grade ports, one has lateral width
variation, and five isolated/already near-straight rows do not warrant a
fit. The review accepts only eight rows over two spans, 225.82 m of the
2,659.61 m baseline route. Modeled edge displacement is at most 0.135 m /
0.375 m, and modeled exterior edge seam error is less than 0.1 mm on each
span. The close overlay shows the proposed cyan edges near the existing
yellow edges within the photographed WB corridor. Both stop before the
occluded grade crossing, and orange authored forks remain unchanged.
These are geometric computations and a visual comparison, not driving or
collision proof on a proposed course. The road remains on its current
gameplay revision.

For the other 92% of this route, fitting more samples is not the next
step: migrate the authored surfaces to the same station contract with
their merge/gore controls and lane-width transitions intact. Recheck
pavement edges, surveyed grade/overpasses, independent colliders, route
identity and Xena performance before activating even the two admitted
review spans.
