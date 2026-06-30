#!/usr/bin/env python3
"""register_weapon_components.py — write the WeaponComponent + WeaponBlueprint .tres for the Blacksmith.

Pure Python (no Blender). Run after the component GLBs exist:
  * tools/blender/gen_placeholder_components.py — the single_blade + Phase 1J family primitive GLBs

    python3 tools/blender/register_weapon_components.py

Emits, under res://shared/data/weapons/:
  * components/<id>.tres  — one per component VARIETY. For single_blade BLADES, each archetype geometry
                            ships in six COMPOSITIONS (wood/iron/gold/obsidian/silver/steel) that share the
                            archetype's GLB + base stats and differ only in material_maps + the Composition
                            block (dmg_mult / crit_bonus / vs_living_mult / vs_undead_mult). Guards/handles
                            have one variety each.
  * blueprints/<id>.tres  — the default reassembled weapons (single_blade/axe/spear/hammer/bow).

Idempotent: overwrites the same files.

Tuple layout per COMPONENTS entry (positional):
  (id, display_name, class, families, mesh_glb_basename_or_None, procedural, fit_scale, material_maps
   [, socket]  — 3-tuple (tx,ty,tz) or 12-tuple (basis9+origin3); None/omit for IDENTITY
   [, stats]   — dict, subset of the 12 stat keys; absent keys default 0 (blades: slash+pierce+chop+blunt = 100)
   [, comp])   — dict, the Composition block (composition/dmg_mult/crit_bonus/vs_living_mult/vs_undead_mult)

Schema version written to component .tres: 4 (WeaponComponent.SCHEMA_VERSION — blunt_pct added, 4-wide profile).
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
STRING_IMPERIAL = {"surfaces": {
    "white": {"albedo": "#c9a23aff", "metallic": 0.6, "roughness": 0.5},
}}

# ── Stat helpers ─────────────────────────────────────────────────────────────────────────────────────
_STAT_KEYS = ["offense", "defense", "speed", "reach", "durability", "crit",
              "weight", "balance", "slash_pct", "pierce_pct", "chop_pct", "blunt_pct"]
# Phase 2 ranged stat group (WeaponComponent v5) — firearms/bows author these; melee parts leave them 0.
_RANGED_KEYS = ["range_bonus", "reload_mod", "accuracy", "spread"]
# The Composition block keys + defaults (a "plain" composition).
_COMP_DEFAULTS = {"composition": "", "dmg_mult": 1.0, "crit_bonus": 0,
                  "vs_living_mult": 1.0, "vs_undead_mult": 1.0}


def _stats(**kwargs):
    """Build a stat dict; only supply non-zero values. slash+pierce+chop must sum to 100 for blades."""
    return kwargs


def _maps(keys, finish):
    """A ClothingDyer material_maps dict applying `finish` to each surface key."""
    return {"surfaces": {k: dict(finish) for k in keys}}


def _bstat(off, df, spd, rch, dur, cr, wt, bal, s, p, c, b):
    """A profile-bearing component's stats (blade / head / end): the 8 numeric axes + 4-wide profile."""
    return _stats(offense=off, defense=df, speed=spd, reach=rch, durability=dur, crit=cr, weight=wt,
                  balance=bal, slash_pct=s, pierce_pct=p, chop_pct=c, blunt_pct=b)


def _nstat(off, df, spd, rch, dur, cr, wt, bal):
    """A profile-less component's stats (guard / handle / haft / pole): the 8 numeric axes, no profile."""
    return _stats(offense=off, defense=df, speed=spd, reach=rch, durability=dur, crit=cr, weight=wt,
                  balance=bal)


COMPONENTS = []


def _handle(family, mesh):
    COMPONENTS.append((f"{family}_handle_wood", "Wooden Handle", "handle", [family], mesh, "", 1.0, {}))
    COMPONENTS.append((f"{family}_handle_iron", "Iron Handle", "handle", [family], mesh, "", 1.0, IRON))


