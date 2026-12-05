#!/usr/bin/env python3
"""Build the reviewed exact-port I-490 curves. Road/fork sources stay immutable."""
import argparse
import gzip
import hashlib
import json
from pathlib import Path

from fit_road_horizontal_chain import (SOURCE_SCHEMA, Settings, add, compile_source,
                                       fit_chain, load_source, sub, unit, write_output)
from probe_rochester_i490_horizontal_chain import BASE_PACK, EXIT_21, SOUTH, chain_input, ordered_chain

SOUTH_FORK_IDS = {"441656500", "441656497"}


def build(source: Path) -> dict:
    blob = source.read_bytes()
    roads = [r for rows in json.loads(gzip.decompress(blob))["roads"].values() for r in rows]
    exit21 = ordered_chain(roads, EXIT_21, ((5651.86, 1374.31), 0.), ((5717.88, 1071.07), 0.))
    east = ordered_chain(roads, SOUTH, ((437.70, 49.16), 0.), ((834.55, 539.30), 0.))
    split = next(i for i, row in enumerate(east) if str(row[9]) in SOUTH_FORK_IDS)
    # The existing physical taper owns all protected rows. End on its exact
    # source port and match its travel direction rather than smoothing it away.
    if split != 27 or any(str(row[9]) in SOUTH_FORK_IDS for row in east[:split]):
        raise ValueError("South Avenue fork boundary has moved; geometry needs review")
    initial, _ = chain_input("i490-wb-exit21-ny590-nb", exit21)
    # The upper approach shares a narrow envelope with South Avenue.
    # Keep its six native rows unchanged until both vehicles pass there.
    guard = 6
    if tuple(east[guard][:2]) != (435.03, 192.48):
        raise ValueError("South Avenue's guarded upstream boundary has moved")
    south, south_rows = chain_input("south-avenue-eb-reviewed", east[guard:split], east[split])
    previous, next_row = east[guard - 1:guard + 1]
    south["start_tangent"] = add(
        unit(sub(tuple(previous[2:4]), tuple(previous[:2]))),
        unit(sub(tuple(next_row[2:4]), tuple(next_row[:2]))))
    digest = {source.name: hashlib.sha256(blob).hexdigest()}
    raw = json.dumps({"schema": SOURCE_SCHEMA, "source_pack_sha256": digest,
                      "chains": [initial]}, sort_keys=True, separators=(",", ":")).encode()
    doc = compile_source(load_source(raw), Settings(max_source_error_m=.82, min_radius_m=35.))
    doc["chains"].append(fit_chain(south["id"], south_rows, south["start_tangent"],
                                    south["end_tangent"], Settings(max_source_error_m=.9, min_radius_m=35.)))
    doc["input_sha256"] = hashlib.sha256(
        json.dumps([initial, south], sort_keys=True, separators=(",", ":")).encode()).hexdigest()
    return doc


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--source", type=Path, default=BASE_PACK)
    parser.add_argument("--output", type=Path, required=True)
    args = parser.parse_args()
    write_output(args.output, build(args.source))


if __name__ == "__main__":
    main()
