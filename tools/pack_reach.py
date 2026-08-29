#!/usr/bin/env python3
"""Report the GDScript in a product's pack that NOTHING in that product can reach.

Why this exists. `export_filter="all_resources"` means a preset ships every script in the tree and
sheds weight only through `exclude_filter` denylists. That is fine while the excluded things are big
obvious asset directories, but it leaves the sibling mini-games' and the overworld's bytecode in
products that never run them — 2.1 MiB of the Icons TCG pack, measured. Cutting it needs an
ALLOWLIST, and an allowlist needs a defensible answer to "what is reachable".

This is that answer. It is deliberately a DIFFERENT question from tools/reach3d.py, which walks only
the edges GDScript resolves at PARSE time (preload + class_name) because that is what a disable_3d
template punishes. This walks EVERY edge that can pull a file in at run time as well:

    from a .gd    preload(...) / load(...) / any "res://..." string literal / any class_name token
    from a .tscn  ExtResource paths, script assignments, any "res://..." string
    from a .tres  the same

It therefore OVER-approximates reachability on purpose: a path mentioned in a comment or an unused
constant still counts as reached. Everything it reports as unreachable is unreachable under a very
generous reading, which is the only safe direction for a tool whose output would be fed to skip().

    Usage:  tools/pack_reach.py [project-root] [--product tcg|mini2d|mini3d|full] [--list]
                                [--why res://path/or/path.gd]

`--why` prints the shortest chain from a root to that file, which is the question that actually
matters once you know a tree is reachable: not "is it in", but "what drags it in".

Reads the roots out of project.godot, so a new autoload is picked up without editing this file.
"""
import os, re, sys, collections

ROOT = "."
PRODUCT = "tcg"
LIST = False
WHY = None
args = sys.argv[1:]
while args:
    a = args.pop(0)
    if a == "--product": PRODUCT = args.pop(0)
    elif a == "--list": LIST = True
    elif a == "--why": WHY = args.pop(0).replace("res://", "")
    else: ROOT = a
os.chdir(ROOT)

SKIP_DIRS = ("/.git", "/.godot", "./build", "./.git", "./.godot")
RES = re.compile(r'res://([A-Za-z0-9_\-./ ]+?\.(?:gd|tscn|tres|res|json|gdshader))')
CLASSREF = re.compile(r'\b([A-Z][A-Za-z0-9_]*)\b')


def strip_comments(txt):
    return "\n".join(l.split("#")[0] for l in txt.split("\n"))


# ---- index every file we care about -------------------------------------------------------------
text, class_of = {}, {}
for dirpath, dirs, files in os.walk("."):
    if any(dirpath.startswith(s) or s in dirpath for s in SKIP_DIRS):
        continue
    for fn in files:
        if not fn.endswith((".gd", ".tscn", ".tres")):
            continue
        p = os.path.join(dirpath, fn)[2:]
        try:
            text[p] = open(p, encoding="utf-8").read()
        except Exception:
            continue
        if fn.endswith(".gd"):
            m = re.search(r"^class_name\s+(\w+)", text[p], re.M)
            if m:
                class_of[m.group(1)] = p


PRELOAD = re.compile(r'preload\(\s*"res://([^"]+)"')


def edges(path, hard_only=False):
    """Every file `path` can pull in.

    HARD edges are the ones the engine resolves for you, with no way to opt out: preload(), a bare
    class_name reference (GDScript resolves those at PARSE time), and a scene's or resource's
    ExtResource list. If a hard-reached file is missing from the pack, whatever named it fails.

    SOFT edges are `res://...` path strings sitting in GDScript — i.e. a run-time load(). Those are
    the ones a BuildProfile predicate can gate, and therefore the only ones a product can exclude.
    PluginLoader._FIRST_PARTY_PLUGINS is the canonical example: five path strings, filtered by
    is_game_available() before any of them is loaded.
    """
    t = text[path]
    out = set()
    if path.endswith(".gd"):
        code = strip_comments(t)
        for m in PRELOAD.finditer(code):
            if m.group(1) in text:
                out.add(m.group(1))
        for name in set(CLASSREF.findall(code)):
            if name in class_of:
                out.add(class_of[name])
        if not hard_only:
            for m in RES.finditer(code):
                if m.group(1) in text:
                    out.add(m.group(1))
    else:
        # In a .tscn/.tres every res:// path IS an ExtResource — a hard dependency of the file.
        for m in RES.finditer(t):
            if m.group(1) in text:
                out.add(m.group(1))
    return out


# ---- roots ---------------------------------------------------------------------------------------
proj = open("project.godot", encoding="utf-8").read()
roots = set()
for line in proj.split("\n"):
    if '="*res://' in line:
        roots.add(line.split('="*res://')[1].rstrip('"'))
