## VegetationGrowth — advances the procedurally scattered vegetation and mushrooms through
## whole growth units (SceneAssetRegistry: 1 unit = 50% scale … 10 units = 500%), in step
## with the day/night cycle, so the world reads as living growth rather than a static prop
## set. Harvest yields equal a plant's unit count, so a grown plant literally gives more.
##
## Twice every day/night cycle (each half cycle), at each growth event:
##   • every plant carrying GROWTH_MULT_META rolls GROWTH_CHANCE to gain ONE unit (up to
##     GROWTH_UNITS_MAX) — an unlucky plant simply waits for the next check — rescaling
##     the node, re-seating it on the terrain, and refreshing its harvest prompt;
##   • every plant rolls its SEED SPREAD: chance per growth unit to drop one level-1
##     offspring of its own species within its cluster radius (the same clustered spread
##     the succession sim used to generate the world — WorldBuilder.try_spawn_offspring
##     applies the same mask / path / territory / competition gates), so harvested ground
##     re-greens outward from the survivors; and
##   • fully grown TALL TREES roll a chance to drop a nut pickup on the ground nearby.
##
## The same growth/spread rates as the succession fast-forward (VegetationSuccession's
## GROWTH_CHANCE / SPREAD_CHANCE_PER_UNIT), so live play continues the simulation at the
## exact nominal pace the world was generated with.
##
## Progress integrates DayNightCycle.time_changed rather than wall-clock time, so the time
## controls (speed multiplier, hour skips, skip-to-phase, pause) advance or hold growth
## exactly as they advance or hold the sun. A map shell without a day/night cycle falls back
## to a wall-clock timer of the same nominal half-cycle length.
##
## Hand-placed build-mode props carry no growth meta and keep their authored size.
##
## Spawned by WorldBuilder beside itself (NOT as its child — WorldBuilder's children carry
## positional build-order ids that an extra sibling would shift). Processing pauses with the
## scene tree, so growth only advances during active play on this map.
class_name VegetationGrowth
extends Node

## Growth events per full day/night cycle (grow + spread + nut drops, together).
const EVENTS_PER_CYCLE: int = 2
## Fallback period between events when no DayNightCycle exists: half of its default
## 600-second cycle, matching the nominal twice-per-cycle cadence.
const FALLBACK_EVENT_SECONDS: float = 300.0

## Per-event chance a plant gains one growth unit (shared with the succession sim).
const GROWTH_CHANCE: float = VegetationSuccession.GROWTH_CHANCE
## Per-event chance per growth unit that a plant seeds one offspring (shared too).
const SPREAD_CHANCE_PER_UNIT: float = VegetationSuccession.SPREAD_CHANCE_PER_UNIT
## At most this many seed-spread ATTEMPTS per event (an attempt = a successful spread
## roll, whether or not the seed then takes). Caps the per-event spawn-gate work — each
## attempt walks the live plant list — so a thriving map never hitches on one event; the
## GLOBAL_CAP bounds the total population regardless.
const MAX_SPREAD_PER_EVENT: int = 24

## Per-event chance a FULLY GROWN tall tree drops a nut pickup nearby, the cap on drops
## per event, and how far from the trunk the nuts land.
const NUT_DROP_CHANCE: float = 0.15
const MAX_NUTS_PER_EVENT: int = 4
const NUT_DROP_RADIUS_MIN: float = 2.0
const NUT_DROP_RADIUS_MAX: float = 6.0

## The world whose scattered plants this ticker grows. Set by WorldBuilder on spawn.
var world_builder: WorldBuilder = null

## Runtime growth/spread is ambience, never persisted, so the rolls are randomised
## rather than seeded (same precedent as WorldBuilder's runtime sprouts).
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()

## Fraction of a day/night cycle accumulated since the last growth event.
var _cycle_progress: float = 0.0
## The last time_of_day observed, for wrap-aware elapsed-time integration. -1 until the
## first sample arrives.
var _last_time_of_day: float = -1.0

