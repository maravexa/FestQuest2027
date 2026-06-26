"""wardrobe_register.py — drive autofit_outfit.py over the converted MakeHuman assets and emit the
Godot registration resources so the new wardrobe shows up in the Character Creator.

Final stage of the pipeline (after fetch_makehuman_assets.py + mhclo_to_glb.py):

    _converted/<id>.glb  --autofit-->  conformed glb + .tres, then:
      cosmetic (hair/brow) -> shared/3d/bodies/hair_fitted/mh_<id>.glb
                              + shared/data/cosmetics/mh_<id>.tres        (CosmeticItem)
      outfit   (clothes)   -> shared/data/outfits/items/mh_<id>.glb/.tres (OutfitItem, by autofit)
                              + shared/data/outfits/mh_<id>.tres          (OutfitDefinition)

Per-asset autofit runs in its own Blender process (isolation; one bad asset never kills the batch).
Skips/failures are reported, never hidden. A committed CREDITS_makehuman.json records every emitted
asset's CC0 license + source for the audit trail (the raw staging tree is gitignored).

No Blender needed for THIS script itself — it subprocess-launches Blender for each autofit. Run from
the repo root:

    python3 tools/blender/wardrobe_register.py \
        --report tools/blender/mh_assets_staging/_converted/convert_report.json \
        --manifest tools/blender/mh_assets_staging/manifest.json \
        [--tex-size 512] [--only id1,id2] [--limit N] [--qa] [--blender /snap/bin/blender]
"""

import argparse
import json
import os
import subprocess
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
REPO = os.path.abspath(os.path.join(HERE, "..", ".."))
AUTOFIT = os.path.join(HERE, "autofit_outfit.py")
BODY_BLEND = os.path.join(HERE, "body_v1_morphed.blend")

HAIR_FITTED_DIR = "shared/3d/bodies/hair_fitted"
COSMETICS_DIR = "shared/data/cosmetics"
OUTFIT_ITEMS_DIR = "shared/data/outfits/items"
OUTFIT_DEFS_DIR = "shared/data/outfits"
CREDITS = "shared/data/CREDITS_makehuman.json"

# EquipmentData.Slot ints (ff27/scripts/equipment_database.gd) — the creator's Clothing-tab section
# each garment lands in. So a hat/top/gloves/bottoms/shoes occupy DISTINCT slots and can be worn
# together, instead of all piling into ARMOR.
EQ_HELMET, EQ_ARMOR, EQ_HANDS, EQ_LEGS, EQ_FEET, EQ_SUIT = 2, 3, 6, 7, 8, 9

ID_PREFIX = "mh_"

# BodyRegion bits (shared/types/body_region.gd) for the per-asset hide overrides below.
REGION_BITS = {"head": 1, "torso": 2, "arms": 4, "hands": 8, "legs": 16, "feet": 32}

# Curation: skip any asset whose manifest id contains one of these (case-insensitive). The Peasant/
# Ranger built-ins live elsewhere (OutfitRegistry._seed_builtin, removed there); these cover the
# MakeHuman pipeline so a re-run never re-adds a removed piece.
DENY_PATTERNS = ["peasant", "garb", "ranger", "maga"]

# Per-asset hide override (manifest id → BodyRegion names). Auto-imported clothes default to NO hiding
# (the region map is too coarse for partial garments), but CLOSED footwear should hide the foot:
#   • heels (gogo / stiletto) lift the boot so the flat foot's toes poke out the top;
#   • the pirate boot's foot pokes through the upper.
# Hiding "feet" removes the foot skin the boot fully encloses.
HIDE_OVERRIDE = {
    "scailman_gogo_platform_boots": "feet",
    "toigo_stiletto_booties": "feet",
    "grinsegold_female_pirate_boots": "feet",
}

