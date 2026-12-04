#!/usr/bin/env python3
"""Convert the game DOT auditor's optional full JSON export to a compact review register."""
import argparse
import csv
import gzip
import io
import json
from pathlib import Path


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("json", type=Path)
    parser.add_argument("csv_gz", type=Path)
    args = parser.parse_args()
    issues = json.loads(args.json.read_text())
    if len(issues) != len({i["id"] for i in issues}):
        raise ValueError("duplicate issue ID")
    output = io.StringIO()
    csv_out = csv.writer(output, lineterminator="\n")
    csv_out.writerow(["road","source_id","code","severity","x_m","z_m","value","limit","unit","profile"])
    for i in sorted(issues, key=lambda v: (v["road"],v["code"],-v["rank"],v["id"])):
        csv_out.writerow([i["road"],i["source_id"],i["code"],i["severity"],*i["xz_metres"],
                          round(i["value"],5),round(i["limit"],5),i["unit"],i["profile"]])
    args.csv_gz.write_bytes(gzip.compress(output.getvalue().encode(),mtime=0))


if __name__ == "__main__":
    main()
