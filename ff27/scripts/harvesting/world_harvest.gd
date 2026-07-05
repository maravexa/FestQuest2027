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
## TALL TREES (trees + palms — model_height ≥ TREE_FELL_MIN_HEIGHT) fell in stages, like the
## scripted TreeHarvestable but on the cheap streamed node (metadata-only, no scene swap):
##   STANDING ──chop to 0 HP──▶ TOPPLE (a real RigidBody3D physics fall via FallingTrunk — the invisible
##   proxy topples and the visible node follows it, so it crashes into other trees, bonks the player, and
##   lands/floats naturally) ──▶ FELLED LOG (the WHOLE trunk, a fresh HP pool) ──chop to 0 HP──▶
##   • non-palm: wood granted + node removed.
##   • palm: the trunk SPLITS into all its segment logs at once and the fern crown (which rode the
##     whole log, anchored to the tip) detaches into a gatherable frond bush where it fell
##     (_split_felled_palm). Each segment then has its own HP pool and drops its wood when chopped.
## Removals persist in ChunkStateStore so they stay gone across reloads. No wood is granted until the
## felled log (or its segments) is cleared. Reload caveat: only full removal is persisted — a tree
## felled-but-not-yet-logged respawns STANDING if its chunk rebuilds first (WorldHarvest has no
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
## Stamped on a felled-trunk SEGMENT log: the wood it grants when chopped through, INDEPENDENT of the
## node's growth size (segments are pre-sized, so the yield/HP don't use the growth curve).
const _SEG_YIELD_META: StringName = &"seg_wood_yield"

## A felled trunk splits into this many independently-choppable SEGMENT logs, by growth level (units):
## levels 1–2 → 1 segment, 3–4 → 2, 5–6 → 3, 7–8 → 4, 9–10 → 5 (Valheim-style trunk splitting). Chopping
## a segment drops its wood and removes THAT segment; the rest stay until each is chopped in turn.
const SEGMENTS_MAX: int = 5
## Each segment tops out at this much wood (a big trunk = more segments, not more wood per segment).
const MAX_WOOD_PER_SEGMENT: int = 6
## Segment group so the player controller can push a downed log with its collisions.
const PUSHABLE_LOG_GROUP: StringName = &"pushable_log"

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

## Rest tilt a felled trunk comes to lie at (from upright). The fall is now a real RigidBody3D topple
## (FallingTrunk), so the trunk settles wherever physics + terrain put it; this constant is retained only as
## the reference lie angle for seat_fallen_trunk's grounding math.
const FALL_ANGLE_DEG: float = 84.0
## Clearance left under a downed trunk when it's seated onto the terrain (≈ trunk radius), so the log rests
## ON the ground rather than half-buried.
const FALLEN_CLEARANCE: float = 0.25
## A falling trunk that lands within this horizontal distance of the player hurts them on impact.
const IMPACT_RADIUS: float = 1.8
const IMPACT_DAMAGE: int = 10

## The felled-crown frond bush's fern fan (spawn_frond_bush): a sprawled, near-flat downed canopy.
const FROND_BUSH_COUNT: int = 10
const FROND_BUSH_REACH: float = 2.6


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
	# A STANDING palm sheds coconuts when struck (33% each, like a shake) — they fall on whoever is hitting
	# it. Splits (bare palm bodies) carry no coconuts and lack the method, so they're skipped.
	if node.has_meta(PalmMeshBuilder.PALM_MESH_META) and node.has_method("attack_shake") \
			and not bool(node.get_meta(_FELLED_META, false)):
		var toward: Vector3 = node.global_position
		var player: Node = node.get_tree().get_first_node_in_group(&"player")
		if player is Node3D:
			toward = (player as Node3D).global_position
		node.call("attack_shake", toward)
	var max_hp: int = int(node.get_meta(_MAXHP_META, 0))
	if max_hp <= 0:
		max_hp = _phase_max_hp(node)
		node.set_meta(_MAXHP_META, max_hp)
		node.set_meta(_HP_META, max_hp)
	var hp: int = int(node.get_meta(_HP_META, max_hp)) - amount
	node.set_meta(_HP_META, hp)
	_show_bar(node, clampf(float(hp) / float(max_hp), 0.0, 1.0))
	# Debug-feel: pop the damage amount in red above the struck node (it has a combat health bar).
	FloatingDamageText.spawn_above(node, amount, _bar_height(node))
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