# Per-asset normal-inflation (manifest id → metres). Enlarges a too-tight garment so the body can't
# poke through — the pirate boot's shaft was tight on the calf.
#
# THICK-CLOTH TEST: the four entries below were thickened (+8 mm of outward normal offset) for a cloth-
# thickness experiment. The COMMITTED glbs already carry this as a post-bake step (tools/blender/
# inflate_baked_glb.py --dist 0.008), applied on top of whatever was baked. The pre-bake values here are
# bumped so a full re-bake reproduces ~the same thickness without the post step (the boot, already 8 mm,
# doubles to 16 mm). Drop these back to remove the test.
INFLATE_OVERRIDE = {
    "grinsegold_female_pirate_boots": 0.016,   # was 0.008 — doubled for the thick-cloth test
    "wdg_mycenaean_tunic": 0.008,
    "rehmanpolanski_viking_tunic": 0.008,
    "rehmanpolanski_viking_pants": 0.008,
}


def is_denied(asset_id):
    low = asset_id.lower()
    return any(p in low for p in DENY_PATTERNS)


def hide_mask_of(hide_str):
    mask = 0
    for n in [s.strip().lower() for s in hide_str.split(",") if s.strip()]:
        mask |= REGION_BITS.get(n, 0)
    return mask


def eq_slot_for(slots_str):
    """Map a garment's SlotRegistry coverage (manifest `slots`) to its EquipmentData.Slot section."""
    s = {x.strip() for x in slots_str.split(",") if x.strip()}
    if "head" in s:
        return EQ_HELMET
    if "feet" in s:
        return EQ_FEET
    if "hands" in s:
        return EQ_HANDS
    if "legs" in s and "body" not in s:  # pants / skirts
        return EQ_LEGS
    if "body" in s and "legs" in s:  # full-body SUIT (covers top + bottom) → its own mutually-evicting slot
        return EQ_SUIT
    return EQ_ARMOR


def log(msg):
    print("[wardrobe] %s" % msg, flush=True)


def sanitize_id(asset_id):
    """Engine id: prefix + lowercased, with anything outside [a-z0-9_] collapsed to '_'."""
    s = "".join(c if (c.isalnum() or c == "_") else "_" for c in asset_id.lower())
    while "__" in s:
        s = s.replace("__", "_")
    return ID_PREFIX + s.strip("_")


def titleize(asset_id, author):
    """A readable display name from the asset id (drop a leading author token, title-case)."""
    name = asset_id
    a = (author or "").strip().lower().replace(" ", "_")
    if a and name.lower().startswith(a + "_"):
        name = name[len(a) + 1:]
    name = name.replace("_", " ").replace("-", " ").strip()
    # collapse spaces, title-case, keep trailing numbers tidy ("01" stays "01")
    return " ".join(w.capitalize() if not w.isdigit() else w for w in name.split()) or asset_id


def run_autofit(blender, cloth_glb, engine_id, name, slots, hide, out_glb, out_tres, tex_size,
                no_morphs=False, inflate=0.0):
    cmd = [blender, "--background", "--python", AUTOFIT, "--",
           "--body", BODY_BLEND, "--cloth", os.path.join(REPO, cloth_glb),
           "--id", engine_id, "--name", name,
           "--slots", slots, "--hide", hide, "--fit-mode", "autofit",
           "--tex-size", str(tex_size),
           "--out-glb", os.path.join(REPO, out_glb),
           "--out-tres", os.path.join(REPO, out_tres)]
    if inflate > 0.0:
        cmd += ["--inflate", str(inflate)]
    if no_morphs:
        cmd.append("--no-morphs")
    r = subprocess.run(cmd, cwd=REPO, capture_output=True, text=True, timeout=900)
    ok = r.returncode == 0 and os.path.isfile(os.path.join(REPO, out_glb))
    if not ok:
        tail = "\n".join((r.stdout + r.stderr).strip().splitlines()[-6:])
        return False, tail
    # autofit binds via Surface Deform; a failed bind still exits 0 but logs it — surface that.
    # (no-morphs skips the wrap deliberately, so don't warn about a missing bind there.)
    if not no_morphs and "Surface Deform" not in r.stdout and "Mesh Deform" not in r.stdout:
        log("    note: %s bound via neither Surface nor Mesh Deform (check fit)" % engine_id)
    return True, ""