def _striker(family, cls, mesh, label):
    COMPONENTS.append((f"{family}_{cls}_iron", f"Iron {label}", cls, [family], mesh, "", 1.0, {}))
    COMPONENTS.append((f"{family}_{cls}_gold", f"Gold {label}", cls, [family], mesh, "", 1.0, GOLD))


# The legacy axe / spear / hammer / bow families were retired with the old weapon assets — single_blade
# (below) and the Phase 1J families are the canonical set now.

# ── Single-blade ARCHETYPES (low-poly primitive GLBs from gen_placeholder_components.py) ──────────────
# The pre-existing `sb_*` prototype set (third-party split art) was removed 2026-06-29: these generated
# archetypes are the canonical single_blade components now. Geometry is baked at final scale → socket =
# IDENTITY (None) + fit_scale = 1.0. The blade material surfaces are "steel"/"lightsteel"; guards/handles
# expose "material".
PH = "single_blade"
GUARD_FINISH = {"albedo": "#7d8389ff", "metallic": 0.8, "roughness": 0.40}   # plain iron-grey
HANDLE_FINISH = {"albedo": "#6e4423ff", "metallic": 0.0, "roughness": 0.85}  # leather brown

# Per-material tints for non-striker parts (handle / haft / pole / guard), picked by id keyword so a leather
# grip reads brown, a wooden haft tan, an iron pommel grey, etc. (second-pass: handle tints).
TINT_LEATHER = {"albedo": "#6e4423ff", "metallic": 0.0, "roughness": 0.85}   # brown
TINT_WOOD = {"albedo": "#b5894eff", "metallic": 0.0, "roughness": 0.80}      # tan
TINT_IRON = {"albedo": "#7d8389ff", "metallic": 0.8, "roughness": 0.40}      # grey metal
TINT_BRASS = {"albedo": "#c8922eff", "metallic": 0.9, "roughness": 0.35}     # brass / bone
TINT_DARK = {"albedo": "#3b3a40ff", "metallic": 0.6, "roughness": 0.30}      # rayskin


def _grip_finish(cid):
    """A material tint for a grip/haft/pole id, by keyword: leather->brown, wood/ash/oak->tan, iron->grey..."""
    if "leather" in cid:
        return TINT_LEATHER
    if "ash" in cid or "oak" in cid or "wood" in cid:
        return TINT_WOOD
    if "brass" in cid or "bone" in cid:
        return TINT_BRASS
    if "rayskin" in cid:
        return TINT_DARK
    return TINT_IRON   # wire / iron / steel / pommel / ricasso / core / default


def _ph_blade_stats(length, base_w, slash, pierce, chop, blunt):
    """Base per-archetype blade stats (shared by all six compositions of that archetype). The 4-wide
    damage profile (slash/pierce/chop/blunt, must sum to 100) is authored per blade in PH_BLADES."""
    return _stats(offense=int(round(length * 30)), reach=int(round(length * 14)),
                  durability=14, crit=2, weight=int(round(base_w * 260)),
                  slash_pct=slash, pierce_pct=pierce, chop_pct=chop, blunt_pct=blunt)


# Blade COMPOSITION: the same blade geometry forged from a different metal. Each modifies the stat output
# via the Composition block; the finish recolours the steel surfaces.  (key, label, finish, comp_fields)
COMPOSITIONS = [
    ("wood",     "Wooden",   {"albedo": "#6e4423ff", "metallic": 0.0, "roughness": 0.85},
        dict(composition="wood", dmg_mult=0.2)),                      # -80% dmg: usable in a pinch
    ("iron",     "Iron",     {"albedo": "#5a514aff", "metallic": 0.6, "roughness": 0.60},
        dict(composition="iron")),                                   # standard, dark greyish-brown rusty
    ("gold",     "Gold",     {"albedo": "#d9a528ff", "metallic": 1.0, "roughness": 0.30},
        dict(composition="gold", crit_bonus=12)),                    # luck: bonus crit
    ("obsidian", "Obsidian", {"albedo": "#0a0a0eff", "metallic": 0.6, "roughness": 0.12},
        dict(composition="obsidian", vs_living_mult=1.4)),           # +40% vs Living
    ("silver",   "Silver",   {"albedo": "#e8ebeeff", "metallic": 1.0, "roughness": 0.15},
        dict(composition="silver", vs_undead_mult=1.5)),             # +50% vs Undead
    ("steel",    "Steel",    {"albedo": "#aeb4baff", "metallic": 1.0, "roughness": 0.22},
        dict(composition="steel", dmg_mult=1.2)),                    # +20% dmg vs all (shinier than iron)
]

