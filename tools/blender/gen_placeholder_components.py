"""gen_placeholder_components.py — generate low-poly PRIMITIVE PLACEHOLDER GLBs for the 21 distinct
single_blade archetypes (9 blades + 7 guards + 5 handles). Throwaway art: real meshes replace these.

Run headless from the repo root (Blender 5.x):
    /snap/bin/blender --background --python tools/blender/gen_placeholder_components.py
To regenerate only selected components into a staging directory:
    /snap/bin/blender --background --python-exit-code 1 --python tools/blender/gen_placeholder_components.py -- --components head_hatchet head_boarding_axe --output-dir /tmp/weapon-preview

These exist so every archetype (a) loads, (b) is selectable in the Blacksmith editor, and (c) assembles
into a coherent sword in the preview. After running this, run register_weapon_components.py to write the
matching WeaponComponent .tres (which point mesh_path at these GLBs).

── ORIGIN / AXIS CONVENTION (discovered in FINDINGS_placeholder_glb.md, §1) ──────────────────────────
Unlike the messy `sb_*` set (centred-origin + per-part socket + fit_scale 0.5/0.8), these placeholders
bake ALL placement into geometry, so their .tres carry socket = IDENTITY and fit_scale = 1.0 and the
assembler stacks them at the origin as-is (WeaponAssembler builds a holder at comp.socket × fit_scale).

We author in BLENDER space with +Z as the assembly "up" axis; `export_yup=True` converts Blender-Z →
glTF/Godot-**Y** (and Blender-X → glTF-X width, Blender-Y → glTF-Z thickness), matching the existing
single_blade GLBs (sword_blade etc. measured: long axis = Godot +Y, width = X, thin = Z).

    Guard : centred at the origin (the blade/handle junction); cross-bar spans X; drop extends −Z.
    Blade : base at the junction (Z≈0); extends +Z to `length`; width = X, thickness = Y.
    Handle: top at the junction (Z≈0); extends −Z to `length`; pommel at the bottom.

Materials are named so the .tres dye material_maps resolve (FINDINGS §5):
    blade  → material "Steel"     (dye key "steel"; the "lightsteel" key simply no-ops)
    guard  → material "Material"  (dye key "material")
    handle → material "Material"  (dye key "material")

Export flags mirror split_weapons.py EXCEPT export_apply (see GLTF_EXPORT_FLAGS note).
"""
import argparse, math, os, sys

import bpy, bmesh

# ── Convention constants (tunable; set from FINDINGS §1) ──────────────────────────────────────────────
ASSEMBLY_UP_AXIS = "Z"        # Blender axis that becomes Godot +Y under export_yup=True
BLADE_BASE_AT_ORIGIN = True   # blade base sits at Z=0, extends +Z
HANDLE_TOP_AT_ORIGIN = True   # handle top sits at Z=0, extends −Z
UNIT_SCALE = 1.0              # placeholders authored at FINAL assembly metres → .tres fit_scale = 1.0

OUT = os.path.normpath(os.path.join(os.path.dirname(__file__), "..", "..",
                                    "ff27", "assets", "gear", "components"))

# split_weapons.py settings, but export_apply=True: we BAKE placement into geometry (object transforms
# are identity anyway), so applying modifiers/transforms is safe and keeps the baked coords authoritative.
GLTF_EXPORT_FLAGS = dict(
    export_format="GLB", export_apply=True, export_yup=True, export_animations=False,
    export_cameras=False, export_lights=False, export_extras=False, use_selection=True,
)

# ── Dimension tables (verbatim from the Phase 1F prompt) ──────────────────────────────────────────────
# Blade: long axis = blade; base at junction. cross 'flat' = single-edge box taper; 'diamond' = thrust
# point. curve = lateral tip offset along the cut (X) axis, applied as a progressive bend.
BLADES = [
    # id,            length, base_w, thick, tip_w, cross,     curve
    ("blade_cutlass",   0.60, 0.055, 0.012, 0.035, "flat",    0.06),
    ("blade_hanger",    0.62, 0.045, 0.011, 0.028, "flat",    0.00),
    ("blade_saber",     0.75, 0.040, 0.011, 0.022, "flat",    0.10),
    ("blade_backsword", 0.72, 0.040, 0.013, 0.024, "flat",    0.00),
    ("blade_broadsword",0.78, 0.060, 0.012, 0.030, "diamond", 0.00),
    ("blade_rapier",    0.85, 0.022, 0.012, 0.006, "diamond", 0.00),
    ("blade_smallsword",0.65, 0.018, 0.014, 0.005, "diamond", 0.00),
    ("blade_falchion",  0.58, 0.070, 0.013, 0.045, "flat",    0.05),
    ("blade_estoc",     0.80, 0.020, 0.018, 0.006, "diamond", 0.00),
]

# Guard: centred at origin; spans the cross (X) axis; drop = downward (−Z) bars toward the grip.
GUARDS = [
    # id,              type,           span, depth, drop
    ("guard_cross",      "bar",          0.18, 0.02, 0.00),
    ("guard_knuckle",    "bar+knuckle",  0.16, 0.02, 0.10),
    ("guard_shell",      "disc",         0.10, 0.06, 0.02),
    ("guard_swept",      "bar+arcs",     0.14, 0.05, 0.08),
    ("guard_cup",        "cup",          0.09, 0.07, 0.05),
    ("guard_basket",     "basket",       0.10, 0.07, 0.10),
    ("guard_naval_bowl", "bowl",         0.11, 0.07, 0.06),
]

