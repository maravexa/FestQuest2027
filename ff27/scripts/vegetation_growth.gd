## VegetationGrowth — slowly grows the procedurally scattered vegetation and mushrooms
## toward full size, so the world reads as living growth at different ages rather than a
## static prop set. Every plant spawns at a randomised size (its GROWTH_MULT_META "age",
## stamped by WorldBuilder) and this ticker advances that multiplier toward
## WorldBuilder.VEG_SCALE_MAX, rescaling the node and re-seating it on the terrain.
##
## Harvest yields read the same multiplier, so a plant literally becomes more rewarding as
## it grows. Hand-placed build-mode props carry no growth meta and keep their authored size.
##
## Spawned by WorldBuilder beside itself (NOT as its child — WorldBuilder's children carry
## positional build-order ids that an extra sibling would shift). The Timer pauses with the
## scene tree, so growth only advances during active play on this map.
class_name VegetationGrowth
extends Node

## Seconds between growth passes.
const TICK_SECONDS: float = 10.0
## Size-multiplier gain per pass: youngest (0.6×) reaches full size (1.5×) in ~7.5 minutes.
const GROWTH_PER_TICK: float = 0.02

## The world whose scattered plants this ticker grows. Set by WorldBuilder on spawn.
var world_builder: WorldBuilder = null


func _ready() -> void:
	var timer: Timer = Timer.new()
	timer.wait_time = TICK_SECONDS
	timer.autostart = true
	timer.timeout.connect(_grow_tick)
	add_child(timer)


## One growth pass: every WorldBuilder child carrying growth meta steps toward full size.
func _grow_tick() -> void:
	if world_builder == null or not is_instance_valid(world_builder):
		return
	for child: Node in world_builder.get_children():
		if not (child is Node3D) or not child.has_meta(SceneAssetRegistry.GROWTH_MULT_META):
			continue
		var node: Node3D = child as Node3D
		var mult: float = float(node.get_meta(SceneAssetRegistry.GROWTH_MULT_META))
		if mult >= WorldBuilder.VEG_SCALE_MAX or mult <= 0.0:
			continue
		var new_mult: float = minf(mult + GROWTH_PER_TICK, WorldBuilder.VEG_SCALE_MAX)
		node.scale *= new_mult / mult
		node.set_meta(SceneAssetRegistry.GROWTH_MULT_META, new_mult)
		# Growing changes the visual bounds; re-seat the plant so it never sinks or floats.
		world_builder.reanchor(node)
