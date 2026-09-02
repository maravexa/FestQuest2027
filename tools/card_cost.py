#!/usr/bin/env python3
"""What one more card costs, and how many more the web build can take.

The Icons TCG web build is hosted on Cloudflare Pages, which refuses any single asset over 25 MiB
(docs/systems/build/web.md). `index.pck` is the file that grows with content, so "can we add a season" is a
question with a numeric answer — this computes it, from the real packs rather than from estimates.

It attributes pack bytes to individual cards three ways:

    card art    the imported .ctex on desktop; the re-encoded PortableCompressedTexture2D that
                addons/lowres_art emits on web
    card data   the customised CardDefinition .res (model_scene stripped)
    stub        the .tres.remap that points at it

and then projects. Art cost is measured from the SEASON BEING ADDED, not assumed from S25, because
a season with busier art costs more per image.

The web art quality point is READ FROM addons/lowres_art, not hardcoded, so retuning ART_RULES
retunes this projection with it.

    Usage:  tools/card_cost.py [--desktop <binary-or-pck>] [--web <pck>] [--add-season s26]

Defaults to the current build/ outputs. Requires Pillow for the projection (the measured columns
work without it).
"""
import collections
import glob
import io
import os
import re
import sys

K, M = 1024.0, 1048576.0
CEILING = 25 * 1024 * 1024  # Cloudflare Pages, per file, every plan

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import importlib.util
_spec = importlib.util.spec_from_file_location(
    "pck", os.path.join(os.path.dirname(os.path.abspath(__file__)), "pck_contents.py"))
_pck = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(_pck)

DESKTOP = "build/iconstcg/IconsTCG_0.5.3-Alpha.x86_64"
WEB = "build/iconstcg_web_dist/v/0.5.3-Alpha/index.pck"
ADD = "s26"
args = sys.argv[1:]
while args:
    a = args.pop(0)
    if a == "--desktop": DESKTOP = args.pop(0)
    elif a == "--web": WEB = args.pop(0)
    elif a == "--add-season": ADD = args.pop(0)
    else: sys.exit("unknown argument: " + a)

EXPORTED = re.compile(r"^\.godot/exported/\d+/export-[0-9a-f]{32}-(.+)\.res$")


def ids(pattern, cut):
    return {os.path.basename(p)[:-cut] for p in glob.glob(pattern, recursive=True)}


def imported_bytes(png, pack):
    """Pack bytes of the .ctex a source image imported to. The .import names it twice (`path=` and
    `dest_files=`); the set() is what stops that being counted twice."""
    imp = png + ".import"
    if not os.path.exists(imp):
        return 0
    ctex = set(re.findall(r'res://([^"\']+\.ctex)', open(imp, encoding="utf-8").read()))
    return sum(pack.get(c, 0) for c in ctex)


def measure(pack_path, art_ids, card_ids, art_pngs):
    """(card art bytes, card data bytes, remap-stub bytes) for one pack."""
    pack = dict(_pck.read_pck(pack_path))
    by_base = collections.defaultdict(list)
    for p, s in pack.items():
        mm = EXPORTED.match(p)
        if mm:
            by_base[mm.group(1)].append(s)
    art = data = 0
    for base in art_ids | card_ids:
        sizes = sorted(by_base.get(base, []), reverse=True)
        is_art, is_card = base in art_ids, base in card_ids
        if is_art and is_card:
            # Art and CardDefinition share a basename. Two entries means the art was re-encoded
            # (web) and the larger one is it; one entry means it was not (desktop), so it is data.
            if len(sizes) >= 2: art += sizes[0]; data += sizes[1]
            elif sizes: data += sizes[0]
        elif is_art and sizes: art += sizes[0]
        elif is_card and sizes: data += sizes[0]
    art += sum(imported_bytes(p, pack) for p in art_pngs)   # desktop keeps art as an imported .ctex
    stub = sum(s for p, s in pack.items()
               if p.startswith("shared/data/cards/") and p.endswith(".remap"))
    return art, data, stub, sum(pack.values()), os.path.getsize(pack_path)


art_pngs = sorted(glob.glob("assets/card_art/s25/*.png"))
art_ids = ids("assets/card_art/s25/*.png", 4)
card_ids = ids("shared/data/cards/s25/**/*.tres", 5)
n_cards, n_art = len(card_ids), len(art_ids)

d_art, d_data, d_stub, d_total, _ = measure(DESKTOP, art_ids, card_ids, art_pngs)
w_art, w_data, w_stub, w_total, w_file = measure(WEB, art_ids, card_ids, art_pngs)

