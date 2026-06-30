## WorldHarvest — attack-to-harvest for the SCATTERED resource nodes actually streamed into the world
## (trees, palms, bushes, rocks). Those live plants are plain model dressings or HarvestableBush ([E])
## nodes WITHOUT a HarvestableStructure apply_damage seam — but every one carries
## SceneAssetRegistry.HARVEST_KIND_META (stamped by ChunkManager / WorldBuilder at spawn). So rather
## than each plant implementing damage, the ATTACKER drives it here: the melee sphere-cast and spell
## projectiles call chop() on any harvestable they hit.
##
## HP is tracked in node metadata, scaled by the plant's growth size (bigger = more hits). A floating
## health bar shows the damage.
##
## TALL TREES (trees + palms — model_height ≥ TREE_FELL_MIN_HEIGHT) fell in TWO stages, like the
## scripted TreeHarvestable but on the cheap streamed node (metadata-only, no scene swap):
##   STANDING ──chop to 0 HP──▶ TOPPLE (a seeded Tween tip-over, ~84°, no physics; damages the player
##   if they're under the trunk on impact) ──▶ FELLED LOG (a fresh HP pool) ──chop to 0 HP──▶ wood
##   granted + node removed (removal persisted in ChunkStateStore so it stays gone across reloads).
## No wood is granted until the felled log is cleared. Reload caveat: only full removal is persisted —
## a tree felled-but-not-yet-logged respawns STANDING if its chunk rebuilds first (WorldHarvest has no
## per-node state store; the scripted TreeHarvestable does).
##
## Everything else (bushes, rocks/ore) keeps the single-stage instant harvest: chop to 0 HP grants the
## size-scaled wood/stone yield (the same amount + item the build-mode axe gives) and removes it.
##
## Pure static helper (RefCounted) — no instance state; everything lives on the node's metas.
class_name WorldHarvest

## The damageable physics layer scattered harvestables are tagged onto at spawn so the melee sphere-cast
## (layer-3 mask) hits them; spells already collide with the world layer. Matches OverworldMelee.
const DAMAGEABLE_LAYER: int = 3

const _HP_META: StringName = &"combat_hp"
const _MAXHP_META: StringName = &"combat_max_hp"
const _DEAD_META: StringName = &"combat_dead"
## Set once a tall tree has toppled — the node is now a felled log (still choppable for its wood).
const _FELLED_META: StringName = &"combat_felled"
## Busy flag during the topple tween: the node is mid-fall and ignores further hits.
const _FELLING_META: StringName = &"combat_felling"
const _BAR_NAME: StringName = &"CombatHealthBar"

## Base HP per growth-unit (×1..10 by size), by harvest kind. Wood fells in a few hits; stone is tougher.
const _BASE_HP: Dictionary = {
	&"wood": 8,
	&"stone": 12,
}
## HP per growth-unit of the FELLED LOG phase (wood only) — a few more hits to chop the downed trunk
## into logs before the wood is granted.
const _LOG_HP_PER_UNIT: int = 6

## Only assets at least this tall (registry model_height) fell in two stages; shorter wood harvestables
## (bushes) keep the single-stage instant harvest. Trees/palms are 6–7; bushes are ~1.3.
const TREE_FELL_MIN_HEIGHT: float = 3.0

## Topple tween shape (mirrors TreeHarvestable): tip ~84° over FALL_TIME seconds, eased-in like gravity.
const FALL_TIME: float = 0.8
const FALL_ANGLE_DEG: float = 84.0
## A falling trunk that lands within this horizontal distance of the player hurts them on impact.
const IMPACT_RADIUS: float = 1.8
const IMPACT_DAMAGE: int = 10


## True when `node` is a scattered harvestable that can still be chopped/mined (carries a harvest kind,
## isn't already felled-out, and isn't mid-topple). A toppled-but-not-yet-logged tree stays harvestable.
static func is_harvestable(node: Object) -> bool:
	return node is Node3D and (node as Node3D).has_meta(SceneAssetRegistry.HARVEST_KIND_META) \
			and not bool((node as Node3D).get_meta(_DEAD_META, false)) \
			and not bool((node as Node3D).get_meta(_FELLING_META, false))


