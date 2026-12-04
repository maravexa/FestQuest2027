#!/usr/bin/env python3
"""Bake offline JPL DE441 observer samples for Rochester. Standard library only."""
import argparse
import csv
import datetime as dt
import gzip
import hashlib
from pathlib import Path
import struct
import urllib.parse
import urllib.request

API = "https://ssd.jpl.nasa.gov/api/horizons.api"
SITE = "-77.6088,43.1566,0.153"  # geodetic longitude, latitude, height km
AU_KM = 149597870.7
STEP_SEC = 3600
EPOCH = dt.datetime(2027, 7, 30, tzinfo=dt.UTC)
CHUNKS = ("2027-07-30", "2032-07-30", "2037-08-03")
HEADER = struct.Struct("<4sIIq")  # magic, seconds/sample, sample count, first UTC Unix second
ROW = struct.Struct("<HhHhHHh")   # az/el×100, degrees; moon illum×10000; (range km - 300000)/2; visible magnitude ×1000
TARGETS = {10: "4", 301: "4,9,10,20"}


def query(target, start, end, step="60m"):
    fractional_time = dict(START_TIME=start, STOP_TIME=end, STEP_SIZE=step)
    q = dict(COMMAND=str(target), OBJ_DATA="NO", MAKE_EPHEM="YES", EPHEM_TYPE="OBSERVER",
             CENTER="coord@399", COORD_TYPE="GEODETIC", SITE_COORD=SITE, QUANTITIES=TARGETS[target],
             CSV_FORMAT="YES", APPARENT="AIRLESS", **fractional_time)
    return API + "?" + urllib.parse.urlencode({"format": "text", **{k: "'" + v + "'" for k, v in q.items()}})


def parse(text, target):
    if "{source: DE441}" not in text or "$$SOE" not in text:
        raise ValueError(f"JPL DE441 ephemeris not present for {target}: {text[:500]}")
    data = text.split("$$SOE\n", 1)[1].split("$$EOE", 1)[0]
    for row in csv.reader(data.splitlines()):
        t = dt.datetime.strptime(row[0].strip(), "%Y-%b-%d %H:%M").replace(tzinfo=dt.UTC)
        az, el = float(row[3]), float(row[4])
        if not (0 <= az <= 360 and -90 <= el <= 90):
            raise ValueError((t, az, el))
        if target == 10:
            yield int(t.timestamp()), (az, el)
        else:
            magnitude = float(row[5])
            illum, distance = float(row[7])/100, float(row[8])*AU_KM
            if not (0 <= illum <= 1 and 340000 < distance < 420000):
                raise ValueError((t, illum, distance))
            yield int(t.timestamp()), (az, el, illum, distance, magnitude)


def fetch_or_read(cache, target, start, end, fetch):
    file = cache / f"{target}-{start}-{end}{'-mag' if target == 301 else ''}.txt"
    if not file.exists():
        if not fetch:
            raise SystemExit(f"Missing JPL response {file}; explicitly use --fetch.")
        print("Fetching", target, start, end, flush=True)
        request = urllib.request.Request(query(target, start, end), headers={"User-Agent": "FestQuest ephemeris source bake"})
        text = urllib.request.urlopen(request, timeout=180).read(20_000_000)
        if b"$$EOE" not in text:
            raise ValueError(text[:800].decode("ascii", "replace"))
        file.write_bytes(text)
    data = file.read_bytes()
    print(file.name, "SHA256", hashlib.sha256(data).hexdigest(), flush=True)
    return parse(data.decode("ascii"), target)


def main():
    a = argparse.ArgumentParser(description=__doc__)
    a.add_argument("--cache", required=True, type=Path)
    a.add_argument("--output", required=True, type=Path)
    a.add_argument("--fetch", action="store_true")
    args = a.parse_args()
    args.cache.mkdir(parents=True, exist_ok=True)
    by_target = {}
    for target in TARGETS:
        raw = {}
        for lo, hi in zip(CHUNKS, CHUNKS[1:]):
            for t, sample in fetch_or_read(args.cache, target, lo, hi, args.fetch):
                raw[t] = sample
        by_target[target] = raw
    dates = sorted(by_target[10])
    if dates != sorted(by_target[301]) or dates[0] != int(EPOCH.timestamp()):
        raise ValueError("Sun and Moon timestamps do not align")
    expected = list(range(dates[0], dates[-1]+STEP_SEC, STEP_SEC))
    if dates != expected:
        raise ValueError("Source data have a temporal gap")
    buf = bytearray(HEADER.pack(b"RCE2", STEP_SEC, len(dates), dates[0]))
    for t in dates:
        az_s, el_s = by_target[10][t]
        az_m, el_m, phase, rng, magnitude = by_target[301][t]
        buf += ROW.pack(round(az_s*100)%36000, round(el_s*100), round(az_m*100)%36000,
                        round(el_m*100), round(phase*10000), round((rng-300000)/2),round(1000*magnitude))
    args.output.write_bytes(gzip.compress(bytes(buf), compresslevel=9, mtime=0))
    print(len(dates), "hourly samples,", len(buf), "uncompressed bytes;",
          args.output.stat().st_size, "on disk; SHA256", hashlib.sha256(args.output.read_bytes()).hexdigest())


if __name__ == "__main__":
    main()
