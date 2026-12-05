#!/usr/bin/env python3
"""Fill the playable Rochester-region road footprint from public NYS Streets.

This deterministic offline supplement writes neither parent roads nor saved edits.
NYS geometry provides centerlines, grade-separation tags and direction, not
surveyed road widths, painted lanes, speed limits or turn restrictions.
"""
import argparse
import gzip
import json
import math
from collections import Counter, defaultdict
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
import re

from bake_rochester_municipal_network import (
    ADDITIONAL, DATA, DX, DZ, E0, FIELDS, N0, NORTH, PARENTS, ROADS, TILE, api,
    baked_parts, chunks, encode, excluded, fragments, paint_class, sha,
)

SUPPLEMENTS = (
    "rochester-municipal-roads.json.gz", "rochester-airport-public-roads.json.gz",
    "rochester-dewitt-public-roads.json.gz", "rochester-commodore-public-roads.json.gz",
)
OUT = "rochester-regional-public-roads.json.gz"
PROOF = "rochester-regional-road-inventory.json"
BOUNDS = (E0 - DX, N0 - DZ, E0 + DX, N0 + NORTH)
DATA_DICT = "https://gis.ny.gov/system/files/documents/2023/07/streets_data_dictionary.pdf"
PRIVATE = re.compile(r"\b(?:private\s+(?:road|street|drive|way)|driveway|parking\s+(?:lot|aisle)|pedestrian\s+(?:path|trail)|walkway|gated\s+road)\b", re.I)
SHORT = .06
MAX_PACK_BYTES = 4 * 1024 * 1024
# The waterfront/High Falls game-specific exceptions are keyed to source
# identity and to these frozen packs. Do not rebuild the removed old pavement
# from the public GIS. Parent/runtime parity is checked by validate_effective.
HIGH_FALLS = {"437629065", "442396037", "437628722", "437628589"}


def fetch():
    inv = api(ROADS + "/query", where="1=1", geometry=",".join(map(str, BOUNDS)), inSR=26918,
              geometryType="esriGeometryEnvelope", spatialRel="esriSpatialRelIntersects",
              returnIdsOnly="true")
    ids = sorted(inv["objectIds"])
    if inv.get("exceededTransferLimit") or inv.get("objectIdFieldName", "").lower() != "objectid" or not ids:
        raise ValueError("Invalid, empty or truncated NYS Streets object inventory")

    def page(group):
        data = api(ROADS + "/query", objectIds=",".join(map(str, group)),
                   outFields=FIELDS + "," + ADDITIONAL, outSR=26918, returnGeometry="true")
        if data.get("exceededTransferLimit") or data["spatialReference"]["wkid"] != 26918:
            raise ValueError(f"Invalid NYS Streets page projection or truncation at {group[0]}")
        if sorted(f["attributes"]["OBJECTID"] for f in data["features"]) != group:
            raise ValueError(f"NYS Streets object mismatch at {group[0]}")
        return data["features"]

    with ThreadPoolExecutor(5) as pool:
        result = [f for batch in pool.map(page, chunks(ids, 180)) for f in batch]
    return {"bounds": list(BOUNDS), "object_ids": ids, "features": result}


def verified_objects(data):
    ids = data["object_ids"]
    got = sorted(f["attributes"]["OBJECTID"] for f in data["features"])
    if data["bounds"] != list(BOUNDS) or not got or got != ids or len(set(got)) != len(got):
        raise ValueError("Source cache does not exactly match the projected inventory")
    return data["features"]


def in_rect(p, rect):
    x, z, right, bottom = rect
    return x <= p[0] < right and z <= p[1] < bottom


def guarded_row(layer, tile, r):
    """Return existing runtime row and its intentionally withheld geometry."""
    road, id_ = r[7], r[9]
    if road == "Platt Street" and id_ in HIGH_FALLS:
        return None, r
    if layer != PARENTS[1]:
        return r, None
    rect = None
    if tile in ("-4,-7", "-3,-7") and (road, id_) == ("Spencer Street", "800004270"):
        rect = (-809.0, -1639.0, -736.4, -1621.0)
    if tile == "22,-26" and (road, id_) == ("Westwood Drive", "443591482"):
        rect = (5693.0, -6503.69, 5795.47, -6445.69)
    if rect and in_rect(r[:2], rect) and in_rect(r[2:4], rect):
        return None, r
    if tile == "-5,-10" and (road, id_) == ("Clarkson Street", "437625354") and r[:4] == [-1227.44, -2536.23, -1235.41, -2560.0]:
        return None, r
    if tile == "-4,-11" and (road, id_) == ("West Avenue A", "437624850") and r[:4] == [-900.87, -2786.99, -1023.92, -2787.33]:
        return [*r[:2], -1002.70, -2787.27, *r[4:6], 3., *r[7:]], [-1002.70, -2787.27, *r[2:]]
    return r, None


