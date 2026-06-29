#!/usr/bin/env python3
"""register_weapon_components.py — write the WeaponComponent + WeaponBlueprint .tres for the Blacksmith.

Pure Python (no Blender). Run after tools/blender/split_weapons.py has produced the component GLBs:
    python3 tools/blender/register_weapon_components.py

Emits, under res://shared/data/weapons/:
  * components/<id>.tres  — one per component VARIETY. Varieties of the same geometry share a mesh_path
                            and differ only in material_maps (the ClothingDyer dye preset, keyed by the
                            imported material name: darkwood/lightwood/steel/lightsteel/darksteel/white,
                            or "grip" for the procedural grip sleeve) and fit_scale.
  * blueprints/<id>.tres  — the default reassembled weapons (sword/axe/spear/hammer/bow), immediately
                            equippable and the disassembly targets in BlacksmithDatabase.

Idempotent: overwrites the same files. Mirrors the .tres written by tools/blender/wardrobe_register.py.

Tuple layout per COMPONENTS entry (positional):
  (id, display_name, class, families, mesh_glb_basename_or_None, procedural, fit_scale, material_maps
   [, socket]  — 3-tuple (tx,ty,tz) or 12-tuple (basis9+origin3); omit for IDENTITY
   [, stats])  — dict with any subset of the 11 stat keys; absent keys default to 0.
               Stats for guards/handles: offense/defense/speed/reach/durability/crit/weight/balance only.
               Stats for blades: all 11 (slash_pct+pierce_pct+chop_pct must sum to 100).
               Dye varieties of the same geometry share IDENTICAL stats (same tuple, different maps).

Schema version written to .tres: 2 (WeaponComponent.SCHEMA_VERSION bumped in Phase 1A).
"""
import os

REPO = os.path.normpath(os.path.join(os.path.dirname(__file__), "..", ".."))
COMP_DIR = os.path.join(REPO, "shared", "data", "weapons", "components")
BP_DIR = os.path.join(REPO, "shared", "data", "weapons", "blueprints")
GLB = "res://ff27/assets/gear/components/%s.glb"

# ── Dye presets (ClothingDyer material_maps, keyed by lower-cased imported material name) ────────────
IRON = {"surfaces": {
	"darkwood": {"albedo": "#54585fff", "metallic": 0.9, "roughness": 0.45},
	"lightwood": {"albedo": "#8b919bff", "metallic": 0.9, "roughness": 0.40},
}}
GOLD = {"surfaces": {
	"steel": {"albedo": "#d9a528ff", "metallic": 1.0, "roughness": 0.30},
	"lightsteel": {"albedo": "#f2cf5bff", "metallic": 1.0, "roughness": 0.25},
}}
CUTLAS = {"surfaces": {
	"darksteel": {"albedo": "#b8772eff", "metallic": 1.0, "roughness": 0.35},
}}
STRING_IMPERIAL = {"surfaces": {
	"white": {"albedo": "#c9a23aff", "metallic": 0.6, "roughness": 0.5},
}}
GRIP_LEATHER = {"surfaces": {
	"grip": {"albedo": "#6e4423ff", "metallic": 0.0, "roughness": 0.85},
}}
GRIP_SHADOW = {"surfaces": {
	"grip": {"albedo": "#141419ff", "metallic": 0.2, "roughness": 0.6,
			"emission": "#4a37a0", "emission_energy": 1.6},
}}

MELEE = ["axe", "spear", "hammer", "bow", "single_blade"]  # `sword` retired 2026-06-28 (see below)

# ── Stat helpers ─────────────────────────────────────────────────────────────────────────────────────
# All 11 stat axes with their defaults (0).
_STAT_KEYS = ["offense", "defense", "speed", "reach", "durability", "crit",
              "weight", "balance", "slash_pct", "pierce_pct", "chop_pct"]


def _stats(**kwargs):
    """Build a stat dict; only supply non-zero values. slash+pierce+chop must sum to 100 for blades."""
    return kwargs


