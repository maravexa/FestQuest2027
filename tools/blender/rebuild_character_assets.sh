#!/usr/bin/env bash
# rebuild_character_assets.sh — one command to (re)generate the whole character + wardrobe asset set
# from source, headless in Blender. This is an AUTHOR-TIME tool (it runs Blender); it is NOT part of the
# shipped game and has nothing to do with runtime hot-loading of mods.
#
# Pipeline:
#   1. build_body_v1_base.py   → tools/blender/body_v1_base.blend   (MPFB human + UE rig + MH_Skin)
#   2. export_body_v1.py       → shared/3d/bodies/body_v1.glb        (morphs baked)  +  the morph-carrying
#                                tools/blender/body_v1_morphed.blend (input for the outfit bakes)
#   3. autofit_outfit.py ×N    → shared/data/outfits/items/<id>.glb + .tres  (conformed, morph-following)
#   4. check_body_v1_glb.py    → gates the body against the contract
#
# Run from the repo root:  bash tools/blender/rebuild_character_assets.sh [--outfits-only] [--only <id>]
#   --outfits-only   skip the body rebuild (steps 1–2); just re-bake the outfits onto the existing morphed blend
#   --only <id>      bake only the named outfit (e.g. outfit_ranger_m)
#
# REQUIRES: Blender 4.2+/5.x with the MPFB2 extension (see docs/BODY_V1_EXPORT.md §4.1). The outfit list
# below MUST mirror OutfitRegistry._seed_builtin (shared/types/outfit_registry.gd).

set -euo pipefail

BLENDER="${BLENDER:-blender}"
DONOR="ff27/assets/characters/Universal Base Characters[Standard]/Base Characters/Godot - UE/Superhero_Male_FullBody.gltf"
BASE_BLEND="tools/blender/body_v1_base.blend"
MORPH_BLEND="tools/blender/body_v1_morphed.blend"
BODY_GLB="shared/3d/bodies/body_v1.glb"
ITEMS_DIR="shared/data/outfits/items"
PARTS_DIR="ff27/assets/gear/ModularOutfitsFantasy/Exports/glTF (Godot-Unreal)/Modular Parts"
TEX_SIZE="${TEX_SIZE:-1024}"

OUTFITS_ONLY=0
ONLY=""
while [ $# -gt 0 ]; do
	case "$1" in
		--outfits-only) OUTFITS_ONLY=1 ;;
		--only) ONLY="$2"; shift ;;
		*) echo "unknown arg: $1" >&2; exit 2 ;;
	esac
	shift
done

run_blender() { "$BLENDER" --background --python "$1" -- "${@:2}"; }

if [ "$OUTFITS_ONLY" -eq 0 ]; then
	echo "== 1/4  build base .blend"
	run_blender tools/blender/build_body_v1_base.py --donor "$DONOR" --out "$BASE_BLEND"
	echo "== 2/4  export body_v1.glb + morphed blend"
	run_blender tools/blender/export_body_v1.py --base "$BASE_BLEND" --out "$BODY_GLB" --out-blend "$MORPH_BLEND"
fi

# id | display name | comma-separated part basenames (under PARTS_DIR). MUST match OutfitRegistry._seed_builtin.
OUTFITS=(
	"outfit_ranger_m|Ranger's Attire|Male_Ranger_Body,Male_Ranger_Arms,Male_Ranger_Legs,Male_Ranger_Feet_Boots,Male_Ranger_Head_Hood,Male_Ranger_Acc_Pauldron"
	"outfit_ranger_f|Ranger's Attire|Female_Ranger_Body,Female_Ranger_Arms,Female_Ranger_Legs,Female_Ranger_Feet,Female_Ranger_Head_Hood,Female_Ranger_Acc_Pauldrons"
	"outfit_peasant_m|Peasant Garb|Male_Peasant_Body,Male_Peasant_Arms,Male_Peasant_Legs,Male_Peasant_Feet"
	"outfit_peasant_f|Peasant Dress|Female_Peasant_Body,Female_Peasant_Arms,Female_Peasant_Legs,Female_Peasant_Feet"
)

mkdir -p "$ITEMS_DIR"
echo "== 3/4  bake outfits (tex-size $TEX_SIZE)"
for entry in "${OUTFITS[@]}"; do
	IFS='|' read -r id name parts <<< "$entry"
	if [ -n "$ONLY" ] && [ "$ONLY" != "$id" ]; then continue; fi
	# Expand the comma list of basenames into absolute part paths.
	partpaths=""
	IFS=',' read -ra names <<< "$parts"
	for n in "${names[@]}"; do
		partpaths="${partpaths:+$partpaths,}$PARTS_DIR/$n.gltf"
	done
	echo "   -> $id"
	run_blender tools/blender/autofit_outfit.py \
		--body "$MORPH_BLEND" --parts "$partpaths" --tex-size "$TEX_SIZE" \
		--out-glb "$ITEMS_DIR/$id.glb" --out-tres "$ITEMS_DIR/$id.tres" \
		--id "$id" --name "$name" --slots body,arms,legs,feet --hide below_neck
done

echo "== 4/4  gate body_v1.glb"
python3 tools/check_body_v1_glb.py
echo "== done"