print("Season 25 as shipped: %d cards, %d card-art images\n" % (n_cards, n_art))
print("%-30s %13s %13s" % ("", "DESKTOP", "WEB"))
print("-" * 58)
print("%-30s %9.2f MiB %9.2f MiB" % ("card art, total", d_art / M, w_art / M))
print("%-30s %9.1f KiB %9.1f KiB" % ("  per art image", d_art / n_art / K, w_art / n_art / K))
print("%-30s %9.1f KiB %9.1f KiB" % ("card data (.res)", d_data / K, w_data / K))
print("%-30s %9.2f KiB %9.2f KiB" % ("  per card", d_data / n_cards / K, w_data / n_cards / K))
print("%-30s %9.2f KiB %9.2f KiB" % ("  + .remap stub per card", d_stub / n_cards / K, w_stub / n_cards / K))
print()
print("MARGINAL COST OF ONE MORE CARD")
print("  data only, no art yet        %8.2f KiB   %8.2f KiB"
      % ((d_data + d_stub) / n_cards / K, (w_data + w_stub) / n_cards / K))
print("  data + its art image         %8.1f KiB   %8.1f KiB"
      % ((d_data + d_stub) / n_cards / K + d_art / n_art / K,
         (w_data + w_stub) / n_cards / K + w_art / n_art / K))
print("\nweb index.pck %.2f MiB of the 25.00 MiB ceiling — %.2f MiB spare"
      % (w_file / M, (CEILING - w_file) / M))

# ---- projection -------------------------------------------------------------------------------
try:
    from PIL import Image
except ImportError:
    sys.exit("\n(install Pillow for the growth projection)")

new_art = sorted(glob.glob("assets/card_art/%s/*.png" % ADD))
if not new_art:
    sys.exit("\nno art under assets/card_art/%s — nothing to project from" % ADD)


def shipped_art_rule():
    """The (max_width, webp quality 0-100) addons/lowres_art actually emits, read from the plugin so
    this projection cannot drift out of step with the build it is projecting."""
    src = open("addons/lowres_art/lowres_art_export_plugin.gd", encoding="utf-8").read()
    mm = re.search(r'"res://assets/card_art/":\s*\{"max_width":\s*(\d+),\s*"quality":\s*([\d.]+)\}', src)
    if not mm:
        sys.exit("could not read ART_RULES from addons/lowres_art/lowres_art_export_plugin.gd")
    return int(mm.group(1)), int(round(float(mm.group(2)) * 100))


def avg_encoded(files, width, quality):
    total = 0
    for f in files:
        im = Image.open(f).convert("RGB")
        if im.width > width:
            im = im.resize((width, round(im.height * width / im.width)), Image.LANCZOS)
        buf = io.BytesIO(); im.save(buf, "WEBP", quality=quality, method=4); total += buf.tell()
    return total / len(files)


WIDTH, QUALITY = shipped_art_rule()
A_D = avg_encoded(new_art, 768, 90)                    # desktop import settings
A_W = avg_encoded(new_art, WIDTH, QUALITY)             # whatever addons/lowres_art ships today
A_W_TIGHT = avg_encoded(new_art, WIDTH - 64, QUALITY - 5)   # one step tighter, for comparison
DATA_D = (d_data + d_stub) / n_cards
DATA_W = (w_data + w_stub) / n_cards
n_new = len(glob.glob("shared/data/cards/%s/**/*.tres" % ADD, recursive=True))

print("\n%s art measured from its own %d images: desktop 768/q90 %.1f KiB, web %d/q%d %.1f KiB"
      " (%.1f KiB one step tighter at %d/q%d)"
      % (ADD.upper(), len(new_art), A_D / K, WIDTH, QUALITY, A_W / K, A_W_TIGHT / K, WIDTH - 64, QUALITY - 5))
print("\n%-40s %11s %11s %11s" % ("SCENARIO", "desktop", "web pck", "headroom"))
print("-" * 78)


def row(label, cards, art, art_cost):
    d = d_total + cards * DATA_D + art * A_D
    w = w_file + cards * DATA_W + art * art_cost
    print("%-40s %8.2f MiB %8.2f MiB %7.2f MiB%s"
          % (label, d / M, w / M, (CEILING - w) / M, "   OVER" if w > CEILING else ""))


row("today", 0, 0, A_W)
row("+ %s as it stands (%d cards, %d art)" % (ADD.upper(), n_new, len(new_art)), n_new, len(new_art), A_W)
for n in (50, 100, 200, 251):
    row("+ %d fully-arted cards" % n, n, n, A_W)
row("+ 251 fully-arted, art at %dpx q%.2f" % (WIDTH - 64, (QUALITY - 5) / 100.0), 251, 251, A_W_TIGHT)
print("\nroom for %d more fully-arted cards at today's %dpx q%.2f; %d at %dpx q%.2f"
      % ((CEILING - w_file) / (DATA_W + A_W), WIDTH, QUALITY / 100.0,
         (CEILING - w_file) / (DATA_W + A_W_TIGHT), WIDTH - 64, (QUALITY - 5) / 100.0))
