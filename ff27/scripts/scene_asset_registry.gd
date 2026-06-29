## SceneAssetRegistry — the single source of truth for every placeable scene asset
## in the FF27 overworld.
##
## Anything the build menu (and, over time, the procedural WorldBuilder) can spawn is
## registered here exactly once. To make a new prop / NPC / tool buildable, add one
## entry to ASSETS — no other file needs to change.
##
## Entry fields:
##   id        StringName  — stable identifier, used as the save key. Never reuse.
##   name      String      — label shown in the palette.
##   scene     String      — res:// path to the PackedScene (omit for tools).
##   scale     float       — uniform scale applied on spawn, matching WorldBuilder.
##   category  StringName  — which dev-menu tab the entry files under
##                           (&"object", &"terrain", &"harvest_tab", &"npc" or
##                           &"functional"; defaults to object).
##   subtype   StringName  — Objects-tab entries only: which labelled section of the tab
##                           the entry files under (&"decoration", &"vegetation" or
##                           &"stone"; defaults to decoration). Purely presentational.
##   tool      StringName  — present only for tools (sculpt / delete / paint); these
##                           carry no scene and act on the world instead of spawning a prop.
##   paint_color Color     — paint-tool only: the ground colour this swatch brushes onto
##                           the terrain's vertex colours.
##   harvest   StringName  — on a PROP: which harvest kind it yields when chopped/mined
##                           (HARVEST_WOOD / HARVEST_STONE). On a HARVEST TOOL: which kind
##                           of object it can harvest. Absent on everything else.
##   yield_item StringName  — harvest-tool only: the inventory item id granted per
##                           harvested object. The amount is the object's growth-unit
##                           count (see GROWTH_UNIT_SCALE below).
##   pin_offset float      — optional: how far (in pre-scale local units) the object is
##                           sunk BELOW its computed ground seat when anchored. Used by
##                           assets whose visual bottom must bury into the terrain — the
##                           portals sink so their ring straddles the ground and nobody
##                           can walk underneath the membrane.
##   guild / barks         — NPC-only: drives guild colour + cycling dialogue.
class_name SceneAssetRegistry
extends RefCounted

## Dev-menu tab buckets. The dev menu reads `category` to decide which tab a
## cell lives under; selection, placement and serialisation are keyed on `id`, so the
## grouping is purely presentational.
const CATEGORY_OBJECT: StringName = &"object"
const CATEGORY_TERRAIN: StringName = &"terrain"
const CATEGORY_NPC: StringName = &"npc"
## Functional placements: spawned like props but KEEP their gameplay script and carry a
## per-placement `extra` config (a portal's destination, a spawn point's name) so map
## connections are authorable from inside build mode.
const CATEGORY_FUNCTIONAL: StringName = &"functional"
## The harvest tools (axe / pickaxe) file under their own "Harvest" tab.
const CATEGORY_HARVEST: StringName = &"harvest_tab"
## Animated four-legged creatures (Quaternius "Ultimate Animated Animals"). Placed like NPCs — they
## KEEP their Creature / Horse script so the dressed GLB wanders and animates (Idle/Walk/Gallop), and
## file under the dev menu's "Creatures" tab.
const CATEGORY_CREATURE: StringName = &"creature"

## Objects-tab subtypes: which labelled section of the "Objects" tab an entry files
## under. Like `category` the grouping is purely presentational — entries without a
## `subtype` default to decoration.
const SUBTYPE_DECORATION: StringName = &"decoration"
const SUBTYPE_VEGETATION: StringName = &"vegetation"
const SUBTYPE_STONE: StringName = &"stone"

## Tool ids. A tool entry has no `scene`; the build controller dispatches on `tool`.
const TOOL_SCULPT: StringName = &"sculpt"
const TOOL_FLATTEN: StringName = &"flatten"
## Smoothing brush: eases each vertex toward its neighbours' average height, melting sharp
## sculpt edges into rounded slopes.
const TOOL_SMOOTH: StringName = &"smooth"
const TOOL_DELETE: StringName = &"delete"
## Eyedropper: samples the painted ground colour under the cursor into the build
## controller's custom swatch (the "Custom Color" paint entry then brushes it).
const TOOL_EYEDROPPER: StringName = &"eyedropper"
## Ground-paint tool: brushes a swatch colour onto the terrain's vertex colours instead
## of deforming its height. Each paint swatch is its own entry, distinguished by paint_color.
const TOOL_PAINT: StringName = &"paint"
## Harvest tool: removes the object under the cursor (like Delete) but only if its harvest
## kind matches the tool's, and grants the tool's yield_item to the inventory. The axe
## (HARVEST_WOOD) and pickaxe (HARVEST_STONE) are both TOOL_HARVEST entries.
const TOOL_HARVEST: StringName = &"harvest"
## Vegetation painter: brushes a 0–1 coverage value (each entry's veg_value) onto the
## terrain's vegetation mask instead of spawning a prop. WorldBuilder scatters trees /
## bushes / rocks only where this mask is set, choosing each prop from the local zone's
## vegetation table — so painting defines WHERE vegetation grows and the zone defines WHAT.
const TOOL_VEGETATION: StringName = &"vegetation"
## Path painter: brushes a 0–1 coverage value (each entry's path_value) onto the terrain's path
## mask instead of spawning a prop. WorldBuilder scatters "path table" NPCs only where this mask is
## set, choosing each from one global table (NPCData.path_table) regardless of zone — so painting
## defines WHERE path villagers may appear and the global table defines WHO.
const TOOL_PATH: StringName = &"path"
## Zone painter: hard-sets a territory id onto the terrain's territory mask, redrawing
## the biome borders that fog and the vegetation scatter follow (cell-based progression
## is untouched). The painted territory comes from the Dev Menu Zone tab's selector;
## the entry flagged zone_clear paints -1, restoring the cell grid's territory.
const TOOL_ZONE: StringName = &"zone_paint"

## Harvest kinds. Stamped on harvestable props (via HARVEST_KIND_META) and carried by the
## harvest tools so a tool only acts on objects of its matching kind.
const HARVEST_WOOD: StringName = &"wood"
const HARVEST_STONE: StringName = &"stone"
## Meta key stamped on every harvestable object — both hand-placed build-mode props and the
## procedural scenery WorldBuilder scatters — recording its harvest kind so the harvest tools
## can classify the object under the cursor without a scene/registry lookup.
const HARVEST_KIND_META: StringName = &"harvest_kind"

## Meta key carrying an asset's pin_offset (see the entry-field doc above) on its placed
## instance, so re-anchoring after terrain edits keeps the object sunk by the same amount.
const PIN_OFFSET_META: StringName = &"pin_offset"

## Meta key carrying a PROP's per-object harvest yield item (from its entry's yield_item
## field). When set, the harvest tools grant THIS item instead of the tool's own
## yield_item — how an ore rock mined with the pickaxe yields iron_ore rather than stone.
const YIELD_ITEM_META: StringName = &"yield_item"

## Meta key recording a scattered plant's current size multiplier (its "age"). Stamped at
## spawn with the randomised starting size, then advanced by VegetationGrowth as the plant
## slowly grows toward full size. Harvest yields scale with it: bigger vegetation gives more.
const GROWTH_MULT_META: StringName = &"growth_mult"

## Meta keys stamped on streamed infinite-map scatter so a removal can be persisted per chunk:
## the integer chunk coordinates (Vector2i) the object was scattered into, and its stable row
## index within that chunk's ChunkScatter output. ChunkStateStore keys removals on (map, chunk,
## row); ChunkManager skips recorded-removed rows when a chunk rebuilds. Save keys — never rename.
const CHUNK_COORDS_META: StringName = &"chunk_coords"
const CHUNK_ROW_META: StringName = &"chunk_row"

## Meta keys recording a scattered plant's species (catalogue id) and vegetation layer
## (ZoneProfiles.LAYER_*), stamped by WorldBuilder at spawn so the runtime seed spread,
## nut drops and vine system can classify a plant without registry walks. Save keys —
## never rename once shipped.
const VEG_ASSET_META: StringName = &"veg_asset_id"
const VEG_LAYER_META: StringName = &"veg_layer"

## Growth is measured in whole "units" (1–10). A plant's size multiplier is its unit count
## times GROWTH_UNIT_SCALE, so the size disparity reads at a glance:
##   1 unit → 50% scale, 2 → 100%, 3 → 150% … 10 → 500%.
## Harvest yields equal the unit count, so the harvest preview can promise an exact amount.
## Applies to ALL scattered scenery — vegetation and rocks alike.
const GROWTH_UNIT_SCALE: float = 0.5
const GROWTH_UNITS_MIN: int = 1
const GROWTH_UNITS_MAX: int = 10


## The whole-unit growth level (1–10) a size multiplier represents.
static func growth_units_for(mult: float) -> int:
	return clampi(int(round(mult / GROWTH_UNIT_SCALE)), GROWTH_UNITS_MIN, GROWTH_UNITS_MAX)


## The size multiplier a whole-unit growth level represents (1 → 0.5×, … 10 → 5.0×).
static func growth_mult_for(units: int) -> float:
	return float(clampi(units, GROWTH_UNITS_MIN, GROWTH_UNITS_MAX)) * GROWTH_UNIT_SCALE