# Handle: extends −Z from origin; tapered grip cylinder + pommel.
HANDLES = [
    # id,                length, grip_r, pommel,        pommel_size
    ("handle_wire",        0.11, 0.011, "small_sphere", 0.016),
    ("handle_leather",     0.12, 0.013, "sphere",       0.020),
    ("handle_rayskin",     0.12, 0.012, "disc",         0.022),
    ("handle_iron_pommel", 0.11, 0.014, "big_sphere",   0.028),
    ("handle_brass_bone",  0.12, 0.013, "faceted_box",  0.022),
]

GUARD_THIN = 0.018   # cross-bar thickness along Z (toward/away from blade)

# ── Phase 1L: new melee families ──────────────────────────────────────────────────────────────────────
# Same baked convention (Blender +Z = Godot +Y up; placement baked, .tres socket = IDENTITY, fit 1.0).
# INLINE parts (blades/ends) reuse build_blade (base at Z=0, +Z). HAFTS/POLES extend −Z from Z=0, so their
# head/end station is the top (Z=0). HEADS bake PERPENDICULAR at Z=0 (bit along +X). The assembler mirrors
# side2 (180° about up) + end2 (flip + drop to the pole butt) — those placements are NOT baked here.

# double_blade blades — scaled single_blade taper (id, length, base_w, thick, tip_w, cross, curve).
DOUBLE_BLADES = [
    ("blade_greatcutlass", 0.95, 0.075, 0.014, 0.045, "flat",    0.00),
    ("blade_zweihander",   1.15, 0.080, 0.014, 0.040, "diamond", 0.00),
    ("blade_warsaber2h",   1.05, 0.055, 0.013, 0.030, "flat",    0.12),
    ("blade_greatestoc",   1.20, 0.028, 0.018, 0.008, "diamond", 0.00),
    ("blade_executioner",  0.90, 0.095, 0.015, 0.060, "flat",    0.00),
]
# double_blade guards (wider spans than single_blade) — (id, type, span, depth, drop).
DOUBLE_GUARDS = [
    ("guard_2h_cross",       "bar",         0.24, 0.025, 0.00),
    ("guard_2h_sidering",    "bar+arcs",    0.22, 0.040, 0.06),
    ("guard_2h_parierhaken", "bar+knuckle", 0.26, 0.050, 0.10),
]
# double_blade handles (long grip + pommel) — (id, length, grip_r, pommel, pommel_size).
DOUBLE_HANDLES = [
    ("handle_2h_leather",      0.28, 0.014, "sphere",     0.024),
    ("handle_2h_ricasso",      0.30, 0.014, "disc",       0.022),
    ("handle_2h_heavy_pommel", 0.26, 0.015, "big_sphere", 0.036),
]
# Hafts (single_hafted) + long hafts (double_hafted) + poles (polearm): cylinder, top Z=0, −Z to length.
SHAFTS = [
    ("haft_short_ash",       0.45, 0.014),
    ("haft_short_iron_core", 0.45, 0.015),
    ("haft_long_ash",        1.30, 0.016),
    ("haft_long_oak",        1.30, 0.017),
    ("pole_ash",             1.80, 0.018),
    ("pole_oak",             1.80, 0.019),
]
# Shared HEADS — perpendicular at the haft tip (id, builder_kind, params).
HEADS = [
    ("head_hatchet",     "axe",  dict(bit_len=0.14, height=0.10, back="none")),
    ("head_boarding_axe","axe",  dict(bit_len=0.16, height=0.11, back="spike")),
    ("head_war_pick",    "pick", dict(spike_len=0.18)),
    ("head_mace",        "mace", dict(dia=0.09)),
    ("head_maul",        "maul", dict(sx=0.14, sy=0.11, sz=0.11)),
    ("head_morningstar", "star", dict(dia=0.10)),
]
# polearm END attachments — inline along +Z (point up); the assembler flips end2 to the butt.
ENDS = [
    ("end_spearhead",     "blade", dict(length=0.22, base_w=0.040, thick=0.018, tip_w=0.006, cross="diamond", curve=0.0)),
    ("end_glaive",        "blade", dict(length=0.30, base_w=0.050, thick=0.012, tip_w=0.020, cross="flat",    curve=0.0)),
    ("end_scythe",        "blade", dict(length=0.30, base_w=0.050, thick=0.012, tip_w=0.018, cross="inner",   curve=0.16)),
    ("end_poleaxe_blade", "blade", dict(length=0.18, base_w=0.060, thick=0.012, tip_w=0.030, cross="flat",    curve=0.0)),
    ("end_polehammer",    "poll",  dict()),
    ("end_spike_buttcap", "blade", dict(length=0.10, base_w=0.020, thick=0.015, tip_w=0.004, cross="diamond", curve=0.0)),
]