# id, display, length, base_w, slash, pierce, chop, blunt  (profile sums to 100; geometry dims live in
# gen_placeholder_components.py). Profiles re-authored per blade in Phase 1G (4-wide, blunt added).
PH_BLADES = [
    ("blade_cutlass", "Cutlass Blade", 0.60, 0.055, 53, 5, 38, 4),
    ("blade_hanger", "Hanger Blade", 0.62, 0.045, 63, 10, 24, 3),
    ("blade_saber", "Saber Blade", 0.75, 0.040, 73, 10, 14, 3),
    ("blade_backsword", "Backsword Blade", 0.72, 0.040, 43, 28, 24, 5),
    ("blade_broadsword", "Broadsword Blade", 0.78, 0.060, 52, 10, 33, 5),
    ("blade_rapier", "Rapier Blade", 0.85, 0.022, 17, 80, 2, 1),
    ("blade_smallsword", "Smallsword Blade", 0.65, 0.018, 10, 87, 2, 1),
    ("blade_falchion", "Falchion Blade", 0.58, 0.070, 33, 5, 57, 5),
    ("blade_estoc", "Estoc Blade", 0.80, 0.020, 3, 95, 1, 1),
]
for _id, _name, _len, _bw, _slash, _pierce, _chop, _blunt in PH_BLADES:
    _base = _ph_blade_stats(_len, _bw, _slash, _pierce, _chop, _blunt)
    for _ck, _clabel, _cfin, _cfields in COMPOSITIONS:
        COMPONENTS.append(("%s_%s" % (_id, _ck), "%s %s" % (_clabel, _name), "blade", [PH], _id, "", 1.0,
            _maps(["steel", "lightsteel"], _cfin), None, _base, _cfields))

PH_GUARD_STATS = _stats(defense=8, durability=8, weight=5)
PH_GUARDS = [
    ("guard_cross", "Cross Guard"), ("guard_knuckle", "Knuckle Guard"),
    ("guard_shell", "Shell Guard"), ("guard_swept", "Swept Hilt"),
    ("guard_cup", "Cup Guard"), ("guard_basket", "Basket Hilt"),
    ("guard_naval_bowl", "Naval Bowl Guard"),
]
for _id, _name in PH_GUARDS:
    COMPONENTS.append((_id, _name, "guard", [PH], _id, "", 1.0, _maps(["material"], GUARD_FINISH),
        None, PH_GUARD_STATS))

PH_HANDLE_STATS = _stats(speed=4, durability=10, crit=2, balance=8, weight=5)
PH_HANDLES = [
    ("handle_wire", "Wire-Wrapped Handle"), ("handle_leather", "Leather Handle"),
    ("handle_rayskin", "Rayskin Handle"), ("handle_iron_pommel", "Iron-Pommel Handle"),
    ("handle_brass_bone", "Brass & Bone Handle"),
]
for _id, _name in PH_HANDLES:
    COMPONENTS.append((_id, _name, "handle", [PH], _id, "", 1.0, _maps(["material"], _grip_finish(_id)),
        None, PH_HANDLE_STATS))

