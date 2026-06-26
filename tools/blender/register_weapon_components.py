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

MELEE = ["sword", "axe", "spear", "hammer", "bow"]

# component: (id, display_name, class, families, mesh_glb_basename_or_None, procedural, fit_scale, material_maps)
COMPONENTS = []


def _handle(family, mesh):
	COMPONENTS.append((f"{family}_handle_wood", "Wooden Handle", "handle", [family], mesh, "", 1.0, {}))
	COMPONENTS.append((f"{family}_handle_iron", "Iron Handle", "handle", [family], mesh, "", 1.0, IRON))


def _striker(family, cls, mesh, label):
	COMPONENTS.append((f"{family}_{cls}_iron", f"Iron {label}", cls, [family], mesh, "", 1.0, {}))
	COMPONENTS.append((f"{family}_{cls}_gold", f"Gold {label}", cls, [family], mesh, "", 1.0, GOLD))


# Handles (each melee family + bow has its own handle/shaft geometry).
_handle("sword", "sword_handle")
_handle("axe", "axe_handle")
_handle("spear", "spear_handle")
_handle("hammer", "hammer_handle")

# Sword guard (only swords have a crossguard this round).
COMPONENTS.append(("sword_guard_standard", "Standard Guard", "guard", ["sword"], "sword_guard", "", 1.0, {}))
COMPONENTS.append(("sword_guard_cutlas", "Cutlas Guard", "guard", ["sword"], "sword_guard", "", 1.1, CUTLAS))

# Sword blade.
_striker("sword", "blade", "sword_blade", "Blade")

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
	("bp_sword_basic", "Iron Sword", "sword", SLOT_WEAPON,
		{"handle": "sword_handle_wood", "guard": "sword_guard_standard", "blade": "sword_blade_iron"}, 0.8),
	("bp_axe_basic", "Iron Axe", "axe", SLOT_WEAPON,
		{"handle": "axe_handle_wood", "head": "axe_head_iron"}, 0.55),
	("bp_spear_basic", "Iron Spear", "spear", SLOT_TWO_HANDED,
		{"handle": "spear_handle_wood", "head": "spear_head_iron"}, 1.8),
	("bp_hammer_basic", "Iron Hammer", "hammer", SLOT_TWO_HANDED,
		{"handle": "hammer_handle_wood", "head": "hammer_head_iron"}, 1.25),
	("bp_bow_basic", "Hunting Bow", "bow", SLOT_WEAPON,
		{"bow": "bow_hunting", "string": "bowstring_hunter"}, 0.9),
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


def write_component(c):
	cid, name, cls, families, mesh, proc, fit, maps = c
	lines = [
		'[gd_resource type="Resource" script_class="WeaponComponent" load_steps=2 format=3]',
		"",
		'[ext_resource type="Script" path="res://shared/types/weapon_component.gd" id="1"]',
		"",
		"[resource]",
		'script = ExtResource("1")',
		"schema_version = 1",
		'id = &"%s"' % cid,
		'display_name = "%s"' % name,
		'component_class = &"%s"' % cls,
		"weapon_families = %s" % sn_array(families),
		'mesh_path = "%s"' % (GLB % mesh if mesh else ""),
		'procedural = &"%s"' % proc,
		"material_maps = %s" % gd_value(maps),
		"fit_scale = %s" % repr(fit),
	]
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