def write_cosmetic_item(engine_id, name, category, glb_file, asset):
    """A CosmeticItem .tres scanned by CosmeticsCatalog (hair/brow)."""
    lines = [
        '[gd_resource type="Resource" script_class="CosmeticItem" load_steps=2 format=3]',
        "",
        '[ext_resource type="Script" path="res://shared/types/cosmetic_item.gd" id="1"]',
        "",
        "[resource]",
        'script = ExtResource("1")',
        'id = &"%s"' % engine_id,
        'display_name = "%s"' % name,
        'category = &"%s"' % category,
        'file = "%s"' % glb_file,
        'license = "CC0"',
        'author = "%s"' % asset.get("author", "").replace('"', "'"),
        'source = "%s"' % asset.get("source", ""),
        "",
    ]
    p = os.path.join(REPO, COSMETICS_DIR, "%s.tres" % engine_id)
    os.makedirs(os.path.dirname(p), exist_ok=True)
    with open(p, "w") as f:
        f.write("\n".join(lines))


def write_outfit_def(engine_id, name, glb_res, eq_slot, description, hides):
    """An OutfitDefinition .tres so the Clothing tab lists the outfit (OutfitRegistry._scan_core).
    hides defaults to 0: the body-region hide map is too coarse (no 'neck' region; legs all-or-nothing)
    to clip partial garments without punching holes (missing neck/legs), so auto-imported clothes don't
    hide body skin — the garment just sits on top. The exception is closed footwear (HIDE_OVERRIDE),
    which hides the foot it fully encloses."""
    desc = (description or "").replace('\\', '\\\\').replace('"', '\\"').replace("\n", " ").strip()
    lines = [
        '[gd_resource type="Resource" script_class="OutfitDefinition" load_steps=2 format=3]',
        "",
        '[ext_resource type="Script" path="res://shared/types/outfit_definition.gd" id="1"]',
        "",
        "[resource]",
        'script = ExtResource("1")',
        'id = &"%s"' % engine_id,
        'display_name = "%s"' % name,
        'description = "%s"' % desc,
        "slot = %d" % eq_slot,
        'parts = Array[String](["%s"])' % glb_res,
        "hides = %d" % hides,
        "fit_scale = 1.0",
        "fit_offset = Vector3(0, 0, 0)",
        "neck_clip_offset = 0.0",
        "",
    ]
    p = os.path.join(REPO, OUTFIT_DEFS_DIR, "%s.tres" % engine_id)
    os.makedirs(os.path.dirname(p), exist_ok=True)
    with open(p, "w") as f:
        f.write("\n".join(lines))


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--report", default="tools/blender/mh_assets_staging/_converted/convert_report.json")
    ap.add_argument("--manifest", default="tools/blender/mh_assets_staging/manifest.json")
    ap.add_argument("--tex-size", type=int, default=512)
    ap.add_argument("--only", default="")
    ap.add_argument("--dest", default="", help="restrict to a single dest: cosmetic | outfit")
    ap.add_argument("--limit", type=int, default=0)
    ap.add_argument("--qa", action="store_true", help="render a QA PNG of each asset on body_v1")
    ap.add_argument("--blender", default=os.environ.get("BLENDER", "/snap/bin/blender"))
    args = ap.parse_args()

    with open(os.path.join(REPO, args.report)) as f:
        converted = json.load(f)["converted"]
    with open(os.path.join(REPO, args.manifest)) as f:
        meta = {a["id"]: a for a in json.load(f)["assets"]}

    only = set(filter(None, args.only.split(",")))
    if only:
        converted = [c for c in converted if c["id"] in only]
    if args.dest:
        converted = [c for c in converted if c["dest"] == args.dest]
    if args.limit:
        converted = converted[:args.limit]
    log("registering %d converted asset(s)" % len(converted))

    registered, failed, denied = [], [], []
    credits = []
    for i, c in enumerate(converted):
        asset_id = c["id"]
        if is_denied(asset_id):  # curation: never register a removed piece (Peasant/Ranger/Maga/…)
            denied.append(asset_id)
            continue
        asset = meta.get(asset_id, {})
        engine_id = sanitize_id(asset_id)
        name = titleize(asset_id, asset.get("author", ""))
        tag = "%d/%d %s" % (i + 1, len(converted), engine_id)

        if c["dest"] == "cosmetic":
            category = "brow" if c["asset_type"] in ("Eyebrows", "Eyelashes") else "hair"
            glb_file = "%s.glb" % engine_id
            out_glb = "%s/%s" % (HAIR_FITTED_DIR, glb_file)
            out_tres_tmp = "tools/blender/mh_assets_staging/_converted/%s.item.tres" % engine_id
            # Hair/eyebrows must follow the HEAD morphs (age, heritage, brow, …) or they detach from
            # the skull when those sliders move. autofit bakes every channel and prunes the ones that
            # don't move this asset, so a hairstyle auto-keeps just the head channels (and drops the
            # body-silhouette ones) — correct AND lean. (No --no-morphs: that froze the head-follow.)
            ok, err = run_autofit(args.blender, c["glb"], engine_id, name,
                                  c["slots"], c["hide"], out_glb, out_tres_tmp, args.tex_size)
            if ok:
                write_cosmetic_item(engine_id, name, category, glb_file, asset)
                registered.append({"id": engine_id, "kind": category, "glb": out_glb})
                log("  OK   %s (%s)" % (tag, category))
            else:
                failed.append({"id": engine_id, "error": err})
                log("  FAIL %s autofit: %s" % (tag, err.splitlines()[-1] if err else "?"))
        else:  # outfit
            out_glb = "%s/%s.glb" % (OUTFIT_ITEMS_DIR, engine_id)
            out_tres = "%s/%s.tres" % (OUTFIT_ITEMS_DIR, engine_id)
            # Default no hiding; closed footwear hides the foot it encloses, and a too-tight piece
            # (pirate boot) is inflated to clear the body — both per-asset overrides.
            hide_str = HIDE_OVERRIDE.get(asset_id, "")
            inflate = INFLATE_OVERRIDE.get(asset_id, 0.0)
            ok, err = run_autofit(args.blender, c["glb"], engine_id, name,
                                  c["slots"], hide_str, out_glb, out_tres, args.tex_size,
                                  inflate=inflate)
            if ok:
                glb_res = "res://%s/%s.glb" % (OUTFIT_ITEMS_DIR, engine_id)
                write_outfit_def(engine_id, name, glb_res, eq_slot_for(c["slots"]),
                                 asset.get("description", ""), hide_mask_of(hide_str))
                registered.append({"id": engine_id, "kind": "outfit", "glb": out_glb})
                log("  OK   %s (outfit)" % tag)
            else:
                failed.append({"id": engine_id, "error": err})
                log("  FAIL %s autofit: %s" % (tag, err.splitlines()[-1] if err else "?"))

        if ok:
            credits.append({"id": engine_id, "display_name": name, "license": "CC0",
                            "author": asset.get("author", ""), "source": asset.get("source", ""),
                            "pack": asset.get("pack", ""), "kind": c["dest"]})

    # provenance (committed; raw staging is gitignored). MERGE into the existing file (keyed by id) — a
    # partial run (e.g. --only) must NOT clobber the credits of assets it didn't touch this time.
    cp = os.path.join(REPO, CREDITS)
    os.makedirs(os.path.dirname(cp), exist_ok=True)
    merged = {}
    if os.path.exists(cp):
        try:
            with open(cp) as f:
                for e in json.load(f).get("assets", []):
                    merged[e["id"]] = e
        except (ValueError, OSError):
            pass
    for e in credits:
        merged[e["id"]] = e
    assets = sorted(merged.values(), key=lambda e: e["id"])
    with open(cp, "w") as f:
        json.dump({"note": "CC0 MakeHuman community assets imported into the Character Creator.",
                   "license": "CC0", "count": len(assets), "assets": assets}, f, indent=1)

    log("done: %d registered, %d denied (curation), %d failed; provenance -> %s" % (
        len(registered), len(denied), len(failed), CREDITS))
    if denied:
        log("denied ids: %s" % ", ".join(denied))
    if failed:
        log("failed ids: %s" % ", ".join(x["id"] for x in failed))
    sys.exit(1 if failed and not registered else 0)


if __name__ == "__main__":
    main()
