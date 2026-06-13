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
	# Trees and (further down) the non-berry bushes each ship four palette variants: the base plus
	# three colour-shifted clones — identical geometry, only the trunk/foliage albedo is nudged
	# (verdant = lusher green, shade = deeper & cooler, amber = warmer & golden). They keep their
	# base's vegetation layer and HARVEST_WOOD kind; the biome tables (ZoneProfiles) mix them so a
	# stand of trees / bushes reads as natural variation instead of copy-pasted clones. Because they
	# share the existing meshes and the per-layer bucket caps are unchanged, the variety adds no
	# extra plants — only diversifies which species fill the same slots.
	{"id": &"tree_oak", "name": "Oak Tree", "scene": "res://ff27/scenes/props/tree_oak.tscn", "scale": 1.0, "harvest": HARVEST_WOOD, "subtype": SUBTYPE_VEGETATION},
	{"id": &"tree_oak_verdant", "name": "Oak Tree (Verdant)", "scene": "res://ff27/scenes/props/tree_oak_verdant.tscn", "scale": 1.0, "harvest": HARVEST_WOOD, "subtype": SUBTYPE_VEGETATION},
	{"id": &"tree_oak_shade", "name": "Oak Tree (Shade)", "scene": "res://ff27/scenes/props/tree_oak_shade.tscn", "scale": 1.0, "harvest": HARVEST_WOOD, "subtype": SUBTYPE_VEGETATION},
	{"id": &"tree_oak_amber", "name": "Oak Tree (Amber)", "scene": "res://ff27/scenes/props/tree_oak_amber.tscn", "scale": 1.0, "harvest": HARVEST_WOOD, "subtype": SUBTYPE_VEGETATION},
	{"id": &"tree_pine", "name": "Pine Tree", "scene": "res://ff27/scenes/props/tree_pine.tscn", "scale": 1.0, "harvest": HARVEST_WOOD, "subtype": SUBTYPE_VEGETATION},
	{"id": &"tree_pine_verdant", "name": "Pine Tree (Verdant)", "scene": "res://ff27/scenes/props/tree_pine_verdant.tscn", "scale": 1.0, "harvest": HARVEST_WOOD, "subtype": SUBTYPE_VEGETATION},
	{"id": &"tree_pine_shade", "name": "Pine Tree (Shade)", "scene": "res://ff27/scenes/props/tree_pine_shade.tscn", "scale": 1.0, "harvest": HARVEST_WOOD, "subtype": SUBTYPE_VEGETATION},
	{"id": &"tree_pine_amber", "name": "Pine Tree (Amber)", "scene": "res://ff27/scenes/props/tree_pine_amber.tscn", "scale": 1.0, "harvest": HARVEST_WOOD, "subtype": SUBTYPE_VEGETATION},
	{"id": &"tree_willow", "name": "Willow Tree", "scene": "res://ff27/scenes/props/tree_willow.tscn", "scale": 1.0, "harvest": HARVEST_WOOD, "subtype": SUBTYPE_VEGETATION},
	{"id": &"tree_willow_verdant", "name": "Willow Tree (Verdant)", "scene": "res://ff27/scenes/props/tree_willow_verdant.tscn", "scale": 1.0, "harvest": HARVEST_WOOD, "subtype": SUBTYPE_VEGETATION},
	{"id": &"tree_willow_shade", "name": "Willow Tree (Shade)", "scene": "res://ff27/scenes/props/tree_willow_shade.tscn", "scale": 1.0, "harvest": HARVEST_WOOD, "subtype": SUBTYPE_VEGETATION},
	{"id": &"tree_willow_amber", "name": "Willow Tree (Amber)", "scene": "res://ff27/scenes/props/tree_willow_amber.tscn", "scale": 1.0, "harvest": HARVEST_WOOD, "subtype": SUBTYPE_VEGETATION},
	# The island palm — a tall canopy tree that also bears coconuts. Its scene carries the
	# HarvestableBush script (like the fruit trees) so [E] picks coconuts; the axe still
	# chops it for wood. The Island biome's tall-tree layer.
	{"id": &"palm_tree", "name": "Palm Tree", "scene": "res://ff27/scenes/props/palm_tree.tscn", "scale": 1.0, "harvest": HARVEST_WOOD, "subtype": SUBTYPE_VEGETATION},
	{"id": &"rock", "name": "Rock", "scene": "res://ff27/scenes/props/rock.tscn", "scale": 1.0, "harvest": HARVEST_STONE, "subtype": SUBTYPE_STONE, "rock_mesh": true},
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
	{"id": &"bush_plain", "name": "Bush", "scene": "res://ff27/scenes/props/bush_plain.tscn", "scale": 1.0, "harvest": HARVEST_WOOD, "subtype": SUBTYPE_VEGETATION},
	{"id": &"bush_plain_verdant", "name": "Bush (Verdant)", "scene": "res://ff27/scenes/props/bush_plain_verdant.tscn", "scale": 1.0, "harvest": HARVEST_WOOD, "subtype": SUBTYPE_VEGETATION},
	{"id": &"bush_plain_shade", "name": "Bush (Shade)", "scene": "res://ff27/scenes/props/bush_plain_shade.tscn", "scale": 1.0, "harvest": HARVEST_WOOD, "subtype": SUBTYPE_VEGETATION},
	{"id": &"bush_plain_amber", "name": "Bush (Amber)", "scene": "res://ff27/scenes/props/bush_plain_amber.tscn", "scale": 1.0, "harvest": HARVEST_WOOD, "subtype": SUBTYPE_VEGETATION},
	{"id": &"bush_thorn", "name": "Thorn Bush", "scene": "res://ff27/scenes/props/bush_thorn.tscn", "scale": 1.0, "harvest": HARVEST_WOOD, "subtype": SUBTYPE_VEGETATION},
	{"id": &"bush_thorn_verdant", "name": "Thorn Bush (Verdant)", "scene": "res://ff27/scenes/props/bush_thorn_verdant.tscn", "scale": 1.0, "harvest": HARVEST_WOOD, "subtype": SUBTYPE_VEGETATION},
	{"id": &"bush_thorn_shade", "name": "Thorn Bush (Shade)", "scene": "res://ff27/scenes/props/bush_thorn_shade.tscn", "scale": 1.0, "harvest": HARVEST_WOOD, "subtype": SUBTYPE_VEGETATION},
	{"id": &"bush_thorn_amber", "name": "Thorn Bush (Amber)", "scene": "res://ff27/scenes/props/bush_thorn_amber.tscn", "scale": 1.0, "harvest": HARVEST_WOOD, "subtype": SUBTYPE_VEGETATION},
	{"id": &"bush_blueberry", "name": "Blueberry Bush", "scene": "res://ff27/scenes/props/bush_blueberry.tscn", "scale": 1.0, "harvest": HARVEST_WOOD, "subtype": SUBTYPE_VEGETATION},
	{"id": &"bush_blackberry", "name": "Blackberry Bush", "scene": "res://ff27/scenes/props/bush_blackberry.tscn", "scale": 1.0, "harvest": HARVEST_WOOD, "subtype": SUBTYPE_VEGETATION},
	{"id": &"bush_redberry", "name": "Redberry Bush", "scene": "res://ff27/scenes/props/bush_redberry.tscn", "scale": 1.0, "harvest": HARVEST_WOOD, "subtype": SUBTYPE_VEGETATION},
	{"id": &"bush_purpleberry", "name": "Purpleberry Bush", "scene": "res://ff27/scenes/props/bush_purpleberry.tscn", "scale": 1.0, "harvest": HARVEST_WOOD, "subtype": SUBTYPE_VEGETATION},
	# Flowers — one uniquely-coloured bloom per territory. Like berry bushes they are both
	# hand-placeable here and scattered by WorldBuilder via each zone's vegetation table. They
	# carry no harvest kind (the axe/pickaxe ignore them); their own HarvestableFlower script
	# grants the flower item on an [E] interaction instead.
	{"id": &"flower_frostbloom", "name": "Frostbloom", "scene": "res://ff27/scenes/props/flower_frostbloom.tscn", "scale": 1.0, "subtype": SUBTYPE_VEGETATION},
	{"id": &"flower_imperial_poppy", "name": "Imperial Poppy", "scene": "res://ff27/scenes/props/flower_imperial_poppy.tscn", "scale": 1.0, "subtype": SUBTYPE_VEGETATION},
	{"id": &"flower_marsh_orchid", "name": "Marsh Orchid", "scene": "res://ff27/scenes/props/flower_marsh_orchid.tscn", "scale": 1.0, "subtype": SUBTYPE_VEGETATION},
	{"id": &"flower_highland_marigold", "name": "Highland Marigold", "scene": "res://ff27/scenes/props/flower_highland_marigold.tscn", "scale": 1.0, "subtype": SUBTYPE_VEGETATION},
	{"id": &"flower_crackweed_bloom", "name": "Crackweed Bloom", "scene": "res://ff27/scenes/props/flower_crackweed_bloom.tscn", "scale": 1.0, "subtype": SUBTYPE_VEGETATION},
	# Five extra wildflower colours, scattered through the biomes' flower tables alongside the
	# signature blooms. Picked via HarvestableFlower for their (MATERIAL) petals.
	{"id": &"flower_goldcup", "name": "Goldcup", "scene": "res://ff27/scenes/props/flower_goldcup.tscn", "scale": 1.0, "subtype": SUBTYPE_VEGETATION},
	{"id": &"flower_violet_bell", "name": "Violet Bell", "scene": "res://ff27/scenes/props/flower_violet_bell.tscn", "scale": 1.0, "subtype": SUBTYPE_VEGETATION},
	{"id": &"flower_coral_aster", "name": "Coral Aster", "scene": "res://ff27/scenes/props/flower_coral_aster.tscn", "scale": 1.0, "subtype": SUBTYPE_VEGETATION},
	{"id": &"flower_azure_star", "name": "Azure Star", "scene": "res://ff27/scenes/props/flower_azure_star.tscn", "scale": 1.0, "subtype": SUBTYPE_VEGETATION},
	{"id": &"flower_crimson_rose", "name": "Crimson Rose", "scene": "res://ff27/scenes/props/flower_crimson_rose.tscn", "scale": 1.0, "subtype": SUBTYPE_VEGETATION},
	# Fruit trees — short orchard trees harvested like bushes ([E] picks the fruit via
	# HarvestableBush with a fruit item id; the axe also chops them for wood). One per
	# natural territory, scattered as vegetation layer 2 (Fruit Trees).
	{"id": &"fruit_tree_apple", "name": "Apple Tree", "scene": "res://ff27/scenes/props/fruit_tree_apple.tscn", "scale": 1.0, "harvest": HARVEST_WOOD, "subtype": SUBTYPE_VEGETATION},
	{"id": &"fruit_tree_frostplum", "name": "Frostplum Tree", "scene": "res://ff27/scenes/props/fruit_tree_frostplum.tscn", "scale": 1.0, "harvest": HARVEST_WOOD, "subtype": SUBTYPE_VEGETATION},
	{"id": &"fruit_tree_bogfig", "name": "Bogfig Tree", "scene": "res://ff27/scenes/props/fruit_tree_bogfig.tscn", "scale": 1.0, "harvest": HARVEST_WOOD, "subtype": SUBTYPE_VEGETATION},
	# The desert's "fruit tree": a saguaro-style cactus picked for cactus fruit ([E] via
	# HarvestableBush) and choppable for wood like the orchard trees.
	{"id": &"fruit_tree_cactus", "name": "Cactus", "scene": "res://ff27/scenes/props/fruit_tree_cactus.tscn", "scale": 1.0, "harvest": HARVEST_WOOD, "subtype": SUBTYPE_VEGETATION},
	# Additional orchard fruit trees — picked for their fruit ([E] via HarvestableBush) and
	# choppable for wood like the others. Distributed across the temperate biomes' fruit-tree tables.
	{"id": &"fruit_tree_plum", "name": "Plum Tree", "scene": "res://ff27/scenes/props/fruit_tree_plum.tscn", "scale": 1.0, "harvest": HARVEST_WOOD, "subtype": SUBTYPE_VEGETATION},
	{"id": &"fruit_tree_peach", "name": "Peach Tree", "scene": "res://ff27/scenes/props/fruit_tree_peach.tscn", "scale": 1.0, "harvest": HARVEST_WOOD, "subtype": SUBTYPE_VEGETATION},
	{"id": &"fruit_tree_pear", "name": "Pear Tree", "scene": "res://ff27/scenes/props/fruit_tree_pear.tscn", "scale": 1.0, "harvest": HARVEST_WOOD, "subtype": SUBTYPE_VEGETATION},
	{"id": &"fruit_tree_cherry", "name": "Cherry Tree", "scene": "res://ff27/scenes/props/fruit_tree_cherry.tscn", "scale": 1.0, "harvest": HARVEST_WOOD, "subtype": SUBTYPE_VEGETATION},
	{"id": &"fruit_tree_orange", "name": "Orange Tree", "scene": "res://ff27/scenes/props/fruit_tree_orange.tscn", "scale": 1.0, "harvest": HARVEST_WOOD, "subtype": SUBTYPE_VEGETATION},
	{"id": &"fruit_tree_mango", "name": "Mango Tree", "scene": "res://ff27/scenes/props/fruit_tree_mango.tscn", "scale": 1.0, "harvest": HARVEST_WOOD, "subtype": SUBTYPE_VEGETATION},
	# Herbs — small pickable plants ([E] via HarvestableFlower with an herb item id).
	# Vegetation layer 4 (Herbs); no harvest kind, the axe/pickaxe ignore them.
	{"id": &"herb_wintermint", "name": "Wintermint", "scene": "res://ff27/scenes/props/herb_wintermint.tscn", "scale": 1.0, "subtype": SUBTYPE_VEGETATION},
	{"id": &"herb_sagebrush", "name": "Sagebrush", "scene": "res://ff27/scenes/props/herb_sagebrush.tscn", "scale": 1.0, "subtype": SUBTYPE_VEGETATION},
	{"id": &"herb_marshroot", "name": "Marshroot", "scene": "res://ff27/scenes/props/herb_marshroot.tscn", "scale": 1.0, "subtype": SUBTYPE_VEGETATION},
	# Culinary herbs — small pickable plants ([E] via HarvestableFlower with a HERB item id).
	{"id": &"herb_mint", "name": "Mint", "scene": "res://ff27/scenes/props/herb_mint.tscn", "scale": 1.0, "subtype": SUBTYPE_VEGETATION},
	{"id": &"herb_thyme", "name": "Thyme", "scene": "res://ff27/scenes/props/herb_thyme.tscn", "scale": 1.0, "subtype": SUBTYPE_VEGETATION},
	{"id": &"herb_rosemary", "name": "Rosemary", "scene": "res://ff27/scenes/props/herb_rosemary.tscn", "scale": 1.0, "subtype": SUBTYPE_VEGETATION},
	{"id": &"herb_onion", "name": "Onion", "scene": "res://ff27/scenes/props/herb_onion.tscn", "scale": 1.0, "subtype": SUBTYPE_VEGETATION},
	{"id": &"herb_leeks", "name": "Leeks", "scene": "res://ff27/scenes/props/herb_leeks.tscn", "scale": 1.0, "subtype": SUBTYPE_VEGETATION},
	{"id": &"herb_basil", "name": "Basil", "scene": "res://ff27/scenes/props/herb_basil.tscn", "scale": 1.0, "subtype": SUBTYPE_VEGETATION},
	# Grass tufts — picked for grain ([E] via HarvestableFlower). Vegetation layer 7 (Grass).
	{"id": &"grass_tuft_meadow", "name": "Meadow Grass", "scene": "res://ff27/scenes/props/grass_tuft_meadow.tscn", "scale": 1.0, "subtype": SUBTYPE_VEGETATION},
	{"id": &"grass_tuft_marsh", "name": "Marsh Grass", "scene": "res://ff27/scenes/props/grass_tuft_marsh.tscn", "scale": 1.0, "subtype": SUBTYPE_VEGETATION},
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
	{"id": &"mushroom_frostcap", "name": "Frostcap", "scene": "res://ff27/scenes/props/mushroom_frostcap.tscn", "scale": 1.0, "subtype": SUBTYPE_VEGETATION},
	{"id": &"mushroom_imperial_toadstool", "name": "Imperial Toadstool", "scene": "res://ff27/scenes/props/mushroom_imperial_toadstool.tscn", "scale": 1.0, "subtype": SUBTYPE_VEGETATION},
	{"id": &"mushroom_bog_glowshroom", "name": "Bog Glowshroom", "scene": "res://ff27/scenes/props/mushroom_bog_glowshroom.tscn", "scale": 1.0, "subtype": SUBTYPE_VEGETATION},
	{"id": &"mushroom_scrapcap", "name": "Scrapcap", "scene": "res://ff27/scenes/props/mushroom_scrapcap.tscn", "scale": 1.0, "subtype": SUBTYPE_VEGETATION},
	{"id": &"mushroom_concrete_morel", "name": "Concrete Morel", "scene": "res://ff27/scenes/props/mushroom_concrete_morel.tscn", "scale": 1.0, "subtype": SUBTYPE_VEGETATION},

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
]


## The catalogue entry for `id`, or an empty Dictionary when no asset is registered under it.
## Lets the procedural WorldBuilder resolve a vegetation asset's scene / scale / harvest kind
## from the same single source of truth the build menu reads.
static func get_entry(id: StringName) -> Dictionary:
	for entry: Dictionary in ASSETS:
		if entry.id == id:
			return entry
	return {}
