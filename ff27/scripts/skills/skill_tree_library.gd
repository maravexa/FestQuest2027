## SkillTreeLibrary — the skill-tree data + overworld sub-context resolver.
##
## The overworld ("ff27" folder) hosts three sub-contexts, each with its own set of skill trees:
##   FF25 "The Younger Scrolls" — the overworld map + infinite-map test → 6 guild trees.
##   FF26 "Vampirates"          — Crimson Cove + island maps            → the 7 deadly sins.
##   FF27 "Cyberfest"           — not yet implemented                   → a single stub tree.
##
## Which context the player is in is inferred from the active map id (SkillTreeLibrary.current_context):
## island maps are Vampirates (FF26); everything else the overworld currently ships (festival, plaza,
## infinite, procgen, dungeons) is The Younger Scrolls (FF25). FF27 has no live map yet.
##
## Every tree shares ONE canonical node layout (CANONICAL_LAYOUT) — same tiers, columns, and dependency
## edges — so the trees are visually identical in structure and differ only in faction colour. The stub
## nodes are intentionally blank (no ability); they exist to showcase what a full skill tree looks like.
class_name SkillTreeLibrary
extends RefCounted

enum Context { FF25 = 0, FF26 = 1, FF27 = 2 }

## The shared 12-node tree shape, unlocked from the bottom (tier 0) upward. Each entry:
##   { tier, column, prereqs = [indices into this array] }
## A branching diamond: one root fans out to two branches that cross once in the middle and rejoin at
## the top. Index order IS the node number shown in hover details ("Skill 1".."Skill 12").
const CANONICAL_LAYOUT: Array[Dictionary] = [
	{"tier": 0, "column": 2, "prereqs": []},          # 0  root
	{"tier": 1, "column": 1, "prereqs": [0]},         # 1
	{"tier": 1, "column": 3, "prereqs": [0]},         # 2
	{"tier": 2, "column": 0, "prereqs": [1]},         # 3
	{"tier": 2, "column": 2, "prereqs": [1, 2]},      # 4  merges the two branches
	{"tier": 2, "column": 4, "prereqs": [2]},         # 5
	{"tier": 3, "column": 1, "prereqs": [3]},         # 6
	{"tier": 3, "column": 2, "prereqs": [4]},         # 7
	{"tier": 3, "column": 4, "prereqs": [5]},         # 8
	{"tier": 4, "column": 0, "prereqs": [6]},         # 9
	{"tier": 4, "column": 2, "prereqs": [7]},         # 10
	{"tier": 4, "column": 3, "prereqs": [8]},         # 11
]

## Per-context tree metadata, in tab order. Colours are authored here (vivid faction colours — the tab
## paints them then dims with a black overlay). Faction is the matching Constants.GuildFaction, kept for
## reference / future wiring; -1 marks a context stub.
## Per-context tree metadata, in tab order. Built at runtime (not a const) because Color("#hex") is not a
## constant expression. Each entry: { id, name, faction, fill, accent }.
static func _context_metas(ctx: int) -> Array:
	match ctx:
		Context.FF25:
			return [
				{"id": &"ff25_might",   "name": "Might",   "faction": 0, "fill": Color("#B0201F"), "accent": Color("#FF6A6A")},
				{"id": &"ff25_magic",   "name": "Magic",   "faction": 1, "fill": Color("#22409E"), "accent": Color("#6E8CFF")},
				{"id": &"ff25_life",    "name": "Life",    "faction": 2, "fill": Color("#1E8A3B"), "accent": Color("#66E08A")},
				{"id": &"ff25_heart",   "name": "Heart",   "faction": 3, "fill": Color("#7A2CC0"), "accent": Color("#C48CFF")},
				{"id": &"ff25_sustain", "name": "Sustain", "faction": 4, "fill": Color("#D98A1E"), "accent": Color("#FFC46A")},
				{"id": &"ff25_shadow",  "name": "Shadow",  "faction": 5, "fill": Color("#161616"), "accent": Color("#9AA0A6")},
			]
		Context.FF26:
			return [
				{"id": &"ff26_wrath",    "name": "Wrath",    "faction": 6,  "fill": Color("#8C0000"), "accent": Color("#FF5A5A")},
				{"id": &"ff26_pride",    "name": "Pride",    "faction": 7,  "fill": Color("#182A66"), "accent": Color("#5E7CD6")},
				{"id": &"ff26_envy",     "name": "Envy",     "faction": 10, "fill": Color("#2FA898"), "accent": Color("#7CF0DD")},
				{"id": &"ff26_lust",     "name": "Lust",     "faction": 8,  "fill": Color("#FF5A7D"), "accent": Color("#FFA6BB")},
				{"id": &"ff26_sloth",    "name": "Sloth",    "faction": 9,  "fill": Color("#5A1E99"), "accent": Color("#B080F0")},
				{"id": &"ff26_gluttony", "name": "Gluttony", "faction": 11, "fill": Color("#C8A21E"), "accent": Color("#FFDE6A")},
				{"id": &"ff26_greed",    "name": "Greed",    "faction": 12, "fill": Color("#0D0D0D"), "accent": Color("#D9C77A")},
			]
		Context.FF27:
			return [
				{"id": &"ff27_cyber", "name": "Cyberfest — Coming Soon", "faction": -1, "fill": Color("#3A4A55"), "accent": Color("#7FE6E6")},
			]
	return []


