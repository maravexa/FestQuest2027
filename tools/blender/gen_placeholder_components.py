"""gen_placeholder_components.py — generate low-poly PRIMITIVE PLACEHOLDER GLBs for the 21 distinct
single_blade archetypes (9 blades + 7 guards + 5 handles). Throwaway art: real meshes replace these.

Run headless from the repo root (Blender 5.x):
    /snap/bin/blender --background --python tools/blender/gen_placeholder_components.py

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
import bpy, bmesh, os, math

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
    ("end_scythe",        "blade", dict(length=0.30, base_w=0.050, thick=0.012, tip_w=0.018, cross="flat",    curve=0.16)),
    ("end_poleaxe_blade", "blade", dict(length=0.18, base_w=0.060, thick=0.012, tip_w=0.030, cross="flat",    curve=0.0)),
    ("end_polehammer",    "poll",  dict()),
    ("end_spike_buttcap", "blade", dict(length=0.10, base_w=0.020, thick=0.015, tip_w=0.004, cross="diamond", curve=0.0)),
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
# broadsword profile the design liked). Both also taper to a point at the tip.
_PROFILE = {
    "flat":    [(-0.5, 0.0), (0.5, 0.5), (0.5, -0.5)],               # single-edge wedge (edge at −X, spine at +X)
    "diamond": [(0.5, 0.0), (0.0, 0.5), (-0.5, 0.0), (0.0, -0.5)],    # double-edge rhombus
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


def build_axe_head(bit_len, height, back="none", eye=0.024, thick=0.020):
    """Perpendicular axe head at the haft tip (Z=0): a collar around the haft + a bit projecting +X (edge
    runs along the up/Z axis, thin in Y). Optional rear spike / hammer poll on −X."""
    parts = [box(0, 0, 0, eye * 2.0, 0.030, height * 0.55)]               # collar around the haft top
    parts.append(box(eye + bit_len * 0.5, 0, 0, bit_len, thick, height))  # the bit slab (+X)
    if back == "spike":
        parts.append(box(-eye - 0.040, 0, 0, 0.080, thick * 0.9, 0.022))  # rear spike (−X)
    elif back == "poll":
        parts.append(box(-eye - 0.025, 0, 0, 0.050, 0.040, 0.040))        # hammer poll (−X)
    return _merge(parts)


def build_pick(spike_len, height=0.05):
    """War pick: a long spike projecting +X plus a small hammer poll on −X (straight placeholder)."""
    parts = [box(0, 0, 0, 0.050, 0.030, height)]                          # collar
    parts.append(box(0.025 + spike_len * 0.5, 0, 0, spike_len, 0.025, 0.030))  # spike (+X)
    parts.append(box(-0.040, 0, 0, 0.050, 0.035, 0.035))                 # poll (−X)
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


# ── Blender mesh creation + export ────────────────────────────────────────────────────────────────────

def _emit(comp_id, verts, faces, mat_name, bevel=0.0):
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
    out_path = os.path.join(OUT, comp_id + ".glb")
    bpy.ops.export_scene.gltf(filepath=out_path, **GLTF_EXPORT_FLAGS)
    print("  OK   %-20s tris=%3d  mat=%s" % (comp_id, tris, mat_name))


def main():
    os.makedirs(OUT, exist_ok=True)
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

    n_new = len(DOUBLE_BLADES) + len(DOUBLE_GUARDS) + len(DOUBLE_HANDLES) + len(SHAFTS) + len(HEADS) + len(ENDS)
    print("DONE %d placeholders (%d single_blade + %d 1L)" \
          % (len(BLADES) + len(GUARDS) + len(HANDLES) + n_new, len(BLADES) + len(GUARDS) + len(HANDLES), n_new))


if __name__ == "__main__":
    main()