## The DayNightCycle we connected to, if any. DayNightCycle lives in the persistent overworld
## shell and outlives any one map's WorldBuilder/VegetationGrowth subtree, so this connection
## must be torn down explicitly on _exit_tree — otherwise a map-swapped-out, not-yet-freed
## instance can still receive time_changed (e.g. from the new map's _ready synchronously
## jumping the shared cycle) after it's no longer inside the tree.
var _day_night: Node = null


func _ready() -> void:
	_rng.randomize()
	_day_night = get_tree().get_first_node_in_group("day_night")
	if _day_night and _day_night.has_signal("time_changed"):
		_day_night.time_changed.connect(_on_time_changed)
	else:
		_day_night = null
		var timer: Timer = Timer.new()
		timer.wait_time = FALLBACK_EVENT_SECONDS
		timer.autostart = true
		timer.timeout.connect(_growth_event)
		add_child(timer)


func _exit_tree() -> void:
	if _day_night and is_instance_valid(_day_night) and _day_night.time_changed.is_connected(_on_time_changed):
		_day_night.time_changed.disconnect(_on_time_changed)


## Integrates day/night progress and fires a growth event each time another
## 1/EVENTS_PER_CYCLE of a cycle has passed. The wrapped delta handles both the midnight
## rollover and forward time jumps (skip_hours / skip_to_phase), so a skipped night still
## grows the world — and a paused cycle (which stops emitting) holds growth still.
func _on_time_changed(time_of_day: float) -> void:
	if _last_time_of_day < 0.0:
		_last_time_of_day = time_of_day
		return
	_cycle_progress += wrapf(time_of_day - _last_time_of_day, 0.0, 1.0)
	_last_time_of_day = time_of_day
	var event_span: float = 1.0 / float(EVENTS_PER_CYCLE)
	while _cycle_progress >= event_span:
		_cycle_progress -= event_span
		_growth_event()


## One growth event over every plant carrying growth meta: a chance to gain one whole
## unit (its actual size and its harvest value update together — the multiplier IS both),
## a chance to seed an offspring within its cluster radius, and — for fully grown tall
## trees — a chance to drop a nut pickup. The vine system (if present) advances too.
func _growth_event() -> void:
	if not is_inside_tree():
		return
	if world_builder == null or not is_instance_valid(world_builder):
		return
	var spread_attempts: int = 0
	var nuts_dropped: int = 0
	for child: Node in world_builder.get_children():
		if not (child is Node3D) or not child.has_meta(SceneAssetRegistry.GROWTH_MULT_META):
			continue
		var node: Node3D = child as Node3D
		# A toppling / felled tree is being logged on the ground — don't grow, re-seat, or spread it
		# (and for palms, don't re-stretch the trunk out from under the flattened head).
		if WorldHarvest.is_felled_or_felling(node):
			continue
		var mult: float = float(node.get_meta(SceneAssetRegistry.GROWTH_MULT_META))
		if mult <= 0.0:
			continue
		var units: int = SceneAssetRegistry.growth_units_for(mult)
		# Growth is a coin flip per check — an unlucky plant waits for the next event.
		if units < SceneAssetRegistry.GROWTH_UNITS_MAX and _rng.randf() <= GROWTH_CHANCE:
			units += 1
			var new_mult: float = SceneAssetRegistry.growth_mult_for(units)
			# Palms grow by lengthening the trunk (constant-size canopy), not by uniform scale, so they
			# branch to apply_growth; GROWTH_MULT_META still tracks age for harvest yield + nut drops.
			if node.has_meta(PalmMeshBuilder.PALM_MESH_META):
				PalmMeshBuilder.apply_growth(node, units)
			else:
				node.scale *= new_mult / mult
			node.set_meta(SceneAssetRegistry.GROWTH_MULT_META, new_mult)
			# Growing changes the visual bounds; re-seat the plant so it never sinks or floats.
			world_builder.reanchor(node)
			# The harvest prompt promises an exact unit count — keep it in sync with the new size.
			if node.has_method("refresh_harvest_prompt"):
				node.call("refresh_harvest_prompt")
		spread_attempts += _roll_seed_spread(node, units, spread_attempts)
		nuts_dropped += _roll_nut_drop(node, units, nuts_dropped)
	# Vines ride the same clock: link level-ups, new sprouts on eligible hosts, and
	# withering of links whose hosts were harvested.
	var vine_system: Node = get_tree().get_first_node_in_group("vine_system")
	if vine_system and vine_system.has_method("on_growth_event"):
		vine_system.call("on_growth_event")