const CONTEXT_NAMES: Dictionary = {
	Context.FF25: "The Younger Scrolls",
	Context.FF26: "Vampirates",
	Context.FF27: "Cyberfest",
}


# ---------------------------------------------------------------------------
# Context resolution
# ---------------------------------------------------------------------------

## The sub-context for a given overworld map id. Island maps (and their islet dungeons) are Vampirates
## (FF26); every other map the overworld ships today — festival, plaza, infinite, procgen, dungeons — is
## The Younger Scrolls (FF25). FF27 has no live map yet, so it's never inferred here.
static func context_for_map(map_id: StringName) -> int:
	var registry: GDScript = _map_registry()
	if registry != null and (registry.is_island_id(map_id) or registry.is_island_dungeon_id(map_id)):
		return Context.FF26
	return Context.FF25


## ProceduralMapRegistry, or null in a build with no overworld.
##
## Loaded by PATH rather than named for the same reason as _map_context() below: this library is
## reached from the SkillEffects autoload, and the registry's generator half annotates
## TerrainGenerator, so naming it dragged the terrain builder into the boot compile — fatal on the
## Icons TCG standalone's disable_3d engine template (see BuildProfile.has_3d). Only the two id
## classifiers are wanted here and they are pure string-prefix checks; a null registry simply means
## no island map can exist in this build, so the FF25 default below is already the right answer.
static var _map_registry_script: GDScript = null

static func _map_registry() -> GDScript:
	if not BuildProfile.has_3d():
		return null
	if _map_registry_script == null:
		_map_registry_script = load("res://ff27/scripts/procgen/procedural_map_registry.gd") as GDScript
	return _map_registry_script


## The player's current sub-context, read from the live map (MapRouter, then MapContext as a fallback).
## Defaults to FF25 when no map is resolvable (e.g. a standalone test scene).
static func current_context() -> int:
	var tree: SceneTree = Engine.get_main_loop() as SceneTree
	if tree != null:
		var router: Node = tree.get_first_node_in_group("map_router")
		if router != null and "current_map_id" in router and StringName(router.current_map_id) != &"":
			return context_for_map(router.current_map_id)
	var ctx: Object = _map_context()
	if ctx != null and ctx.active_map != null:
		return context_for_map(ctx.active_map.map_id)
	return Context.FF25


## The live MapContext, or null when no overworld map is loaded.
##
## Resolved by PATH at run time rather than named: SkillEffects is an autoload and reaches this
## library, so naming MapContext here pulled the whole overworld terrain/prop chain into the boot
## compile — fatal in the Icons TCG standalone, whose engine template is built with disable_3d=yes
## (see BuildProfile.has_3d). Same seam as OceanState._map_context(). The card game never gets past
## the MapRouter group lookup above, which finds nothing and falls through to FF25.
static var _map_context_script: GDScript = null

static func _map_context() -> Object:
	# A disable_3d build can never parse this script — it names Node3D-derived classes — so the load
	# is guaranteed to fail. Failing is already handled (null below), but Godot logs the whole parse
	# failure to the console on the way, which on the web build meant 25 red errors in every player's
	# devtools. Ask only when the answer can be yes. See BuildProfile.has_3d().
	if not BuildProfile.has_3d():
		return null
	if _map_context_script == null:
		_map_context_script = load("res://ff27/scripts/map_context.gd") as GDScript
	if _map_context_script == null:
		return null
	return _map_context_script.instance