# ── Phase 2: ranged weapon families ────────────────────────────────────────────────────────────────────
# Same baked convention (Blender +Z = Godot +Y up; placement baked, .tres socket = IDENTITY, fit 1.0).
# The gun is authored like a sword (the hand-mount orients it in-game; NO assembler change):
#   barrel       = the long member, base at Z=0 extending +Z (like a blade/pole)            → "Steel"
#   gun grip     = the handle member, top at Z=0 extending −Z (like the melee handle)        → "Material"
#   sights       = a small shape baked ATOP the barrel (+Y = Godot +Z) toward the rear (low Z) → "Steel"
# Bow:
#   riser grip   = handle member, top Z=0 extending −Z                                        → "Material"
#   limbs        = a curved/bent stave, base Z=0 extending +Z, bowed along X                  → "Material"
#   string       = a very thin long cylinder along Z (spans the limb tips, centred)           → "White"
# Arrow:
#   head         = a small point/blade at the +Z tip (base at Z=0)                            → "Steel"
#   shaft        = a thin cylinder, top Z=0 extending −Z (mini-haft; reuses build_shaft)      → "Material"
#   fletching    = 3 thin vanes radiating around the shaft's rear (−Z) end                    → "Material"

# Barrels — the long member (id, builder_kind, params). r0→r1 cones flare the muzzle.
BARRELS = [
    ("barrel_flintlock",   "tube",   dict(length=0.26, radius=0.012)),                       # short pistol tube
    ("barrel_twin",        "twin",   dict(length=0.30, radius=0.011, sep=0.028)),            # two parallel tubes
    ("barrel_musket_std",  "tube",   dict(length=0.70, radius=0.012)),                       # long tube
    ("barrel_musket_long", "tube",   dict(length=0.92, radius=0.012)),                       # longer tube
    ("barrel_blunderbuss", "flared", dict(length=0.42, radius=0.014, flare_len=0.11, flare_r=0.032)),  # flared muzzle
    ("barrel_handcannon",  "tube",   dict(length=0.22, radius=0.024)),                       # short fat stub
    ("barrel_spy_long",    "tube",   dict(length=1.05, radius=0.009)),                       # very long thin tube
    ("barrel_flamespitter","flame",  dict(length=0.40, radius=0.016)),                       # nozzle + fuel tank
]
# Sights — baked atop the barrel (id, style).
SIGHTS = [
    ("sights_iron",     "iron"),       # small box + notch ears
    ("sights_glow",     "glow"),       # small post + glowing bead
    ("sights_spyglass", "spyglass"),   # a scope tube atop, longer
]
# Gun grips — pistol grip, top Z=0 extending −Z (id, params). Vary size light→heavy.
GUN_HANDLES = [
    ("handle_gun_light",  dict(length=0.13, width=0.026, depth=0.034, rake=0.012)),
    ("handle_gun_medium", dict(length=0.15, width=0.030, depth=0.038, rake=0.014)),
    ("handle_gun_heavy",  dict(length=0.17, width=0.034, depth=0.044, rake=0.016)),
]
# Bow riser grip — handle member, top Z=0 extending −Z (id, params).
BOW_RISERS = [
    ("handle_bow_yew", dict(length=0.34, width=0.030, depth=0.040)),
]
# Bow limbs — curved staves, base Z=0 extending +Z, bowed along X (id, params).
BOW_LIMBS = [
    ("limbs_yew",  dict(length=0.55, base_w=0.022, base_t=0.012, tip_w=0.010, tip_t=0.008, curve=0.10)),
    ("limbs_horn", dict(length=0.50, base_w=0.024, base_t=0.013, tip_w=0.012, tip_t=0.009, curve=0.17)),
]
# Bow strings — very thin long cylinders along Z, centred (id, params).
STRINGS = [
    ("string_hemp",  dict(length=1.20, radius=0.0016)),
    ("string_sinew", dict(length=1.14, radius=0.0013)),
]
# Arrow heads — small point/blade at the +Z tip (id, style).
ARROW_HEADS = [
    ("head_broadhead", "broadhead"),   # wide flat point
    ("head_bodkin",    "bodkin"),      # narrow spike
    ("head_blunt_tip", "blunt"),       # rounded nub
]
# Arrow shafts — thin mini-hafts, top Z=0 extending −Z (id, params); reuse build_shaft.
ARROW_SHAFTS = [
    ("shaft_ash",   dict(length=0.70, radius=0.0040)),
    ("shaft_birch", dict(length=0.68, radius=0.0038)),
]
# Fletching — 3 vanes at the rear (−Z) end (id, params).
FLETCHINGS = [
    ("fletching_goose", dict(z_rear=-0.64, vane_len=0.13, vane_h=0.014)),
    ("fletching_hawk",  dict(z_rear=-0.63, vane_len=0.15, vane_h=0.017)),
]


# ── Low-level primitive builders (return (verts, faces) lists; faces are index tuples) ────────────────

def _lerp(a, b, t):
    return a + (b - a) * t