## Tips a standing tree over toward a seeded direction, then lands it as a felled log. The fall itself is a
## real RigidBody3D physics simulation (FallingTrunk: an invisible trunk-sized proxy the visible node
## follows) — so a toppling trunk crashes into and chops trees it falls across, bonks the player, lands on
## the terrain, and floats if it comes to rest in the sea. See FallingTrunk.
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
	# Palms keep their detachable head + coconuts world-upright (fronds flat) as the trunk tips.
	var is_palm: bool = node.has_meta(PalmMeshBuilder.PALM_MESH_META)
	# The real, growth-scaled trunk length drives the physics proxy's collider. A dressed palm carries its
	# height as Trunk.scale.y (the unit-height mesh stretched by PalmMeshBuilder), so a young palm gets a
	# short proxy, not the full base height. Other trees scale from the registry model height.
	var trunk_len: float = _trunk_height(node) * maxf(node.scale.y, 0.01)
	if is_palm:
		var trunk_mi: MeshInstance3D = node.get_node_or_null("Trunk") as MeshInstance3D
		if trunk_mi != null:
			trunk_len = maxf(trunk_mi.scale.y, 0.5)
	# Hand off to the kinematic faller (a child of the node, so it's auto-freed if the chunk unloads the
	# tree mid-fall). It drives the topple, chops trees in the arc, bonks the player, and lands/floats.
	FallingTrunk.begin(node, dir, axis, node.quaternion, trunk_len, is_palm)


## Finalises a felled log once FallingTrunk lands it: flips STANDING→FELLED, resets the (smaller) log HP
## pool, persists its removal, and — for a palm — sheds its canopy coconuts. When the log came to rest on
## the ground (not floating) it's also seated on the terrain; a floating log has its Y driven by
## FallingTrunk instead. The player impact is handled continuously during the fall (see FallingTrunk).
static func finish_topple(node: Node3D, dir: Vector3, trunk_len: float, is_palm: bool,
		seat_on_ground: bool) -> void:
	if not is_instance_valid(node):
		return
	node.set_meta(_FELLING_META, false)
	node.set_meta(_FELLED_META, true)
	# Force the next chop to re-size the (smaller) log HP pool.
	node.set_meta(_MAXHP_META, 0)
	node.set_meta(_HP_META, 0)
	if seat_on_ground:
		seat_fallen_trunk(node, dir, trunk_len)
	# Persist the removal the MOMENT it's felled (not only when finally logged for wood). Otherwise a felled
	# trunk that its chunk rebuilds before it's logged respawns STANDING — worst of all when it toppled into
	# the water and drifted off. It stays a choppable-for-wood log while the chunk is loaded; if the chunk
	# unloads first it's simply gone (no upright respawn, and no re-felling a ghost). Idempotent with the
	# second _persist_removal in _harvest.
	_persist_removal(node)
	# The palm crown was kept world-flat through the fall. Shed the canopy coconuts to the ground as pickups.
	# The fronds get NO collider — they clip freely through the terrain (kept intentionally simple).
	if is_palm:
		_detach_palm_coconuts(node)
		# The nuts are ground pickups now — clear the bush's shake state so the felled log can't be
		# [E]-shaken into dropping the same coconuts again (splits carry no script; guarded).
		if node.has_method("notify_felled"):
			node.call("notify_felled")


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
		# One coconut per physical nut — a palm never yields more than the ≤3 it visibly carried.
		if "amount" in pickup:
			pickup.amount = 1
		world.add_child(pickup)
		pickup.global_position = Vector3(m.global_position.x, ground_y, m.global_position.z)
	(berries as Node3D).visible = false