def load_parents(data_dir=DATA):
    keep, blocked = defaultdict(list), defaultdict(list)
    hashes = {}
    for name in (*PARENTS, *SUPPLEMENTS):
        raw = (data_dir / name).read_bytes()
        hashes[name] = sha(raw)
        pack = json.loads(gzip.decompress(raw))
        if name in PARENTS:
            if pack.get("format") != 1 or pack.get("epsg") != 26918:
                raise ValueError(f"Invalid GIS parent: {name}")
            if name == PARENTS[1] and pack.get("base_sha256") != hashes[PARENTS[0]]:
                raise ValueError(f"Waterfront parent mismatch: {name}")
        elif (pack.get("version") != 1 or pack.get("crs") != 26918
              or any(pack.get("parents", {}).get(p) != hashes[p] for p in PARENTS)):
            raise ValueError(f"Incompatible road supplement: {name}")
        for tile, rr in pack.get("retired_rows", {}).items():
            for signature in rr:
                key = tile, signature[9]
                if keep[key].count(signature) != 1:
                    raise ValueError(f"Unmatched or ambiguous retired road {tile}: {signature}")
                keep[key].remove(signature)
                blocked[key].append(signature)
        for tile, rr in pack["roads"].items():
            for row in rr:
                if len(row) != 10 or not row[9]:
                    raise ValueError(f"Invalid frozen road row in {name}, {tile}")
                key = tile, row[9]
                active, withheld = guarded_row(name, tile, row)
                if active is not None:
                    keep[key].append(active)
                if withheld is not None:
                    blocked[key].append(withheld)
    return keep, blocked, hashes


def section_length(row):
    return math.dist(row[:2], row[2:4])


def edge(row):
    """Same physical endpoint pair at source Z levels; do not collapse stacked roads."""
    return tuple(sorted(((*row[:2], row[4]), (*row[2:4], row[5]))))


def profile(a):
    fc = a["FCC"]
    kind = (
        "ramp" if fc in ("A60", "A63") else "service" if fc in ("A64", "A73") else
        "freeway" if fc.startswith("A1") else "arterial" if fc.startswith("A2") or a["ACC"] == "2" else
        "collector" if fc.startswith("A3") or a["ACC"] == "3" else "local"
    )
    return [fc, a["JURISDICTION"], kind, paint_class(a)]


def policy(a):
    why = excluded(a)
    if why:
        return why
    if PRIVATE.search(a["CompleteStreetName"] or ""):
        return "explicit private/off-street name despite public jurisdiction code"
    return ""


def validate_effective(keep, blocked, roads, path):
    """Cross-check source identity and exact exclusions against the game export.

    Effective data is a test input only, not required to reproduce the pack.
    Runtime also legitimately reshapes several authored roads and crossings.
    """
    output = json.loads(path.read_bytes())
    if output.get("epsg") != 26918:
        raise ValueError("Expected effective-roads EPSG:26918 export")
    effective = defaultdict(list)
    for tile, rows in output["roads"].items():
        for row in rows:
            effective[tile, row[9]].append(row[:10])
    for key in blocked:
        active_shapes = {tuple(r) for r in keep.get(key, ())}
        if active_shapes != {tuple(r) for r in effective.get(key, ())}:
            raise ValueError(f"Landmark/retirement rules drifted from runtime at {key}")
    effective_edges = {(tile, edge(r)) for (tile, _), rows in effective.items() for r in rows}
    for tile, rows in roads.items():
        for row in rows:
            if (tile, edge(row)) in effective_edges:
                raise ValueError(f"Would duplicate an effective runtime road at {tile}: {row}")
    return sum(map(len, effective.values()))