## True while a node is mid-topple or already toppled (a felled log on the ground). The growth ticker
## skips these so a downed tree doesn't keep growing, re-seating, or spreading while it's being logged.
static func is_felled_or_felling(node: Node3D) -> bool:
	return bool(node.get_meta(_FELLING_META, false)) or bool(node.get_meta(_FELLED_META, false))


## Deals `amount` damage to a harvestable node, sizing the current phase's HP pool on the first hit.
## At 0 HP a tall tree TOPPLES (first time) or yields its wood (once felled); everything else yields
## immediately. Shows a health bar.
static func chop(node: Node3D, amount: int, _source: Node = null) -> void:
	if amount <= 0 or not is_harvestable(node):
		return
	var max_hp: int = int(node.get_meta(_MAXHP_META, 0))
	if max_hp <= 0:
		max_hp = _phase_max_hp(node)
		node.set_meta(_MAXHP_META, max_hp)
		node.set_meta(_HP_META, max_hp)
	var hp: int = int(node.get_meta(_HP_META, max_hp)) - amount
	node.set_meta(_HP_META, hp)
	_show_bar(node, clampf(float(hp) / float(max_hp), 0.0, 1.0))
	if hp <= 0:
		if _should_topple(node):
			_topple(node)
		else:
			_harvest(node)


## The HP pool for the node's CURRENT phase: a felled log uses the log curve; everything else (standing
## tree, bush, rock) uses its harvest-kind base curve. Scaled by the node's growth size.
static func _phase_max_hp(node: Node3D) -> int:
	var units: int = SceneAssetRegistry.growth_units_for(_growth_mult(node))
	if bool(node.get_meta(_FELLED_META, false)):
		return maxi(1, _LOG_HP_PER_UNIT * units)
	var kind: StringName = node.get_meta(SceneAssetRegistry.HARVEST_KIND_META)
	var per_unit: int = int(_BASE_HP.get(kind, 8))
	return maxi(1, per_unit * units)


## True when chopping this node to 0 HP should TOPPLE it rather than harvest it: a tall wood tree that
## hasn't been felled yet. Bushes (short), rocks (stone), and already-felled logs harvest directly.
static func _should_topple(node: Node3D) -> bool:
	return node.get_meta(SceneAssetRegistry.HARVEST_KIND_META, &"") == SceneAssetRegistry.HARVEST_WOOD \
			and not bool(node.get_meta(_FELLED_META, false)) \
			and _trunk_height(node) >= TREE_FELL_MIN_HEIGHT


## Tips a standing tree over toward a seeded direction using a Tween (no physics), then lands it as a
## felled log: resets the HP pool for the log phase and damages the player if they were underneath.
static func _topple(node: Node3D) -> void:
	node.set_meta(_FELLING_META, true)
	# A clustered palm carries its extra trunks as child harvestable bodies. Detach them BEFORE the
	# primary tips so they stay upright + grounded (each is independently choppable) instead of swinging
	# down with the root. A single-trunk palm / split has none, so this is a no-op there.
	_detach_cluster_splits(node)
	# Drop the standing health bar; the log phase shows a fresh one on its first hit.
	var bar: Node = node.get_node_or_null(NodePath(_BAR_NAME))
	if bar != null:
		bar.queue_free()
	var dir: Vector3 = _fall_direction(node)
	var axis: Vector3 = Vector3.UP.cross(dir)
	if axis.length() < 0.01:
		axis = Vector3.RIGHT
	axis = axis.normalized()
	var start_q: Quaternion = node.quaternion
	var target_q: Quaternion = Quaternion(axis, deg_to_rad(FALL_ANGLE_DEG)) * start_q
	var trunk_len: float = _trunk_height(node) * maxf(node.scale.y, 0.01)
	# Palms keep their detachable head + coconuts world-upright (fronds flat) as the trunk tips, so the
	# leaves don't swing down and clip through the ground; a flat crown collider is added on landing.
	var is_palm: bool = node.has_meta(PalmMeshBuilder.PALM_MESH_META)
	# The tween is bound to `node` (Node.create_tween), so it is auto-killed if the chunk unloads the
	# tree mid-fall; the is_instance_valid guard is belt-and-suspenders.
	var apply_fall: Callable = func(t: float) -> void:
		if is_instance_valid(node):
			node.quaternion = start_q.slerp(target_q, t)
			if is_palm:
				PalmMeshBuilder.orient_head_flat(node, start_q)
	var on_landed: Callable = func() -> void:
		WorldHarvest._on_landed(node, dir, trunk_len)
		if is_palm and is_instance_valid(node):
			PalmMeshBuilder.orient_head_flat(node, start_q)
			PalmMeshBuilder.add_fallen_head_collision(node)
	var tween: Tween = node.create_tween()
	tween.tween_method(apply_fall, 0.0, 1.0, FALL_TIME).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	tween.tween_callback(on_landed)


