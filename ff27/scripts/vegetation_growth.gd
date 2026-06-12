## VegetationGrowth — advances the procedurally scattered vegetation and mushrooms through
## whole growth units (SceneAssetRegistry: 1 unit = 50% scale … 5 units = 250%), in step
## with the day/night cycle, so the world reads as living growth rather than a static prop
## set. Harvest yields equal a plant's unit count, so a grown plant literally gives more.
##
## Twice every day/night cycle (each half cycle):
##   • every plant carrying GROWTH_MULT_META grows ONE unit (up to GROWTH_UNITS_MAX),
##     rescaling the node, re-seating it on the terrain, and refreshing its harvest-preview
##     prompt; and
##   • a handful of brand-new 1-unit plants sprout wherever the vegetation mask allows
##     (WorldBuilder.spawn_new_vegetation), so harvested ground slowly re-greens.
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

## Growth events per full day/night cycle (grow-one-unit + sprout-new, together).
const EVENTS_PER_CYCLE: int = 2
## Fresh 1-unit plants sprouted at each growth event.
const NEW_PLANTS_PER_EVENT: int = 12
## Fallback period between events when no DayNightCycle exists: half of its default
## 600-second cycle, matching the nominal twice-per-cycle cadence.
const FALLBACK_EVENT_SECONDS: float = 300.0

## The world whose scattered plants this ticker grows. Set by WorldBuilder on spawn.
var world_builder: WorldBuilder = null

## Fraction of a day/night cycle accumulated since the last growth event.
var _cycle_progress: float = 0.0
## The last time_of_day observed, for wrap-aware elapsed-time integration. -1 until the
## first sample arrives.
var _last_time_of_day: float = -1.0


func _ready() -> void:
	var day_night: Node = get_tree().get_first_node_in_group("day_night")
	if day_night and day_night.has_signal("time_changed"):
		day_night.time_changed.connect(_on_time_changed)
	else:
		var timer: Timer = Timer.new()
		timer.wait_time = FALLBACK_EVENT_SECONDS
		timer.autostart = true
		timer.timeout.connect(_growth_event)
		add_child(timer)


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


## One growth event: every plant carrying growth meta gains one whole unit (its actual size
## and its harvest value update together — the multiplier IS both), then fresh 1-unit
## vegetation sprouts from the mask.
func _growth_event() -> void:
	if world_builder == null or not is_instance_valid(world_builder):
		return
	for child: Node in world_builder.get_children():
		if not (child is Node3D) or not child.has_meta(SceneAssetRegistry.GROWTH_MULT_META):
			continue
		var node: Node3D = child as Node3D
		var mult: float = float(node.get_meta(SceneAssetRegistry.GROWTH_MULT_META))
		if mult <= 0.0:
			continue
		var units: int = SceneAssetRegistry.growth_units_for(mult)
		if units >= SceneAssetRegistry.GROWTH_UNITS_MAX:
			continue
		var new_mult: float = SceneAssetRegistry.growth_mult_for(units + 1)
		node.scale *= new_mult / mult
		node.set_meta(SceneAssetRegistry.GROWTH_MULT_META, new_mult)
		# Growing changes the visual bounds; re-seat the plant so it never sinks or floats.
		world_builder.reanchor(node)
		# The harvest prompt promises an exact unit count — keep it in sync with the new size.
		if node.has_method("refresh_harvest_prompt"):
			node.call("refresh_harvest_prompt")
	world_builder.spawn_new_vegetation(NEW_PLANTS_PER_EVENT)
