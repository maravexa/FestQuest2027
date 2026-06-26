#!/usr/bin/env python3
"""fetch_makehuman_assets.py — download CC0 MakeHuman community asset packs into a
gitignored staging tree and emit a provenance manifest for the converter to consume.

This is the ACQUISITION half of the wardrobe pipeline (no Blender needed here):

    fetch_makehuman_assets.py  ->  mh_assets_staging/<pack>/<cat>/<asset>/*.mhclo  (+ manifest.json)
    mhclo_to_glb.py            ->  per-asset plain GLB at body_v1 scale
    autofit_outfit.py          ->  conformed GLB + OutfitItem .tres / hair_fitted glb

Source: the MakeHuman Community asset packs. Every pack ships a CC0-ONLY subset zip at a
predictable URL, so under the project's strict-CC0 rule we only ever pull `<pack>_cc0.zip`:

    https://files.makehumancommunity.org/asset_packs/<pack>/<pack>_cc0.zip   (mirror: files2.*)

Pack layout on extract: <pack>/<category>/<asset_name>/ each holding a `.mhclo` (+ `.obj`,
`.mhmat`, texture PNGs, `.thumb`) and a `packs/<pack>.json` with per-asset metadata
(license/author/source). We re-assert `license == CC0` per asset as defence-in-depth.

Usage:
    python3 tools/blender/fetch_makehuman_assets.py                 # fetch the default CC0 set
    python3 tools/blender/fetch_makehuman_assets.py --packs hair01,eyebrows01
    python3 tools/blender/fetch_makehuman_assets.py --force         # re-download + re-extract
    python3 tools/blender/fetch_makehuman_assets.py --list          # print the known packs and exit

Idempotent: a cached zip of the right size is reused, an already-extracted pack is skipped
(unless --force). The raw staging tree is gitignored — only the converted GLBs/.tres get
committed downstream.
"""

import argparse
import json
import os
import shutil
import sys
import urllib.request
import zipfile

HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.abspath(os.path.join(HERE, "..", ".."))
STAGING = os.path.join(HERE, "mh_assets_staging")
CACHE = os.path.join(STAGING, ".zip_cache")
MANIFEST = os.path.join(STAGING, "manifest.json")

HOSTS = [
    "https://files.makehumancommunity.org",
    "https://files2.makehumancommunity.org",
]