## Grants a node's yield and removes it: the kind's item (wood/stone) or a per-node override (ore/gem
## rocks), × growth units. Records the removal so it stays gone after the chunk rebuilds.
static func _harvest(node: Node3D) -> void:
	# A felled PALM's whole-log phase ends by SPLITTING, not by a wood grant: the trunk breaks into
	# all its segment logs at once and the fern crown detaches to rest where it fell. The wood comes
	# only from the segments (each with its own HP bar). Segment logs themselves carry
	# _SEG_YIELD_META and fall through to the normal grant below.
	if node.has_meta(PalmMeshBuilder.PALM_MESH_META) and bool(node.get_meta(_FELLED_META, false)) \
			and not node.has_meta(_SEG_YIELD_META):
		_split_felled_palm(node)
		return
	node.set_meta(_DEAD_META, true)
	var kind: StringName = node.get_meta(SceneAssetRegistry.HARVEST_KIND_META)
	var item_id: String = String(node.get_meta(SceneAssetRegistry.YIELD_ITEM_META, kind))
	# A felled-trunk segment grants its pre-sized wood (capped per segment); everything else grants the
	# size-scaled growth-unit count.
	var amount: int = int(node.get_meta(_SEG_YIELD_META)) if node.has_meta(_SEG_YIELD_META) \
			else SceneAssetRegistry.growth_units_for(_growth_mult(node))
	# Envy/Sustain HARVEST_YIELD perks scale the gathered amount (×1.0 with no perk; a real yield stays ≥1).
	if amount > 0:
		amount = maxi(1, int(round(amount * SkillEffects.get_mult(SkillEffectDef.Channel.HARVEST_YIELD))))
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
## the same way each time. Terrain-aware: of several seeded candidate directions it picks the one whose
## ground drops the most (the most downhill), so a felled trunk leans away from rising terrain and lies
## along / above the slope instead of plunging into a hillside. Falls back to a plain seeded direction
## when no terrain query is available (e.g. a flat festival map).
static func _fall_direction(node: Node3D) -> Vector3:
	var p: Vector3 = node.global_position
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = absi(int(round(p.x * 73.0 + p.z * 19.0))) + 1
	var start_a: float = rng.randf() * TAU
	var terrain: Node = _terrain()
	if terrain == null or not terrain.has_method("get_height_at"):
		return Vector3(cos(start_a), 0.0, sin(start_a))
	var probe: float = maxf(_trunk_height(node) * maxf(node.scale.y, 0.01) * 0.6, 2.0)
	var base_y: float = float(terrain.call("get_height_at", p.x, p.z))
	var best_dir: Vector3 = Vector3(cos(start_a), 0.0, sin(start_a))
	var best_rise: float = INF
	var samples: int = 8
	for i: int in range(samples):
		var a: float = start_a + TAU * float(i) / float(samples)
		var d: Vector3 = Vector3(cos(a), 0.0, sin(a))
		var tip_y: float = float(terrain.call("get_height_at", p.x + d.x * probe, p.z + d.z * probe))
		var rise: float = tip_y - base_y
		if rise < best_rise - 0.01:
			best_rise = rise
			best_dir = d
	return best_dir


## The active map's terrain query node (MapContext seam), or null when there is none (dungeons, headless).
static func _terrain() -> Node:
	if MapContext.instance == null:
		return null
	return MapContext.instance.terrain


## Lifts a downed trunk so it rests on the HIGHEST terrain under its footprint (stump → tip), so a rise in
## the ground can't poke through the log. Only ever lifts (never sinks), mirroring the build system's
## "buoyed out of the ground" seating rule. No-op without a terrain query. Public — FallingTrunk seats a
## log here when it lands on (or drifts back onto) dry ground.
static func seat_fallen_trunk(node: Node3D, dir: Vector3, trunk_len: float) -> void:
	var terrain: Node = _terrain()
	if terrain == null or not terrain.has_method("get_height_at"):
		return
	var base: Vector3 = node.global_position
	var max_t: float = base.y
	var steps: int = 5
	for i: int in range(steps + 1):
		var f: float = float(i) / float(steps)
		var sx: float = base.x + dir.x * trunk_len * f
		var sz: float = base.z + dir.z * trunk_len * f
		max_t = maxf(max_t, float(terrain.call("get_height_at", sx, sz)))
	var rest_y: float = max_t + FALLEN_CLEARANCE
	if rest_y > base.y:
		node.global_position = Vector3(base.x, rest_y, base.z)


## Felled-trunk segment count for a growth level (units 1..10): every 2 levels adds a segment, capped at
## SEGMENTS_MAX. 1–2 → 1, 3–4 → 2, 5–6 → 3, 7–8 → 4, 9–10 → 5.
static func segments_for_units(units: int) -> int:
	return clampi((units + 1) / 2, 1, SEGMENTS_MAX)