def box(cx, cy, cz, sx, sy, sz):
    hx, hy, hz = sx * 0.5, sy * 0.5, sz * 0.5
    v = [(cx - hx, cy - hy, cz - hz), (cx + hx, cy - hy, cz - hz),
         (cx + hx, cy + hy, cz - hz), (cx - hx, cy + hy, cz - hz),
         (cx - hx, cy - hy, cz + hz), (cx + hx, cy - hy, cz + hz),
         (cx + hx, cy + hy, cz + hz), (cx - hx, cy + hy, cz + hz)]
    f = [(0, 1, 2, 3), (4, 5, 6, 7), (0, 4, 5, 1),
         (1, 5, 6, 2), (2, 6, 7, 3), (3, 7, 4, 0)]
    return v, f


def cyl(cx, cy, z0, z1, r0, r1, seg=16):
    """Cylinder/cone along Z from z0(radius r0) to z1(radius r1), capped both ends.
    seg defaults to 16 (was 8) so cones/cylinders/discs read smooth, not boxy."""
    v, f = [], []
    for i in range(seg):
        a = 2 * math.pi * i / seg
        v.append((cx + r0 * math.cos(a), cy + r0 * math.sin(a), z0))
    for i in range(seg):
        a = 2 * math.pi * i / seg
        v.append((cx + r1 * math.cos(a), cy + r1 * math.sin(a), z1))
    for i in range(seg):
        j = (i + 1) % seg
        f.append((i, j, seg + j, seg + i))
    v.append((cx, cy, z0)); b0 = len(v) - 1
    v.append((cx, cy, z1)); b1 = len(v) - 1
    for i in range(seg):
        j = (i + 1) % seg
        f.append((b0, j, i))
        f.append((b1, seg + i, seg + j))
    return v, f


def uv_sphere(cx, cy, cz, r, seg=12, rings=8):
    """UV sphere; seg/rings bumped (was 8×6) so pommels read round, not faceted."""
    v, f = [], []
    v.append((cx, cy, cz + r)); top = 0
    for ri in range(1, rings):
        phi = math.pi * ri / rings
        for si in range(seg):
            th = 2 * math.pi * si / seg
            v.append((cx + r * math.sin(phi) * math.cos(th),
                      cy + r * math.sin(phi) * math.sin(th),
                      cz + r * math.cos(phi)))
    v.append((cx, cy, cz - r)); bot = len(v) - 1
    for si in range(seg):
        f.append((top, 1 + (si + 1) % seg, 1 + si))
    for ri in range(rings - 2):
        a = 1 + ri * seg
        b = 1 + (ri + 1) * seg
        for si in range(seg):
            sj = (si + 1) % seg
            f.append((a + si, a + sj, b + sj, b + si))
    a = 1 + (rings - 2) * seg
    for si in range(seg):
        f.append((bot, a + si, a + (si + 1) % seg))
    return v, f


def _merge(parts):
    """Concatenate multiple (verts, faces) into one, offsetting indices."""
    verts, faces = [], []
    for v, f in parts:
        base = len(verts)
        verts.extend(v)
        faces.extend(tuple(i + base for i in face) for face in f)
    return verts, faces


# ── Per-class shape builders ──────────────────────────────────────────────────────────────────────────

# Blade cross-sections give a real cutting EDGE, not a flat slab. 'flat' (single-edged: cutlass/saber/
# hanger/backsword/falchion) becomes a WEDGE — a flat spine plus a sharp cutting edge tapering to a point.
# The blade centreline curves toward +X (cx = curve·t²), so +X is the CONCAVE (inner) side and −X is the
# CONVEX (outer) side. A saber/cutlass edge lives on the CONVEX side, so the sharp edge sits at −X and the
# flat spine at +X (putting the edge at +X gave a "backwards scythe": edge on the inward-curving side).
# 'diamond' (double-edged: broadsword/rapier/smallsword/estoc) stays a rhombus, sharp at BOTH ±X (the
# broadsword profile the design liked). A scythe uses the concave (+X) inside edge instead.
# All profiles taper to a point at the tip.
_PROFILE = {
    "flat":    [(-0.5, 0.0), (0.5, 0.5), (0.5, -0.5)],               # single-edge wedge (edge at −X, spine at +X)
    "diamond": [(0.5, 0.0), (0.0, 0.5), (-0.5, 0.0), (0.0, -0.5)],    # double-edge rhombus
    "inner":   [(0.5, 0.0), (-0.5, -0.5), (-0.5, 0.5)],               # scythe, edge at +X
}


def build_blade(length, base_w, thick, tip_w, cross, curve, segs=6):
    prof = _PROFILE[cross]
    n = len(prof)
    verts, faces = [], []
    for i in range(segs + 1):
        t = i / segs
        z = length * t
        w = _lerp(base_w, tip_w, t)
        cx = curve * (t * t)
        for (px, py) in prof:
            verts.append((cx + px * w, py * thick, z))
    for r in range(segs):
        a, b = r * n, (r + 1) * n
        for k in range(n):
            k2 = (k + 1) % n
            faces.append((a + k, a + k2, b + k2, b + k))
    faces.append(tuple(range(n - 1, -1, -1)))            # base cap
    apex = len(verts)
    verts.append((curve, 0.0, length + min(0.03, length * 0.06)))
    last = segs * n
    for k in range(n):
        faces.append((last + k, last + (k + 1) % n, apex))  # tip fan
    return verts, faces


