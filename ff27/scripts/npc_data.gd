class_name NPCData

## Static data for all NPCs in the FF27 overworld.
## Each NPC definition:
##   guild: ZoneData.Guild enum value
##   cell: which cell (zone) they belong to — their spawn-table key
##   position_offset: Vector3 hint from cell center (legacy; ignored by procedural spawning,
##                    which drops the NPC at a random free spot anywhere inside its zone)
##   barks: array of strings — cycled on each interaction
##   dialogue_tree_id: String — empty for now, future hook for branching dialogue

const NPCS: Array[Dictionary] = [
	# === CELL 2 — The Capitol (Imperial Legion HQ) ===
	{
		"id": "imperial_captain",
		"name": "Captain Varro",
		"guild": ZoneData.Guild.IMPERIAL_LEGION,
		"cell": 2,
		"position_offset": Vector3(5, 0, 3),
		"barks": [
			"The Legion keeps order here. Without us, this would be chaos.",
			"Have you registered with the Capitol? Every citizen should.",
			"The Trashfighters are useful, I suppose. Someone has to handle the refuse.",
			"If you're heading to the Marsh, watch your step. Literally."
		],
		"dialogue_tree_id": ""
	},
	{
		"id": "imperial_guard",
		"name": "Legionnaire Petra",
		"guild": ZoneData.Guild.IMPERIAL_LEGION,
		"cell": 2,
		"position_offset": Vector3(-6, 0, -4),
		"barks": [
			"Move along, citizen.",
			"The palace is the heart of the Capitol. Treat it with respect.",
			"I've been stationed here since dawn. Could use some Gourmet Guild coffee."
		],
		"dialogue_tree_id": ""
	},
	{
		"id": "imperial_clerk",
		"name": "Scribe Dion",
		"guild": ZoneData.Guild.IMPERIAL_LEGION,
		"cell": 2,
		"position_offset": Vector3(8, 0, -7),
		"barks": [
			"Forms! Get your guild registration forms here!",
			"The bureaucracy is the backbone of civilization. Don't laugh.",
			"I've filed more paperwork today than the Bards have written songs all year."
		],
		"dialogue_tree_id": ""
	},

	# === CELL 5 — The Capitol (Gourmet Guild HQ) ===
	{
		"id": "gourmet_chef",
		"name": "Chef Magnolia",
		"guild": ZoneData.Guild.GOURMET_GUILD,
		"cell": 5,
		"position_offset": Vector3(-4, 0, 5),
		"barks": [
			"Welcome to the feast hall! Everything here is plant-based and magnificent.",
			"Today's special: roasted root medley with a mushroom glaze.",
			"The Trashfighters brought us some incredible foraged herbs this morning.",
			"Cooking is alchemy. The Mages Guild just hasn't figured that out yet."
		],
		"dialogue_tree_id": ""
	},
	{
		"id": "gourmet_server",
		"name": "Sous Chef Bramble",
		"guild": ZoneData.Guild.GOURMET_GUILD,
		"cell": 5,
		"position_offset": Vector3(3, 0, 7),
		"barks": [
			"Hungry? You look hungry. Everyone looks hungry to me.",
			"The secret ingredient is always love. And also smoked paprika.",
			"We're catering the Bards' next show. Don't tell anyone — it's a surprise menu."
		],
		"dialogue_tree_id": ""
	},
	{
		"id": "gourmet_forager",
		"name": "Forager Thistle",
		"guild": ZoneData.Guild.GOURMET_GUILD,
		"cell": 5,
		"position_offset": Vector3(-7, 0, -3),
		"barks": [
			"I just came back from the Highlands. The wild garlic up there is incredible.",
			"The Marsh has edible mushrooms if you know where to look. I know where to look.",
			"Don't eat anything glowing on Pinefrost. Trust me on this one."
		],
		"dialogue_tree_id": ""
	},

	# === CELL 8 — Murkwater Marsh (Bards College HQ) ===
	{
		"id": "bard_performer",
		"name": "Lyrist Cadence",
		"guild": ZoneData.Guild.BARDS_COLLEGE,
		"cell": 8,
		"position_offset": Vector3(4, 0, 2),
		"barks": [
			"The acoustics in the Marsh are surprisingly good. All the moisture in the air.",
			"I'm composing a ballad about the Mages Spire. Have you seen it? Breathtaking.",
			"Every guild has a story. I'm here to collect them all.",
			"The amphitheater opens at dusk. That's when the magic happens."
		],
		"dialogue_tree_id": ""
	},
	{
		"id": "bard_historian",
		"name": "Chronicler Fable",
		"guild": ZoneData.Guild.BARDS_COLLEGE,
		"cell": 8,
		"position_offset": Vector3(-5, 0, -5),
		"barks": [
			"Did you know this marsh was once a lake? The old maps show it clearly.",
			"The Shadow Legion leaves messages in places you wouldn't think to look.",
			"History isn't written by the victors. It's written by whoever has the best bard."
		],
		"dialogue_tree_id": ""
	},
	{
		"id": "bard_student",
		"name": "Apprentice Riff",
		"guild": ZoneData.Guild.BARDS_COLLEGE,
		"cell": 8,
		"position_offset": Vector3(7, 0, -3),
		"barks": [
			"I'm still learning. My lute sounds like a cat in a rainstorm, apparently.",
			"Chronicler Fable says I have potential. I think she says that to everyone.",
			"Have you tried the Gourmet Guild's food? Inspiration fuel, honestly."
		],
		"dialogue_tree_id": ""
	},

	# === CELL 7 — Trashfighter Highlands (Trashfighters HQ) ===
	{
		"id": "trash_warden",
		"name": "Warden Scrap",
		"guild": ZoneData.Guild.TRASHFIGHTERS,
		"cell": 7,
		"position_offset": Vector3(-3, 0, 4),
		"barks": [
			"One person's trash is another person's building material. That's our motto.",
			"We built this outpost from what everyone else threw away. Look at it. Beautiful.",
			"The Highlands are ours because nobody else wanted them. Their loss.",
			"If you find any scrap metal on your travels, bring it here. We'll make something of it."
		],
		"dialogue_tree_id": ""
	},
	{
		"id": "trash_tinker",
		"name": "Tinker Cog",
		"guild": ZoneData.Guild.TRASHFIGHTERS,
		"cell": 7,
		"position_offset": Vector3(5, 0, -2),
		"barks": [
			"I'm working on a device that turns mud into fuel. Don't ask how. Trade secret.",
			"The Mages think magic solves everything. I think a good wrench does the same job.",
			"This whole outpost runs on reclaimed energy. Zero waste, maximum chaos."
		],
		"dialogue_tree_id": ""
	},
	{
		"id": "trash_scout",
		"name": "Scout Patch",
		"guild": ZoneData.Guild.TRASHFIGHTERS,
		"cell": 7,
		"position_offset": Vector3(-6, 0, -6),
		"barks": [
			"I patrol the border between here and the Marsh. Soggy work.",
			"The Shadow Legion keeps sneaking through the Highlands. I don't mind — they're quiet.",
			"Best view in the whole faire is from the top of our watchtower. Don't tell the Mages."
		],
		"dialogue_tree_id": ""
	},

	# === CELL 1 — Pinefrost Mountain (Mages Guild HQ) ===
	{
		"id": "mage_archmage",
		"name": "Archmage Glacia",
		"guild": ZoneData.Guild.MAGES_GUILD,
		"cell": 1,
		"position_offset": Vector3(3, 0, 3),
		"barks": [
			"You've climbed all the way up here? The Spire rewards the persistent.",
			"The crystals at the peak resonate with something ancient. We're still studying it.",
			"Knowledge is the only resource that grows when shared. The Legion disagrees.",
			"From up here you can see the entire faire. Every guild, every path, every story."
		],
		"dialogue_tree_id": ""
	},
	{
		"id": "mage_researcher",
		"name": "Researcher Prism",
		"guild": ZoneData.Guild.MAGES_GUILD,
		"cell": 1,
		"position_offset": Vector3(-4, 0, -2),
		"barks": [
			"I'm measuring the ambient energy at the summit. The readings are... unusual.",
			"The Trashfighters' tinker asked me about magic. I asked her about wrenches. Fair trade.",
			"Don't touch the crystals. Seriously. Last person who did lost three hours of memory."
		],
		"dialogue_tree_id": ""
	},
	{
		"id": "mage_apprentice",
		"name": "Novice Flicker",
		"guild": ZoneData.Guild.MAGES_GUILD,
		"cell": 1,
		"position_offset": Vector3(6, 0, -5),
		"barks": [
			"It's so cold up here. The Archmage says the cold sharpens the mind. My nose is sharp enough.",
			"I can almost see the Marsh from here. It looks purple at night. Is that normal?",
			"One day I'll have my own research project. For now I carry Prism's equipment."
		],
		"dialogue_tree_id": ""
	},

	# === CELL 3 — Parking Lot ===
	{
		"id": "parking_attendant",
		"name": "Attendant Gravel",
		"guild": ZoneData.Guild.SHADOW_LEGION,
		"cell": 3,
		"position_offset": Vector3(0, 0, 5),
		"barks": [
			"Welcome to FestQuest. The Capitol is through the driveway, that way.",
			"Yes, I'm Shadow Legion. No, I won't tell you what that means.",
			"Park your horse anywhere. We don't actually have horses. It's a figure of speech."
		],
		"dialogue_tree_id": ""
	},

	# === CELL 6 — Parking Lot (Spawn) ===
	{
		"id": "shadow_greeter",
		"name": "???",
		"guild": ZoneData.Guild.SHADOW_LEGION,
		"cell": 6,
		"position_offset": Vector3(3, 0, 0),
		"barks": [
			"First time at the faire? Head to the driveway. Cell 3, then into the Capitol.",
			"The Shadow Legion sees everything. We just don't always share.",
			"You'll want to visit every zone eventually. Trust me.",
			"Don't worry about the gates. They open when you're ready."
		],
		"dialogue_tree_id": ""
	},
	{
		"id": "shadow_lurker",
		"name": "...",
		"guild": ZoneData.Guild.SHADOW_LEGION,
		"cell": 6,
		"position_offset": Vector3(-5, 0, -4),
		"barks": [
			"...",
			"You didn't see me.",
			"..."
		],
		"dialogue_tree_id": ""
	},

	# === CELL 9 — Murkwater Marsh (deep swamp) ===
	{
		"id": "marsh_hermit",
		"name": "Hermit Moss",
		"guild": ZoneData.Guild.BARDS_COLLEGE,
		"cell": 9,
		"position_offset": Vector3(-3, 0, 3),
		"barks": [
			"Most people turn back before they reach this deep. Not you, apparently.",
			"The swamp sings at night. Not metaphorically. I've recorded it.",
			"I came here to write in solitude. The frogs are not as quiet as advertised."
		],
		"dialogue_tree_id": ""
	},

	# === CELL 4 — Trashfighter Highlands (inner) ===
	{
		"id": "trash_elder",
		"name": "Elder Rust",
		"guild": ZoneData.Guild.TRASHFIGHTERS,
		"cell": 4,
		"position_offset": Vector3(0, 0, -3),
		"barks": [
			"This part of the Highlands is the old camp. Where it all started.",
			"Before the faire, this was just a hill with junk on it. Now it's a hill with PURPOSE and junk on it.",
			"The path to Pinefrost starts here. Dress warm. Or don't. Your choice."
		],
		"dialogue_tree_id": ""
	},
	{
		"id": "shadow_watcher",
		"name": "Watcher",
		"guild": ZoneData.Guild.SHADOW_LEGION,
		"cell": 4,
		"position_offset": Vector3(7, 0, 5),
		"barks": [
			"I go where I'm needed. Right now that's here.",
			"The Trashfighters don't mind us passing through. Professional courtesy.",
			"There's an access point nearby. You might find it... useful."
		],
		"dialogue_tree_id": ""
	}
]