# ── Phase 1J: new melee families ──────────────────────────────────────────────────────────────────────
# Authored as one variety each (no composition multiplication); placeholder GLBs land in 1L so these
# list in the Blacksmith editor but won't preview until then. mesh basename = id; no dye (material_maps {}).
# Slot/class note: shared HEADS carry component_class "head" + weapon_families [single_hafted, double_hafted]
# and fill side1 (both families) + side2 (double_hafted) via the SLOT_CLASS_ALIAS. Polearm ENDS carry
# component_class "end" + family [polearm], filling end1 + end2.

# double_blade — blades (2H greatswords; offense premium, speed penalty). (id, name, stats)
DB_BLADES = [
    ("blade_greatcutlass", "Greatcutlass Blade", _bstat(48, 0, -20, 24, 26, 0, 38, 0, 53, 5, 38, 4)),
    ("blade_zweihander", "Zweihander Blade", _bstat(52, 0, -24, 30, 24, 0, 44, 0, 55, 15, 28, 2)),
    ("blade_warsaber2h", "War Saber (2H) Blade", _bstat(46, 0, -18, 28, 22, 0, 34, 0, 78, 8, 12, 2)),
    ("blade_greatestoc", "Great Estoc Blade", _bstat(44, 0, -18, 32, 22, 0, 30, 0, 5, 90, 3, 2)),
    ("blade_executioner", "Executioner Blade", _bstat(58, 0, -28, 22, 26, 0, 48, 0, 30, 2, 60, 8)),
]
for _id, _name, _st in DB_BLADES:
    for _ck, _clabel, _cfin, _cfields in COMPOSITIONS:
        COMPONENTS.append(("%s_%s" % (_id, _ck), "%s %s" % (_clabel, _name), "blade", ["double_blade"], _id, "", 1.0,
            _maps(["steel", "lightsteel"], _cfin), None, _st, _cfields))

# double_blade — guards
DB_GUARDS = [
    ("guard_2h_cross", "2H Cross Guard", _nstat(0, 8, 4, 0, 8, 0, 6, 0)),
    ("guard_2h_sidering", "2H Side-Ring Guard", _nstat(0, 16, 0, 0, 12, 0, 12, 0)),
    ("guard_2h_parierhaken", "2H Parierhaken Guard", _nstat(0, 22, -4, 2, 14, 0, 16, 0)),
]
for _id, _name, _st in DB_GUARDS:
    COMPONENTS.append((_id, _name, "guard", ["double_blade"], _id, "", 1.0, _maps(["material"], GUARD_FINISH), None, _st))

# double_blade — handles (large balance = counterweight for the heavy blade)
DB_HANDLES = [
    ("handle_2h_leather", "2H Leather Handle", _nstat(0, 0, 4, 0, 14, 2, 8, 24)),
    ("handle_2h_ricasso", "2H Ricasso Handle", _nstat(0, 0, 6, 4, 12, 3, 10, 20)),
    ("handle_2h_heavy_pommel", "2H Heavy-Pommel Handle", _nstat(0, 0, -2, 0, 18, 1, 16, 34)),
]
for _id, _name, _st in DB_HANDLES:
    COMPONENTS.append((_id, _name, "handle", ["double_blade"], _id, "", 1.0, _maps(["material"], _grip_finish(_id)), None, _st))

# Shared HEADS — single_hafted side1 + double_hafted side1/side2 (mixable; e.g. axe + hammer = pollaxe).
HEADS = [
    ("head_hatchet", "Hatchet Head", _bstat(26, 0, -6, 4, 18, 0, 14, 0, 20, 2, 73, 5)),
    ("head_boarding_axe", "Boarding Axe Head", _bstat(30, 0, -8, 6, 20, 0, 18, 0, 25, 3, 67, 5)),
    ("head_war_pick", "War Pick Head", _bstat(28, 0, -7, 4, 16, 0, 16, 0, 5, 55, 5, 35)),
    ("head_mace", "Mace Head", _bstat(30, 0, -9, 2, 22, 0, 20, 0, 2, 3, 5, 90)),
    ("head_maul", "Maul Head", _bstat(40, 0, -16, 2, 24, 0, 30, 0, 0, 0, 5, 95)),
    ("head_morningstar", "Morningstar Head", _bstat(32, 0, -10, 3, 18, 0, 22, 0, 3, 30, 2, 65)),
]
for _id, _name, _st in HEADS:
    for _ck, _clabel, _cfin, _cfields in COMPOSITIONS:
        COMPONENTS.append(("%s_%s" % (_id, _ck), "%s %s" % (_clabel, _name), "head", ["single_hafted", "double_hafted"], _id, "", 1.0,
            _maps(["steel", "lightsteel"], _cfin), None, _st, _cfields))

