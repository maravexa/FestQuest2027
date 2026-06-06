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
##   category  StringName  — which build-menu tab the entry files under
##                           (&"object", &"terrain", or &"npc"; defaults to object).
##   tool      StringName  — present only for tools (sculpt / delete / paint); these
##                           carry no scene and act on the world instead of spawning a prop.
##   paint_color Color     — paint-tool only: the ground colour this swatch brushes onto
##                           the terrain's vertex colours.
##   guild / barks         — NPC-only: drives guild colour + cycling dialogue.
class_name SceneAssetRegistry
extends RefCounted

## Build-menu tab buckets. The build menu reads `category` to decide which tab a
## cell lives under; selection, placement and serialisation are keyed on `id`, so the
## grouping is purely presentational.
const CATEGORY_OBJECT: StringName = &"object"
const CATEGORY_TERRAIN: StringName = &"terrain"
const CATEGORY_NPC: StringName = &"npc"

## Tool ids. A tool entry has no `scene`; the build controller dispatches on `tool`.
const TOOL_SCULPT: StringName = &"sculpt"
const TOOL_FLATTEN: StringName = &"flatten"
const TOOL_DELETE: StringName = &"delete"
## Ground-paint tool: brushes a swatch colour onto the terrain's vertex colours instead
## of deforming its height. Each paint swatch is its own entry, distinguished by paint_color.
const TOOL_PAINT: StringName = &"paint"

const ASSETS: Array[Dictionary] = [
	# ── Objects ──────────────────────────────────────────────────────────────
	{"id": &"barrel", "name": "Barrel", "scene": "res://ff27/scenes/props/barrel.tscn", "scale": 1.5},
	{"id": &"tree_oak", "name": "Oak Tree", "scene": "res://ff27/scenes/props/tree_oak.tscn", "scale": 1.0},
	{"id": &"tree_pine", "name": "Pine Tree", "scene": "res://ff27/scenes/props/tree_pine.tscn", "scale": 1.0},
	{"id": &"tree_willow", "name": "Willow Tree", "scene": "res://ff27/scenes/props/tree_willow.tscn", "scale": 1.0},
	{"id": &"rock", "name": "Rock", "scene": "res://ff27/scenes/props/rock.tscn", "scale": 1.0},
	{"id": &"bench", "name": "Bench", "scene": "res://ff27/scenes/props/bench.tscn", "scale": 1.0},
	{"id": &"market_stall", "name": "Market Stall", "scene": "res://ff27/scenes/props/market_stall.tscn", "scale": 1.0},
	{"id": &"lantern_post", "name": "Lantern Post", "scene": "res://ff27/scenes/props/lantern_post.tscn", "scale": 1.0},
	{"id": &"sign_post", "name": "Sign Post", "scene": "res://ff27/scenes/props/sign_post.tscn", "scale": 1.0},
	{"id": &"chest", "name": "Treasure Chest", "scene": "res://ff27/scenes/terminals/normal_chest.tscn", "scale": 1.5},
	# Bushes — previously only scattered by WorldBuilder; now hand-placeable too.
	{"id": &"bush_plain", "name": "Bush", "scene": "res://ff27/scenes/props/bush_plain.tscn", "scale": 1.0},
	{"id": &"bush_thorn", "name": "Thorn Bush", "scene": "res://ff27/scenes/props/bush_thorn.tscn", "scale": 1.0},
	{"id": &"bush_blueberry", "name": "Blueberry Bush", "scene": "res://ff27/scenes/props/bush_blueberry.tscn", "scale": 1.0},
	{"id": &"bush_blackberry", "name": "Blackberry Bush", "scene": "res://ff27/scenes/props/bush_blackberry.tscn", "scale": 1.0},
	{"id": &"bush_redberry", "name": "Redberry Bush", "scene": "res://ff27/scenes/props/bush_redberry.tscn", "scale": 1.0},
	{"id": &"bush_purpleberry", "name": "Purpleberry Bush", "scene": "res://ff27/scenes/props/bush_purpleberry.tscn", "scale": 1.0},

	# ── Terrain tools ────────────────────────────────────────────────────────
	# Tools rather than props: instead of spawning a scene they deform the terrain or
	# remove the placed object under the cursor. They file under the "Terrain" tab.
	{"id": &"terrain_sculpt", "name": "Terrain Sculpt", "tool": TOOL_SCULPT, "scale": 1.0, "category": CATEGORY_TERRAIN},
	{"id": &"terrain_flatten", "name": "Plane Normalizer", "tool": TOOL_FLATTEN, "scale": 1.0, "category": CATEGORY_TERRAIN},
	{"id": &"delete", "name": "Delete", "tool": TOOL_DELETE, "scale": 1.0, "category": CATEGORY_TERRAIN},

	# ── Ground paint ───────────────────────────────────────────────────────────
	# Paint tools rather than props: each brushes its swatch colour onto the terrain's
	# vertex colours under the cursor. They share the "Terrain" tab but file under its own
	# "Ground Paint" section (see BuildModeController._is_paint).
	{"id": &"paint_sand", "name": "Sand", "tool": TOOL_PAINT, "scale": 1.0, "category": CATEGORY_TERRAIN, "paint_color": Color(0.82, 0.72, 0.52)},
	{"id": &"paint_grass", "name": "Grass", "tool": TOOL_PAINT, "scale": 1.0, "category": CATEGORY_TERRAIN, "paint_color": Color(0.34, 0.55, 0.26)},
	{"id": &"paint_dirt", "name": "Dirt", "tool": TOOL_PAINT, "scale": 1.0, "category": CATEGORY_TERRAIN, "paint_color": Color(0.45, 0.32, 0.20)},
	{"id": &"paint_stone", "name": "Stone", "tool": TOOL_PAINT, "scale": 1.0, "category": CATEGORY_TERRAIN, "paint_color": Color(0.50, 0.50, 0.52)},
	{"id": &"paint_snow", "name": "Snow", "tool": TOOL_PAINT, "scale": 1.0, "category": CATEGORY_TERRAIN, "paint_color": Color(0.95, 0.96, 1.0)},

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