# ── Single-blade geometry stat tables ────────────────────────────────────────────────────────────────
# Stats are PER GEOMETRY. Dye varieties (tint) of the same geometry carry identical stats.
#
# Blade geometry → closest archetype from the Phase 1 spec table.
# Existing geometry   Mapped spec row      Rationale
# sb_blade_sword   →  blade_cutlass        Curved, chop-dominant single-edge (chop=40)
# sb_blade_dagger  →  blade_falchion       Short heavy chopper (chop=60), stubby profile
# sb_blade_knife   →  blade_hanger         Short light cutter (chop=25), narrow
#
# Guard geometry → closest archetype from the spec guard table.
# sb_guard_basic   →  guard_cross          Simple cross-guard (lowest defence)
# sb_guard_cutlass →  guard_knuckle        Knuckle-bow (mid defence, slight speed)
# sb_guard_wide    →  guard_shell          Shell guard (higher defence, heavier)
#
# Handle geometry → handle_leather (one geometry available; leather grip stats are most generic).

SB_BLADE_STATS = {
    # geometry_key: stats dict (all tints share these)
    "sword":  _stats(offense=28, speed=-8,  reach=10, durability=22, weight=18,
                     slash_pct=55, pierce_pct=5,  chop_pct=40),
    "dagger": _stats(offense=36, speed=-16, reach=12, durability=22, weight=26,
                     slash_pct=35, pierce_pct=5,  chop_pct=60),
    "knife":  _stats(offense=22, speed=-4,  reach=12, durability=18, weight=12,
                     slash_pct=65, pierce_pct=10, chop_pct=25),
}

SB_GUARD_STATS = {
    # geometry_key: stats dict
    "basic":   _stats(defense=4,  speed=6,  durability=6,  weight=4),
    "cutlass": _stats(defense=12, speed=2,  durability=10, weight=7),
    "wide":    _stats(defense=16, speed=0,  durability=12, weight=10),
}

# One handle geometry; maps to handle_leather.
SB_HANDLE_STATS = _stats(speed=4, durability=12, crit=2, weight=6, balance=10)

# component: (id, display_name, class, families, mesh_glb_basename_or_None, procedural, fit_scale, material_maps)
COMPONENTS = []


def _handle(family, mesh):
    COMPONENTS.append((f"{family}_handle_wood", "Wooden Handle", "handle", [family], mesh, "", 1.0, {}))
    COMPONENTS.append((f"{family}_handle_iron", "Iron Handle", "handle", [family], mesh, "", 1.0, IRON))


def _striker(family, cls, mesh, label):
    COMPONENTS.append((f"{family}_{cls}_iron", f"Iron {label}", cls, [family], mesh, "", 1.0, {}))
    COMPONENTS.append((f"{family}_{cls}_gold", f"Gold {label}", cls, [family], mesh, "", 1.0, GOLD))


# Handles (each melee family + bow has its own handle/shaft geometry). The legacy `sword` type was retired
# 2026-06-28 (single_blade is the canonical one-handed type) — its handle/guard/blade components are no
# longer authored here. The sword_blade.glb is kept (reused by the sb_blade_sword_* set).
_handle("axe", "axe_handle")
_handle("spear", "spear_handle")
_handle("hammer", "hammer_handle")

# ── Single-Blade set (its own weapon type "single_blade", family ["single_blade"]) ───────────────────
# Hand-authored, CENTRED-origin parts (handle + basic/cutlas/wide guards, fit_scale 0.5 — the source art
# is ~2× too big) plus dagger/knife/sword blades seated onto the guard via per-blade sockets. EVERY part
# comes in four surface tints: wood (brown), iron (grey), gold, obsidian (shiny black). Handle/guards
# carry one material ("Material.002" → ClothingDyer key "material"); blades carry Steel + LightSteel — so
# `_sb_maps` applies the same finish to whichever surface keys that mesh exposes.
# ids: sb_handle_<tint>, sb_guard_<style>_<tint>, sb_blade_<style>_<tint> (style = basic/cutlas/wide for
# guards, sword/dagger/knife for blades). Tune socket/fit_scale per part with the editor's nudge tool.
SB_FINISHES = {
    "wood":     ("Wood",     {"albedo": "#6e4423ff", "metallic": 0.0, "roughness": 0.80}),
    "iron":     ("Iron",     {"albedo": "#888d94ff", "metallic": 1.0, "roughness": 0.40}),
    "gold":     ("Gold",     {"albedo": "#d9a528ff", "metallic": 1.0, "roughness": 0.30}),
    "obsidian": ("Obsidian", {"albedo": "#0a0a0eff", "metallic": 0.5, "roughness": 0.10}),  # shiny black
}


def _sb_maps(keys, finish):
    return {"surfaces": {k: dict(finish) for k in keys}}


SB_FIN_ORDER = ["wood", "iron", "gold", "obsidian"]