## Rolls one plant's seed spread: chance per growth unit to drop a level-1 offspring of
## its own species within its cluster radius. Returns 1 when an ATTEMPT was made (the
## spread roll succeeded — the seed may still be rejected by the spawn gates), else 0.
func _roll_seed_spread(node: Node3D, units: int, attempts_this_event: int) -> int:
	if attempts_this_event >= MAX_SPREAD_PER_EVENT:
		return 0
	if not node.has_meta(SceneAssetRegistry.VEG_ASSET_META) or not node.has_meta(SceneAssetRegistry.VEG_LAYER_META):
		return 0
	if _rng.randf() > SPREAD_CHANCE_PER_UNIT * float(units):
		return 0
	if world_builder.count_scattered() >= VegetationSuccession.effective_global_cap():
		return 1
	var layer: int = int(node.get_meta(SceneAssetRegistry.VEG_LAYER_META))
	var asset_id: StringName = StringName(node.get_meta(SceneAssetRegistry.VEG_ASSET_META))
	var reach: float = lerpf(VegetationSuccession.CLUSTER_RADIUS_MAX,
		VegetationSuccession.CLUSTER_RADIUS_MIN, _cluster_of(node, layer, asset_id))
	var angle: float = _rng.randf() * TAU
	var dist: float = _rng.randf_range(VegetationSuccession.CLUSTER_RADIUS_MIN * 0.5, reach)
	var pos: Vector3 = Vector3(
		node.global_position.x + cos(angle) * dist, 0.0, node.global_position.z + sin(angle) * dist)
	world_builder.try_spawn_offspring(asset_id, layer, pos)
	return 1


## Rolls one plant's nut drop: only fully grown tall trees qualify. Returns 1 on a drop.
func _roll_nut_drop(node: Node3D, units: int, dropped_this_event: int) -> int:
	if dropped_this_event >= MAX_NUTS_PER_EVENT:
		return 0
	if units < SceneAssetRegistry.GROWTH_UNITS_MAX:
		return 0
	if int(node.get_meta(SceneAssetRegistry.VEG_LAYER_META, -1)) != ZoneProfiles.LAYER_TALL_TREES:
		return 0
	if node.has_meta(PalmMeshBuilder.PALM_MESH_META):
		return 0   # palms shed coconuts via shake / fell, not generic nut piles
	if _rng.randf() > NUT_DROP_CHANCE:
		return 0
	var angle: float = _rng.randf() * TAU
	var dist: float = _rng.randf_range(NUT_DROP_RADIUS_MIN, NUT_DROP_RADIUS_MAX)
	world_builder.spawn_nut_pickup(Vector3(
		node.global_position.x + cos(angle) * dist, 0.0, node.global_position.z + sin(angle) * dist))
	return 1


## The plant's cluster value from its zone profile (looked up by territory at the plant's
## position + layer + species), falling back to a middle-of-the-road 0.5 when the species
## isn't in the local profile (e.g. just across a repainted border).
func _cluster_of(node: Node3D, layer: int, asset_id: StringName) -> float:
	var territory: int = ZoneData.territory_at(node.global_position)
	if territory >= 0:
		for entry: Dictionary in ZoneProfiles.layer_entries(territory, layer):
			if StringName(entry.get("asset_id", &"")) == asset_id:
				return float(entry.get("cluster", 0.5))
	return 0.5