# ── Spawn tables ─────────────────────────────────────────────────────────────────
# NPCs are placed procedurally (see NPCSpawner): every villager is registered to the zone it
# belongs to and a single copy is dropped at a random spot inside that zone. The per-zone grouping
# below is the "spawn table" — built by grouping NPCS by their `cell` — and mirrors the
# vegetation-table pattern (ZoneData.vegetation_tables) so the system stays composable and the
# tables can be overridden per map.

## Per-zone NPC spawn tables: cell_id (int) -> Array of NPC definition dictionaries. Returns the
## active map's override (MapDefinition.npc_spawn_tables) when one is registered, otherwise the
## default grouping of NPCS by cell. NPCSpawner consumes this to place one copy of each NPC inside
## its zone.
static func spawn_tables() -> Dictionary:
	var override: Dictionary = _map_spawn_tables()
	if not override.is_empty():
		return override
	var tables: Dictionary = {}
	for npc_def: Dictionary in NPCS:
		var cell: int = int(npc_def.get("cell", -1))
		if cell == -1:
			continue
		if not tables.has(cell):
			tables[cell] = []
		tables[cell].append(npc_def)
	return tables


## The active map's NPC spawn-table override (cell_id -> Array of NPC def dicts), or an empty
## dictionary when none is registered. Mirrors ZoneData.vegetation_tables()'s per-map lookup, so a
## different overworld map can populate its zones with different villagers.
static func _map_spawn_tables() -> Dictionary:
	if MapContext.instance:
		var def: MapDefinition = MapContext.instance.active_map_def
		if def and not def.npc_spawn_tables.is_empty():
			return def.npc_spawn_tables
	return {}


# ── Path table ─────────────────────────────────────────────────────────────────────
# Unlike spawn_tables() (which groups villagers BY zone), the path table is a single GLOBAL list —
# one of each guild's NPC — used by the build-mode Path painter. WorldBuilder scatters these onto
# painted path areas (see WorldBuilder._build_path_npcs), picking uniformly from this flat list at
# each scatter point, so any of them may appear on any painted path REGARDLESS of which zone the
# path runs through. The entries are sourced from the shared scene-asset catalogue's NPC entries
# (one per guild), so "one of each of the NPCs" is defined in exactly one place.

## The global path NPC table: an Array of NPC definition dictionaries (same shape consumed by
## NPCSpawner — id / name / guild / barks), one for each guild, drawn from SceneAssetRegistry's NPC
## catalogue entries. Any of these may spawn on any painted path corridor, zone-agnostic.
static func path_table() -> Array:
	var out: Array = []
	for entry: Dictionary in SceneAssetRegistry.ASSETS:
		if StringName(entry.get("category", &"")) == SceneAssetRegistry.CATEGORY_NPC:
			out.append(entry)
	return out