# Handle (one centred-origin geometry). All tints share SB_HANDLE_STATS.
for _t in SB_FIN_ORDER:
    _lbl, _fin = SB_FINISHES[_t]
    COMPONENTS.append(("sb_handle_%s" % _t, "%s Handle (1)" % _lbl, "handle", ["single_blade"],
        "handle_single_blade", "", 0.5, _sb_maps(["material"], _fin), None, SB_HANDLE_STATS))

# Guards: basic / cutlass / wide. All tints within each guard geometry share the same guard stats.
for _style, _slabel, _mesh in [("basic", "Basic", "guard_basic"), ("cutlass", "Cutlass", "guard_cutlas"),
        ("wide", "Wide", "guard_wide")]:
    _gstats = SB_GUARD_STATS[_style]
    for _t in SB_FIN_ORDER:
        _lbl, _fin = SB_FINISHES[_t]
        COMPONENTS.append(("sb_guard_%s_%s" % (_style, _t), "%s %s Guard" % (_lbl, _slabel), "guard",
            ["single_blade"], _mesh, "", 0.5, _sb_maps(["material"], _fin), None, _gstats))

# Blades: sword / dagger / knife, seated onto the guard. The guard tops out at ~0.38 in the assembly
# (authored 0.76 × the 0.5 guard scale), so the socket Y drops the blade base to ~0.30, clipping ~0.08
# INTO the guard so they read as one piece. fit_scale 0.8 keeps each blade's natural length. The dagger
# mesh is authored point-DOWN, so its socket is a 180° X flip (basis 1,0,0, 0,-1,0, 0,0,-1) + reseat.
# socket = 3-tuple (translate) OR 12-tuple (basis9 + origin3). Fine-tune in-editor with the nudge tool.
for _style, _slabel, _mesh, _sock in [
        ("sword",  "Sword",  "sword_blade",  (0.0, -0.054, 0.0)),
        ("dagger", "Dagger", "dagger_blade", (1, 0, 0, 0, -1, 0, 0, 0, -1, 0.0, 0.90, 0.0)),
        ("knife",  "Knife",  "knife_blade",  (0.0, -0.513, 0.0))]:
    _bstats = SB_BLADE_STATS[_style]
    for _t in SB_FIN_ORDER:
        _lbl, _fin = SB_FINISHES[_t]
        COMPONENTS.append(("sb_blade_%s_%s" % (_style, _t), "%s %s Blade" % (_lbl, _slabel), "blade",
            ["single_blade"], _mesh, "", 0.8, _sb_maps(["steel", "lightsteel"], _fin), _sock, _bstats))

# ── Phase 1F: 21 distinct single_blade ARCHETYPES (placeholder primitive GLBs) ────────────────────────
# Geometry authored by tools/blender/gen_placeholder_components.py at FINAL assembly scale with placement
# BAKED into the mesh → socket = IDENTITY (None) + fit_scale = 1.0 (unlike the sb_* set's per-part socket
# + fit_scale 0.5/0.8). One GLB per id (no tints this phase). These COEXIST with the sb_* geometries; the
# real-art pass reconciles the overlap. Default single tint + PLACEHOLDER stats (real balance pass later);
# blade slash/pierce/chop sum to 100 per the authoring rule.
PH = "single_blade"
PH_BLADE_MAPS = _sb_maps(["steel", "lightsteel"], SB_FINISHES["iron"][1])
PH_GUARD_MAPS = _sb_maps(["material"], SB_FINISHES["iron"][1])
PH_HANDLE_MAPS = _sb_maps(["material"], SB_FINISHES["wood"][1])


def _ph_blade_stats(length, base_w, cross, curve):
    if cross == "diamond":
        s, p, c = 20, 75, 5            # thrust profile
    elif curve > 0.02:
        s, p, c = 50, 5, 45            # curved cutter
    else:
        s, p, c = 62, 8, 30            # straight cutter
    return _stats(offense=int(round(length * 30)), reach=int(round(length * 14)),
                  durability=14, weight=int(round(base_w * 260)),
                  slash_pct=s, pierce_pct=p, chop_pct=c)


