"""mhclo_to_glb.py — headless Blender + MPFB: convert staged MakeHuman .mhclo assets into plain
GLBs already aligned to body_v1, ready for tools/blender/autofit_outfit.py.

Conversion half of the wardrobe pipeline (run AFTER fetch_makehuman_assets.py):

    mh_assets_staging/manifest.json  ->  mh_assets_staging/_converted/<id>.glb  (+ convert_report.json)

The trick: fit each garment DIRECTLY onto `body_v1_base.blend`'s mesh. That mesh is the MakeHuman
base (full 19158-vert topology, so `.mhclo` vertex references resolve) that build_body_v1_base.py has
ALREADY reposed to the UE T-pose and scaled to the UE skeleton — i.e. it is body_v1 in its neutral
shape. So MPFB's `add_mhclo_asset` lands the cloth in body_v1 space with the correct pose, scale and
position — no bbox guessing, no A-pose→T-pose mismatch (which used to fling gloves off the hands and
float shirts behind the back). Skin weights / rigs are dropped; autofit re-transfers them from
body_v1 and (for clothes) bakes the morph blendshapes.

Reloads the base per asset so MPFB's per-garment delete-group masks never accumulate. Per-asset
try/except: one bad asset never kills the batch. Writes _converted/convert_report.json.

    blender --background --python tools/blender/mhclo_to_glb.py -- \
        --manifest tools/blender/mh_assets_staging/manifest.json \
        --base     tools/blender/body_v1_base.blend \
        --out-dir  tools/blender/mh_assets_staging/_converted
    # optional: --only id1,id2   --limit N   --dest cosmetic|outfit
"""

import importlib
import json
import os
import sys

import bpy


def _arg(flag, default=None):
    a = sys.argv
    return a[a.index(flag) + 1] if flag in a else default


MANIFEST = _arg("--manifest", "tools/blender/mh_assets_staging/manifest.json")
BASE = _arg("--base", "tools/blender/body_v1_base.blend")
OUT_DIR = _arg("--out-dir", "tools/blender/mh_assets_staging/_converted")
ONLY = set(filter(None, (_arg("--only", "") or "").split(",")))
DEST = _arg("--dest", "")
LIMIT = int(_arg("--limit", "0") or "0")