def build_guard(gtype, span, depth, drop):
    parts = [box(0, 0, 0, span, depth, GUARD_THIN)]  # every guard has the central cross-bar
    half = span * 0.5
    if gtype == "bar":
        pass
    elif gtype == "bar+knuckle":
        # one bar dropping −Z from the +X end, then curving back toward centre (2 boxes).
        parts.append(box(+half * 0.9, 0, -drop * 0.5, 0.02, depth, drop))
        parts.append(box(+half * 0.45, 0, -drop * 0.92, span * 0.5, depth, 0.02))
    elif gtype == "bar+arcs":
        for sx in (+1, -1):
            parts.append(box(sx * half * 0.85, 0, -drop * 0.5, 0.018, depth, drop))
            parts.append(box(sx * half * 0.45, 0, -drop * 0.92, span * 0.45, depth, 0.018))
    elif gtype == "disc":
        parts.append(cyl(0, 0, -depth, +0.01, half, half))           # short puck of metal
    elif gtype in ("cup", "bowl"):
        # a shallow inverted bell: wide rim toward the grip (−Z), narrow neck at the blade.
        parts.append(cyl(0, 0, -drop, +0.01, half, half * 0.35))
        parts.append(cyl(0, 0, -drop - 0.012, -drop, half * 0.95, half * 0.6))  # rim lip
    elif gtype == "basket":
        parts.append(cyl(0, 0, -drop, +0.01, half, half * 0.4))
        for sx in (+1, -1):
            parts.append(box(sx * half * 0.8, 0, -drop * 0.55, 0.016, depth, drop))
    return _merge(parts)


def build_handle(length, grip_r, pommel, pommel_size):
    parts = [cyl(0, 0, 0.0, -length, grip_r * 1.05, grip_r * 0.85)]   # tapered grip, top at Z=0
    pz = -length
    if pommel in ("small_sphere", "sphere", "big_sphere"):
        parts.append(uv_sphere(0, 0, pz, pommel_size))
    elif pommel == "disc":
        parts.append(cyl(0, 0, pz - pommel_size * 0.3, pz + pommel_size * 0.3, pommel_size, pommel_size))
    elif pommel == "faceted_box":
        s = pommel_size * 1.4
        parts.append(box(0, 0, pz, s, s, s))
    return _merge(parts)


# ── Phase 1L builders ─────────────────────────────────────────────────────────────────────────────────

def build_shaft(length, radius):
    """A plain haft / pole: a cylinder along the long axis, top at Z=0 extending −Z to `length`."""
    return cyl(0, 0, 0.0, -length, radius, radius, seg=12)


def _tool_tip(x_base, x_tip, thick, height, bevel_start, pointed):
    """Flat-sided head profile ending in a vertical edge or single point at x_tip."""
    half_y, half_z = thick * 0.5, height * 0.5
    verts = [(x, y, z) for x in (x_base, _lerp(x_base, x_tip, bevel_start))
             for y, z in ((-half_y, -half_z), (half_y, -half_z),
                          (half_y, half_z), (-half_y, half_z))]
    faces = [(0, 3, 2, 1)]
    faces.extend((i, (i + 1) % 4, (i + 1) % 4 + 4, i + 4) for i in range(4))
    if pointed:
        verts.append((x_tip, 0.0, 0.0))
        faces.extend((i + 4, (i + 1) % 4 + 4, 8) for i in range(4))
    else:
        verts.extend(((x_tip, 0.0, -half_z), (x_tip, 0.0, half_z)))
        faces.extend(((4, 5, 8), (5, 6, 9, 8), (6, 7, 9), (7, 4, 8, 9)))
    return verts, faces


def build_axe_head(bit_len, height, back="none", eye=0.024, thick=0.020):
    """Perpendicular axe head at the haft tip (Z=0), with a cutting bevel on the +X edge."""
    parts = [box(0, 0, 0, eye * 2.0, 0.030, height * 0.55)]
    parts.append(_tool_tip(eye, eye + bit_len, thick, height, 0.65, pointed=False))
    if back == "spike":
        parts.append(_tool_tip(-eye, -eye - 0.080, thick * 0.9, 0.022, 0.35, pointed=True))
    elif back == "poll":
        parts.append(box(-eye - 0.025, 0, 0, 0.050, 0.040, 0.040))
    return _merge(parts)


def build_pick(spike_len, height=0.05):
    """War pick: a long tapered spike projecting +X and a blunt hammer poll on −X."""
    parts = [box(0, 0, 0, 0.050, 0.030, height)]
    parts.append(_tool_tip(0.025, 0.025 + spike_len, 0.025, 0.030, 0.30, pointed=True))
    parts.append(box(-0.040, 0, 0, 0.050, 0.035, 0.035))
    return _merge(parts)


def build_mace_head(dia):
    """Flanged head around the haft axis (Z): a short ball-ish cylinder + four radial flange fins."""
    r = dia * 0.5
    parts = [cyl(0, 0, -r, +r, r, r, seg=10)]
    for k in range(4):
        a = math.pi * 0.5 * k
        parts.append(box(math.cos(a) * r, math.sin(a) * r, 0, 0.020, 0.020, dia * 0.7))
    return _merge(parts)


