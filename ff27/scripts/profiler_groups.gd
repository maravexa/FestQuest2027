## ProfilerGroups — the node-group ids the pause menu's Performance panel uses for its
## scene-cost attribution pass (SceneCostProfiler). Every spawner that adds visible world
## content tags the spawned root with one of these groups; the profiler then hides one
## group at a time and measures the GPU-time delta to attribute rendering cost.
##
## Groups are inert metadata — nothing else queries them — so tagging has zero gameplay
## cost or risk. Always tag through these constants, never string literals, so a rename
## can't silently orphan a spawner.
class_name ProfilerGroups


const VEGETATION: StringName = &"profiler_vegetation"
const PROPS: StringName = &"profiler_props"
const NPCS: StringName = &"profiler_npcs"
const TERRAIN: StringName = &"profiler_terrain"
const BUILDINGS: StringName = &"profiler_buildings"
const PARTICLES: StringName = &"profiler_particles"
const LIGHTS: StringName = &"profiler_lights"


## The hideable categories the Performance panel measures, in display order. Each entry
## is { "label": String, "group": StringName }. Pseudo-categories that aren't node groups
## (fog, glow) are handled separately by SceneCostProfiler.
static func categories() -> Array[Dictionary]:
	return [
		{"label": "Vegetation", "group": VEGETATION},
		{"label": "Props & Paths", "group": PROPS},
		{"label": "Buildings & Terminals", "group": BUILDINGS},
		{"label": "NPCs", "group": NPCS},
		{"label": "Terrain", "group": TERRAIN},
		{"label": "Particles", "group": PARTICLES},
		{"label": "Lights", "group": LIGHTS},
	]