# Hafts — single_hafted (haft) + double_hafted (long_haft)
HAFTS = [
    ("haft_short_ash", "Short Ash Haft", "haft", ["single_hafted"], _nstat(0, 0, 2, 2, 10, 1, 6, 8)),
    ("haft_short_iron_core", "Short Iron-Core Haft", "haft", ["single_hafted"], _nstat(0, 0, -1, 2, 20, 0, 12, 12)),
    ("haft_long_ash", "Long Ash Haft", "long_haft", ["double_hafted"], _nstat(0, 0, 0, 8, 12, 0, 10, 14)),
    ("haft_long_oak", "Long Oak Haft", "long_haft", ["double_hafted"], _nstat(0, 0, -2, 8, 18, 0, 14, 16)),
]
for _id, _name, _cls, _fam, _st in HAFTS:
    COMPONENTS.append((_id, _name, _cls, _fam, _id, "", 1.0, _maps(["material"], _grip_finish(_id)), None, _st))

# polearm — poles
POLES = [
    ("pole_ash", "Ash Pole", _nstat(0, 0, 2, 16, 12, 0, 10, 10)),
    ("pole_oak", "Oak Pole", _nstat(0, 0, 0, 16, 18, 0, 14, 12)),
]
for _id, _name, _st in POLES:
    COMPONENTS.append((_id, _name, "pole", ["polearm"], _id, "", 1.0, _maps(["material"], _grip_finish(_id)), None, _st))

# polearm — end attachments (end1 primary / end2 optional rear). component_class "end".
ENDS = [
    ("end_spearhead", "Spearhead", _bstat(24, 0, -2, 8, 16, 0, 8, 0, 5, 90, 3, 2)),
    ("end_glaive", "Glaive", _bstat(30, 0, -6, 6, 18, 0, 14, 0, 55, 10, 33, 2)),
    ("end_scythe", "Scythe", _bstat(28, 0, -7, 5, 16, 0, 14, 0, 80, 5, 13, 2)),
    ("end_poleaxe_blade", "Poleaxe Blade", _bstat(30, 0, -7, 5, 20, 0, 16, 0, 22, 3, 70, 5)),
    ("end_polehammer", "Polehammer", _bstat(30, 0, -9, 3, 22, 0, 20, 0, 2, 5, 3, 90)),
    ("end_spike_buttcap", "Spike Buttcap", _bstat(14, 0, 0, 4, 16, 0, 4, 0, 3, 93, 2, 2)),
]
for _id, _name, _st in ENDS:
    for _ck, _clabel, _cfin, _cfields in COMPOSITIONS:
        COMPONENTS.append(("%s_%s" % (_id, _ck), "%s %s" % (_clabel, _name), "end", ["polearm"], _id, "", 1.0,
            _maps(["steel", "lightsteel"], _cfin), None, _st, _cfields))

# (Legacy axe / spear / hammer heads + bow + bowstring removed — see the note above.)

# ── Phase 2: ranged families (firearms / bows / arrows) ───────────────────────────────────────────────
# Firearms = handle + barrel (+ optional sights); bows = handle + limbs + string; arrows = head + shaft +
# fletching. Launcher parts contribute the ranged stat group (range_bonus / reload_mod / accuracy / spread)
# plus a little offense / durability / weight; the loaded AmmoDefinition supplies the damage profile + riders.
# One variety each, placeholder GLBs (gen_placeholder_components.py), no dye (material_maps {}).
GUN_FAMILIES = ["pistol", "double_barrel", "musket", "blunderbuss", "hand_cannon", "spy_musket", "flamespitter"]
LONGARM_FAMILIES = ["musket", "blunderbuss", "hand_cannon", "spy_musket"]