# id, display, length, base_w, cross, curve  (full geometry dims live in gen_placeholder_components.py)
PH_BLADES = [
    ("blade_cutlass", "Cutlass Blade", 0.60, 0.055, "flat", 0.06),
    ("blade_hanger", "Hanger Blade", 0.62, 0.045, "flat", 0.00),
    ("blade_saber", "Saber Blade", 0.75, 0.040, "flat", 0.10),
    ("blade_backsword", "Backsword Blade", 0.72, 0.040, "flat", 0.00),
    ("blade_broadsword", "Broadsword Blade", 0.78, 0.060, "diamond", 0.00),
    ("blade_rapier", "Rapier Blade", 0.85, 0.022, "diamond", 0.00),
    ("blade_smallsword", "Smallsword Blade", 0.65, 0.018, "diamond", 0.00),
    ("blade_falchion", "Falchion Blade", 0.58, 0.070, "flat", 0.05),
    ("blade_estoc", "Estoc Blade", 0.80, 0.020, "diamond", 0.00),
]
for _id, _name, _len, _bw, _cross, _curve in PH_BLADES:
    COMPONENTS.append((_id, _name, "blade", [PH], _id, "", 1.0, PH_BLADE_MAPS, None,
        _ph_blade_stats(_len, _bw, _cross, _curve)))

PH_GUARD_STATS = _stats(defense=8, durability=8, weight=5)
PH_GUARDS = [
    ("guard_cross", "Cross Guard"), ("guard_knuckle", "Knuckle Guard"),
    ("guard_shell", "Shell Guard"), ("guard_swept", "Swept Hilt"),
    ("guard_cup", "Cup Guard"), ("guard_basket", "Basket Hilt"),
    ("guard_naval_bowl", "Naval Bowl Guard"),
]
for _id, _name in PH_GUARDS:
    COMPONENTS.append((_id, _name, "guard", [PH], _id, "", 1.0, PH_GUARD_MAPS, None, PH_GUARD_STATS))

PH_HANDLE_STATS = _stats(speed=4, durability=10, crit=2, balance=8, weight=5)
PH_HANDLES = [
    ("handle_wire", "Wire-Wrapped Handle"), ("handle_leather", "Leather Handle"),
    ("handle_rayskin", "Rayskin Handle"), ("handle_iron_pommel", "Iron-Pommel Handle"),
    ("handle_brass_bone", "Brass & Bone Handle"),
]
for _id, _name in PH_HANDLES:
    COMPONENTS.append((_id, _name, "handle", [PH], _id, "", 1.0, PH_HANDLE_MAPS, None, PH_HANDLE_STATS))

# Axe / spear / hammer heads.
_striker("axe", "head", "axe_head", "Axe Head")
_striker("spear", "head", "spear_head", "Spearhead")
_striker("hammer", "head", "hammer_head", "Hammerhead")

# Bow (scale varieties of one bow mesh).
COMPONENTS.append(("bow_short", "Short Bow", "bow", ["bow"], "bow", "", 0.8, {}))
COMPONENTS.append(("bow_hunting", "Hunting Bow", "bow", ["bow"], "bow", "", 1.0, {}))

# Bowstring.
COMPONENTS.append(("bowstring_hunter", "Hunter String", "string", ["bow"], "bowstring", "", 1.0, {}))
COMPONENTS.append(("bowstring_imperial", "Imperial String", "string", ["bow"], "bowstring", "", 1.0, STRING_IMPERIAL))

# Grip (procedural sleeve, universal optional).
COMPONENTS.append(("grip_leather", "Leather Grip", "grip", MELEE, None, "grip_sleeve", 1.0, GRIP_LEATHER))
COMPONENTS.append(("grip_shadow", "Shadow Grip", "grip", MELEE, None, "grip_sleeve", 1.0, GRIP_SHADOW))

# blueprint: (id, display_name, type, slot, components{class:component_id}, model_height)
SLOT_WEAPON = 0
SLOT_TWO_HANDED = 10
BLUEPRINTS = [
    ("bp_sword_basic", "Iron Sword", "single_blade", SLOT_WEAPON,
        {"handle": "sb_handle_wood", "guard": "sb_guard_basic_iron", "blade": "sb_blade_sword_iron"}, 0.8),
    ("bp_axe_basic", "Iron Axe", "axe", SLOT_WEAPON,
        {"handle": "axe_handle_wood", "head": "axe_head_iron"}, 0.55),
    ("bp_spear_basic", "Iron Spear", "spear", SLOT_TWO_HANDED,
        {"handle": "spear_handle_wood", "head": "spear_head_iron"}, 1.8),
    ("bp_hammer_basic", "Iron Hammer", "hammer", SLOT_TWO_HANDED,
        {"handle": "hammer_handle_wood", "head": "hammer_head_iron"}, 1.25),
    ("bp_bow_basic", "Hunting Bow", "bow", SLOT_WEAPON,
        {"bow": "bow_hunting", "string": "bowstring_hunter"}, 0.9),
    ("bp_single_blade_basic", "Single-Blade Sword", "single_blade", SLOT_WEAPON,
        {"handle": "sb_handle_iron", "guard": "sb_guard_basic_iron", "blade": "sb_blade_sword_iron"}, 0.8),
]