## The whole-log chop finished on a felled palm: split the trunk into ALL its segment logs at once
## (laid along the trunk's actual lie — following its curve when it kept one) and detach the fern
## crown into a gatherable frond bush where it fell. The palm node (and its resting FallingTrunk
## proxy, which frees itself once the node is gone) is removed; its removal was already persisted at
## fell time and is re-persisted here (idempotent).
static func _split_felled_palm(node: Node3D) -> void:
	node.set_meta(_DEAD_META, true)
	var parent: Node = node.get_parent()
	if parent != null:
		var units: int = SceneAssetRegistry.growth_units_for(_growth_mult(node))
		var variant: int = int(node.get_meta(PalmMeshBuilder.PALM_VARIANT_META, 0))
		# A LOW-fidelity fell straightened the trunk (PALM_STRAIGHT_META) — split it straight; a
		# curved trunk splits along its curve and its segments barely roll (bend-scaled damping).
		var straight: bool = bool(node.get_meta(PalmMeshBuilder.PALM_STRAIGHT_META, false))
		var bend: float = 0.0 if straight else PalmMeshBuilder.bend_for(variant)
		var radius: float = clampf(PalmMeshBuilder.TRUNK_BOTTOM_R * PalmMeshBuilder.trunk_radius_for(units),
				0.3, 1.2)
		var trunk: MeshInstance3D = node.get_node_or_null("Trunk") as MeshInstance3D
		var trunk_len: float = maxf(trunk.scale.y, 0.5) if trunk != null else 4.0
		# The lying trunk's direction is its local +Y flattened onto the ground plane.
		var dir: Vector3 = node.global_transform.basis.y
		dir.y = 0.0
		dir = dir.normalized() if dir.length() > 0.01 else Vector3.FORWARD
		spawn_felled_segments(parent, node.global_position, dir, trunk_len, units, bend, radius,
				node if not straight else null, variant)
		spawn_frond_bush(node)
		# Leave a flared palm STUMP standing at the base (Valheim-style) — its own choppable object with a
		# separate health bar, dropping a little more wood when finished off.
		spawn_palm_stump(parent, node.global_position, PalmMeshBuilder.trunk_radius_for(units), clampi(units, 1, 3))
	_persist_removal(node)
	node.queue_free()


## Replaces a landed palm trunk with a row of pushable, choppable SEGMENT logs laid end-to-end along the
## trunk's lie. Each segment is its own RigidBody3D (world + damageable layers) so the player bumps and
## PUSHES it, an attack chops THAT segment (it drops ≤ MAX_WOOD_PER_SEGMENT wood and vanishes), and a
## curved palm's segments barely roll while a straight one's roll freely (angular damping from `bend`).
## `base` is the stump position; `dir` the horizontal lie direction. When `curve_source` (the lying palm
## node) is given, segment centres/orientations follow the trunk's ACTUAL curved centreline through the
## node's transform (curve_point × the grown (r, len, r) scale), so the split visibly matches the trunk
## it replaces; without it the row is laid straight along `dir`.
static func spawn_felled_segments(parent: Node, base: Vector3, dir: Vector3, trunk_len: float,
		units: int, bend: float, radius: float, curve_source: Node3D = null, variant: int = 0) -> void:
	if parent == null:
		return
	var n: int = segments_for_units(units)
	var seg_len: float = maxf(trunk_len / float(n), 0.5)
	var seg_wood: int = clampi(units, 1, MAX_WOOD_PER_SEGMENT)
	# Curvature 0 (straight) → 1 (fully bent): a straight log rolls easily (low damp), a curved one barely
	# rolls before settling (high damp). Palm bends run ~0.45–0.8; a straightened trunk (bend 0) sits at
	# the free-rolling end of the range.
	var curve_t: float = clampf(bend / PalmMeshBuilder.BEND_MAX, 0.0, 1.0)
	var ang_damp: float = lerpf(1.5, 12.0, curve_t)
	var r_scale: float = PalmMeshBuilder.trunk_radius_for(units)
	var terrain: Node = _terrain()
	for i: int in range(n):
		var p0: Vector3
		var p1: Vector3
		if curve_source != null:
			var t0: float = float(i) / float(n)
			var t1: float = float(i + 1) / float(n)
			p0 = curve_source.to_global(PalmMeshBuilder.curve_point(variant, t0)
					* Vector3(r_scale, trunk_len, r_scale))
			p1 = curve_source.to_global(PalmMeshBuilder.curve_point(variant, t1)
					* Vector3(r_scale, trunk_len, r_scale))
		else:
			p0 = base + dir * (seg_len * float(i))
			p1 = base + dir * (seg_len * float(i + 1))
		# Lie direction of THIS segment, flattened (the log rests on the ground and rolls about it).
		var seg_dir: Vector3 = p1 - p0
		seg_dir.y = 0.0
		seg_dir = seg_dir.normalized() if seg_dir.length() > 0.01 else dir
		var pos: Vector3 = (p0 + p1) * 0.5
		# Rest each segment ON the terrain under its centre (never sink into a rise).
		var ground: float = base.y
		if terrain != null and terrain.has_method("get_height_at"):
			ground = float(terrain.call("get_height_at", pos.x, pos.z))
		pos.y = ground + radius
		_make_segment_log(parent, Transform3D(_log_basis(seg_dir), pos), seg_len, radius, seg_wood, ang_damp)