def _gstat(off, dur, wt, rng=0, rld=0, acc=0, spr=0):
    """A ranged launcher-part's stats: light base axes + the ranged group (range/reload/accuracy/spread)."""
    return _stats(offense=off, durability=dur, weight=wt,
                  range_bonus=rng, reload_mod=rld, accuracy=acc, spread=spr)


# Shared firearm grips (fit every gun family): light = faster reload / less steady; heavy = slower / steadier.
COMPONENTS.append(("handle_gun_light", "Light Grip", "handle", GUN_FAMILIES, "handle_gun_light", "", 1.0, {}, None, _gstat(3, 8, 4, 0, -10, -5, 2)))
COMPONENTS.append(("handle_gun_medium", "Balanced Grip", "handle", GUN_FAMILIES, "handle_gun_medium", "", 1.0, {}, None, _gstat(4, 12, 6, 0, 0, 2, 0)))
COMPONENTS.append(("handle_gun_heavy", "Heavy Grip", "handle", GUN_FAMILIES, "handle_gun_heavy", "", 1.0, {}, None, _gstat(5, 16, 10, 0, 10, 8, -2)))

# Shared sights — iron / glow on every gun; the SPYGLASS is LONGARM-ONLY (omits pistol/double_barrel, so the
# editor's family filter refuses it on pistols — ranged spec §6/§7).
COMPONENTS.append(("sights_iron", "Iron Sights", "sights", GUN_FAMILIES, "sights_iron", "", 1.0, {}, None, _gstat(0, 4, 1, 4, 0, 6, -1)))
COMPONENTS.append(("sights_glow", "Glowsight", "sights", GUN_FAMILIES, "sights_glow", "", 1.0, {}, None, _gstat(0, 4, 1, 6, 0, 7, -1)))
COMPONENTS.append(("sights_spyglass", "Spyglass", "sights", LONGARM_FAMILIES, "sights_spyglass", "", 1.0, {}, None, _gstat(0, 6, 3, 30, 2, 18, -2)))

# Barrels — one distinct silhouette per gun family (the part that defines the gun).
COMPONENTS.append(("barrel_flintlock", "Flintlock Barrel", "barrel", ["pistol"], "barrel_flintlock", "", 1.0, {}, None, _gstat(6, 12, 8, 6, 0, 4, 3)))
COMPONENTS.append(("barrel_twin", "Twin Barrel", "barrel", ["double_barrel"], "barrel_twin", "", 1.0, {}, None, _gstat(8, 14, 12, 4, 4, 0, 4)))
COMPONENTS.append(("barrel_musket_std", "Musket Barrel", "barrel", ["musket"], "barrel_musket_std", "", 1.0, {}, None, _gstat(10, 16, 14, 14, 0, 6, 1)))
COMPONENTS.append(("barrel_musket_long", "Long Musket Barrel", "barrel", ["musket"], "barrel_musket_long", "", 1.0, {}, None, _gstat(11, 18, 18, 22, 6, 9, -2)))
COMPONENTS.append(("barrel_blunderbuss", "Flared Barrel", "barrel", ["blunderbuss"], "barrel_blunderbuss", "", 1.0, {}, None, _gstat(9, 16, 16, -6, 4, -4, 18)))
COMPONENTS.append(("barrel_handcannon", "Hand-Cannon Stub", "barrel", ["hand_cannon"], "barrel_handcannon", "", 1.0, {}, None, _gstat(16, 22, 26, 2, 8, 0, 4)))
COMPONENTS.append(("barrel_spy_long", "Rifled Long Barrel", "barrel", ["spy_musket"], "barrel_spy_long", "", 1.0, {}, None, _gstat(12, 18, 18, 40, 4, 14, -4)))
COMPONENTS.append(("barrel_flamespitter", "Flamespitter Nozzle", "barrel", ["flamespitter"], "barrel_flamespitter", "", 1.0, {}, None, _gstat(4, 20, 16, 0, 0, 0, 0)))