# Each pack -> the asset_type to pass MPFB's add_mhclo_asset and a default slot/hide hint
# (SlotRegistry ids + BodyRegion names) for the autofit step. dest "cosmetic" -> hair_fitted/,
# "outfit" -> shared/data/outfits/items/. Hints are conservative defaults; the orchestrator may
# refine per asset. asset_type matches MPFB's apply_assets categories (Hair/Eyebrows/Eyelashes/
# Clothes/Eyes/Teeth).
PACKS = {
    # cosmetics -> hair_fitted/
    "hair01":      {"type": "Hair",      "dest": "cosmetic", "slots": "hair", "hide": ""},
    "hair02":      {"type": "Hair",      "dest": "cosmetic", "slots": "hair", "hide": ""},
    "hair03":      {"type": "Hair",      "dest": "cosmetic", "slots": "hair", "hide": ""},
    "eyebrows01":  {"type": "Eyebrows",  "dest": "cosmetic", "slots": "face", "hide": ""},
    "eyelashes01": {"type": "Eyelashes", "dest": "cosmetic", "slots": "face", "hide": ""},
    # clothes -> shared/data/outfits/items/  (+ generated OutfitDefinition)
    "shirts01":    {"type": "Clothes",   "dest": "outfit", "slots": "body,arms",      "hide": "torso"},
    "shirts02":    {"type": "Clothes",   "dest": "outfit", "slots": "body,arms",      "hide": "torso"},
    "shirts03":    {"type": "Clothes",   "dest": "outfit", "slots": "body,arms",      "hide": "torso"},
    "pants01":     {"type": "Clothes",   "dest": "outfit", "slots": "legs",           "hide": "legs"},
    "pants02":     {"type": "Clothes",   "dest": "outfit", "slots": "legs",           "hide": "legs"},
    "pants03":     {"type": "Clothes",   "dest": "outfit", "slots": "legs",           "hide": "legs"},
    "dress01":     {"type": "Clothes",   "dest": "outfit", "slots": "body,arms,legs", "hide": "torso,legs"},
    "dress02":     {"type": "Clothes",   "dest": "outfit", "slots": "body,arms,legs", "hide": "torso,legs"},
    "dress03":     {"type": "Clothes",   "dest": "outfit", "slots": "body,arms,legs", "hide": "torso,legs"},
    "skirts01":    {"type": "Clothes",   "dest": "outfit", "slots": "legs",           "hide": ""},
    "shoes01":     {"type": "Clothes",   "dest": "outfit", "slots": "feet",           "hide": "feet"},
    "shoes02":     {"type": "Clothes",   "dest": "outfit", "slots": "feet",           "hide": "feet"},
    "shoes03":     {"type": "Clothes",   "dest": "outfit", "slots": "feet",           "hide": "feet"},
    "gloves01":    {"type": "Clothes",   "dest": "outfit", "slots": "hands",          "hide": "hands"},
    "hats01":      {"type": "Clothes",   "dest": "outfit", "slots": "head",           "hide": ""},
    "hats02":      {"type": "Clothes",   "dest": "outfit", "slots": "head",           "hide": ""},
    # Glasses registered as head/HELMET-slot items too (per design — no separate eyewear slot overworld).
    "glasses01":   {"type": "Clothes",   "dest": "outfit", "slots": "head",           "hide": ""},
    # Full-body SUITS (top + bottom). Most assets occupy body+arms+legs and hide torso+legs; a handful of
    # exceptions (viking pants/boots, monk hoods) are re-slotted per-asset at registration time.
    "suits02":     {"type": "Clothes",   "dest": "outfit", "slots": "body,arms,legs", "hide": "torso,legs"},
}

# The default bulk set (user opted into bulk import). System assets are huge and mostly
# duplicate body_v1's bundled eyes/teeth, so they're opt-in via --packs.
DEFAULT_PACKS = list(PACKS.keys())


def log(msg: str) -> None:
    print("[fetch] %s" % msg, flush=True)


def download(pack: str, force: bool) -> str:
    """Fetch <pack>_cc0.zip into the cache (trying each mirror). Returns the local zip path."""
    os.makedirs(CACHE, exist_ok=True)
    dest = os.path.join(CACHE, "%s_cc0.zip" % pack)
    if os.path.exists(dest) and not force and os.path.getsize(dest) > 1024:
        log("cached zip %s (%d bytes)" % (os.path.basename(dest), os.path.getsize(dest)))
        return dest
    last_err = None
    for host in HOSTS:
        url = "%s/asset_packs/%s/%s_cc0.zip" % (host, pack, pack)
        try:
            log("downloading %s ..." % url)
            tmp = dest + ".part"
            with urllib.request.urlopen(url, timeout=180) as r, open(tmp, "wb") as f:
                shutil.copyfileobj(r, f)
            if os.path.getsize(tmp) < 1024:
                raise IOError("suspiciously small download")
            os.replace(tmp, dest)
            log("  saved %d bytes" % os.path.getsize(dest))
            return dest
        except Exception as e:  # noqa: BLE001 - try the next mirror
            last_err = e
            log("  mirror failed: %s" % e)
    # In a bulk run one unavailable pack must not abort everything — skip it.
    log("  ! SKIPPING pack '%s' (no CC0 zip on any mirror): %s" % (pack, last_err))
    return None


def extract(pack: str, zip_path: str, force: bool) -> str:
    """Extract a pack zip into mh_assets_staging/<pack>/. Returns that dir."""
    out = os.path.join(STAGING, pack)
    if os.path.isdir(out) and not force:
        log("already extracted %s" % pack)
        return out
    if os.path.isdir(out):
        shutil.rmtree(out)
    os.makedirs(out, exist_ok=True)
    with zipfile.ZipFile(zip_path) as z:
        z.extractall(out)
    log("extracted %s" % pack)
    return out