## An orthonormal basis with local +Y along the horizontal `dir` (capsules/cylinders run along local
## Y, so the log lies along it and rolls about it).
static func _log_basis(dir: Vector3) -> Basis:
	var y_axis: Vector3 = dir.normalized()
	var x_axis: Vector3 = Vector3.UP.cross(y_axis)
	if x_axis.length() < 0.01:
		x_axis = Vector3.RIGHT
	x_axis = x_axis.normalized()
	var z_axis: Vector3 = x_axis.cross(y_axis).normalized()
	return Basis(x_axis, y_axis, z_axis)


## Builds one felled-trunk segment log as a pushable, choppable RigidBody3D and adds it to `parent`.
static func _make_segment_log(parent: Node, world_xform: Transform3D, length: float, radius: float,
		wood: int, ang_damp: float) -> void:
	var body: RigidBody3D = RigidBody3D.new()
	body.name = "FelledLogSegment"
	# World layer (player bump + push) + damageable layer (attacks chop it); collides only with the world.
	body.collision_layer = 0
	body.set_collision_layer_value(1, true)
	body.set_collision_layer_value(DAMAGEABLE_LAYER, true)
	body.collision_mask = 1 << 0
	body.mass = maxf(length * 3.0, 1.0)
	body.gravity_scale = 1.0
	body.angular_damp = ang_damp
	body.linear_damp = 0.6
	body.can_sleep = true
	body.add_to_group(PUSHABLE_LOG_GROUP)
	body.add_to_group(ProfilerGroups.VEGETATION)
	# Choppable-for-wood via the shared WorldHarvest.chop path. Pre-stamped HP + FELLED so it never
	# re-topples and takes a few hits before dropping its capped wood (see chop / _harvest / _bar_height).
	body.set_meta(SceneAssetRegistry.HARVEST_KIND_META, SceneAssetRegistry.HARVEST_WOOD)
	body.set_meta(_FELLED_META, true)
	var hp: int = maxi(6, 4 * wood)
	body.set_meta(_MAXHP_META, hp)
	body.set_meta(_HP_META, hp)
	body.set_meta(_SEG_YIELD_META, wood)
	# Collider: a capsule running the segment length (rounded ends settle without catching an edge).
	var shape: CollisionShape3D = CollisionShape3D.new()
	var cap: CapsuleShape3D = CapsuleShape3D.new()
	cap.radius = radius
	cap.height = maxf(length, 2.0 * radius)
	shape.shape = cap
	body.add_child(shape)
	# Visual: a matching cylinder in the palm trunk material.
	var mi: MeshInstance3D = MeshInstance3D.new()
	var cyl: CylinderMesh = CylinderMesh.new()
	cyl.radial_segments = 10
	cyl.rings = 0
	cyl.top_radius = radius
	cyl.bottom_radius = radius
	cyl.height = length
	mi.mesh = cyl
	mi.material_override = PalmMeshBuilder.trunk_material()
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	body.add_child(mi)
	# Seat the pose as a LOCAL transform BEFORE entering the tree (avoids poking a physics-server transform
	# on an already-simulated body, mirroring FallingTrunk.begin).
	if parent is Node3D:
		body.transform = (parent as Node3D).global_transform.affine_inverse() * world_xform
	else:
		body.transform = world_xform
	parent.add_child(body)
	WorldBuilder.apply_distance_culling(body, VideoSettings.cull_range(), WorldBuilder.VEG_VISIBILITY_MARGIN)