def build(source, keep, blocked, hashes, minimum=20000, minimum_localities=10):
    out, excluded_ids = defaultdict(list), defaultdict(list)
    profiles, places, localities = {}, defaultdict(Counter), defaultdict(set)
    stats, classes = Counter(), Counter()
    source_ids, accepted_ids, added_ids, withheld_ids = set(), [], set(), set()
    approved_ids = {id_ for (_, id_), rr in keep.items() if rr}
    protected_ids = {id_ for (_, id_), rr in blocked.items() if rr}
    seen_edges = {(tile, edge(row)) for index in (keep, blocked) for (tile, _), rows in index.items() for row in rows}
    lengths = Counter()
    missing = []
    for f in sorted(verified_objects(source), key=lambda f: str(f["attributes"]["NYSStreetID"])):
        a = f["attributes"]
        id_ = str(a["NYSStreetID"])
        if not id_.isdigit() or id_ in source_ids:
            raise ValueError(f"Missing/ambiguous NYSStreetID {id_}")
        source_ids.add(id_)
        why = policy(a)
        geom = (f.get("geometry") or {}).get("paths", [])
        if not geom or not all(len(path) >= 2 for path in geom):
            if not why:
                raise ValueError(f"Missing road geometry for eligible NYSStreetID {id_}")
            stats["excluded_without_geometry"] += 1
            excluded_ids[why].append(id_)
            continue
        if why:
            excluded_ids[why].append(id_)
            continue
        source_rows = list(fragments(f))
        if not source_rows:
            excluded_ids["no nonzero centerline inside playable terrain"].append(id_)
            continue
        accepted_ids.append(id_)
        towns = sorted({a["LeftCityTownName"], a["RightCityTownName"]} - {None, ""}) or ["Unattributed"]
        for town in towns:
            localities[town].add(id_)
        classes[a["FCC"]] += 1
        new_len = 0.
        for tile, r in source_rows:
            key = tile, id_
            length = section_length(r)
            lengths["accepted_centreline_m"] += length
            for town in towns:
                places[town]["accepted_m"] += length
            active = keep.get(key, ())
            withheld = blocked.get(key, ())
            before = baked_parts(r, active)
            extra = baked_parts(r, [*active, *withheld]) if withheld else before
            if withheld:
                withheld_len = max(0., sum(map(section_length, before)) - sum(map(section_length, extra)))
                if withheld_len > SHORT:
                    withheld_ids.add(id_)
                    lengths["intentional_exception_centreline_m"] += withheld_len
            if extra and id_ in protected_ids:
                # Fail closed if NYS changes a deliberately retired alignment.
                missing.append((tile, id_, "geometry changed around protected source ID"))
                continue
            # A date-vintage disagreement with an existing same-ID alignment is
            # not a new parallel lane. Only genuinely complementary fragments
            # may follow a frozen source line; protect exact seam endpoints.
            if extra and active and any(
                overlaps_different_alignment(r, old) for old in active
            ):
                missing.append((tile, id_, "overlapping same-ID alignment changed"))
                continue
            for row in extra:
                signature = tile, edge(row)
                if signature in seen_edges:
                    missing.append((tile, id_, "exact duplicate of another identity"))
                    continue
                seen_edges.add(signature)
                out[tile].append(row)
                meters = section_length(row)
                new_len += meters
                for town in towns:
                    places[town]["added_m"] += meters
                    places[town]["added_rows"] += 1
            if length > SHORT:
                stats["source_fragments_checked_above_6cm"] += 1
                uncovered = sum(section_length(rem) for rem in baked_parts(r, [*active, *withheld, *extra]) if section_length(rem) > SHORT)
                if uncovered:
                    missing.append((tile, id_, round(uncovered, 3)))
        if new_len:
            added_ids.add(id_)
            profiles[id_] = profile(a)
            for town in towns:
                places[town]["added_ids"] += 1
            lengths["added_centreline_m"] += new_len
            stats["extended_existing_ids" if id_ in approved_ids else "new_source_ids"] += 1
    if missing:
        raise ValueError(f"{len(missing)} unsupported/duplicate source fragments; examples: {missing[:25]}")
    if len(accepted_ids) < minimum or len(localities) < minimum_localities or not added_ids:
        raise ValueError("Regional source unexpectedly sparse; do not replace the published pack")
    pack = {"version": 1, "crs": 26918, "parents": hashes, "roads": out,
            "profiles": profiles, "new_rows": sum(map(len, out.values()))}
    all_excluded = sorted(id_ for group in excluded_ids.values() for id_ in group)
    proof = {
        "source": ROADS, "source_data_dictionary": DATA_DICT,
        "source_object_inventory_sha256": sha(encode(source["object_ids"])),
        "source_cache_sha256": sha(encode(source)),
        "scope": "Current playable Rochester terrain only, not all of Monroe County or a new terrain extension. This verifies centerline coverage of the enumerated public source, not pavement surveys, legal turns, traffic controls, junction layouts or Godot driveability.",
        "selection": "Active A1–A4, A60–64 and A73 features in public NYS jurisdictions 01, 02, 03, 06, 12, 13. Explicit names identifying private roads or non-road links are a secondary fail-closed filter. A street merely named Trail remains eligible when motor-road attributes agree.",
        "geometric_method": "NYS NAD83 / UTM zone 18N, game X east and Z south, clipped at the 256 m grid and half-open terrain rectangle. Source shapes and separate carriageways are measured as planar centerline meters, rounded to 0.01 m at packing (not GIS accuracy). Collinear same-ID overlap permits 0.10 m cross-track residual; gaps above 0.06 m are checked for coverage. Values may count both municipalities at borders.",
        "utm_bounds": list(BOUNDS), "world_xz_bounds": [-DX, -NORTH, DX, DZ],
        "source_objects": len(source_ids), "accepted_ids": len(accepted_ids), "excluded_ids": len(all_excluded),
        "accepted_id_sha256": sha(encode(sorted(accepted_ids))), "added_ids_sha256": sha(encode(sorted(added_ids))),
        "excluded_id_sha256": sha(encode(all_excluded)),
        "exclusions": {why: {"count": len(ids), "examples": ids[:10]} for why, ids in excluded_ids.items()},
        "accepted_fcc": dict(classes), "stats": dict(stats),
        "parent_rows": sum(map(len, keep.values())), "additions": pack["new_rows"],
        "tiles_receiving_additions": len(out), "added_source_ids": len(added_ids),
        "intentional_exception_ids_with_source_geometry": sorted(withheld_ids),
        "preserved_exception_ids": sorted(protected_ids), "remaining_uncovered_ids": 0,
        "accepted_uncovered_m": 0.,
        "municipalities": {
            town: {"source_ids": len(ids), **{k: round(v, 2) for k, v in places[town].items()}}
            for town, ids in localities.items()
        },
        **{k: round(v, 2) for k, v in lengths.items()}, "parents": hashes,
    }
    return pack, proof