static func context_display_name(ctx: int) -> String:
	return CONTEXT_NAMES.get(ctx, "Overworld")


# ---------------------------------------------------------------------------
# Tree building
# ---------------------------------------------------------------------------

## The trees (tabs) for a context. FF26 Vampirate + FF25 guild trees use bespoke per-tree layouts + real
## perks (VampiratePerks / GuildPerks); FF27 (and any tree without a table) falls back to the shared stub
## CANONICAL_LAYOUT. Node ids are namespaced by tree id ("<tree>_n<index>"), globally unique in
## CharacterProgression's unlocked set.
static func trees_for_context(ctx: int) -> Array[SkillTreeDef]:
	var out: Array[SkillTreeDef] = []
	for meta: Dictionary in _context_metas(ctx):
		var table: Array = _authored_table_for(ctx, meta.get("id", &"tree"))
		if table.is_empty():
			out.append(_build_tree(meta))
		else:
			out.append(_build_authored_tree(meta, table))
	return out


## The authored node table for a tree id in a context (VampiratePerks for FF26, GuildPerks for FF25), or
## an empty array when the context/tree has no authored perks (→ the stub builder).
static func _authored_table_for(ctx: int, tree_id: StringName) -> Array:
	match ctx:
		Context.FF26:
			return VampiratePerks.perks_for(tree_id)
		Context.FF25:
			return GuildPerks.perks_for(tree_id)
	return []


## Builds one tree from an authored node table (a custom layout + perks). Each table entry fully specifies
## its node: { tier, col, prereqs:[indices], name, desc, cost, effects:[SkillEffectDef] }.
static func _build_authored_tree(meta: Dictionary, table: Array) -> SkillTreeDef:
	var tree_id: StringName = meta.get("id", &"tree")
	var def := SkillTreeDef.new(
		tree_id,
		String(meta.get("name", "Skill Tree")),
		int(meta.get("faction", -1)),
		meta.get("fill", Color(0.2, 0.2, 0.2)),
		meta.get("accent", Color(0.9, 0.9, 0.9)))
	for i: int in table.size():
		var perk: Dictionary = table[i]
		var fx: Array[SkillEffectDef] = []
		for e: Variant in perk.get("effects", []):
			fx.append(e)
		var node := SkillNodeDef.new(
			_node_id(tree_id, i),
			int(perk.get("tier", 0)),
			int(perk.get("col", 0)),
			_prereq_ids(tree_id, perk.get("prereqs", [])),
			String(perk.get("name", "Skill %d" % (i + 1))),
			String(perk.get("desc", "")),
			int(perk.get("cost", 1)),
			fx)
		def.nodes.append(node)
	return def


static func _build_tree(meta: Dictionary) -> SkillTreeDef:
	var tree_id: StringName = meta.get("id", &"tree")
	var def := SkillTreeDef.new(
		tree_id,
		String(meta.get("name", "Skill Tree")),
		int(meta.get("faction", -1)),
		meta.get("fill", Color(0.2, 0.2, 0.2)),
		meta.get("accent", Color(0.9, 0.9, 0.9)))
	for i: int in CANONICAL_LAYOUT.size():
		var layout: Dictionary = CANONICAL_LAYOUT[i]
		var node := SkillNodeDef.new(
			_node_id(tree_id, i),
			int(layout.get("tier", 0)),
			int(layout.get("column", 0)),
			_prereq_ids(tree_id, layout.get("prereqs", [])),
			"Skill %d" % (i + 1),
			"A placeholder skill node. This tree is a preview of what a full %s skill tree could look like." % def.display_name,
			1)
		def.nodes.append(node)
	return def


static func _node_id(tree_id: StringName, index: int) -> StringName:
	return StringName("%s_n%d" % [tree_id, index])


static func _prereq_ids(tree_id: StringName, prereq_indices: Array) -> Array[StringName]:
	var ids: Array[StringName] = []
	for idx: Variant in prereq_indices:
		ids.append(_node_id(tree_id, int(idx)))
	return ids