BOOT = {
    "tcg":    ["icons_tcg/scenes/tcg_main.tscn", "addons/icons_and_minions/icons_and_minions_entry.gd"],
    "mini2d": ["icons_mini/scenes/mini_main.tscn", "addons/icons_and_minions/icons_and_minions_entry.gd",
               "addons/icons_td/icons_td_entry.gd"],
    "mini3d": ["icons_mini/scenes/mini_main.tscn"],
    "full":   ["ff27/scenes/main_menu.tscn"],
}
for r in BOOT.get(PRODUCT, []):
    if r in text:
        roots.add(r)
if PRODUCT in ("mini3d", "full"):
    for entry in ("addons/icons_td/icons_td_entry.gd", "addons/empire_icon/empire_icon_entry.gd",
                  "addons/icon_arena/icon_arena_entry.gd", "addons/icon_brawl/icon_brawl_entry.gd",
                  "addons/icons_and_minions/icons_and_minions_entry.gd"):
        if entry in text:
            roots.add(entry)

missing = [r for r in roots if r not in text]
roots = {r for r in roots if r in text}

# ---- walk (breadth-first, so `came_from` yields SHORTEST chains for --why) --------------------------
def closure(hard_only):
    seen, queue, came = set(roots), collections.deque(roots), {}
    while queue:
        cur = queue.popleft()
        for nxt in edges(cur, hard_only):
            if nxt not in seen:
                seen.add(nxt)
                came[nxt] = cur
                queue.append(nxt)
    return seen, came

seen, came_from = closure(False)
hard_seen, _ = closure(True)

if WHY is not None:
    if WHY not in text:
        sys.exit("no such file in the tree: %s" % WHY)
    if WHY not in seen:
        print("%s is NOT reachable from the %s roots — it can be excluded." % (WHY, PRODUCT))
        sys.exit(0)
    chain, cur = [WHY], WHY
    while cur in came_from:
        cur = came_from[cur]
        chain.append(cur)
    print("shortest chain pulling in %s (%d hops):\n" % (WHY, len(chain) - 1))
    for i, step in enumerate(reversed(chain)):
        print("  %s%s%s" % ("  " * i, "└─ " if i else "ROOT ", step))
    sys.exit(0)

scripts = [p for p in text if p.endswith(".gd")]
unreached = sorted(p for p in scripts if p not in seen)

soft_only = sorted(p for p in scripts if p in seen and p not in hard_seen)

rows = collections.defaultdict(lambda: [0, 0, 0, 0])  # tree -> [unreach n, unreach B, soft n, soft B]
for p in unreached:
    r = rows[p.split("/")[0]]; r[0] += 1; r[1] += os.path.getsize(p)
for p in soft_only:
    r = rows[p.split("/")[0]]; r[2] += 1; r[3] += os.path.getsize(p)

print("product=%s  roots=%d%s" % (PRODUCT, len(roots), ("  (unresolved roots: %s)" % missing) if missing else ""))
print("%d of %d .gd files reachable at all; %d unreachable; %d reachable ONLY through a run-time load()\n"
      % (len(scripts) - len(unreached), len(scripts), len(unreached), len(soft_only)))
print("%-16s %19s %28s" % ("", "NEVER REACHED", "RUN-TIME load() ONLY"))
print("%-16s %7s %11s %9s %11s" % ("TREE", "files", "source KiB", "files", "source KiB"))
print("-" * 60)
for tree in sorted(rows, key=lambda t: -(rows[t][1] + rows[t][3])):
    n1, b1, n2, b2 = rows[tree]
    print("%-16s %7d %11.1f %9d %11.1f" % (tree, n1, b1 / 1024.0, n2, b2 / 1024.0))
t1 = sum(r[1] for r in rows.values()); t2 = sum(r[3] for r in rows.values())
print("%-16s %7d %11.1f %9d %11.1f" % ("TOTAL", len(unreached), t1 / 1024.0, len(soft_only), t2 / 1024.0))
print("\nNEVER REACHED is safe to exclude outright. RUN-TIME load() ONLY is excludable *if* the"
      "\npredicate guarding that load is false in this product — check each one before cutting."
      "\nSource bytes are NOT pack bytes: the pack ships compiled .gdc, roughly 0.6x source.")
if LIST:
    print("\n--- never reached ---")
    for p in unreached:
        print("  %8d  %s" % (os.path.getsize(p), p))
    print("\n--- run-time load() only ---")
    for p in soft_only:
        print("  %8d  %s" % (os.path.getsize(p), p))