# Bow parts: riser (handle), limbs (draw weight → range/power), string (draw speed).
COMPONENTS.append(("handle_bow_yew", "Yew Riser", "handle", ["bow"], "handle_bow_yew", "", 1.0, {}, None, _gstat(2, 10, 4, 4, 0, 6, 0)))
COMPONENTS.append(("limbs_yew", "Yew Limbs", "limbs", ["bow"], "limbs_yew", "", 1.0, {}, None, _gstat(6, 10, 4, 10, -4, 2, 0)))
COMPONENTS.append(("limbs_horn", "Horn Limbs", "limbs", ["bow"], "limbs_horn", "", 1.0, {}, None, _gstat(8, 12, 6, 14, 2, 0, 0)))
COMPONENTS.append(("string_hemp", "Hemp String", "string", ["bow"], "string_hemp", "", 1.0, {}, None, _gstat(0, 6, 0, 2, -2, 2, 0)))
COMPONENTS.append(("string_sinew", "Sinew String", "string", ["bow"], "string_sinew", "", 1.0, {}, None, _gstat(0, 8, 0, 4, 0, 4, 0)))

# Arrow parts — the HEAD carries a 4-type profile (feeds the arrow blueprint's get_stats / the arrow ammo);
# shaft + fletching are profile-less ranged-stat contributors. (Arrows forge to an AmmoDefinition consumable.)
ARROW_HEADS = [
    ("head_broadhead", "Broadhead", _bstat(10, 0, 0, 2, 8, 0, 2, 0, 70, 22, 6, 2)),
    ("head_bodkin", "Bodkin Point", _bstat(10, 0, 0, 3, 8, 0, 2, 0, 8, 88, 2, 2)),
    ("head_blunt_tip", "Blunt Tip", _bstat(8, 0, 0, 1, 8, 0, 3, 0, 4, 6, 5, 85)),
]
for _id, _name, _st in ARROW_HEADS:
    COMPONENTS.append((_id, _name, "head", ["arrow"], _id, "", 1.0, {}, None, _st))
COMPONENTS.append(("shaft_ash", "Ash Shaft", "shaft", ["arrow"], "shaft_ash", "", 1.0, {}, None, _gstat(2, 6, 2, 6, 0, 2, 0)))
COMPONENTS.append(("shaft_birch", "Birch Shaft", "shaft", ["arrow"], "shaft_birch", "", 1.0, {}, None, _gstat(2, 5, 1, 8, 0, 1, 0)))
COMPONENTS.append(("fletching_goose", "Goose Fletching", "fletching", ["arrow"], "fletching_goose", "", 1.0, {}, None, _gstat(0, 3, 0, 4, 0, 6, 0)))
COMPONENTS.append(("fletching_hawk", "Hawk Fletching", "fletching", ["arrow"], "fletching_hawk", "", 1.0, {}, None, _gstat(0, 3, 0, 6, 0, 8, 0)))