REPO = os.path.abspath(os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", ".."))

# body_v1_base.blend's MakeHuman mesh keeps the full base topology (helpers included) so .mhclo verts
# resolve. 19158 is the MakeHuman base + helper vert count create_human() yields.
BASE_VERT_COUNT = 19158

# Cosmetics (hair/eyebrows) above this vert count are art-grade, not game-grade — the MakeHuman MESH
# eyebrows run 9k-28k verts (each brow hair is a separate strip, so they don't decimate) and blow the
# integrated-GPU triangle budget when worn. Skip them; the low-poly cosmetics + textured base brows
# remain. Outfits are NOT capped (their poly counts are reasonable). 0 disables the cap.
COSMETIC_VERT_CAP = 8000


def log(msg):
    print("[mhclo2glb] %s" % msg, flush=True)


def _mpfb_root():
    for name in list(sys.modules):
        if name.endswith(".mpfb") and name.startswith("bl_ext") and name.count(".") <= 2:
            return name
    try:
        importlib.import_module("mpfb")
        return "mpfb"
    except Exception:  # noqa: BLE001
        pass
    import addon_utils
    for m in addon_utils.modules():
        if "mpfb" in m.__name__.lower():
            addon_utils.enable(m.__name__, default_set=True, persistent=True)
            return m.__name__
    raise SystemExit("mhclo2glb: MPFB addon not found")


ROOT = _mpfb_root()
HumanService = getattr(importlib.import_module("%s.services.humanservice" % ROOT), "HumanService")


def _find_base():
    """The body_v1_base MakeHuman mesh: full MakeHuman topology (so .mhclo verts map), T-posed, scaled."""
    bpy.ops.wm.open_mainfile(filepath=os.path.join(REPO, BASE))
    meshes = [o for o in bpy.data.objects if o.type == "MESH"]
    base = next((o for o in meshes if len(o.data.vertices) == BASE_VERT_COUNT), None)
    if base is None:  # fall back to the biggest mesh
        base = max(meshes, key=lambda o: len(o.data.vertices))
    return base


def convert_one(asset):
    """Fit one .mhclo onto a freshly-reloaded body_v1_base, export the aligned cloth GLB."""
    mhclo = os.path.join(REPO, asset["mhclo"])
    if not os.path.isfile(mhclo):
        raise IOError("missing mhclo: %s" % mhclo)

    base = _find_base()  # reload base each asset → no delete-group masks accumulate
    before = set(bpy.data.objects)
    HumanService.add_mhclo_asset(
        mhclo, base, asset_type=asset["asset_type"],
        set_up_rigging=False, interpolate_weights=False,
        import_subrig=False, import_weights=False)

    new_meshes = [o for o in (set(bpy.data.objects) - before)
                  if o.type == "MESH" and o is not base]
    if not new_meshes:
        raise RuntimeError("no cloth mesh produced")
    cloth = max(new_meshes, key=lambda o: len(o.data.vertices))
    cloth.parent = None  # already in body_v1 world space — keep its placement, drop the parent
    vcount = len(cloth.data.vertices)

    # Drop art-grade high-poly cosmetics (mesh eyebrows / dense hair) — over the integrated-GPU budget.
    if asset["dest"] == "cosmetic" and COSMETIC_VERT_CAP and vcount > COSMETIC_VERT_CAP:
        return None, vcount

    out_glb = os.path.join(REPO, OUT_DIR, "%s.glb" % asset["id"])
    os.makedirs(os.path.dirname(out_glb), exist_ok=True)
    bpy.ops.object.select_all(action="DESELECT")
    cloth.select_set(True)
    bpy.context.view_layer.objects.active = cloth
    bpy.ops.export_scene.gltf(
        filepath=out_glb, export_format="GLB",
        use_selection=True, export_apply=True, export_yup=True)
    return out_glb, vcount


def main():
    with open(os.path.join(REPO, MANIFEST)) as f:
        assets = json.load(f)["assets"]
    if ONLY:
        assets = [a for a in assets if a["id"] in ONLY]
    if DEST:
        assets = [a for a in assets if a["dest"] == DEST]
    if LIMIT:
        assets = assets[:LIMIT]
    log("converting %d asset(s) (fit onto %s)" % (len(assets), BASE))

    converted, failed, skipped = [], [], []
    for i, asset in enumerate(assets):
        tag = "%d/%d %s" % (i + 1, len(assets), asset["id"])
        try:
            glb, vcount = convert_one(asset)
            if glb is None:  # over the cosmetic vert cap — intentionally skipped, not a failure
                skipped.append({"id": asset["id"], "verts": vcount})
                log("  SKIP %s (%d verts > cosmetic cap %d)" % (tag, vcount, COSMETIC_VERT_CAP))
                continue
            converted.append({"id": asset["id"], "dest": asset["dest"],
                              "asset_type": asset["asset_type"], "slots": asset["slots"],
                              "hide": asset["hide"], "glb": os.path.relpath(glb, REPO),
                              "verts": vcount})
            log("  OK   %s (%d verts)" % (tag, vcount))
        except Exception as e:  # noqa: BLE001 - isolate per-asset failures
            failed.append({"id": asset["id"], "error": str(e)})
            log("  FAIL %s: %s" % (tag, e))

    report = {"converted": converted, "failed": failed, "skipped_hipoly": skipped,
              "n_converted": len(converted), "n_failed": len(failed), "n_skipped": len(skipped)}
    rpath = os.path.join(REPO, OUT_DIR, "convert_report.json")
    os.makedirs(os.path.dirname(rpath), exist_ok=True)
    with open(rpath, "w") as f:
        json.dump(report, f, indent=1)
    log("done: %d converted, %d skipped (hi-poly), %d failed -> %s" % (
        len(converted), len(skipped), len(failed), os.path.relpath(rpath, REPO)))


if __name__ == "__main__":
    main()