const ASSETS: Array[Dictionary] = [
	# ── Objects ──────────────────────────────────────────────────────────────
	{"id": &"barrel", "name": "Barrel", "scene": "res://ff27/scenes/props/barrel.tscn", "scale": 1.5},
	# Building-piece primitive kit — grid-sized (2.0) panels for hand-building structures (forts, docks)
	# in the Building editor (snap-to-grid + M to save). Each piece shares one material so a saved
	# structure merges to a few surfaces. The merger generates a box collider per piece.
	# build_piece: placed FREE (grid-snapped to other pieces, NOT anchored to the ground — flat floors on
	# any terrain, clipping allowed) and auto-given a box collider at spawn. Set it on future low-poly GLB
	# building pieces too, so the editor treats them identically.
	{"id": &"bld_wall_wood", "name": "Wall (Wood)", "scene": "res://ff27/scenes/props/building/wall_wood.tscn", "scale": 1.0, "subtype": &"decoration", "build_piece": true},
	{"id": &"bld_wall_stone", "name": "Wall (Stone)", "scene": "res://ff27/scenes/props/building/wall_stone.tscn", "scale": 1.0, "subtype": &"decoration", "build_piece": true},
	{"id": &"bld_floor_wood", "name": "Floor (Wood)", "scene": "res://ff27/scenes/props/building/floor_wood.tscn", "scale": 1.0, "subtype": &"decoration", "build_piece": true},
	{"id": &"bld_post_wood", "name": "Post (Wood)", "scene": "res://ff27/scenes/props/building/post_wood.tscn", "scale": 1.0, "subtype": &"decoration", "build_piece": true},
	{"id": &"bld_ramp_wood", "name": "Ramp / Roof (Wood)", "scene": "res://ff27/scenes/props/building/ramp_wood.tscn", "scale": 1.0, "subtype": &"decoration", "build_piece": true},
	# Low-poly building-piece GLBs (Kenney-style). build_piece → free, grid-snapped placement + auto box
	# collider. The generic glb_prop.tscn is just a Node3D the GLB dresses onto. Sizes are native — tune
	# the snap grid ( , / . ) to match, or set model_size here once eyeballed in-engine.
	{"id": &"bld_wall", "name": "Wall", "scene": "res://ff27/scenes/props/glb_prop.tscn", "scale": 1.0, "subtype": &"decoration", "model": "res://ff27/assets/building/Wall.glb", "build_piece": true},
	{"id": &"bld_dock_long", "name": "Dock (Long)", "scene": "res://ff27/scenes/props/glb_prop.tscn", "scale": 1.0, "subtype": &"decoration", "model": "res://ff27/assets/building/Dock Long.glb", "build_piece": true},
	{"id": &"bld_dock_long_norope", "name": "Dock (Long, No Rope)", "scene": "res://ff27/scenes/props/glb_prop.tscn", "scale": 1.0, "subtype": &"decoration", "model": "res://ff27/assets/building/Dock Long No Rope.glb", "build_piece": true},
	{"id": &"bld_dock_wide", "name": "Dock (Wide)", "scene": "res://ff27/scenes/props/glb_prop.tscn", "scale": 1.0, "subtype": &"decoration", "model": "res://ff27/assets/building/Dock Wide.glb", "build_piece": true},
	{"id": &"bld_dock_stairs", "name": "Dock Stairs", "scene": "res://ff27/scenes/props/glb_prop.tscn", "scale": 1.0, "subtype": &"decoration", "model": "res://ff27/assets/building/Dock Stairs.glb", "build_piece": true},
	{"id": &"bld_path_straight", "name": "Path (Straight)", "scene": "res://ff27/scenes/props/glb_prop.tscn", "scale": 1.0, "subtype": &"decoration", "model": "res://ff27/assets/building/Path Straight.glb", "build_piece": true},
	# Low-poly floor-piece GLBs — flat tiles for laying decks/floors in the Building editor. Same
	# build_piece treatment as the walls/docks above (free, grid-snapped placement + auto box collider);
	# native scale, snap grid tuned to the tile (or set model_size here once eyeballed in-engine).
	{"id": &"bld_floor_tile", "name": "Floor (Tile)", "scene": "res://ff27/scenes/props/glb_prop.tscn", "scale": 1.0, "subtype": &"decoration", "model": "res://ff27/assets/building/Tile Floor.glb", "build_piece": true},
	{"id": &"bld_floor_planks", "name": "Floor (Planks)", "scene": "res://ff27/scenes/props/glb_prop.tscn", "scale": 1.0, "subtype": &"decoration", "model": "res://ff27/assets/building/Wood Floor.glb", "build_piece": true},
	{"id": &"bld_floor_planks_broken", "name": "Floor (Planks, Broken)", "scene": "res://ff27/scenes/props/glb_prop.tscn", "scale": 1.0, "subtype": &"decoration", "model": "res://ff27/assets/building/Wood Floor Broken.glb", "build_piece": true},
	# Misc dev-menu props (decoration).
	{"id": &"prop_broken_cart", "name": "Broken Cart", "scene": "res://ff27/scenes/props/glb_prop.tscn", "scale": 1.0, "subtype": &"decoration", "model": "res://ff27/assets/props/Broken Cart.glb", "model_height": 2.2},
	{"id": &"prop_compass", "name": "Compass", "scene": "res://ff27/scenes/props/glb_prop.tscn", "scale": 1.0, "subtype": &"decoration", "model": "res://ff27/assets/props/Compass.glb", "model_height": 0.4},
	{"id": &"prop_trapdoor", "name": "Trapdoor", "scene": "res://ff27/scenes/props/glb_prop.tscn", "scale": 1.0, "subtype": &"decoration", "model": "res://ff27/assets/props/Trapdoor.glb", "model_size": 1.6},
	{"id": &"prop_wall_flag", "name": "Wall Flag", "scene": "res://ff27/scenes/props/glb_prop.tscn", "scale": 1.0, "subtype": &"decoration", "model": "res://ff27/assets/props/Wall Flag.glb", "model_height": 2.4},
	# ── Modular Dungeons kit (for the procedural dungeon generator — see docs/DUNGEONS plan).
	# Structural tiles are build_piece (free grid-snap + auto collider) so dungeons can be hand-built too;
	# props are plain decoration. Native scale — the dungeon builder sizes the grid to the tile.
	{"id": &"dng_floor_tile", "name": "Dungeon Floor Tile", "scene": "res://ff27/scenes/props/glb_prop.tscn", "scale": 1.0, "subtype": &"stone", "model": "res://ff27/assets/dungeon/Floor Tile.glb", "build_piece": true},
	{"id": &"dng_wall", "name": "Dungeon Wall", "scene": "res://ff27/scenes/props/glb_prop.tscn", "scale": 1.0, "subtype": &"stone", "model": "res://ff27/assets/dungeon/Wall Modular.glb", "build_piece": true},
	{"id": &"dng_bricks", "name": "Dungeon Bricks", "scene": "res://ff27/scenes/props/glb_prop.tscn", "scale": 1.0, "subtype": &"stone", "model": "res://ff27/assets/dungeon/Bricks.glb", "build_piece": true},
	{"id": &"dng_arch", "name": "Dungeon Arch", "scene": "res://ff27/scenes/props/glb_prop.tscn", "scale": 1.0, "subtype": &"stone", "model": "res://ff27/assets/dungeon/Arch.glb", "build_piece": true},
	{"id": &"dng_arch_door", "name": "Dungeon Arch Door", "scene": "res://ff27/scenes/props/glb_prop.tscn", "scale": 1.0, "subtype": &"stone", "model": "res://ff27/assets/dungeon/Arch Door.glb", "build_piece": true},
	{"id": &"dng_column", "name": "Dungeon Column", "scene": "res://ff27/scenes/props/glb_prop.tscn", "scale": 1.0, "subtype": &"stone", "model": "res://ff27/assets/dungeon/Column.glb", "build_piece": true},
	{"id": &"dng_pedestal", "name": "Dungeon Pedestal", "scene": "res://ff27/scenes/props/glb_prop.tscn", "scale": 1.0, "subtype": &"stone", "model": "res://ff27/assets/dungeon/Pedestal.glb"},
	{"id": &"dng_chest_gold", "name": "Dungeon Chest (Gold)", "scene": "res://ff27/scenes/props/glb_prop.tscn", "scale": 1.0, "subtype": &"decoration", "model": "res://ff27/assets/dungeon/Chest with Gold.glb"},
	{"id": &"dng_torch", "name": "Dungeon Torch", "scene": "res://ff27/scenes/props/glb_prop.tscn", "scale": 1.0, "subtype": &"decoration", "model": "res://ff27/assets/dungeon/Torch.glb"},
	{"id": &"dng_banner", "name": "Dungeon Banner", "scene": "res://ff27/scenes/props/glb_prop.tscn", "scale": 1.0, "subtype": &"decoration", "model": "res://ff27/assets/dungeon/Banner Wall.glb"},
	{"id": &"dng_barrel", "name": "Dungeon Barrel", "scene": "res://ff27/scenes/props/glb_prop.tscn", "scale": 1.0, "subtype": &"decoration", "model": "res://ff27/assets/dungeon/Barrel.glb"},
	{"id": &"dng_crate", "name": "Dungeon Crate", "scene": "res://ff27/scenes/props/glb_prop.tscn", "scale": 1.0, "subtype": &"decoration", "model": "res://ff27/assets/dungeon/Crate.glb"},
	{"id": &"dng_table", "name": "Dungeon Table", "scene": "res://ff27/scenes/props/glb_prop.tscn", "scale": 1.0, "subtype": &"decoration", "model": "res://ff27/assets/dungeon/Table Big.glb"},
	{"id": &"dng_chair", "name": "Dungeon Chair", "scene": "res://ff27/scenes/props/glb_prop.tscn", "scale": 1.0, "subtype": &"decoration", "model": "res://ff27/assets/dungeon/Chair.glb"},
	{"id": &"dng_cobweb", "name": "Dungeon Cobweb", "scene": "res://ff27/scenes/props/glb_prop.tscn", "scale": 1.0, "subtype": &"decoration", "model": "res://ff27/assets/dungeon/Cobweb.glb"},
	{"id": &"dng_skull", "name": "Dungeon Skull", "scene": "res://ff27/scenes/props/glb_prop.tscn", "scale": 1.0, "subtype": &"decoration", "model": "res://ff27/assets/dungeon/Skull.glb"},
	{"id": &"dng_statue", "name": "Dungeon Statue", "scene": "res://ff27/scenes/props/glb_prop.tscn", "scale": 1.0, "subtype": &"decoration", "model": "res://ff27/assets/dungeon/Horse Statue.glb"},
	{"id": &"dng_coins", "name": "Dungeon Coin Piles", "scene": "res://ff27/scenes/props/glb_prop.tscn", "scale": 1.0, "subtype": &"decoration", "model": "res://ff27/assets/dungeon/Coin Piles.glb"},
	{"id": &"dng_trapdoor", "name": "Dungeon Trap Door", "scene": "res://ff27/scenes/props/glb_prop.tscn", "scale": 1.0, "subtype": &"decoration", "model": "res://ff27/assets/dungeon/Trap Door.glb"},
	{"id": &"dng_sword_mount", "name": "Dungeon Sword Wall Mount", "scene": "res://ff27/scenes/props/glb_prop.tscn", "scale": 1.0, "subtype": &"decoration", "model": "res://ff27/assets/dungeon/Sword Wall Mount.glb"},
	# Trees and (further down) the non-berry bushes each ship four palette variants: the base plus
	# three colour-shifted clones — identical geometry, only the trunk/foliage albedo is nudged
	# (verdant = lusher green, shade = deeper & cooler, amber = warmer & golden). They keep their
	# base's vegetation layer and HARVEST_WOOD kind; the biome tables (ZoneProfiles) mix them so a
	# stand of trees / bushes reads as natural variation instead of copy-pasted clones. Because they
	# share the existing meshes and the per-layer bucket caps are unchanged, the variety adds no
	# extra plants — only diversifies which species fill the same slots.
	# Each tree id now carries a "model" GLB (ModelMeshBuilder swaps it in at every spawn seam,
	# hiding the .tscn's placeholder trunk/canopy primitives); the oak/pine/willow variants map onto
	# the matching GLB variant set so a stand still reads as natural variation. model_height fits the
	# model to a consistent world height regardless of its native export scale.
	{"id": &"tree_oak", "name": "Oak Tree", "scene": "res://ff27/scenes/props/tree_oak.tscn", "scale": 1.0, "harvest": HARVEST_WOOD, "subtype": SUBTYPE_VEGETATION, "model": "res://ff27/assets/terrain/Tree.glb", "model_height": 6.0},
	{"id": &"tree_oak_verdant", "name": "Oak Tree (Verdant)", "scene": "res://ff27/scenes/props/tree_oak_verdant.tscn", "scale": 1.0, "harvest": HARVEST_WOOD, "subtype": SUBTYPE_VEGETATION, "model": "res://ff27/assets/terrain/Tree-QVOop92WmG.glb", "model_height": 6.0},
	{"id": &"tree_oak_shade", "name": "Oak Tree (Shade)", "scene": "res://ff27/scenes/props/tree_oak_shade.tscn", "scale": 1.0, "harvest": HARVEST_WOOD, "subtype": SUBTYPE_VEGETATION, "model": "res://ff27/assets/terrain/Tree-aVOxaHRPWe.glb", "model_height": 6.0},
	{"id": &"tree_oak_amber", "name": "Oak Tree (Amber)", "scene": "res://ff27/scenes/props/tree_oak_amber.tscn", "scale": 1.0, "harvest": HARVEST_WOOD, "subtype": SUBTYPE_VEGETATION, "model": "res://ff27/assets/terrain/Tree-qZtx0AHhcy.glb", "model_height": 6.0},
	{"id": &"tree_pine", "name": "Pine Tree", "scene": "res://ff27/scenes/props/tree_pine.tscn", "scale": 1.0, "harvest": HARVEST_WOOD, "subtype": SUBTYPE_VEGETATION, "model": "res://ff27/assets/terrain/Pine.glb", "model_height": 6.5},
	{"id": &"tree_pine_verdant", "name": "Pine Tree (Verdant)", "scene": "res://ff27/scenes/props/tree_pine_verdant.tscn", "scale": 1.0, "harvest": HARVEST_WOOD, "subtype": SUBTYPE_VEGETATION, "model": "res://ff27/assets/terrain/Pine-699sFuLCN2.glb", "model_height": 6.5},
	{"id": &"tree_pine_shade", "name": "Pine Tree (Shade)", "scene": "res://ff27/scenes/props/tree_pine_shade.tscn", "scale": 1.0, "harvest": HARVEST_WOOD, "subtype": SUBTYPE_VEGETATION, "model": "res://ff27/assets/terrain/Pine-79gmlLnweB.glb", "model_height": 6.5},
	{"id": &"tree_pine_amber", "name": "Pine Tree (Amber)", "scene": "res://ff27/scenes/props/tree_pine_amber.tscn", "scale": 1.0, "harvest": HARVEST_WOOD, "subtype": SUBTYPE_VEGETATION, "model": "res://ff27/assets/terrain/Pine-Zt62gceKXZ.glb", "model_height": 6.5},
	{"id": &"tree_willow", "name": "Willow Tree", "scene": "res://ff27/scenes/props/tree_willow.tscn", "scale": 1.0, "harvest": HARVEST_WOOD, "subtype": SUBTYPE_VEGETATION, "model": "res://ff27/assets/terrain/Twisted Tree.glb", "model_height": 6.0},
	{"id": &"tree_willow_verdant", "name": "Willow Tree (Verdant)", "scene": "res://ff27/scenes/props/tree_willow_verdant.tscn", "scale": 1.0, "harvest": HARVEST_WOOD, "subtype": SUBTYPE_VEGETATION, "model": "res://ff27/assets/terrain/Twisted Tree-7PDBpElkQr.glb", "model_height": 6.0},
	{"id": &"tree_willow_shade", "name": "Willow Tree (Shade)", "scene": "res://ff27/scenes/props/tree_willow_shade.tscn", "scale": 1.0, "harvest": HARVEST_WOOD, "subtype": SUBTYPE_VEGETATION, "model": "res://ff27/assets/terrain/Twisted Tree-8oraKn9m0x.glb", "model_height": 6.0},
	{"id": &"tree_willow_amber", "name": "Willow Tree (Amber)", "scene": "res://ff27/scenes/props/tree_willow_amber.tscn", "scale": 1.0, "harvest": HARVEST_WOOD, "subtype": SUBTYPE_VEGETATION, "model": "res://ff27/assets/terrain/Twisted Tree-9aWlx82xUf.glb", "model_height": 6.0},
	# The island palm — a tall canopy tree that also bears coconuts. Its scene carries the
	# HarvestableBush script (like the fruit trees) so [E] picks coconuts; the axe still
	# chops it for wood. The Island biome's tall-tree layer.
	# PROCEDURAL: PalmMeshBuilder.dress() (called by every spawn seam) builds a curved, variable-
	# height trunk + a constant-size frond head from the "palm_mesh" flag — replacing the old
	# split-GLB art. The trunk lengthens with age (apply_growth sets Trunk.scale.y) while the
	# canopy stays a fixed size, which a uniform root scale could never do.
	{"id": &"palm_tree", "name": "Palm Tree", "scene": "res://ff27/scenes/props/palm_tree.tscn", "scale": 1.0, "harvest": HARVEST_WOOD, "subtype": SUBTYPE_VEGETATION, "palm_mesh": true},
	# Base rock now uses the GLB boulder instead of the faceted-icosahedron dressing (rock_mesh dropped
	# here); the ore / gem MINERAL rocks below keep rock_mesh because their tinted ore/gem blobs have no
	# GLB equivalent (a flagged gap — see docs).
	{"id": &"rock", "name": "Rock", "scene": "res://ff27/scenes/props/rock.tscn", "scale": 1.0, "harvest": HARVEST_STONE, "subtype": SUBTYPE_STONE, "model": "res://ff27/assets/terrain/Rock Medium.glb", "model_height": 1.2},
	# Mineral rocks — the base rock body with ore nuggets / cut gems embedded in it. All
	# share one scene; RockMeshBuilder.dress() (called by every spawn seam) assigns the
	# faceted rock mesh and tints the blobs from mineral_color (gem_cut switches the blob
	# mesh from nugget to crystal). Mined with the pickaxe like the base rock, but their
	# yield_item overrides the tool's: an ore rock yields its ore, a gem rock its gem.
	# Scattered by each biome's minerals layer (ZoneProfiles.LAYER_MINERALS).
	{"id": &"rock_ore_iron", "name": "Iron Ore Rock", "scene": "res://ff27/scenes/props/rock_mineral.tscn", "scale": 1.0, "harvest": HARVEST_STONE, "subtype": SUBTYPE_STONE, "rock_mesh": true, "yield_item": "iron_ore", "mineral_color": Color(0.48, 0.36, 0.32)},
	{"id": &"rock_ore_copper", "name": "Copper Ore Rock", "scene": "res://ff27/scenes/props/rock_mineral.tscn", "scale": 1.0, "harvest": HARVEST_STONE, "subtype": SUBTYPE_STONE, "rock_mesh": true, "yield_item": "copper_ore", "mineral_color": Color(0.72, 0.45, 0.25)},
	{"id": &"rock_ore_tin", "name": "Tin Ore Rock", "scene": "res://ff27/scenes/props/rock_mineral.tscn", "scale": 1.0, "harvest": HARVEST_STONE, "subtype": SUBTYPE_STONE, "rock_mesh": true, "yield_item": "tin_ore", "mineral_color": Color(0.66, 0.67, 0.7)},
	{"id": &"rock_ore_silver", "name": "Silver Ore Rock", "scene": "res://ff27/scenes/props/rock_mineral.tscn", "scale": 1.0, "harvest": HARVEST_STONE, "subtype": SUBTYPE_STONE, "rock_mesh": true, "yield_item": "silver_ore", "mineral_color": Color(0.85, 0.87, 0.92)},
	{"id": &"rock_ore_gold", "name": "Gold Ore Rock", "scene": "res://ff27/scenes/props/rock_mineral.tscn", "scale": 1.0, "harvest": HARVEST_STONE, "subtype": SUBTYPE_STONE, "rock_mesh": true, "yield_item": "gold_ore", "mineral_color": Color(0.95, 0.78, 0.2)},
	{"id": &"rock_gem_quartz", "name": "Quartz Rock", "scene": "res://ff27/scenes/props/rock_mineral.tscn", "scale": 1.0, "harvest": HARVEST_STONE, "subtype": SUBTYPE_STONE, "rock_mesh": true, "yield_item": "quartz", "gem_cut": true, "mineral_color": Color(0.88, 0.85, 0.8)},
	{"id": &"rock_gem_amethyst", "name": "Amethyst Rock", "scene": "res://ff27/scenes/props/rock_mineral.tscn", "scale": 1.0, "harvest": HARVEST_STONE, "subtype": SUBTYPE_STONE, "rock_mesh": true, "yield_item": "amethyst", "gem_cut": true, "mineral_color": Color(0.6, 0.3, 0.85)},
	{"id": &"rock_gem_onyx", "name": "Onyx Rock", "scene": "res://ff27/scenes/props/rock_mineral.tscn", "scale": 1.0, "harvest": HARVEST_STONE, "subtype": SUBTYPE_STONE, "rock_mesh": true, "yield_item": "onyx", "gem_cut": true, "mineral_color": Color(0.12, 0.1, 0.14)},
	{"id": &"rock_gem_emerald", "name": "Emerald Rock", "scene": "res://ff27/scenes/props/rock_mineral.tscn", "scale": 1.0, "harvest": HARVEST_STONE, "subtype": SUBTYPE_STONE, "rock_mesh": true, "yield_item": "emerald", "gem_cut": true, "mineral_color": Color(0.1, 0.75, 0.35)},
	{"id": &"rock_gem_ruby", "name": "Ruby Rock", "scene": "res://ff27/scenes/props/rock_mineral.tscn", "scale": 1.0, "harvest": HARVEST_STONE, "subtype": SUBTYPE_STONE, "rock_mesh": true, "yield_item": "ruby", "gem_cut": true, "mineral_color": Color(0.85, 0.1, 0.2)},
	{"id": &"rock_gem_sapphire", "name": "Sapphire Rock", "scene": "res://ff27/scenes/props/rock_mineral.tscn", "scale": 1.0, "harvest": HARVEST_STONE, "subtype": SUBTYPE_STONE, "rock_mesh": true, "yield_item": "sapphire", "gem_cut": true, "mineral_color": Color(0.15, 0.3, 0.9)},
	{"id": &"rock_gem_opal", "name": "Opal Rock", "scene": "res://ff27/scenes/props/rock_mineral.tscn", "scale": 1.0, "harvest": HARVEST_STONE, "subtype": SUBTYPE_STONE, "rock_mesh": true, "yield_item": "opal", "gem_cut": true, "mineral_color": Color(0.9, 0.75, 0.85)},
	{"id": &"rock_gem_diamond", "name": "Diamond Rock", "scene": "res://ff27/scenes/props/rock_mineral.tscn", "scale": 1.0, "harvest": HARVEST_STONE, "subtype": SUBTYPE_STONE, "rock_mesh": true, "yield_item": "diamond", "gem_cut": true, "mineral_color": Color(0.92, 0.97, 1.0)},
	{"id": &"bench", "name": "Bench", "scene": "res://ff27/scenes/props/bench.tscn", "scale": 1.0},
	{"id": &"market_stall", "name": "Market Stall", "scene": "res://ff27/scenes/props/market_stall.tscn", "scale": 1.0},
	{"id": &"lantern_post", "name": "Lantern Post", "scene": "res://ff27/scenes/props/lantern_post.tscn", "scale": 1.0},
	{"id": &"sign_post", "name": "Sign Post", "scene": "res://ff27/scenes/props/sign_post.tscn", "scale": 1.0},
	{"id": &"chest", "name": "Treasure Chest", "scene": "res://ff27/scenes/terminals/normal_chest.tscn", "scale": 1.5},
	# Bushes — previously only scattered by WorldBuilder; now hand-placeable too. All bushes
	# (plain, thorn and berry) harvest as wood.
	# Plain + thorn bushes take the GLB bush body (thorn bushes keep their ThornHurtbox Area3D — only the
	# placeholder thorn cylinders are hidden). Berry bushes set model_keep_overlay so their coloured
	# procedural berries stay visible over the GLB body: there is NO berry-bush GLB in the set (the
	# missing-asset gap called out for the different-colour berry bushes — see docs).
	{"id": &"bush_plain", "name": "Bush", "scene": "res://ff27/scenes/props/bush_plain.tscn", "scale": 1.0, "harvest": HARVEST_WOOD, "subtype": SUBTYPE_VEGETATION, "model": "res://ff27/assets/terrain/Bush.glb", "model_height": 1.3},
	{"id": &"bush_plain_verdant", "name": "Bush (Verdant)", "scene": "res://ff27/scenes/props/bush_plain_verdant.tscn", "scale": 1.0, "harvest": HARVEST_WOOD, "subtype": SUBTYPE_VEGETATION, "model": "res://ff27/assets/terrain/Bushes.glb", "model_height": 1.3},
	{"id": &"bush_plain_shade", "name": "Bush (Shade)", "scene": "res://ff27/scenes/props/bush_plain_shade.tscn", "scale": 1.0, "harvest": HARVEST_WOOD, "subtype": SUBTYPE_VEGETATION, "model": "res://ff27/assets/terrain/Bush.glb", "model_height": 1.3},
	{"id": &"bush_plain_amber", "name": "Bush (Amber)", "scene": "res://ff27/scenes/props/bush_plain_amber.tscn", "scale": 1.0, "harvest": HARVEST_WOOD, "subtype": SUBTYPE_VEGETATION, "model": "res://ff27/assets/terrain/Bushes.glb", "model_height": 1.3},
	{"id": &"bush_thorn", "name": "Thorn Bush", "scene": "res://ff27/scenes/props/bush_thorn.tscn", "scale": 1.0, "harvest": HARVEST_WOOD, "subtype": SUBTYPE_VEGETATION, "model": "res://ff27/assets/terrain/Bush.glb", "model_height": 1.3},
	{"id": &"bush_thorn_verdant", "name": "Thorn Bush (Verdant)", "scene": "res://ff27/scenes/props/bush_thorn_verdant.tscn", "scale": 1.0, "harvest": HARVEST_WOOD, "subtype": SUBTYPE_VEGETATION, "model": "res://ff27/assets/terrain/Bushes.glb", "model_height": 1.3},
	{"id": &"bush_thorn_shade", "name": "Thorn Bush (Shade)", "scene": "res://ff27/scenes/props/bush_thorn_shade.tscn", "scale": 1.0, "harvest": HARVEST_WOOD, "subtype": SUBTYPE_VEGETATION, "model": "res://ff27/assets/terrain/Bush.glb", "model_height": 1.3},
	{"id": &"bush_thorn_amber", "name": "Thorn Bush (Amber)", "scene": "res://ff27/scenes/props/bush_thorn_amber.tscn", "scale": 1.0, "harvest": HARVEST_WOOD, "subtype": SUBTYPE_VEGETATION, "model": "res://ff27/assets/terrain/Bushes.glb", "model_height": 1.3},
	{"id": &"bush_blueberry", "name": "Blueberry Bush", "scene": "res://ff27/scenes/props/bush_blueberry.tscn", "scale": 1.0, "harvest": HARVEST_WOOD, "subtype": SUBTYPE_VEGETATION, "model": "res://ff27/assets/terrain/Bush.glb", "model_height": 1.3, "model_keep_overlay": true},
	{"id": &"bush_blackberry", "name": "Blackberry Bush", "scene": "res://ff27/scenes/props/bush_blackberry.tscn", "scale": 1.0, "harvest": HARVEST_WOOD, "subtype": SUBTYPE_VEGETATION, "model": "res://ff27/assets/terrain/Bushes.glb", "model_height": 1.3, "model_keep_overlay": true},
	{"id": &"bush_redberry", "name": "Redberry Bush", "scene": "res://ff27/scenes/props/bush_redberry.tscn", "scale": 1.0, "harvest": HARVEST_WOOD, "subtype": SUBTYPE_VEGETATION, "model": "res://ff27/assets/terrain/Bush.glb", "model_height": 1.3, "model_keep_overlay": true},
	{"id": &"bush_purpleberry", "name": "Purpleberry Bush", "scene": "res://ff27/scenes/props/bush_purpleberry.tscn", "scale": 1.0, "harvest": HARVEST_WOOD, "subtype": SUBTYPE_VEGETATION, "model": "res://ff27/assets/terrain/Bushes.glb", "model_height": 1.3, "model_keep_overlay": true},
	# Flowers — one uniquely-coloured bloom per territory. Like berry bushes they are both
	# hand-placeable here and scattered by WorldBuilder via each zone's vegetation table. They
	# carry no harvest kind (the axe/pickaxe ignore them); their own HarvestableFlower script
	# grants the flower item on an [E] interaction instead.
	# Each flower id maps to one of the GLB blooms (the whole plant is swapped — placeholder stem +
	# blossom hidden). NOTE: the GLB blooms carry their own baked colours, which won't always match the
	# flavour name (e.g. a "Crimson Rose" GLB may not be red) — a documented colour-identity drift,
	# since the set has generic flowers rather than one per named species.
	{"id": &"flower_frostbloom", "name": "Frostbloom", "scene": "res://ff27/scenes/props/flower_frostbloom.tscn", "scale": 1.0, "subtype": SUBTYPE_VEGETATION, "model": "res://ff27/assets/terrain/Flower Single.glb", "model_height": 0.7},
	{"id": &"flower_imperial_poppy", "name": "Imperial Poppy", "scene": "res://ff27/scenes/props/flower_imperial_poppy.tscn", "scale": 1.0, "subtype": SUBTYPE_VEGETATION, "model": "res://ff27/assets/terrain/Flower Petal.glb", "model_height": 0.7},
	{"id": &"flower_marsh_orchid", "name": "Marsh Orchid", "scene": "res://ff27/scenes/props/flower_marsh_orchid.tscn", "scale": 1.0, "subtype": SUBTYPE_VEGETATION, "model": "res://ff27/assets/terrain/Flower Single-GvfHo0roi3.glb", "model_height": 0.7},
	{"id": &"flower_highland_marigold", "name": "Highland Marigold", "scene": "res://ff27/scenes/props/flower_highland_marigold.tscn", "scale": 1.0, "subtype": SUBTYPE_VEGETATION, "model": "res://ff27/assets/terrain/Flower Petal-tzG4JcqYWs.glb", "model_height": 0.7},
	{"id": &"flower_crackweed_bloom", "name": "Crackweed Bloom", "scene": "res://ff27/scenes/props/flower_crackweed_bloom.tscn", "scale": 1.0, "subtype": SUBTYPE_VEGETATION, "model": "res://ff27/assets/terrain/Flower Petal-niuBUEJdvM.glb", "model_height": 0.7},
	# Five extra wildflower colours, scattered through the biomes' flower tables alongside the
	# signature blooms. Picked via HarvestableFlower for their (MATERIAL) petals.
	{"id": &"flower_goldcup", "name": "Goldcup", "scene": "res://ff27/scenes/props/flower_goldcup.tscn", "scale": 1.0, "subtype": SUBTYPE_VEGETATION, "model": "res://ff27/assets/terrain/Flower Petal-eVE0j49ux9.glb", "model_height": 0.7},
	{"id": &"flower_violet_bell", "name": "Violet Bell", "scene": "res://ff27/scenes/props/flower_violet_bell.tscn", "scale": 1.0, "subtype": SUBTYPE_VEGETATION, "model": "res://ff27/assets/terrain/Flower Petal-LqvxG9OBOU.glb", "model_height": 0.7},
	{"id": &"flower_coral_aster", "name": "Coral Aster", "scene": "res://ff27/scenes/props/flower_coral_aster.tscn", "scale": 1.0, "subtype": SUBTYPE_VEGETATION, "model": "res://ff27/assets/terrain/Flower Group.glb", "model_height": 0.7},
	{"id": &"flower_azure_star", "name": "Azure Star", "scene": "res://ff27/scenes/props/flower_azure_star.tscn", "scale": 1.0, "subtype": SUBTYPE_VEGETATION, "model": "res://ff27/assets/terrain/Flower Group-LqTljN6Wg2.glb", "model_height": 0.7},
	{"id": &"flower_crimson_rose", "name": "Crimson Rose", "scene": "res://ff27/scenes/props/flower_crimson_rose.tscn", "scale": 1.0, "subtype": SUBTYPE_VEGETATION, "model": "res://ff27/assets/terrain/Flowers.glb", "model_height": 0.7},
	# Fruit trees — short orchard trees harvested like bushes ([E] picks the fruit via
	# HarvestableBush with a fruit item id; the axe also chops them for wood). One per
	# natural territory, scattered as vegetation layer 2 (Fruit Trees).
	# Fruit trees swap to a deciduous GLB body but set model_keep_overlay so the procedural fruit in the
	# Berries container stays visible (there are no individual fruit GLBs — flagged gap). The cactus has
	# no cactus GLB either, so it keeps its full procedural mesh (no model).
	{"id": &"fruit_tree_apple", "name": "Apple Tree", "scene": "res://ff27/scenes/props/fruit_tree_apple.tscn", "scale": 1.0, "harvest": HARVEST_WOOD, "subtype": SUBTYPE_VEGETATION, "model": "res://ff27/assets/terrain/Tree-t9KbsfYdXz.glb", "model_height": 4.5, "model_keep_overlay": true},
	{"id": &"fruit_tree_frostplum", "name": "Frostplum Tree", "scene": "res://ff27/scenes/props/fruit_tree_frostplum.tscn", "scale": 1.0, "harvest": HARVEST_WOOD, "subtype": SUBTYPE_VEGETATION, "model": "res://ff27/assets/terrain/Birch Trees.glb", "model_height": 4.5, "model_keep_overlay": true},
	{"id": &"fruit_tree_bogfig", "name": "Bogfig Tree", "scene": "res://ff27/scenes/props/fruit_tree_bogfig.tscn", "scale": 1.0, "harvest": HARVEST_WOOD, "subtype": SUBTYPE_VEGETATION, "model": "res://ff27/assets/terrain/Twisted Tree-GVTsMmuzv7.glb", "model_height": 4.5, "model_keep_overlay": true},
	# The desert's "fruit tree": a saguaro-style cactus picked for cactus fruit ([E] via
	# HarvestableBush) and choppable for wood like the orchard trees. The saguaro Cactus GLB swaps in
	# for the procedural body; model_keep_overlay keeps the procedural fruit in the Berries container
	# visible over it (there is no individual fruit GLB — same as the orchard trees).
	{"id": &"fruit_tree_cactus", "name": "Cactus", "scene": "res://ff27/scenes/props/fruit_tree_cactus.tscn", "scale": 1.0, "harvest": HARVEST_WOOD, "subtype": SUBTYPE_VEGETATION, "model": "res://ff27/assets/terrain/Cactus.glb", "model_height": 3.0, "model_keep_overlay": true},
	# Desert flora — decorative GLB plants scattered through the Desert biome (succulents in the herb
	# layer, blooms in the flower layer; see ZoneProfiles' DESERT profile). Pure art on the generic
	# model_prop wrapper (collider only), so they scatter like the other flora with no bespoke scene.
	{"id": &"desert_aloe", "name": "Aloe Plant", "scene": "res://ff27/scenes/props/model_prop.tscn", "scale": 1.0, "subtype": SUBTYPE_VEGETATION, "model": "res://ff27/assets/terrain/Aloe plant.glb", "model_height": 0.8},
	{"id": &"desert_bromeliad", "name": "Bromeliad", "scene": "res://ff27/scenes/props/model_prop.tscn", "scale": 1.0, "subtype": SUBTYPE_VEGETATION, "model": "res://ff27/assets/terrain/Bromeliad.glb", "model_height": 0.7},
	{"id": &"desert_lily", "name": "Desert Lily", "scene": "res://ff27/scenes/props/model_prop.tscn", "scale": 1.0, "subtype": SUBTYPE_VEGETATION, "model": "res://ff27/assets/terrain/Desert lily.glb", "model_height": 1.0},
	{"id": &"desert_marigold", "name": "Desert Marigold", "scene": "res://ff27/scenes/props/model_prop.tscn", "scale": 1.0, "subtype": SUBTYPE_VEGETATION, "model": "res://ff27/assets/terrain/Desert marigold.glb", "model_height": 0.6},
	# Additional orchard fruit trees — picked for their fruit ([E] via HarvestableBush) and
	# choppable for wood like the others. Distributed across the temperate biomes' fruit-tree tables.
	{"id": &"fruit_tree_plum", "name": "Plum Tree", "scene": "res://ff27/scenes/props/fruit_tree_plum.tscn", "scale": 1.0, "harvest": HARVEST_WOOD, "subtype": SUBTYPE_VEGETATION, "model": "res://ff27/assets/terrain/Tree.glb", "model_height": 4.5, "model_keep_overlay": true},
	{"id": &"fruit_tree_peach", "name": "Peach Tree", "scene": "res://ff27/scenes/props/fruit_tree_peach.tscn", "scale": 1.0, "harvest": HARVEST_WOOD, "subtype": SUBTYPE_VEGETATION, "model": "res://ff27/assets/terrain/Maple Trees.glb", "model_height": 4.5, "model_keep_overlay": true},
	{"id": &"fruit_tree_pear", "name": "Pear Tree", "scene": "res://ff27/scenes/props/fruit_tree_pear.tscn", "scale": 1.0, "harvest": HARVEST_WOOD, "subtype": SUBTYPE_VEGETATION, "model": "res://ff27/assets/terrain/Tree-QVOop92WmG.glb", "model_height": 4.5, "model_keep_overlay": true},
	{"id": &"fruit_tree_cherry", "name": "Cherry Tree", "scene": "res://ff27/scenes/props/fruit_tree_cherry.tscn", "scale": 1.0, "harvest": HARVEST_WOOD, "subtype": SUBTYPE_VEGETATION, "model": "res://ff27/assets/terrain/Maple Trees.glb", "model_height": 4.5, "model_keep_overlay": true},
	{"id": &"fruit_tree_orange", "name": "Orange Tree", "scene": "res://ff27/scenes/props/fruit_tree_orange.tscn", "scale": 1.0, "harvest": HARVEST_WOOD, "subtype": SUBTYPE_VEGETATION, "model": "res://ff27/assets/terrain/Tree-aVOxaHRPWe.glb", "model_height": 4.5, "model_keep_overlay": true},
	{"id": &"fruit_tree_mango", "name": "Mango Tree", "scene": "res://ff27/scenes/props/fruit_tree_mango.tscn", "scale": 1.0, "harvest": HARVEST_WOOD, "subtype": SUBTYPE_VEGETATION, "model": "res://ff27/assets/terrain/Tree-qZtx0AHhcy.glb", "model_height": 4.5, "model_keep_overlay": true},
	# Herbs — small pickable plants ([E] via HarvestableFlower with an herb item id).
	# Vegetation layer 4 (Herbs); no harvest kind, the axe/pickaxe ignore them.
	# Herbs take small leafy-plant GLBs (whole plant swapped). onion/leeks have no allium GLB in the set
	# (gap) — mapped to the generic plant models as the closest stand-in.
	{"id": &"herb_wintermint", "name": "Wintermint", "scene": "res://ff27/scenes/props/herb_wintermint.tscn", "scale": 1.0, "subtype": SUBTYPE_VEGETATION, "model": "res://ff27/assets/terrain/Plant.glb", "model_height": 0.55},
	{"id": &"herb_sagebrush", "name": "Sagebrush", "scene": "res://ff27/scenes/props/herb_sagebrush.tscn", "scale": 1.0, "subtype": SUBTYPE_VEGETATION, "model": "res://ff27/assets/terrain/Plant-xH5gNlQxAZ.glb", "model_height": 0.55},
	{"id": &"herb_marshroot", "name": "Marshroot", "scene": "res://ff27/scenes/props/herb_marshroot.tscn", "scale": 1.0, "subtype": SUBTYPE_VEGETATION, "model": "res://ff27/assets/terrain/Fern.glb", "model_height": 0.6},
	# Culinary herbs — small pickable plants ([E] via HarvestableFlower with a HERB item id).
	{"id": &"herb_mint", "name": "Mint", "scene": "res://ff27/scenes/props/herb_mint.tscn", "scale": 1.0, "subtype": SUBTYPE_VEGETATION, "model": "res://ff27/assets/terrain/Plant.glb", "model_height": 0.5},
	{"id": &"herb_thyme", "name": "Thyme", "scene": "res://ff27/scenes/props/herb_thyme.tscn", "scale": 1.0, "subtype": SUBTYPE_VEGETATION, "model": "res://ff27/assets/terrain/Clover.glb", "model_height": 0.45},
	{"id": &"herb_rosemary", "name": "Rosemary", "scene": "res://ff27/scenes/props/herb_rosemary.tscn", "scale": 1.0, "subtype": SUBTYPE_VEGETATION, "model": "res://ff27/assets/terrain/Plant-xH5gNlQxAZ.glb", "model_height": 0.55},
	{"id": &"herb_onion", "name": "Onion", "scene": "res://ff27/scenes/props/herb_onion.tscn", "scale": 1.0, "subtype": SUBTYPE_VEGETATION, "model": "res://ff27/assets/terrain/Plant.glb", "model_height": 0.45},
	{"id": &"herb_leeks", "name": "Leeks", "scene": "res://ff27/scenes/props/herb_leeks.tscn", "scale": 1.0, "subtype": SUBTYPE_VEGETATION, "model": "res://ff27/assets/terrain/Plant-xH5gNlQxAZ.glb", "model_height": 0.6},
	{"id": &"herb_basil", "name": "Basil", "scene": "res://ff27/scenes/props/herb_basil.tscn", "scale": 1.0, "subtype": SUBTYPE_VEGETATION, "model": "res://ff27/assets/terrain/Fern.glb", "model_height": 0.5},
	# Grass tufts — picked for grain ([E] via HarvestableFlower). Vegetation layer 7 (Grass).
	{"id": &"grass_tuft_meadow", "name": "Meadow Grass", "scene": "res://ff27/scenes/props/grass_tuft_meadow.tscn", "scale": 1.0, "subtype": SUBTYPE_VEGETATION, "model": "res://ff27/assets/terrain/Grass.glb", "model_height": 0.7},
	{"id": &"grass_tuft_marsh", "name": "Marsh Grass", "scene": "res://ff27/scenes/props/grass_tuft_marsh.tscn", "scale": 1.0, "subtype": SUBTYPE_VEGETATION, "model": "res://ff27/assets/terrain/Tall Grass.glb", "model_height": 0.85},
	# Aquatic plants — root in the shallow water bed and poke above the surface (Aquatic layer).
	# AquaticMeshBuilder.dress() builds their blade meshes (the .tscn is a placeholder Body). Spawned
	# at full size by the scatter so they always clear the water; no harvest kind (pure dressing).
	{"id": &"reed", "name": "Reeds", "scene": "res://ff27/scenes/props/reed.tscn", "scale": 0.5, "subtype": SUBTYPE_VEGETATION, "aquatic_mesh": true, "aquatic_kind": &"reed"},
	{"id": &"cattail", "name": "Cattails", "scene": "res://ff27/scenes/props/cattail.tscn", "scale": 0.5, "subtype": SUBTYPE_VEGETATION, "aquatic_mesh": true, "aquatic_kind": &"cattail"},
	# Mushrooms — one uniquely-coloured cluster per territory. Unlike flowers (scattered by the
	# vegetation mask) these are placed one-per-zone via the mushroom spawn table (see
	# ZoneData.MUSHROOM_SPAWN_TABLES + WorldBuilder._build_mushrooms), mirroring how NPCs spawn.
	# They are also hand-placeable here. Like flowers they carry no harvest kind (the axe/pickaxe
	# ignore them); their HarvestableMushroom script grants the mushroom item on an [E] gather.
	# Two mushroom GLBs cover the five flavours (cap + stem swapped, soil base hidden); colours come
	# from the GLB, so the per-species colour identity is approximate (documented).
	{"id": &"mushroom_frostcap", "name": "Frostcap", "scene": "res://ff27/scenes/props/mushroom_frostcap.tscn", "scale": 1.0, "subtype": SUBTYPE_VEGETATION, "model": "res://ff27/assets/terrain/Mushroom.glb", "model_height": 0.55},
	{"id": &"mushroom_imperial_toadstool", "name": "Imperial Toadstool", "scene": "res://ff27/scenes/props/mushroom_imperial_toadstool.tscn", "scale": 1.0, "subtype": SUBTYPE_VEGETATION, "model": "res://ff27/assets/terrain/Mushroom.glb", "model_height": 0.6},
	{"id": &"mushroom_bog_glowshroom", "name": "Bog Glowshroom", "scene": "res://ff27/scenes/props/mushroom_bog_glowshroom.tscn", "scale": 1.0, "subtype": SUBTYPE_VEGETATION, "model": "res://ff27/assets/terrain/Mushroom.glb", "model_height": 0.55},
	{"id": &"mushroom_scrapcap", "name": "Scrapcap", "scene": "res://ff27/scenes/props/mushroom_scrapcap.tscn", "scale": 1.0, "subtype": SUBTYPE_VEGETATION, "model": "res://ff27/assets/terrain/Mushroom Laetiporus.glb", "model_height": 0.5},
	{"id": &"mushroom_concrete_morel", "name": "Concrete Morel", "scene": "res://ff27/scenes/props/mushroom_concrete_morel.tscn", "scale": 1.0, "subtype": SUBTYPE_VEGETATION, "model": "res://ff27/assets/terrain/Mushroom Laetiporus.glb", "model_height": 0.5},

	# ── New GLB decorations (dev-menu placeable) ───────────────────────────────
	# Every new ff27/assets GLB that isn't already wired into a gameplay id above is exposed here as a
	# hand-placeable decoration so the whole asset set is usable from build mode (and, via the same
	# registry, the scatter). They reuse lightweight wrappers: tree_oak / bush_plain / rock give a
	# collider + harvest kind so the new trees/bushes/rocks chop and mine like the originals; the rest
	# use the bare model_prop wrapper (small collider, no harvest). ModelMeshBuilder swaps the GLB in
	# and hides the wrapper's placeholder mesh; model_height fits upright models, model_size fits flat
	# ones. None of these feed the biome scatter tables (they're set-dressing) — adding one to a
	# ZoneProfiles layer table would scatter it too.

	# Extra & dead trees (choppable: tree_oak wrapper).
	{"id": &"deco_tree_pine_cluster", "name": "Pine Cluster", "scene": "res://ff27/scenes/props/tree_oak.tscn", "scale": 1.0, "harvest": HARVEST_WOOD, "subtype": SUBTYPE_VEGETATION, "model": "res://ff27/assets/terrain/Pine Trees.glb", "model_height": 6.5},
	{"id": &"deco_tree_pine_tall", "name": "Pine Tree (Tall)", "scene": "res://ff27/scenes/props/tree_oak.tscn", "scale": 1.0, "harvest": HARVEST_WOOD, "subtype": SUBTYPE_VEGETATION, "model": "res://ff27/assets/terrain/Pine-rfnxJv0Rqa.glb", "model_height": 6.5},
	{"id": &"deco_tree_birch", "name": "Birch Tree", "scene": "res://ff27/scenes/props/tree_oak.tscn", "scale": 1.0, "harvest": HARVEST_WOOD, "subtype": SUBTYPE_VEGETATION, "model": "res://ff27/assets/terrain/Birch Trees.glb", "model_height": 6.0},
	{"id": &"deco_tree_maple", "name": "Maple Tree", "scene": "res://ff27/scenes/props/tree_oak.tscn", "scale": 1.0, "harvest": HARVEST_WOOD, "subtype": SUBTYPE_VEGETATION, "model": "res://ff27/assets/terrain/Maple Trees.glb", "model_height": 6.0},
	{"id": &"deco_tree_cluster", "name": "Tree Cluster", "scene": "res://ff27/scenes/props/tree_oak.tscn", "scale": 1.0, "harvest": HARVEST_WOOD, "subtype": SUBTYPE_VEGETATION, "model": "res://ff27/assets/terrain/Trees.glb", "model_height": 6.0},
	{"id": &"deco_tree_dead", "name": "Dead Tree", "scene": "res://ff27/scenes/props/tree_oak.tscn", "scale": 1.0, "harvest": HARVEST_WOOD, "subtype": SUBTYPE_VEGETATION, "model": "res://ff27/assets/terrain/Dead Tree.glb", "model_height": 5.0},
	{"id": &"deco_tree_dead_2", "name": "Dead Tree 2", "scene": "res://ff27/scenes/props/tree_oak.tscn", "scale": 1.0, "harvest": HARVEST_WOOD, "subtype": SUBTYPE_VEGETATION, "model": "res://ff27/assets/terrain/Dead Tree-CD4edbPSGm.glb", "model_height": 5.0},
	{"id": &"deco_tree_dead_3", "name": "Dead Tree 3", "scene": "res://ff27/scenes/props/tree_oak.tscn", "scale": 1.0, "harvest": HARVEST_WOOD, "subtype": SUBTYPE_VEGETATION, "model": "res://ff27/assets/terrain/Dead Tree-Mcd2zYqyww.glb", "model_height": 5.0},
	{"id": &"deco_tree_dead_4", "name": "Dead Tree 4", "scene": "res://ff27/scenes/props/tree_oak.tscn", "scale": 1.0, "harvest": HARVEST_WOOD, "subtype": SUBTYPE_VEGETATION, "model": "res://ff27/assets/terrain/Dead Tree-MlmK5488ou.glb", "model_height": 5.0},
	{"id": &"deco_tree_dead_5", "name": "Dead Tree 5", "scene": "res://ff27/scenes/props/tree_oak.tscn", "scale": 1.0, "harvest": HARVEST_WOOD, "subtype": SUBTYPE_VEGETATION, "model": "res://ff27/assets/terrain/Dead Tree-n8FhMgMldD.glb", "model_height": 5.0},
	{"id": &"deco_tree_dead_cluster", "name": "Dead Tree Cluster", "scene": "res://ff27/scenes/props/tree_oak.tscn", "scale": 1.0, "harvest": HARVEST_WOOD, "subtype": SUBTYPE_VEGETATION, "model": "res://ff27/assets/terrain/Dead Trees.glb", "model_height": 5.0},
	{"id": &"deco_tree_dead_cluster_2", "name": "Dead Tree Cluster 2", "scene": "res://ff27/scenes/props/tree_oak.tscn", "scale": 1.0, "harvest": HARVEST_WOOD, "subtype": SUBTYPE_VEGETATION, "model": "res://ff27/assets/terrain/Dead Trees-F5I0Q7TwO5.glb", "model_height": 5.0},

	# Extra bushes (choppable: bush_plain wrapper) + low ground cover (model_prop, no harvest).
	{"id": &"deco_bush_flowering", "name": "Flowering Bush", "scene": "res://ff27/scenes/props/bush_plain.tscn", "scale": 1.0, "harvest": HARVEST_WOOD, "subtype": SUBTYPE_VEGETATION, "model": "res://ff27/assets/terrain/Bush with Flowers.glb", "model_height": 1.4},
	{"id": &"deco_bush_flower_cluster", "name": "Flower Bush Cluster", "scene": "res://ff27/scenes/props/bush_plain.tscn", "scale": 1.0, "harvest": HARVEST_WOOD, "subtype": SUBTYPE_VEGETATION, "model": "res://ff27/assets/terrain/Flower Bushes.glb", "model_height": 1.3},
	{"id": &"deco_clover", "name": "Clover Patch", "scene": "res://ff27/scenes/props/model_prop.tscn", "scale": 1.0, "subtype": SUBTYPE_VEGETATION, "model": "res://ff27/assets/terrain/Clover-u5SOgBFiut.glb", "model_size": 0.5},
	{"id": &"deco_plant_big", "name": "Big Plant", "scene": "res://ff27/scenes/props/model_prop.tscn", "scale": 1.0, "subtype": SUBTYPE_VEGETATION, "model": "res://ff27/assets/terrain/Plant Big.glb", "model_height": 0.9},
	{"id": &"deco_plant_big_2", "name": "Big Plant 2", "scene": "res://ff27/scenes/props/model_prop.tscn", "scale": 1.0, "subtype": SUBTYPE_VEGETATION, "model": "res://ff27/assets/terrain/Plant Big-MbhbP7JrTI.glb", "model_height": 0.9},
	{"id": &"deco_grass_wispy", "name": "Wispy Grass", "scene": "res://ff27/scenes/props/model_prop.tscn", "scale": 1.0, "subtype": SUBTYPE_VEGETATION, "model": "res://ff27/assets/terrain/Grass Wispy.glb", "model_height": 0.7},
	{"id": &"deco_grass_wispy_2", "name": "Wispy Grass 2", "scene": "res://ff27/scenes/props/model_prop.tscn", "scale": 1.0, "subtype": SUBTYPE_VEGETATION, "model": "res://ff27/assets/terrain/Grass Wispy-Msr9zx66VU.glb", "model_height": 0.7},

	# Extra rocks (mineable: rock wrapper) + pebbles / path stones (model_prop).
	{"id": &"deco_rock_cluster", "name": "Rock Cluster", "scene": "res://ff27/scenes/props/rock.tscn", "scale": 1.0, "harvest": HARVEST_STONE, "subtype": SUBTYPE_STONE, "model": "res://ff27/assets/terrain/Rocks.glb", "model_height": 1.4},
	{"id": &"deco_rock_medium_2", "name": "Rock (Medium 2)", "scene": "res://ff27/scenes/props/rock.tscn", "scale": 1.0, "harvest": HARVEST_STONE, "subtype": SUBTYPE_STONE, "model": "res://ff27/assets/terrain/Rock Medium-JQxF95498B.glb", "model_height": 1.2},
	{"id": &"deco_rock_medium_3", "name": "Rock (Medium 3)", "scene": "res://ff27/scenes/props/rock.tscn", "scale": 1.0, "harvest": HARVEST_STONE, "subtype": SUBTYPE_STONE, "model": "res://ff27/assets/terrain/Rock Medium-s1OJ3bBzqc.glb", "model_height": 1.2},
	{"id": &"deco_pebble_round", "name": "Pebble (Round)", "scene": "res://ff27/scenes/props/model_prop.tscn", "scale": 1.0, "harvest": HARVEST_STONE, "subtype": SUBTYPE_STONE, "model": "res://ff27/assets/terrain/Pebble Round.glb", "model_size": 0.5},
	{"id": &"deco_pebble_round_2", "name": "Pebble (Round 2)", "scene": "res://ff27/scenes/props/model_prop.tscn", "scale": 1.0, "harvest": HARVEST_STONE, "subtype": SUBTYPE_STONE, "model": "res://ff27/assets/terrain/Pebble Round-KYtJ6JNXh2.glb", "model_size": 0.5},
	{"id": &"deco_pebble_round_3", "name": "Pebble (Round 3)", "scene": "res://ff27/scenes/props/model_prop.tscn", "scale": 1.0, "harvest": HARVEST_STONE, "subtype": SUBTYPE_STONE, "model": "res://ff27/assets/terrain/Pebble Round-icVsN3lmVy.glb", "model_size": 0.5},
	{"id": &"deco_pebble_round_4", "name": "Pebble (Round 4)", "scene": "res://ff27/scenes/props/model_prop.tscn", "scale": 1.0, "harvest": HARVEST_STONE, "subtype": SUBTYPE_STONE, "model": "res://ff27/assets/terrain/Pebble Round-kAMfq1uJUY.glb", "model_size": 0.5},
	{"id": &"deco_pebble_round_5", "name": "Pebble (Round 5)", "scene": "res://ff27/scenes/props/model_prop.tscn", "scale": 1.0, "harvest": HARVEST_STONE, "subtype": SUBTYPE_STONE, "model": "res://ff27/assets/terrain/Pebble Round-nMf8LHOsbM.glb", "model_size": 0.5},
	{"id": &"deco_pebble_square", "name": "Pebble (Square)", "scene": "res://ff27/scenes/props/model_prop.tscn", "scale": 1.0, "harvest": HARVEST_STONE, "subtype": SUBTYPE_STONE, "model": "res://ff27/assets/terrain/Pebble Square.glb", "model_size": 0.5},
	{"id": &"deco_pebble_square_2", "name": "Pebble (Square 2)", "scene": "res://ff27/scenes/props/model_prop.tscn", "scale": 1.0, "harvest": HARVEST_STONE, "subtype": SUBTYPE_STONE, "model": "res://ff27/assets/terrain/Pebble Square-2YtLzwgsWp.glb", "model_size": 0.5},
	{"id": &"deco_pebble_square_3", "name": "Pebble (Square 3)", "scene": "res://ff27/scenes/props/model_prop.tscn", "scale": 1.0, "harvest": HARVEST_STONE, "subtype": SUBTYPE_STONE, "model": "res://ff27/assets/terrain/Pebble Square-6juX57sLHe.glb", "model_size": 0.5},
	{"id": &"deco_pebble_square_4", "name": "Pebble (Square 4)", "scene": "res://ff27/scenes/props/model_prop.tscn", "scale": 1.0, "harvest": HARVEST_STONE, "subtype": SUBTYPE_STONE, "model": "res://ff27/assets/terrain/Pebble Square-Mm4RMgwNO8.glb", "model_size": 0.5},
	{"id": &"deco_pebble_square_5", "name": "Pebble (Square 5)", "scene": "res://ff27/scenes/props/model_prop.tscn", "scale": 1.0, "harvest": HARVEST_STONE, "subtype": SUBTYPE_STONE, "model": "res://ff27/assets/terrain/Pebble Square-l5XiYQj1oD.glb", "model_size": 0.5},
	{"id": &"deco_pebble_square_6", "name": "Pebble (Square 6)", "scene": "res://ff27/scenes/props/model_prop.tscn", "scale": 1.0, "harvest": HARVEST_STONE, "subtype": SUBTYPE_STONE, "model": "res://ff27/assets/terrain/Pebble Square-s71L3q1nXN.glb", "model_size": 0.5},
	{"id": &"deco_path_round_sm", "name": "Path Stone (Round S)", "scene": "res://ff27/scenes/props/model_prop.tscn", "scale": 1.0, "subtype": SUBTYPE_STONE, "model": "res://ff27/assets/terrain/Rock Path Round Small.glb", "model_size": 1.0},
	{"id": &"deco_path_round_sm_2", "name": "Path Stone (Round S2)", "scene": "res://ff27/scenes/props/model_prop.tscn", "scale": 1.0, "subtype": SUBTYPE_STONE, "model": "res://ff27/assets/terrain/Rock Path Round Small-GMttpOEFKT.glb", "model_size": 1.0},
	{"id": &"deco_path_round_sm_3", "name": "Path Stone (Round S3)", "scene": "res://ff27/scenes/props/model_prop.tscn", "scale": 1.0, "subtype": SUBTYPE_STONE, "model": "res://ff27/assets/terrain/Rock Path Round Small-yHEdadj5I0.glb", "model_size": 1.0},
	{"id": &"deco_path_round_thin", "name": "Path Stone (Round Thin)", "scene": "res://ff27/scenes/props/model_prop.tscn", "scale": 1.0, "subtype": SUBTYPE_STONE, "model": "res://ff27/assets/terrain/Rock Path Round Thin.glb", "model_size": 1.0},
	{"id": &"deco_path_round_wide", "name": "Path Stone (Round Wide)", "scene": "res://ff27/scenes/props/model_prop.tscn", "scale": 1.0, "subtype": SUBTYPE_STONE, "model": "res://ff27/assets/terrain/Rock Path Round Wide.glb", "model_size": 1.3},
	{"id": &"deco_path_sq_sm", "name": "Path Stone (Square S)", "scene": "res://ff27/scenes/props/model_prop.tscn", "scale": 1.0, "subtype": SUBTYPE_STONE, "model": "res://ff27/assets/terrain/Rock Path Square Smal.glb", "model_size": 1.0},
	{"id": &"deco_path_sq_sm_2", "name": "Path Stone (Square S2)", "scene": "res://ff27/scenes/props/model_prop.tscn", "scale": 1.0, "subtype": SUBTYPE_STONE, "model": "res://ff27/assets/terrain/Rock Path Square Smal-cI9XBpVijV.glb", "model_size": 1.0},
	{"id": &"deco_path_sq_sm_3", "name": "Path Stone (Square S3)", "scene": "res://ff27/scenes/props/model_prop.tscn", "scale": 1.0, "subtype": SUBTYPE_STONE, "model": "res://ff27/assets/terrain/Rock Path Square Smal-w4TKZMjjcw.glb", "model_size": 1.0},
	{"id": &"deco_path_sq_thin", "name": "Path Stone (Square Thin)", "scene": "res://ff27/scenes/props/model_prop.tscn", "scale": 1.0, "subtype": SUBTYPE_STONE, "model": "res://ff27/assets/terrain/Rock Path Square Thin.glb", "model_size": 1.0},
	{"id": &"deco_path_sq_wide", "name": "Path Stone (Square Wide)", "scene": "res://ff27/scenes/props/model_prop.tscn", "scale": 1.0, "subtype": SUBTYPE_STONE, "model": "res://ff27/assets/terrain/Rock Path Square Wide.glb", "model_size": 1.3},

	# Loot / treasure props (model_prop wrapper, decoration subtype).
	{"id": &"prop_chest", "name": "Chest (decor)", "scene": "res://ff27/scenes/props/model_prop.tscn", "scale": 1.0, "model": "res://ff27/assets/props/Chest.glb", "model_height": 0.8},
	{"id": &"prop_skull", "name": "Skull", "scene": "res://ff27/scenes/props/model_prop.tscn", "scale": 1.0, "model": "res://ff27/assets/props/Skull.glb", "model_size": 0.35},
	{"id": &"prop_skull_2", "name": "Skull 2", "scene": "res://ff27/scenes/props/model_prop.tscn", "scale": 1.0, "model": "res://ff27/assets/props/Skull-ExZmhOIjka.glb", "model_size": 0.35},
	{"id": &"prop_skull_coin", "name": "Skull Coin", "scene": "res://ff27/scenes/props/model_prop.tscn", "scale": 1.0, "model": "res://ff27/assets/props/Skull Coin.glb", "model_size": 0.25},
	{"id": &"prop_bone", "name": "Bone", "scene": "res://ff27/scenes/props/model_prop.tscn", "scale": 1.0, "model": "res://ff27/assets/props/Bone.glb", "model_size": 0.5},
	{"id": &"prop_fish_bone", "name": "Fish Bone", "scene": "res://ff27/scenes/props/model_prop.tscn", "scale": 1.0, "model": "res://ff27/assets/props/Fish Bone.glb", "model_size": 0.45},
	{"id": &"prop_crown", "name": "Crown", "scene": "res://ff27/scenes/props/model_prop.tscn", "scale": 1.0, "model": "res://ff27/assets/props/Crown.glb", "model_size": 0.35},
	{"id": &"prop_chalice", "name": "Chalice", "scene": "res://ff27/scenes/props/model_prop.tscn", "scale": 1.0, "model": "res://ff27/assets/props/Chalice.glb", "model_height": 0.35},
	{"id": &"prop_coin", "name": "Coin", "scene": "res://ff27/scenes/props/model_prop.tscn", "scale": 1.0, "model": "res://ff27/assets/props/Coin.glb", "model_size": 0.2},
	{"id": &"prop_coin_pouch", "name": "Coin Pouch", "scene": "res://ff27/scenes/props/model_prop.tscn", "scale": 1.0, "model": "res://ff27/assets/props/Coin Pouch.glb", "model_size": 0.35},
	{"id": &"prop_gold_ingots", "name": "Gold Ingots", "scene": "res://ff27/scenes/props/model_prop.tscn", "scale": 1.0, "model": "res://ff27/assets/props/Gold Ingots.glb", "model_size": 0.5},
	{"id": &"prop_star_coin", "name": "Star Coin", "scene": "res://ff27/scenes/props/model_prop.tscn", "scale": 1.0, "model": "res://ff27/assets/props/Star Coin.glb", "model_size": 0.2},
	{"id": &"prop_mineral", "name": "Mineral Crystal", "scene": "res://ff27/scenes/props/model_prop.tscn", "scale": 1.0, "model": "res://ff27/assets/props/Mineral.glb", "model_size": 0.5},
	{"id": &"prop_padlock", "name": "Padlock", "scene": "res://ff27/scenes/props/model_prop.tscn", "scale": 1.0, "model": "res://ff27/assets/props/Padlock.glb", "model_size": 0.3},
	{"id": &"prop_parchment", "name": "Parchment", "scene": "res://ff27/scenes/props/model_prop.tscn", "scale": 1.0, "model": "res://ff27/assets/props/Parchment.glb", "model_size": 0.4},
	{"id": &"prop_book", "name": "Book", "scene": "res://ff27/scenes/props/model_prop.tscn", "scale": 1.0, "model": "res://ff27/assets/props/Book-LC0w7VI75u.glb", "model_size": 0.3},
	{"id": &"prop_book_2", "name": "Book 2", "scene": "res://ff27/scenes/props/model_prop.tscn", "scale": 1.0, "model": "res://ff27/assets/props/Book-h3Wh4fxSQX.glb", "model_size": 0.3},
	{"id": &"prop_book_open", "name": "Book (Open)", "scene": "res://ff27/scenes/props/model_prop.tscn", "scale": 1.0, "model": "res://ff27/assets/props/Book Open.glb", "model_size": 0.4},
	{"id": &"prop_open_book", "name": "Open Book", "scene": "res://ff27/scenes/props/model_prop.tscn", "scale": 1.0, "model": "res://ff27/assets/props/Open Book.glb", "model_size": 0.4},
	{"id": &"prop_open_book_2", "name": "Open Book 2", "scene": "res://ff27/scenes/props/model_prop.tscn", "scale": 1.0, "model": "res://ff27/assets/props/Open Book-1A07aI9j2d.glb", "model_size": 0.4},
	{"id": &"prop_open_book_3", "name": "Open Book 3", "scene": "res://ff27/scenes/props/model_prop.tscn", "scale": 1.0, "model": "res://ff27/assets/props/Open Book-JEDMpG0UIR.glb", "model_size": 0.4},
	{"id": &"prop_snowflake", "name": "Snowflake", "scene": "res://ff27/scenes/props/model_prop.tscn", "scale": 1.0, "model": "res://ff27/assets/props/Snowflake.glb", "model_size": 0.4},

	# Gear-as-decoration (model_prop wrapper, decoration subtype). The SAME GLBs are also worn on the
	# character via EquipmentData / PlayerAvatar; these entries make them placeable set-dressing too.
	{"id": &"deco_sword", "name": "Sword", "scene": "res://ff27/scenes/props/model_prop.tscn", "scale": 1.0, "model": "res://ff27/assets/gear/Sword.glb", "model_height": 1.0},
	{"id": &"deco_sword_2", "name": "Sword 2", "scene": "res://ff27/scenes/props/model_prop.tscn", "scale": 1.0, "model": "res://ff27/assets/gear/Sword-9lLmH8Et4K.glb", "model_height": 1.0},
	{"id": &"deco_claymore", "name": "Claymore", "scene": "res://ff27/scenes/props/model_prop.tscn", "scale": 1.0, "model": "res://ff27/assets/gear/Claymore.glb", "model_height": 1.3},
	{"id": &"deco_dagger", "name": "Dagger", "scene": "res://ff27/scenes/props/model_prop.tscn", "scale": 1.0, "model": "res://ff27/assets/gear/Dagger.glb", "model_height": 0.5},
	{"id": &"deco_knife", "name": "Knife", "scene": "res://ff27/scenes/props/model_prop.tscn", "scale": 1.0, "model": "res://ff27/assets/gear/Knife.glb", "model_height": 0.4},
	{"id": &"deco_axe_double", "name": "Double Axe", "scene": "res://ff27/scenes/props/model_prop.tscn", "scale": 1.0, "model": "res://ff27/assets/gear/Axe Double.glb", "model_height": 1.0},
	{"id": &"deco_axe_small", "name": "Small Axe", "scene": "res://ff27/scenes/props/model_prop.tscn", "scale": 1.0, "model": "res://ff27/assets/gear/Axe Small.glb", "model_height": 0.7},
	{"id": &"deco_hammer", "name": "War Hammer", "scene": "res://ff27/scenes/props/model_prop.tscn", "scale": 1.0, "model": "res://ff27/assets/gear/Doublesided Hammer.glb", "model_height": 1.0},
	{"id": &"deco_scythe", "name": "Scythe", "scene": "res://ff27/scenes/props/model_prop.tscn", "scale": 1.0, "model": "res://ff27/assets/gear/Scythe.glb", "model_height": 1.5},
	{"id": &"deco_spear", "name": "Spear", "scene": "res://ff27/scenes/props/model_prop.tscn", "scale": 1.0, "model": "res://ff27/assets/gear/Spear.glb", "model_height": 1.8},
	{"id": &"deco_bow", "name": "Wooden Bow", "scene": "res://ff27/scenes/props/model_prop.tscn", "scale": 1.0, "model": "res://ff27/assets/gear/Wooden Bow.glb", "model_height": 1.2},
	{"id": &"deco_arrow", "name": "Arrow", "scene": "res://ff27/scenes/props/model_prop.tscn", "scale": 1.0, "model": "res://ff27/assets/gear/Arrow.glb", "model_size": 0.8},
	{"id": &"deco_armor_leather", "name": "Leather Armor", "scene": "res://ff27/scenes/props/model_prop.tscn", "scale": 1.0, "model": "res://ff27/assets/gear/Armor Leather.glb", "model_height": 1.0},
	{"id": &"deco_armor_metal", "name": "Metal Armor", "scene": "res://ff27/scenes/props/model_prop.tscn", "scale": 1.0, "model": "res://ff27/assets/gear/Armor Metal.glb", "model_height": 1.0},
	{"id": &"deco_armor_golden", "name": "Golden Armor", "scene": "res://ff27/scenes/props/model_prop.tscn", "scale": 1.0, "model": "res://ff27/assets/gear/Armor Golden.glb", "model_height": 1.0},
	{"id": &"deco_shield_round", "name": "Round Shield", "scene": "res://ff27/scenes/props/model_prop.tscn", "scale": 1.0, "model": "res://ff27/assets/gear/Shield Round.glb", "model_height": 0.7},
	{"id": &"deco_shield_round_2", "name": "Round Shield 2", "scene": "res://ff27/scenes/props/model_prop.tscn", "scale": 1.0, "model": "res://ff27/assets/gear/Shield Round-lWajrVXcnA.glb", "model_height": 0.7},
	{"id": &"deco_shield_heater", "name": "Heater Shield", "scene": "res://ff27/scenes/props/model_prop.tscn", "scale": 1.0, "model": "res://ff27/assets/gear/Shield Heater.glb", "model_height": 0.8},
	{"id": &"deco_shield_heater_2", "name": "Heater Shield 2", "scene": "res://ff27/scenes/props/model_prop.tscn", "scale": 1.0, "model": "res://ff27/assets/gear/Shield Heater-xoHSnOjsBG.glb", "model_height": 0.8},
	{"id": &"deco_shield_celtic", "name": "Celtic Shield", "scene": "res://ff27/scenes/props/model_prop.tscn", "scale": 1.0, "model": "res://ff27/assets/gear/Shield Celtic Golden.glb", "model_height": 0.7},
	{"id": &"deco_necklace", "name": "Necklace", "scene": "res://ff27/scenes/props/model_prop.tscn", "scale": 1.0, "model": "res://ff27/assets/gear/Necklace.glb", "model_size": 0.3},
	{"id": &"deco_necklace_2", "name": "Necklace 2", "scene": "res://ff27/scenes/props/model_prop.tscn", "scale": 1.0, "model": "res://ff27/assets/gear/Necklace-Jvhs8DCNDZ.glb", "model_size": 0.3},
	{"id": &"deco_glove", "name": "Glove", "scene": "res://ff27/scenes/props/model_prop.tscn", "scale": 1.0, "model": "res://ff27/assets/gear/Glove.glb", "model_size": 0.3},
	{"id": &"deco_backpack", "name": "Backpack", "scene": "res://ff27/scenes/props/model_prop.tscn", "scale": 1.0, "model": "res://ff27/assets/gear/Backpack.glb", "model_height": 0.6},
	{"id": &"deco_bag", "name": "Bag", "scene": "res://ff27/scenes/props/model_prop.tscn", "scale": 1.0, "model": "res://ff27/assets/gear/Bag.glb", "model_height": 0.4},
	{"id": &"deco_book_gear", "name": "Tome", "scene": "res://ff27/scenes/props/model_prop.tscn", "scale": 1.0, "model": "res://ff27/assets/gear/Book.glb", "model_size": 0.3},
	{"id": &"deco_scroll", "name": "Scroll", "scene": "res://ff27/scenes/props/model_prop.tscn", "scale": 1.0, "model": "res://ff27/assets/gear/Scroll.glb", "model_size": 0.4},
	{"id": &"deco_potion", "name": "Potion Bottle", "scene": "res://ff27/scenes/props/model_prop.tscn", "scale": 1.0, "model": "res://ff27/assets/gear/Potion Bottle.glb", "model_height": 0.3},
	{"id": &"deco_potion_2", "name": "Potion Bottle 2", "scene": "res://ff27/scenes/props/model_prop.tscn", "scale": 1.0, "model": "res://ff27/assets/gear/Potion Bottle-WJxYta4Z96.glb", "model_height": 0.3},
	{"id": &"deco_key", "name": "Key", "scene": "res://ff27/scenes/props/model_prop.tscn", "scale": 1.0, "model": "res://ff27/assets/gear/Key.glb", "model_size": 0.3},
	{"id": &"deco_key_2", "name": "Key 2", "scene": "res://ff27/scenes/props/model_prop.tscn", "scale": 1.0, "model": "res://ff27/assets/gear/Key-MUl40QpEvv.glb", "model_size": 0.3},
	{"id": &"deco_key_3", "name": "Key 3", "scene": "res://ff27/scenes/props/model_prop.tscn", "scale": 1.0, "model": "res://ff27/assets/gear/Key-bg6e1lfNsO.glb", "model_size": 0.3},
	{"id": &"deco_key_4", "name": "Key 4", "scene": "res://ff27/scenes/props/model_prop.tscn", "scale": 1.0, "model": "res://ff27/assets/gear/Key-h5nke04hRD.glb", "model_size": 0.3},

	# ── Terrain tools ────────────────────────────────────────────────────────
	# Tools rather than props: instead of spawning a scene they deform the terrain or
	# remove the placed object under the cursor. They file under the "Terrain" tab.
	{"id": &"terrain_sculpt", "name": "Terrain Sculpt", "tool": TOOL_SCULPT, "scale": 1.0, "category": CATEGORY_TERRAIN},
	{"id": &"terrain_flatten", "name": "Plane Normalizer", "tool": TOOL_FLATTEN, "scale": 1.0, "category": CATEGORY_TERRAIN},
	{"id": &"terrain_smooth", "name": "Smooth Terrain", "tool": TOOL_SMOOTH, "scale": 1.0, "category": CATEGORY_TERRAIN},
	{"id": &"delete", "name": "Delete", "tool": TOOL_DELETE, "scale": 1.0, "category": CATEGORY_TERRAIN},
	# Harvest tools: remove a matching-kind object and grant its resource. The axe chops
	# wood (trees + bushes); the pickaxe mines stone (rocks). Each harvest yields the
	# object's growth-unit count (50% scale = 1 unit … 500% = 10), previewed while hovering.
	# They file under their own "Harvest" tab.
	{"id": &"harvest_wood", "name": "Harvest Wood (Axe)", "tool": TOOL_HARVEST, "harvest": HARVEST_WOOD, "yield_item": "wood", "scale": 1.0, "category": CATEGORY_HARVEST},
	{"id": &"harvest_stone", "name": "Harvest Stone (Pickaxe)", "tool": TOOL_HARVEST, "harvest": HARVEST_STONE, "yield_item": "stone", "scale": 1.0, "category": CATEGORY_HARVEST},

	# ── Ground paint ───────────────────────────────────────────────────────────
	# Paint tools rather than props: each brushes its swatch colour onto the terrain's
	# vertex colours under the cursor. They share the "Terrain" tab but file under its own
	# "Ground Paint" section (see BuildModeController._is_paint).
	{"id": &"paint_sand", "name": "Sand", "tool": TOOL_PAINT, "scale": 1.0, "category": CATEGORY_TERRAIN, "paint_color": Color(0.82, 0.72, 0.52)},
	{"id": &"paint_grass", "name": "Grass", "tool": TOOL_PAINT, "scale": 1.0, "category": CATEGORY_TERRAIN, "paint_color": Color(0.34, 0.55, 0.26)},
	{"id": &"paint_dirt", "name": "Dirt", "tool": TOOL_PAINT, "scale": 1.0, "category": CATEGORY_TERRAIN, "paint_color": Color(0.45, 0.32, 0.20)},
	{"id": &"paint_stone", "name": "Stone", "tool": TOOL_PAINT, "scale": 1.0, "category": CATEGORY_TERRAIN, "paint_color": Color(0.50, 0.50, 0.52)},
	{"id": &"paint_snow", "name": "Snow", "tool": TOOL_PAINT, "scale": 1.0, "category": CATEGORY_TERRAIN, "paint_color": Color(0.95, 0.96, 1.0)},
	# The custom swatch paints whatever colour the eyedropper last sampled (the controller
	# substitutes its live custom colour for this entry's placeholder paint_color).
	{"id": &"paint_custom", "name": "Custom Color", "tool": TOOL_PAINT, "scale": 1.0, "category": CATEGORY_TERRAIN, "paint_color": Color.WHITE, "custom_color": true},
	{"id": &"paint_eyedropper", "name": "Eyedropper", "tool": TOOL_EYEDROPPER, "scale": 1.0, "category": CATEGORY_TERRAIN},

	# ── Vegetation painter ───────────────────────────────────────────────────────
	# Paint tools rather than props: each brushes a 0–1 coverage value onto the terrain's
	# vegetation mask. WorldBuilder scatters trees / bushes / rocks only where the mask is
	# set (picking each from the zone's vegetation table), so the painter defines where
	# vegetation may grow. They file under the "Terrain" tab's own "Vegetation" section.
	{"id": &"veg_plant", "name": "Vegetation", "tool": TOOL_VEGETATION, "veg_value": 1.0, "scale": 1.0, "category": CATEGORY_TERRAIN},
	{"id": &"veg_clear", "name": "Clear Vegetation", "tool": TOOL_VEGETATION, "veg_value": 0.0, "scale": 1.0, "category": CATEGORY_TERRAIN},

	# ── Path painter ───────────────────────────────────────────────────────────
	# Paint tools rather than props: each brushes a 0–1 coverage value onto the terrain's path
	# mask. WorldBuilder scatters NPCs from the global path table (NPCData.path_table) wherever the
	# mask is set, so the painter defines where path villagers may appear — independent of zone.
	# They file under the "Terrain" tab's own "Paths" section.
	{"id": &"path_paint", "name": "Path", "tool": TOOL_PATH, "path_value": 1.0, "scale": 1.0, "category": CATEGORY_TERRAIN},
	{"id": &"path_clear", "name": "Clear Path", "tool": TOOL_PATH, "path_value": 0.0, "scale": 1.0, "category": CATEGORY_TERRAIN},

	# ── Zone painter ───────────────────────────────────────────────────────────
	# Paint tools rather than props: zone_paint hard-sets the Zone tab's selected
	# territory onto the terrain's territory mask (fine-tuning the biome borders that fog
	# and the vegetation scatter follow); zone_clear restores the cell grid's territory.
	# They file under the "Terrain" tab's own "Zones" section.
	{"id": &"zone_paint", "name": "Zone Painter", "tool": TOOL_ZONE, "scale": 1.0, "category": CATEGORY_TERRAIN},
	{"id": &"zone_clear", "name": "Clear Zone Paint", "tool": TOOL_ZONE, "zone_clear": true, "scale": 1.0, "category": CATEGORY_TERRAIN},

	# ── Functional placements (Travel tab) ──────────────────────────────────────
	# Spawned like props but KEEP their gameplay scripts, configured from a per-placement
	# `extra` dictionary: a placed portal really travels (its destination is picked from a
	# target dialog when the asset is selected), a placed spawn marker is a real named spawn
	# that portals can target.
	# Both portals sink 1.0 unit below their computed seat (pin_offset): their ring torus
	# (centre local Y=1.6, outer radius 1.5) otherwise rests its lowest arc ON the surface,
	# leaving a gap under the membrane (bottom at local Y≈0.4) that the player could walk
	# through without triggering. Sinking 1.0 buries the lower arc and grounds the membrane.
	{"id": &"portal", "name": "Portal", "scene": "res://ff27/scenes/portal.tscn", "scale": 1.0, "category": CATEGORY_FUNCTIONAL, "pin_offset": 1.0},
	# The red portal teleports WITHIN the current map (to a named spawn point) instead of
	# routing to another map — an intra-map shortcut next to the blue inter-map portal.
	{"id": &"portal_red", "name": "Red Portal (intra-map)", "scene": "res://ff27/scenes/portal_red.tscn", "scale": 1.0, "category": CATEGORY_FUNCTIONAL, "pin_offset": 1.0},
	{"id": &"spawn_marker", "name": "Spawn Point", "scene": "res://ff27/scenes/props/spawn_marker.tscn", "scale": 1.0, "category": CATEGORY_FUNCTIONAL},

	# ── NPCs ─────────────────────────────────────────────────────────────────
	# Placed like props but, unlike props, they KEEP their NPCInteractable script so the
	# spawned character is a real, talk-to-able villager. All share the one npc.tscn body
	# and differ only by guild colour and barks.
	{"id": &"npc_imperial", "name": "Legionnaire", "scene": "res://ff27/scenes/npc/npc.tscn", "scale": 1.0, "category": CATEGORY_NPC, "guild": ZoneData.Guild.IMPERIAL_LEGION, "barks": ["The Legion keeps order here.", "Move along, citizen.", "Register with the Capitol if you haven't."]},
	{"id": &"npc_mage", "name": "Mage", "scene": "res://ff27/scenes/npc/npc.tscn", "scale": 1.0, "category": CATEGORY_NPC, "guild": ZoneData.Guild.MAGES_GUILD, "barks": ["Knowledge grows when shared.", "The crystals resonate with something ancient.", "Mind the cold — it sharpens the mind."]},
	{"id": &"npc_trash", "name": "Trashfighter", "scene": "res://ff27/scenes/npc/npc.tscn", "scale": 1.0, "category": CATEGORY_NPC, "guild": ZoneData.Guild.TRASHFIGHTERS, "barks": ["One person's trash is another's treasure.", "Bring me scrap and I'll make something of it.", "Zero waste, maximum chaos."]},
	{"id": &"npc_gourmet", "name": "Gourmet Cook", "scene": "res://ff27/scenes/npc/npc.tscn", "scale": 1.0, "category": CATEGORY_NPC, "guild": ZoneData.Guild.GOURMET_GUILD, "barks": ["Hungry? Everyone looks hungry to me.", "Cooking is alchemy.", "The secret ingredient is always love."]},
	{"id": &"npc_bard", "name": "Bard", "scene": "res://ff27/scenes/npc/npc.tscn", "scale": 1.0, "category": CATEGORY_NPC, "guild": ZoneData.Guild.BARDS_COLLEGE, "barks": ["Every guild has a story.", "I'm composing a ballad — care to hear it?", "The show opens at dusk."]},
	{"id": &"npc_shadow", "name": "Shadow Agent", "scene": "res://ff27/scenes/npc/npc.tscn", "scale": 1.0, "category": CATEGORY_NPC, "guild": ZoneData.Guild.SHADOW_LEGION, "barks": ["The Shadow Legion sees everything.", "You didn't see me.", "..."]},

	# ── Creatures (Quaternius "Ultimate Animated Animals") ───────────────────────
	# Each dresses its GLB via the shared "model" seam, so the palette thumbnail/ghost, dev-menu
	# placement and the world spawners all show + animate the same art. model_yaw=180 turns the rig
	# to lead with the node's +Z (the way WanderMover steers it), keeping it head-first; this wants an
	# in-editor confirm (see horse.gd's set_ridden_transform). model_height fits each animal's standing
	# height (first-pass values — eyeball-tune in editor). Wildlife uses creature.tscn (Creature); the
	# rideable horses keep horse.tscn (Horse) and ship as two colours for the 50/50 overworld split.
	{"id": &"creature_deer", "name": "Deer", "scene": "res://ff27/scenes/npc/creature.tscn", "scale": 1.0, "category": CATEGORY_CREATURE, "model": "res://ff27/assets/creatures/Deer.glb", "model_height": 1.7, "model_yaw": 180.0},
	{"id": &"creature_fox", "name": "Fox", "scene": "res://ff27/scenes/npc/creature.tscn", "scale": 1.0, "category": CATEGORY_CREATURE, "model": "res://ff27/assets/creatures/Fox.glb", "model_height": 0.6, "model_yaw": 180.0},
	{"id": &"creature_stag", "name": "Stag", "scene": "res://ff27/scenes/npc/creature.tscn", "scale": 1.0, "category": CATEGORY_CREATURE, "model": "res://ff27/assets/creatures/Stag.glb", "model_height": 2.0, "model_yaw": 180.0},
	{"id": &"creature_wolf", "name": "Wolf", "scene": "res://ff27/scenes/npc/creature.tscn", "scale": 1.0, "category": CATEGORY_CREATURE, "model": "res://ff27/assets/creatures/Wolf.glb", "model_height": 0.9, "model_yaw": 180.0},
	{"id": &"creature_horse_white", "name": "Horse (White)", "scene": "res://ff27/scenes/npc/horse.tscn", "scale": 1.0, "category": CATEGORY_CREATURE, "model": "res://ff27/assets/creatures/HorseWhite.glb", "model_height": 2.4, "model_yaw": 180.0},
	{"id": &"creature_horse_brown", "name": "Horse (Brown)", "scene": "res://ff27/scenes/npc/horse.tscn", "scale": 1.0, "category": CATEGORY_CREATURE, "model": "res://ff27/assets/creatures/HorseBrown.glb", "model_height": 2.4, "model_yaw": 180.0},
	# Aquatic creatures — swim the island ocean (creature_aquatic.tscn + SwimMover, seeded by
	# ChunkManager._build_aquatic_creatures into ocean chunks). model_yaw tunes facing if a fish swims
	# backwards in-engine.
	{"id": &"creature_dolphin", "name": "Dolphin", "scene": "res://ff27/scenes/npc/creature_aquatic.tscn", "scale": 1.0, "category": CATEGORY_CREATURE, "model": "res://ff27/assets/creatures/Dolphin.glb", "model_height": 1.0},
	{"id": &"creature_fish", "name": "Fish", "scene": "res://ff27/scenes/npc/creature_aquatic.tscn", "scale": 1.0, "category": CATEGORY_CREATURE, "model": "res://ff27/assets/creatures/Fish.glb", "model_height": 0.4},
	{"id": &"creature_fish_b", "name": "Fish (Reef)", "scene": "res://ff27/scenes/npc/creature_aquatic.tscn", "scale": 1.0, "category": CATEGORY_CREATURE, "model": "res://ff27/assets/creatures/FishB.glb", "model_height": 0.4},
	{"id": &"creature_manta", "name": "Manta Ray", "scene": "res://ff27/scenes/npc/creature_aquatic.tscn", "scale": 1.0, "category": CATEGORY_CREATURE, "model": "res://ff27/assets/creatures/MantaRay.glb", "model_height": 0.6},
	{"id": &"creature_shark", "name": "Shark", "scene": "res://ff27/scenes/npc/creature_aquatic.tscn", "scale": 1.0, "category": CATEGORY_CREATURE, "model": "res://ff27/assets/creatures/Shark.glb", "model_height": 1.2},
	{"id": &"creature_whale", "name": "Whale", "scene": "res://ff27/scenes/npc/creature_aquatic.tscn", "scale": 1.0, "category": CATEGORY_CREATURE, "model": "res://ff27/assets/creatures/Whale.glb", "model_height": 2.8},
]