## Topple landed: the node becomes a felled log (fresh HP pool) and a player caught under the trunk
## takes impact damage.
static func _on_landed(node: Node3D, dir: Vector3, trunk_len: float) -> void:
	if not is_instance_valid(node):
		return
	node.set_meta(_FELLING_META, false)
	node.set_meta(_FELLED_META, true)
	# Force the next chop to re-size the (smaller) log HP pool.
	node.set_meta(_MAXHP_META, 0)
	node.set_meta(_HP_META, 0)
	_impact_player(node, dir, trunk_len)
	# A felled palm sheds its canopy coconuts to the ground as gatherable pickups.
	if node.has_meta(PalmMeshBuilder.PALM_MESH_META):
		_detach_palm_coconuts(node)


## Hurts the player if they're standing within IMPACT_RADIUS of the fallen trunk's footprint — the
## segment from the stump (node origin) out along the fall direction for the trunk's length.
static func _impact_player(node: Node3D, dir: Vector3, trunk_len: float) -> void:
	var tree: SceneTree = node.get_tree()
	if tree == null:
		return
	var player: Node = tree.get_first_node_in_group(&"player")
	if not (player is Node3D):
		return
	var origin: Vector3 = node.global_position
	var foot: Vector2 = Vector2(origin.x, origin.z)
	var tip: Vector2 = foot + Vector2(dir.x, dir.z) * trunk_len
	var pp: Vector3 = (player as Node3D).global_position
	if _dist_point_segment(Vector2(pp.x, pp.z), foot, tip) <= IMPACT_RADIUS:
		PlayerVitals.damage(IMPACT_DAMAGE)


## Reparents a clustered palm's extra "Split*" trunk bodies out to the palm's parent (the chunk/world),
## preserving their world transform, so when the primary trunk topples they stay standing exactly where
## they are — each remaining trunk is its own harvestable and fells on its own hit. No-op for a palm with
## no split children (the common single-trunk case) and for a split being felled (it has none).
static func _detach_cluster_splits(node: Node3D) -> void:
	if not node.has_meta(PalmMeshBuilder.PALM_MESH_META):
		return
	var parent: Node = node.get_parent()
	if parent == null:
		return
	for child: Node in node.get_children():
		if child is Node3D and String(child.name).begins_with("Split") \
				and (child as Node3D).has_meta(PalmMeshBuilder.PALM_MESH_META):
			(child as Node3D).reparent(parent, true)


## Detaches a felled palm's canopy coconuts onto the ground as gatherable NutPickups (item "coconut"), so
## the downed log has no floating coconuts. The Berries node is hidden once shed.
static func _detach_palm_coconuts(node: Node3D) -> void:
	var berries: Node = node.get_node_or_null("Berries")
	if berries == null:
		return
	var world: Node = node.get_parent()
	if world == null:
		return
	var scene: PackedScene = preload("res://ff27/scenes/props/nut_pickup.tscn")
	var ground_y: float = node.global_position.y
	for child: Node in berries.get_children():
		var m: Node3D = child as Node3D
		if m == null or not m.visible:
			continue
		var pickup: Node3D = scene.instantiate() as Node3D
		if pickup == null:
			continue
		if "item_id" in pickup:
			pickup.item_id = "coconut"
		world.add_child(pickup)
		pickup.global_position = Vector3(m.global_position.x, ground_y, m.global_position.z)
	(berries as Node3D).visible = false