def build_maul_head(sx, sy, sz):
    """Large symmetric hammer block crossing the haft, centred at the tip (Z=0)."""
    return box(0, 0, 0, sx, sy, sz)


def build_morningstar(dia, spikes=6):
    """A ball at the tip with a few low-poly box spikes radiating outward."""
    r = dia * 0.5
    parts = [uv_sphere(0, 0, 0, r, seg=8, rings=6)]
    dirs = [(r, 0, 0), (-r, 0, 0), (0, r, 0), (0, -r, 0), (0, 0, r), (0, 0, -r)]
    for (dx, dy, dz) in dirs[:spikes]:
        parts.append(box(dx * 1.4, dy * 1.4, dz * 1.4, 0.020, 0.020, 0.020))
    return _merge(parts)


def build_poll(size=0.08):
    """A hammer poll end block sitting on the pole tip (Z=0), extending +Z."""
    return box(0, 0, size * 0.5, size, size * 0.75, size)


# ── Phase 2 builders (ranged: guns, bows, arrows) ──────────────────────────────────────────────────────

def build_barrel_tube(length, radius, seg=12):
    """A single gun-barrel tube: a cylinder along Z, base at Z=0 extending +Z to `length`."""
    return cyl(0, 0, 0.0, length, radius, radius, seg=seg)


def build_barrel_twin(length, radius, sep, seg=10):
    """Two parallel short tubes, side-by-side along X (separation `sep`)."""
    return _merge([cyl(+sep * 0.5, 0, 0.0, length, radius, radius, seg=seg),
                   cyl(-sep * 0.5, 0, 0.0, length, radius, radius, seg=seg)])


def build_barrel_flared(length, radius, flare_len, flare_r, seg=12):
    """A tube with a FLARED (blunderbuss) muzzle: straight bore, then a cone widening to `flare_r`."""
    return _merge([cyl(0, 0, 0.0, length - flare_len, radius, radius, seg=seg),
                   cyl(0, 0, length - flare_len, length, radius, flare_r, seg=seg)])


def build_barrel_flamespitter(length, radius, seg=12):
    """A tapering nozzle with a flared mouth + a fuel reservoir 'tank' lump near the grip (Z≈0)."""
    parts = [cyl(0, 0, 0.05, length, radius, radius * 0.8, seg=seg)]                          # tapering nozzle
    parts.append(cyl(0, 0, length, length + 0.03, radius * 0.8, radius * 1.5, seg=seg))       # flared mouth
    parts.append(uv_sphere(0, -radius * 1.6, 0.05, radius * 2.2, seg=10, rings=6))            # tank under the breech
    return _merge(parts)


def build_sights(style, barrel_r=0.013):
    """A small sight baked ATOP a representative barrel (+Y = Godot +Z) near the rear (low Z)."""
    crown = barrel_r                                                                          # barrel top surface
    if style == "iron":
        base_sy = 0.006
        parts = [box(0, crown + base_sy * 0.5, 0.045, 0.024, base_sy, 0.012)]                 # rear base block
        post_h = 0.012
        for sx in (+1, -1):
            parts.append(box(sx * 0.009, crown + base_sy + post_h * 0.5, 0.045, 0.005, post_h, 0.010))  # notch ears
        return _merge(parts)
    if style == "glow":
        post_h = 0.012
        parts = [box(0, crown + post_h * 0.5, 0.05, 0.008, post_h, 0.010)]                    # post
        parts.append(uv_sphere(0, crown + post_h + 0.005, 0.05, 0.006, seg=8, rings=6))       # glowing bead
        return _merge(parts)
    # spyglass — a scope tube atop, longer, parallel to the barrel (axis along Z)
    tube_r = 0.013
    cy = crown + 0.006 + tube_r
    parts = [cyl(0, cy, 0.02, 0.22, tube_r, tube_r, seg=10)]                                  # scope tube atop
    mh = cy - crown
    for z in (0.05, 0.19):
        parts.append(box(0, crown + mh * 0.5, z, 0.010, mh, 0.012))                           # ring mounts to barrel
    return _merge(parts)


def build_gun_handle(length, width, depth, rake=0.012):
    """A pistol grip: a receiver/frame block at Z≈0, a two-segment grip raked along Y extending −Z,
    and a base floorplate. Top at Z=0 (mirrors the melee handle station)."""
    parts = [box(0, 0, 0.0, width * 1.2, depth * 1.3, 0.034)]                                       # receiver / frame
    parts.append(box(0, -rake * 0.5, -length * 0.30, width, depth, length * 0.62))                  # upper grip
    parts.append(box(0, -rake * 1.1, -length * 0.78, width * 0.95, depth * 0.95, length * 0.52))    # lower grip
    parts.append(box(0, -rake * 1.3, -length - 0.005, width * 1.15, depth * 1.15, 0.014))           # floorplate
    return _merge(parts)


def build_bow_riser(length, width, depth):
    """A bow riser/grip: a narrow central grip with wider limb-mount blocks at top (Z≈0) and bottom
    (Z≈−length), plus an arrow shelf jutting +X. Top at Z=0 extending −Z."""
    parts = [box(0, 0, -length * 0.5, width * 0.7, depth, length * 0.56)]                     # narrow grip
    parts.append(box(0, 0, -length * 0.08, width, depth * 1.1, length * 0.20))               # upper limb mount
    parts.append(box(0, 0, -length * 0.92, width, depth * 1.1, length * 0.20))               # lower limb mount
    parts.append(box(width * 0.6, 0, -length * 0.30, width * 0.5, depth * 0.6, length * 0.10))  # arrow shelf (+X)
    return _merge(parts)