## The catalogue entry for `id`, or an empty Dictionary when no asset is registered under it.
## Lets the procedural WorldBuilder resolve a vegetation asset's scene / scale / harvest kind
## from the same single source of truth the build menu reads.
static func get_entry(id: StringName) -> Dictionary:
	for entry: Dictionary in ASSETS:
		if entry.id == id:
			return entry
	return {}


## Instantiates a placeable asset by id and dresses it (rock facets / aquatic blades / GLB art) exactly
## as the build menu does, scaled to its catalogue size × `scale_mult`. The single shared "spawn this
## asset" path — used by build-mode placement AND by BuildingMeshMerger (which bakes pieces with no
## live build controller). Returns null for tools / unknown ids / unscened entries / bad scenes.
static func instantiate_dressed(id: StringName, scale_mult: float = 1.0) -> Node3D:
	var entry: Dictionary = get_entry(id)
	if entry.is_empty() or not entry.has("scene"):
		return null
	var scene: PackedScene = load(String(entry.scene)) as PackedScene
	if scene == null:
		push_warning("SceneAssetRegistry: could not load " + String(entry.scene))
		return null
	var inst: Node3D = scene.instantiate() as Node3D
	if inst == null:
		return null
	inst.scale = Vector3.ONE * float(entry.get("scale", 1.0)) * scale_mult
	RockMeshBuilder.dress(inst, entry)
	AquaticMeshBuilder.dress(inst, entry)
	ModelMeshBuilder.dress(inst, entry)
	# Palms build their curved trunk + frond head here, then size to an adult (hand-placed /
	# baked palms aren't growth-driven). A no-op without the palm_mesh flag.
	PalmMeshBuilder.dress(inst, entry)
	if bool(entry.get(PalmMeshBuilder.PALM_MESH_FLAG, false)):
		PalmMeshBuilder.apply_growth(inst, GROWTH_UNITS_MAX)
	return inst
