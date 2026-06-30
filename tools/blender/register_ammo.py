#!/usr/bin/env python3
"""register_ammo.py — write the AmmoDefinition .tres for ranged combat (Phase 2).

Pure Python (no Blender). Run:
    python3 tools/blender/register_ammo.py

Emits res://shared/data/weapons/ammo/<id>.tres — the DAMAGE side of a shot (profile + riders + economy).
Idempotent: overwrites the same files. The inventory COUNT of each ammo lives in InventoryManager under
ItemDatabase.Category.AMMO (one ITEMS row per id); craftable ones have a RecipeDatabase recipe.

Profiles (slash/pierce/chop/blunt) sum to 100 — they split base_magnitude × launcher power into the packet
(rum is the exception: the flamespitter cone applies its burn, not a physical packet). Values seed §9.
"""
import os

REPO = os.path.normpath(os.path.join(os.path.dirname(__file__), "..", ".."))
AMMO_DIR = os.path.join(REPO, "shared", "data", "weapons", "ammo")

# (id, name, family, base_mag, s, p, c, b, credit_cost, recovery, fouls_rifling,
#  silver, vs_undead, vs_living, burn_per_tick, explode_radius, explode_edge_falloff)
AMMO = [
    ("musket_ball_rusty",  "Rusty Ball",      "ball",       14,  3, 90,  2,  5, 1, 0.0, True,  False, 1.0, 1.0, 0.0, 0.0, 0.3),
    ("musket_ball_steel",  "Steel Ball",      "ball",       24,  3, 90,  2,  5, 3, 0.0, False, False, 1.0, 1.0, 0.0, 0.0, 0.3),
    ("musket_ball_silver", "Silver Ball",     "ball",       20,  3, 90,  2,  5, 5, 0.0, False, True,  1.6, 0.7, 0.0, 0.0, 0.3),
    ("cannonball",         "Cannonball",      "cannonball", 40,  0, 20,  0, 80, 8, 0.0, False, False, 1.0, 1.0, 0.0, 3.0, 0.3),
    ("arrow_bodkin",       "Bodkin Arrow",    "arrow",      16,  5, 90,  2,  3, 0, 0.5, False, False, 1.0, 1.0, 0.0, 0.0, 0.3),
    ("arrow_broadhead",    "Broadhead Arrow", "arrow",      16, 70, 22,  6,  2, 0, 0.5, False, False, 1.0, 1.0, 0.0, 0.0, 0.3),
    ("arrow_fire",         "Fire Arrow",      "arrow",      14,  5, 85,  5,  5, 0, 0.4, False, False, 1.0, 1.0, 3.0, 0.0, 0.3),
    ("arrow_silver",       "Silver Arrow",    "arrow",      16,  5, 90,  2,  3, 0, 0.5, False, True,  1.6, 0.7, 0.0, 0.0, 0.3),
    ("arrow_explode",      "Exploding Arrow", "arrow",      14,  5, 60,  5, 30, 0, 0.25, False, False, 1.0, 1.0, 0.0, 1.5, 0.3),
    ("rum_bottle",         "Rum Bottle",      "rum",         4,  0,  0,  0,  0, 2, 0.0, False, False, 1.0, 1.0, 3.0, 0.0, 0.3),
]


def _b(v):
    return "true" if v else "false"


def write(a):
    (aid, name, fam, mag, s, p, c, bl, credit, rec, fouls,
     silver, vu, vl, burn, er, ef) = a
    lines = [
        '[gd_resource type="Resource" script_class="AmmoDefinition" load_steps=2 format=3]',
        "",
        '[ext_resource type="Script" path="res://shared/types/ammo_definition.gd" id="1"]',
        "",
        "[resource]",
        'script = ExtResource("1")',
        "schema_version = 1",
        'id = &"%s"' % aid,
        'display_name = "%s"' % name,
        'ammo_family = &"%s"' % fam,
        'item_id = &"%s"' % aid,
        "fouls_rifling = %s" % _b(fouls),
        "base_magnitude = %d" % mag,
        "slash_pct = %d" % s,
        "pierce_pct = %d" % p,
        "chop_pct = %d" % c,
        "blunt_pct = %d" % bl,
        "silver = %s" % _b(silver),
        "vs_undead_mult = %s" % repr(float(vu)),
        "vs_living_mult = %s" % repr(float(vl)),
        "burn_per_tick = %s" % repr(float(burn)),
        "explode_radius = %s" % repr(float(er)),
        "explode_edge_falloff = %s" % repr(float(ef)),
        "credit_cost = %d" % credit,
        "recovery_chance = %s" % repr(float(rec)),
    ]
    with open(os.path.join(AMMO_DIR, aid + ".tres"), "w") as f:
        f.write("\n".join(lines) + "\n")


def main():
    os.makedirs(AMMO_DIR, exist_ok=True)
    for a in AMMO:
        write(a)
        print("AMMO", a[0])
    print("DONE %d ammo" % len(AMMO))


if __name__ == "__main__":
    main()