def load_pack_meta(pack_dir: str, pack: str) -> dict:
    """The per-asset metadata dict from packs/<pack>.json (license/author/source/...)."""
    p = os.path.join(pack_dir, "packs", "%s.json" % pack)
    if not os.path.isfile(p):
        # some packs name the json differently; take the first json under packs/
        pdir = os.path.join(pack_dir, "packs")
        if os.path.isdir(pdir):
            js = [f for f in os.listdir(pdir) if f.endswith(".json")]
            if js:
                p = os.path.join(pdir, js[0])
    try:
        with open(p) as f:
            return json.load(f)
    except Exception:  # noqa: BLE001
        return {}


def mhclo_license(mhclo_path: str) -> str:
    """Read the `# license: X` header line from a .mhclo (fallback when json lacks it)."""
    try:
        with open(mhclo_path, errors="ignore") as f:
            for line in f:
                if line.startswith("verts ") or not line.startswith("#"):
                    break
                low = line.lower()
                if "license:" in low:
                    return line.split(":", 1)[1].strip()
    except Exception:  # noqa: BLE001
        pass
    return ""


def index_pack(pack: str, pack_dir: str, spec: dict) -> list:
    """Walk a pack dir, return manifest entries for every CC0 .mhclo asset."""
    meta = load_pack_meta(pack_dir, pack)
    entries = []
    skipped = []
    for root, _dirs, files in os.walk(pack_dir):
        if os.sep + "packs" in root:
            continue
        for fn in files:
            if not fn.endswith(".mhclo"):
                continue
            mhclo = os.path.join(root, fn)
            asset_id = os.path.basename(os.path.dirname(mhclo))
            m = meta.get(asset_id, {}) if isinstance(meta, dict) else {}
            lic = (m.get("license") or mhclo_license(mhclo) or "").strip()
            if lic.upper() != "CC0":
                skipped.append("%s (license=%r)" % (asset_id, lic))
                continue
            entries.append({
                "id": asset_id,
                "pack": pack,
                "asset_type": spec["type"],
                "dest": spec["dest"],
                "slots": spec["slots"],
                "hide": spec["hide"],
                "mhclo": os.path.relpath(mhclo, REPO),
                "license": "CC0",
                "author": m.get("author", ""),
                "source": m.get("source", ""),
                "description": m.get("description", ""),
            })
    if skipped:
        log("  %s: skipped %d non-CC0 asset(s): %s" % (pack, len(skipped), ", ".join(skipped[:5])))
    log("  %s: %d CC0 assets" % (pack, len(entries)))
    return entries


def main() -> None:
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--packs", default="", help="comma-separated pack names (default: the full CC0 set)")
    ap.add_argument("--force", action="store_true", help="re-download and re-extract even if cached")
    ap.add_argument("--list", action="store_true", help="print the known packs and exit")
    args = ap.parse_args()

    if args.list:
        for name, spec in PACKS.items():
            print("  %-12s type=%-10s dest=%-9s slots=%s" % (name, spec["type"], spec["dest"], spec["slots"]))
        return

    packs = [p.strip() for p in args.packs.split(",") if p.strip()] or DEFAULT_PACKS
    unknown = [p for p in packs if p not in PACKS]
    if unknown:
        raise SystemExit("fetch: unknown pack(s): %s (use --list)" % ", ".join(unknown))

    os.makedirs(STAGING, exist_ok=True)
    all_entries = []
    for pack in packs:
        spec = PACKS[pack]
        zip_path = download(pack, args.force)
        if zip_path is None:
            continue
        pack_dir = extract(pack, zip_path, args.force)
        all_entries.extend(index_pack(pack, pack_dir, spec))

    manifest = {
        "schema": 1,
        "license_filter": "CC0",
        "packs": packs,
        "asset_count": len(all_entries),
        "assets": sorted(all_entries, key=lambda e: (e["dest"], e["pack"], e["id"])),
    }
    with open(MANIFEST, "w") as f:
        json.dump(manifest, f, indent=1)
    log("wrote %s (%d CC0 assets across %d packs)" % (
        os.path.relpath(MANIFEST, REPO), len(all_entries), len(packs)))


if __name__ == "__main__":
    main()