def build_bow_limb(length, base_w, base_t, tip_w, tip_t, curve, segs=8):
    """A bow limb: a tapered rectangular stave, base at Z=0 extending +Z, bowed toward +X (curve·t²)."""
    verts, faces = [], []
    for i in range(segs + 1):
        t = i / segs
        z = length * t
        w = _lerp(base_w, tip_w, t)
        th = _lerp(base_t, tip_t, t)
        cx = curve * (t * t)
        hw, ht = w * 0.5, th * 0.5
        verts.append((cx - hw, -ht, z)); verts.append((cx + hw, -ht, z))
        verts.append((cx + hw, +ht, z)); verts.append((cx - hw, +ht, z))
    for r in range(segs):
        a, b = r * 4, (r + 1) * 4
        for k in range(4):
            k2 = (k + 1) % 4
            faces.append((a + k, a + k2, b + k2, b + k))
    faces.append((3, 2, 1, 0))                          # base cap
    last = segs * 4
    faces.append((last, last + 1, last + 2, last + 3))  # tip cap
    return verts, faces


def build_string(length, radius=0.0015, seg=6):
    """A bowstring: a very thin long cylinder along Z, centred at the origin (spans both limb tips)."""
    return cyl(0, 0, -length * 0.5, +length * 0.5, radius, radius, seg=seg)


def _fin(dx, dy, r_in, r_out, z0, z1, tt):
    """A thin radial fin (oriented box) pointing along unit dir (dx,dy): spans z0..z1, radius r_in..r_out,
    tangential half-thickness tt. Used to build fletching vanes around the shaft axis."""
    tx, ty = -dy, dx                                    # tangential unit (dir rotated 90° in XY)
    v = []
    for z in (z0, z1):
        for rr in (r_in, r_out):
            bx, by = dx * rr, dy * rr
            for s in (-1, +1):
                v.append((bx + tx * tt * s, by + ty * tt * s, z))
    f = [(0, 1, 3, 2), (4, 5, 7, 6), (0, 1, 5, 4), (2, 3, 7, 6), (0, 2, 6, 4), (1, 3, 7, 5)]
    return v, f


def build_fletching(z_rear, vane_len, vane_h, shaft_r=0.004, count=3, tt=0.0006):
    """`count` thin vanes radiating around the shaft near its rear (−Z) end, from z_rear forward."""
    parts = []
    for k in range(count):
        a = 2 * math.pi * k / count
        parts.append(_fin(math.cos(a), math.sin(a), shaft_r * 0.8, shaft_r + vane_h,
                          z_rear, z_rear + vane_len, tt))
    return _merge(parts)


def build_arrowhead(style):
    """A small arrow head at the +Z tip (base at Z=0): broadhead (wide flat point), bodkin (narrow
    spike), or blunt (rounded nub). Reuses build_blade for the two pointed kinds."""
    if style == "broadhead":
        return build_blade(0.060, 0.030, 0.0045, 0.0015, "diamond", 0.0, segs=3)
    if style == "bodkin":
        return build_blade(0.075, 0.009, 0.0090, 0.0008, "diamond", 0.0, segs=3)
    # blunt — a rounded nub: a short fat cylinder + a hemisphere-ish cap at the tip
    parts = [cyl(0, 0, 0.0, 0.030, 0.010, 0.011, seg=10)]
    parts.append(uv_sphere(0, 0, 0.030, 0.011, seg=10, rings=6))
    return _merge(parts)


# ── Blender mesh creation + export ────────────────────────────────────────────────────────────────────

def _export_component(comp_id, verts, faces, mat_name, out_dir, bevel=0.0):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    mesh = bpy.data.meshes.new(comp_id)
    mesh.from_pydata([tuple(c * UNIT_SCALE for c in v) for v in verts], [], list(faces))
    mesh.validate()
    obj = bpy.data.objects.new(comp_id, mesh)
    bpy.context.collection.objects.link(obj)
    mat = bpy.data.materials.new(mat_name)
    mat.diffuse_color = (0.6, 0.62, 0.66, 1.0)
    obj.data.materials.append(mat)
    bm = bmesh.new()
    bm.from_mesh(mesh)
    # Guards get a single-segment edge chamfer so the boxy edges read low-poly realistic.
    if bevel > 0.0:
        bmesh.ops.bevel(bm, geom=bm.edges[:] + bm.verts[:], offset=bevel, offset_type="OFFSET",
                        segments=1, profile=0.5, affect="EDGES", clamp_overlap=True)
    # Recalculate outward normals so no face is back-culled in Godot.
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm.to_mesh(mesh)
    bm.free()
    tris = sum(len(p.vertices) - 2 for p in mesh.polygons)
    bpy.ops.object.select_all(action="DESELECT")
    obj.select_set(True)
    bpy.context.view_layer.objects.active = obj
    out_path = os.path.join(out_dir, comp_id + ".glb")
    bpy.ops.export_scene.gltf(filepath=out_path, **GLTF_EXPORT_FLAGS)
    print("  OK   %-20s tris=%3d  mat=%s" % (comp_id, tris, mat_name))


