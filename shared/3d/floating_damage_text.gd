## FloatingDamageText — a small red damage number that pops above a struck target, floats up and fades.
##
## A debug/feel aid for the overworld damage pipeline: every time something WITH A HEALTH BAR takes damage
## (the target dummy, scripted harvestables, and the scattered WorldHarvest trees/rocks), the sink spawns one
## of these with the amount actually applied — so the numbers flowing through the pipeline are visible on
## screen regardless of the damage source (melee, spell, ranged, a falling trunk, …).
##
## A billboarded, depth-test-off Label3D (reads through geometry like the health bars), fixed screen size so
## it's legible at any distance, self-freeing once it finishes. Pure static, no scene dependency.
class_name FloatingDamageText

## Plain red, matching the "you hit a health-bar target" cue (OverworldHitFx.HIT_RED hue).
const TEXT_COLOR: Color = Color(1.0, 0.2, 0.15, 1.0)
const OUTLINE_COLOR: Color = Color(0.0, 0.0, 0.0, 0.9)
## World metres the number drifts upward over its life.
const RISE: float = 1.2
const LIFE: float = 0.85
## Constant on-screen size (Label3D fixed_size): smaller = smaller text.
const PIXEL_SIZE: float = 0.0009


## Spawns a floating damage number `height` world-metres above `target`. Parented to the target's PARENT
## (so it persists even when the target is freed on the same hit, e.g. a depleted tree), at the target's
## current world position. No-op for a non-positive amount or a target that isn't in the tree.
static func spawn_above(target: Node3D, amount: int, height: float) -> void:
	if target == null or not is_instance_valid(target) or amount <= 0 or not target.is_inside_tree():
		return
	var host: Node = target.get_parent()
	if host == null or not is_instance_valid(host):
		host = target
	var pos: Vector3 = target.global_position + Vector3(0.0, height, 0.0)
	_spawn_at(host, pos, amount)


## Spawns a floating damage number at an explicit world position, parented under `host`.
static func spawn_at(host: Node, world_pos: Vector3, amount: int) -> void:
	if host == null or not is_instance_valid(host) or amount <= 0:
		return
	_spawn_at(host, world_pos, amount)


static func _spawn_at(host: Node, world_pos: Vector3, amount: int) -> void:
	var label: Label3D = Label3D.new()
	label.text = str(amount)
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.no_depth_test = true
	label.fixed_size = true
	label.pixel_size = PIXEL_SIZE
	label.font_size = 128
	label.outline_size = 24
	label.modulate = TEXT_COLOR
	label.outline_modulate = OUTLINE_COLOR
	label.render_priority = 2
	label.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	host.add_child(label)
	label.global_position = world_pos
	var tw: Tween = label.create_tween()
	tw.tween_property(label, "global_position:y", world_pos.y + RISE, LIFE)
	tw.parallel().tween_property(label, "modulate:a", 0.0, LIFE)
	tw.tween_callback(label.queue_free)