## Grants a node's yield and removes it: the kind's item (wood/stone) or a per-node override (ore/gem
## rocks), × growth units. Records the removal so it stays gone after the chunk rebuilds.
static func _harvest(node: Node3D) -> void:
	node.set_meta(_DEAD_META, true)
	var kind: StringName = node.get_meta(SceneAssetRegistry.HARVEST_KIND_META)
	var item_id: String = String(node.get_meta(SceneAssetRegistry.YIELD_ITEM_META, kind))
	var amount: int = SceneAssetRegistry.growth_units_for(_growth_mult(node))
	if item_id != "" and amount > 0:
		InventoryManager.add_item(item_id, amount)
	_persist_removal(node)
	node.queue_free()


## Records the removal so a felled scattered plant stays gone after its chunk rebuilds (mirrors the
## build-mode axe's _remove_target). No-op for hand-placed nodes without chunk metadata.
static func _persist_removal(node: Node3D) -> void:
	if not node.has_meta(SceneAssetRegistry.CHUNK_ROW_META):
		return
	var chunk: Node = node.get_parent()
	var manager: Node = chunk.get_parent() if chunk != null else null
	if not (manager is ChunkManager):
		return
	var coords: Vector2i = node.get_meta(SceneAssetRegistry.CHUNK_COORDS_META, Vector2i.ZERO)
	ChunkStateStore.mark_removed((manager as ChunkManager).map_id, coords.x, coords.y,
			int(node.get_meta(SceneAssetRegistry.CHUNK_ROW_META)))


## The plant's size multiplier (growth meta on scattered spawns, else build-placement scale, else 1.0).
static func _growth_mult(node: Node3D) -> float:
	if node.has_meta(SceneAssetRegistry.GROWTH_MULT_META):
		return float(node.get_meta(SceneAssetRegistry.GROWTH_MULT_META))
	return float(node.get_meta(&"build_scale_mult", 1.0))


## The asset's authored trunk height (registry model_height, before the node's growth scale). 0 when the
## node carries no known veg asset id — such nodes never topple (treated as short). Procedural palms
## carry no model_height (their trunk is built, not fitted), so they report PalmMeshBuilder's base height.
static func _trunk_height(node: Node3D) -> float:
	if node.has_meta(PalmMeshBuilder.PALM_MESH_META):
		return PalmMeshBuilder.BASE_TRUNK_HEIGHT
	var asset_id: StringName = node.get_meta(SceneAssetRegistry.VEG_ASSET_META, &"")
	if asset_id == &"":
		return 0.0
	var entry: Dictionary = SceneAssetRegistry.get_entry(asset_id)
	return float(entry.get("model_height", 0.0))


## Deterministic horizontal fall direction, seeded from the node's world position so the same tree tips
## the same way each time (and would survive a future per-node state store).
static func _fall_direction(node: Node3D) -> Vector3:
	var p: Vector3 = node.global_position
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = absi(int(round(p.x * 73.0 + p.z * 19.0))) + 1
	var a: float = rng.randf() * TAU
	return Vector3(cos(a), 0.0, sin(a))


## Shortest distance from point `p` to the segment a→b, all in the XZ plane.
static func _dist_point_segment(p: Vector2, a: Vector2, b: Vector2) -> float:
	var ab: Vector2 = b - a
	var len_sq: float = ab.length_squared()
	if len_sq < 0.0001:
		return p.distance_to(a)
	var t: float = clampf((p - a).dot(ab) / len_sq, 0.0, 1.0)
	return p.distance_to(a + ab * t)


## Creates (once) and updates a floating combat health bar above the node, counter-scaled so it reads at
## a steady world size + height even on a growth-scaled plant.
static func _show_bar(node: Node3D, fraction: float) -> void:
	var bar: WorldHealthBar = node.get_node_or_null(NodePath(_BAR_NAME)) as WorldHealthBar
	if bar == null:
		bar = WorldHealthBar.new()
		bar.name = _BAR_NAME
		node.add_child(bar)
		var s: float = maxf(node.scale.y, 0.01)
		bar.position = Vector3(0.0, _bar_height(node) / s, 0.0)
		bar.scale = Vector3.ONE / s
	bar.set_fraction(fraction)


## World height to float the bar above the node, by phase/kind: a felled log sits on the ground, rocks
## sit low, standing trees are tall.
static func _bar_height(node: Node3D) -> float:
	if bool(node.get_meta(_FELLED_META, false)):
		return 1.0
	return 1.2 if node.get_meta(SceneAssetRegistry.HARVEST_KIND_META, &"") == &"stone" else 3.5