# blueprint: (id, display_name, type, slot, components{class:component_id}, model_height)
SLOT_WEAPON = 0
SLOT_TWO_HANDED = 10
BLUEPRINTS = [
    ("bp_sword_basic", "Iron Cutlass", "single_blade", SLOT_WEAPON,
        {"handle": "handle_leather", "guard": "guard_cross", "blade": "blade_cutlass_iron"}, 0.8),
    ("bp_single_blade_basic", "Steel Broadsword", "single_blade", SLOT_WEAPON,
        {"handle": "handle_leather", "guard": "guard_cross", "blade": "blade_broadsword_steel"}, 0.8),
    # Ranged (Phase 2) — one nautical/vampirate-named default per family.
    ("bp_pistol_corsair", "Corsair's Bark", "pistol", SLOT_WEAPON,
        {"handle": "handle_gun_medium", "barrel": "barrel_flintlock", "sights": "sights_iron"}, 0.45),
    ("bp_double_barrel_fangs", "Twin Fangs", "double_barrel", SLOT_WEAPON,
        {"handle": "handle_gun_light", "barrel": "barrel_twin"}, 0.5),
    ("bp_musket_deadeye", "Deadeye's Word", "musket", SLOT_TWO_HANDED,
        {"handle": "handle_gun_medium", "barrel": "barrel_musket_std", "sights": "sights_iron"}, 1.3),
    ("bp_blunderbuss_scattergut", "Scattergut", "blunderbuss", SLOT_TWO_HANDED,
        {"handle": "handle_gun_heavy", "barrel": "barrel_blunderbuss"}, 1.1),
    ("bp_hand_cannon_widowmaker", "Widowmaker", "hand_cannon", SLOT_TWO_HANDED,
        {"handle": "handle_gun_heavy", "barrel": "barrel_handcannon"}, 1.0),
    ("bp_spy_musket_longeye", "The Long Eye", "spy_musket", SLOT_TWO_HANDED,
        {"handle": "handle_gun_medium", "barrel": "barrel_spy_long", "sights": "sights_spyglass"}, 1.5),
    ("bp_flamespitter_davy", "Davy's Breath", "flamespitter", SLOT_TWO_HANDED,
        {"handle": "handle_gun_heavy", "barrel": "barrel_flamespitter"}, 1.2),
    ("bp_bow_gull", "Gull's Whisper", "bow", SLOT_TWO_HANDED,
        {"handle": "handle_bow_yew", "limbs": "limbs_yew", "string": "string_hemp"}, 1.4),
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
    stats = c[9] if len(c) > 9 else None    # optional stats dict; None = all zeros
    comp = c[10] if len(c) > 10 else None    # optional Composition block; None = plain defaults
    lines = [
        '[gd_resource type="Resource" script_class="WeaponComponent" load_steps=2 format=3]',
        "",
        '[ext_resource type="Script" path="res://shared/types/weapon_component.gd" id="1"]',
        "",
        "[resource]",
        'script = ExtResource("1")',
        "schema_version = 5",
        'id = &"%s"' % cid,
        'display_name = "%s"' % name,
        'component_class = &"%s"' % cls,
        "weapon_families = %s" % sn_array(families),
        'mesh_path = "%s"' % (GLB % mesh if mesh else ""),
        'procedural = &"%s"' % proc,
        "material_maps = %s" % gd_value(maps),
    ]
    # Stats — all 11, defaulting to 0.
    for key in _STAT_KEYS:
        lines.append("%s = %d" % (key, (stats or {}).get(key, 0)))
    # Composition block — defaults make a plain (non-special) component.
    cf = dict(_COMP_DEFAULTS)
    if comp:
        cf.update(comp)
    lines.append('composition = &"%s"' % cf["composition"])
    lines.append("dmg_mult = %s" % repr(float(cf["dmg_mult"])))
    lines.append("crit_bonus = %d" % int(cf["crit_bonus"]))
    lines.append("vs_living_mult = %s" % repr(float(cf["vs_living_mult"])))
    lines.append("vs_undead_mult = %s" % repr(float(cf["vs_undead_mult"])))
    # Ranged stat group (v5) — read from the same stats dict (firearms/bows set them; melee leaves 0).
    for key in _RANGED_KEYS:
        lines.append("%s = %d" % (key, (stats or {}).get(key, 0)))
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
        # Held-grip nudge so the assembled grip lines up with the hand bone — must match
        # BlacksmithDatabase.HELD_GRIP_NUDGE (the editor / forge / save-restore default).
        "model_pos = Vector3(0.09, -0.02, -0.06)",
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