def overlaps_different_alignment(row, old):
    # Detect a close, overlapping second representation of this same ID
    # even where vintage movement is beyond baked_parts' 10 cm tolerance.
    # Require a near-parallel alignment and a substantial overlap; adjacent
    # curved segments and exact endpoint continuations are legitimate.
    ax, az, bx, bz = row[:4]
    dx, dz = bx - ax, bz - az
    length = math.hypot(dx, dz)
    along, cross = zip(*[
        (((x - ax)*dx + (z - az)*dz)/length, ((x - ax)*dz - (z - az)*dx)/length)
        for x, z in (old[:2], old[2:4])
    ])
    if max(map(abs, cross)) > 12. or max(map(abs, cross)) <= .10:
        return False
    if abs(along[1] - along[0]) < 4.*abs(cross[1] - cross[0]):
        return False
    overlap = min(length, max(along)) - max(0., min(along))
    return overlap > max(.25, .15 * min(length, section_length(old)))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--cache", required=True, type=Path, help="complete regional .json.gz source cache")
    parser.add_argument("--refresh", action="store_true", help="fetch a fresh complete official inventory into the cache")
    parser.add_argument("--check", action="store_true", help="verify reproducibility without writing game data")
    parser.add_argument("--effective", type=Path, help="optional pre-regional effective game road audit export")
    args = parser.parse_args()
    if args.refresh:
        source = fetch()
        verified_objects(source)
        args.cache.parent.mkdir(parents=True, exist_ok=True)
        temp = args.cache.with_name(args.cache.name + ".part")
        temp.write_bytes(gzip.compress(encode(source), mtime=0))
        temp.replace(args.cache)
    else:
        with gzip.open(args.cache, "rt") as stream:
            source = json.load(stream)
    keep, blocked, hashes = load_parents()
    pack, proof = build(source, keep, blocked, hashes)
    if args.effective:
        count = validate_effective(keep, blocked, pack["roads"], args.effective)
        print(f"Protected geometries agree with the {count:,}-row effective runtime export.")
    raw = encode(pack)
    if len(raw) > MAX_PACK_BYTES:
        raise ValueError(f"Regional pack exceeds road loader limit: {len(raw):,} bytes")
    packed = gzip.compress(raw, compresslevel=9, mtime=0)
    proof.update(supplement_sha256=sha(packed), packed_bytes=len(packed), unpacked_bytes=len(raw))
    report = json.dumps(proof, indent=2, sort_keys=True) + "\n"
    if args.check:
        if (DATA / OUT).read_bytes() != packed or (DATA / PROOF).read_text() != report:
            raise SystemExit("Regional pack or evidence differs; check source changes before publication.")
    else:
        (DATA / OUT).write_bytes(packed)
        (DATA / PROOF).write_text(report)
    print(f"{proof['source_objects']:,} source objects, {proof['accepted_ids']:,} public IDs, "
          f"{proof['additions']:,} new fragments ({proof['added_centreline_m']/1000:,.2f} km).")


if __name__ == "__main__":
    main()