def main():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--components", nargs="+", help="Only export these component IDs")
    parser.add_argument("--output-dir", default=OUT, help="Destination for the selected GLBs")
    args = parser.parse_args(sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else [])
    selected = set(args.components or [])
    groups = (BLADES, GUARDS, HANDLES, DOUBLE_BLADES, DOUBLE_GUARDS, DOUBLE_HANDLES, SHAFTS,
              HEADS, ENDS, BARRELS, SIGHTS, GUN_HANDLES, BOW_RISERS, BOW_LIMBS, STRINGS,
              ARROW_HEADS, ARROW_SHAFTS, FLETCHINGS)
    unknown = selected - {entry[0] for group in groups for entry in group}
    if unknown:
        parser.error("unknown component IDs: " + ", ".join(sorted(unknown)))
    os.makedirs(args.output_dir, exist_ok=True)
    exported = 0

    def _emit(comp_id, verts, faces, mat_name, bevel=0.0):
        nonlocal exported
        if not selected or comp_id in selected:
            _export_component(comp_id, verts, faces, mat_name, args.output_dir, bevel)
            exported += 1

    for cid, length, base_w, thick, tip_w, cross, curve in BLADES:
        v, f = build_blade(length, base_w, thick, tip_w, cross, curve)
        _emit(cid, v, f, "Steel")
    for cid, gtype, span, depth, drop in GUARDS:
        v, f = build_guard(gtype, span, depth, drop)
        # Bevel only the box-built guards (cross/knuckle/swept); the cone guards (shell/cup/bowl/basket)
        # already read smooth from the seg bump, and beveling a cone's rings explodes the tri count.
        bev = 0.003 if gtype in ("bar", "bar+knuckle", "bar+arcs") else 0.0
        _emit(cid, v, f, "Material", bevel=bev)
    for cid, length, grip_r, pommel, psize in HANDLES:
        v, f = build_handle(length, grip_r, pommel, psize)
        _emit(cid, v, f, "Material")

    # ── Phase 1L families ──────────────────────────────────────────────────────────────────
    for cid, length, base_w, thick, tip_w, cross, curve in DOUBLE_BLADES:
        v, f = build_blade(length, base_w, thick, tip_w, cross, curve)
        _emit(cid, v, f, "Steel")
    for cid, gtype, span, depth, drop in DOUBLE_GUARDS:
        v, f = build_guard(gtype, span, depth, drop)
        bev = 0.003 if gtype in ("bar", "bar+knuckle", "bar+arcs") else 0.0
        _emit(cid, v, f, "Material", bevel=bev)
    for cid, length, grip_r, pommel, psize in DOUBLE_HANDLES:
        v, f = build_handle(length, grip_r, pommel, psize)
        _emit(cid, v, f, "Material")
    for cid, length, radius in SHAFTS:
        v, f = build_shaft(length, radius)
        _emit(cid, v, f, "Material")
    for cid, kind, p in HEADS:
        if kind == "axe":    v, f = build_axe_head(**p)
        elif kind == "pick": v, f = build_pick(**p)
        elif kind == "mace": v, f = build_mace_head(**p)
        elif kind == "maul": v, f = build_maul_head(**p)
        else:                v, f = build_morningstar(**p)
        _emit(cid, v, f, "Steel")
    for cid, kind, p in ENDS:
        v, f = build_blade(**p) if kind == "blade" else build_poll(**p)
        _emit(cid, v, f, "Steel")

    # ── Phase 2: ranged weapon families ─────────────────────────────────────────────────────
    for cid, kind, p in BARRELS:
        if kind == "tube":     v, f = build_barrel_tube(**p)
        elif kind == "twin":   v, f = build_barrel_twin(**p)
        elif kind == "flared": v, f = build_barrel_flared(**p)
        else:                  v, f = build_barrel_flamespitter(**p)
        _emit(cid, v, f, "Steel")
    for cid, style in SIGHTS:
        v, f = build_sights(style)
        _emit(cid, v, f, "Steel")
    for cid, p in GUN_HANDLES:
        v, f = build_gun_handle(**p)
        _emit(cid, v, f, "Material")
    for cid, p in BOW_RISERS:
        v, f = build_bow_riser(**p)
        _emit(cid, v, f, "Material")
    for cid, p in BOW_LIMBS:
        v, f = build_bow_limb(**p)
        _emit(cid, v, f, "Material")
    for cid, p in STRINGS:
        v, f = build_string(**p)
        _emit(cid, v, f, "White")
    for cid, style in ARROW_HEADS:
        v, f = build_arrowhead(style)
        _emit(cid, v, f, "Steel")
    for cid, p in ARROW_SHAFTS:
        v, f = build_shaft(**p)
        _emit(cid, v, f, "Material")
    for cid, p in FLETCHINGS:
        v, f = build_fletching(**p)
        _emit(cid, v, f, "Material")

    print("DONE %d placeholders" % exported)


if __name__ == "__main__":
    main()