# ── Godot variant serialisation ─────────────────────────────────────────────────────────────────────

def gd_value(v):
    if isinstance(v, bool):
        return "true" if v else "false"
    if isinstance(v, float):
        return repr(v)
    if isinstance(v, int):
        return str(v)
    if isinstance(v, str):
        return '"%s"' % v
    if isinstance(v, dict):
        if not v:
            return "{}"
        items = ",\n".join('%s: %s' % (gd_value(k), gd_value(val)) for k, val in v.items())
        return "{\n%s\n}" % items
    raise TypeError("unhandled value %r" % v)


def sn_array(names):
    return "Array[StringName]([%s])" % ", ".join('&"%s"' % n for n in names)


def _socket_xform(s):
    """A Godot Transform3D literal for a component socket. `s` is a 3-tuple (pure translation) or a
    12-tuple (basis xx,xy,xz, yx,yy,yz, zx,zy,zz + origin ox,oy,oz)."""
    if len(s) == 3:
        s = (1, 0, 0, 0, 1, 0, 0, 0, 1, s[0], s[1], s[2])
    return "Transform3D(%s)" % ", ".join(repr(float(v)) for v in s)


def write_component(c):
    cid, name, cls, families, mesh, proc, fit, maps = c[:8]
    socket = c[8] if len(c) > 8 else None   # optional socket; None = IDENTITY (omit line)
    stats  = c[9] if len(c) > 9 else None   # optional stats dict; None = all zeros (omit lines)
    lines = [
        '[gd_resource type="Resource" script_class="WeaponComponent" load_steps=2 format=3]',
        "",
        '[ext_resource type="Script" path="res://shared/types/weapon_component.gd" id="1"]',
        "",
        "[resource]",
        'script = ExtResource("1")',
        "schema_version = 2",
        'id = &"%s"' % cid,
        'display_name = "%s"' % name,
        'component_class = &"%s"' % cls,
        "weapon_families = %s" % sn_array(families),
        'mesh_path = "%s"' % (GLB % mesh if mesh else ""),
        'procedural = &"%s"' % proc,
        "material_maps = %s" % gd_value(maps),
    ]
    # Write stat fields — all 11, defaulting to 0 if not in the stats dict.
    if stats:
        for key in _STAT_KEYS:
            lines.append("%s = %d" % (key, stats.get(key, 0)))
    else:
        for key in _STAT_KEYS:
            lines.append("%s = 0" % key)
    if socket is not None:
        lines.append("socket = %s" % _socket_xform(socket))
    lines.append("fit_scale = %s" % repr(fit))
    with open(os.path.join(COMP_DIR, cid + ".tres"), "w") as f:
        f.write("\n".join(lines) + "\n")


def write_blueprint(bp):
    bid, name, wtype, slot, comps, height = bp
    lines = [
        '[gd_resource type="Resource" script_class="WeaponBlueprint" load_steps=2 format=3]',
        "",
        '[ext_resource type="Script" path="res://shared/types/weapon_blueprint.gd" id="1"]',
        "",
        "[resource]",
        'script = ExtResource("1")',
        "schema_version = 1",
        'id = &"%s"' % bid,
        'display_name = "%s"' % name,
        'weapon_type = &"%s"' % wtype,
        "slot = %d" % slot,
        'attach = &"RightHand"',
        "components = %s" % gd_value(comps),
        "model_height = %s" % repr(height),
        "model_pos = Vector3(0, 0, 0)",
        "model_scale = 1.0",
        "attack_bonus = 0",
        "defense_bonus = 0",
    ]
    with open(os.path.join(BP_DIR, bid + ".tres"), "w") as f:
        f.write("\n".join(lines) + "\n")


def main():
    os.makedirs(COMP_DIR, exist_ok=True)
    os.makedirs(BP_DIR, exist_ok=True)
    for c in COMPONENTS:
        write_component(c)
        print("COMP", c[0])
    for bp in BLUEPRINTS:
        write_blueprint(bp)
        print("BP  ", bp[0])
    print("DONE %d components, %d blueprints" % (len(COMPONENTS), len(BLUEPRINTS)))


if __name__ == "__main__":
    main()