## Spawns a walk-through frond bush (palm_fronds harvestable) at a felled palm's crown, so the downed
## canopy can be gathered for fronds like a fern. No-op if the palm has no Head or no parent.
static func spawn_frond_bush(node: Node3D) -> void:
	var head: Node3D = node.get_node_or_null("Head") as Node3D
	var parent: Node = node.get_parent()
	if head == null or parent == null:
		return
	var scene: PackedScene = load("res://ff27/scenes/props/frond_bush.tscn")
	if scene == null:
		return
	var bush: Node3D = scene.instantiate() as Node3D
	if bush == null:
		return
	var crown: Vector3 = head.global_position
	var ground: float = crown.y
	var terrain: Node = _terrain()
	if terrain != null and terrain.has_method("get_height_at"):
		ground = float(terrain.call("get_height_at", crown.x, crown.z))
	parent.add_child(bush)
	bush.global_position = Vector3(crown.x, ground, crown.z)
	# Dress the bush's placeholder sphere crown with a wide, near-flat fern fan — the downed palm
	# canopy sprawled on the ground (same frond unit as the standing crown, smaller + flatter).
	var crown_mi: MeshInstance3D = bush.get_node_or_null("Blossom/Crown") as MeshInstance3D
	if crown_mi != null:
		var fan: ArrayMesh = FrondFanBuilder.build_fan(FROND_BUSH_COUNT, FROND_BUSH_REACH, 0.8, 1.2,
				-6.0, 10.0, FrondFanBuilder.pos_seed(bush.global_position))
		if fan != null:
			crown_mi.mesh = fan
			crown_mi.material_override = FrondFanBuilder.frond_material()
			crown_mi.position = Vector3(0.0, 0.35, 0.0)


## Spawns a palm STUMP at the felled palm's base: the flared trunk base left standing after the trunk is
## logged (Valheim-style). It's a StaticBody3D on the world + damageable layers with its own HP pool +
## health bar, pre-stamped FELLED + segment-yield (and NO palm meta) so WorldHarvest.chop takes a few hits,
## drops `wood`, and removes it — it never re-topples or re-splits. `r_scale` is the grown trunk radius scale.
static func spawn_palm_stump(parent: Node, base_pos: Vector3, r_scale: float, wood: int) -> void:
	if parent == null:
		return
	var body: StaticBody3D = StaticBody3D.new()
	body.name = "PalmStump"
	# Solid on the world layer (the player bumps it) + tagged damageable (attacks chop it); collides with nothing.
	body.collision_layer = 0
	body.set_collision_layer_value(1, true)
	body.set_collision_layer_value(DAMAGEABLE_LAYER, true)
	body.collision_mask = 0
	body.add_to_group(ProfilerGroups.VEGETATION)
	body.set_meta(SceneAssetRegistry.HARVEST_KIND_META, SceneAssetRegistry.HARVEST_WOOD)
	body.set_meta(_FELLED_META, true)
	var hp: int = maxi(8, 5 * wood)
	body.set_meta(_MAXHP_META, hp)
	body.set_meta(_HP_META, hp)
	body.set_meta(_SEG_YIELD_META, wood)
	# Collider: a cylinder matching the stump's girth + height (base radius, the wider end).
	var radii: Vector2 = PalmMeshBuilder.stump_radii(r_scale)
	var shape: CollisionShape3D = CollisionShape3D.new()
	var cyl: CylinderShape3D = CylinderShape3D.new()
	cyl.radius = maxf(radii.x, 0.2)
	cyl.height = PalmMeshBuilder.STUMP_HEIGHT
	shape.shape = cyl
	shape.position.y = PalmMeshBuilder.STUMP_HEIGHT * 0.5   # mesh origin is at the base; centre the collider
	body.add_child(shape)
	# Visual: the flared stump mesh in the shared (fern-tinted) trunk material.
	var mi: MeshInstance3D = MeshInstance3D.new()
	mi.mesh = PalmMeshBuilder.build_stump_mesh(r_scale)
	mi.material_override = PalmMeshBuilder.trunk_material()
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	body.add_child(mi)
	parent.add_child(body)
	# Seat the base on the terrain under it (sunk a touch so the flare tucks into the ground, not floating).
	var y: float = base_pos.y
	var terrain: Node = _terrain()
	if terrain != null and terrain.has_method("get_height_at"):
		y = float(terrain.call("get_height_at", base_pos.x, base_pos.z))
	body.global_position = Vector3(base_pos.x, y - 0.15, base_pos.z)
	WorldBuilder.apply_distance_culling(body, VideoSettings.cull_range(), WorldBuilder.VEG_VISIBILITY_MARGIN)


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
