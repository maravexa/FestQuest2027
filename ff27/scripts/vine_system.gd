## VineSystem — grows wild vines ON the scattered vegetation rather than from the
## ground. A vine needs a host: any layer 0–2 plant (tall tree / fruit tree / bush) that
## has reached level 3, with a boosted chance once the host is fully grown. A sprouted
## vine immediately strings a LINK to the nearest other eligible plant within reach;
## each link levels 1→10 on the growth clock, growing more grapes per level (the [E]
## harvest yield IS the level — see VineLink).
##
## Lifecycle:
##   • build_initial_links() — called by WorldBuilder after the succession scatter
##     spawns — fast-forwards the vines the same way the plants were fast-forwarded:
##     a deterministic seeded pass over the eligible hosts creates links at varied
##     levels, so the world starts with established vines in its oldest thickets.
##   • on_growth_event() — called by VegetationGrowth twice per day cycle — levels
##     links up (coin flip, like plant growth), re-stretches links whose hosts rescaled,
##     sprouts new links on eligible hosts, and WITHERS any link whose host was
##     harvested or deleted (a vine cannot outlive what it grows on).
##
## Sprout chance and link reach come from each territory's zone-profile vines layer
## (ZoneProfiles.LAYER_VINES: density scales the chance, cluster shortens the reach).
## Links live under this node — NEVER under WorldBuilder, whose children carry
## positional build-order ids — and are never persisted: the initial pass regenerates
## deterministically, and runtime sprouts are ambience (same rule as plant offspring).
##
## Spawned by WorldBuilder beside itself (a sibling under the map root, like
## VegetationGrowth) and resolved by the &"vine_system" group.
class_name VineSystem
extends Node3D

const VINE_LINK_SCENE: PackedScene = preload("res://ff27/scenes/props/vine_link.tscn")

## A plant can host a vine from this growth level (1–10); fully grown hosts sprout at
## FULL_GROWN_SPROUT_MULT times the chance.
const HOST_MIN_UNITS: int = 3
const FULL_GROWN_SPROUT_MULT: float = 2.0
## Per-event sprout chance for an eligible host, scaled by the territory profile's
## vine-layer density.
const SPROUT_CHANCE: float = 0.05
## Per-event chance an existing link gains a level (mirrors plant GROWTH_CHANCE).
const LEVEL_UP_CHANCE: float = 0.5
const LINK_LEVEL_MAX: int = 10
## Link reach between hosts, lerped by the vine entry's cluster value (1.0 = short,
## tight links; 0.0 = long reaching ones).
const LINK_RADIUS_NEAR: float = 10.0
const LINK_RADIUS_FAR: float = 24.0
## Population caps: total live links, links created by the initial fast-forward, and
## new sprouts per growth event. Links count toward the scene's instance budget
## (≤ 12 meshes each), so keep these modest.
const MAX_LINKS: int = 80
const MAX_INITIAL_LINKS: int = 40
const MAX_NEW_LINKS_PER_EVENT: int = 3
## Seed for the deterministic initial pass (runtime sprouts are randomised).
const INITIAL_SEED: int = 4242

## The world whose plants host the vines. Set by WorldBuilder on spawn.
var world_builder: WorldBuilder = null

## Live links: {a: Node3D, b: Node3D, node: VineLink}. Level lives on the node.
var _links: Array[Dictionary] = []
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()


func _ready() -> void:
	add_to_group("vine_system")
	_rng.randomize()


## Clears every link and re-runs the deterministic initial pass over the current
## scatter. Called by WorldBuilder after the world builds and after every scatter
## regeneration (the old links pointed at freed plants).
func build_initial_links() -> void:
	for link: Dictionary in _links:
		var node: VineLink = link.node as VineLink
		if is_instance_valid(node):
			node.queue_free()
	_links.clear()
	if world_builder == null or not is_instance_valid(world_builder):
		return
	var seeded: RandomNumberGenerator = RandomNumberGenerator.new()
	seeded.seed = INITIAL_SEED
	var hosts: Array[Node3D] = _eligible_hosts()
	for host: Node3D in hosts:
		if _links.size() >= MAX_INITIAL_LINKS:
			break
		var entry: Dictionary = _vine_entry_at(host.global_position)
		if entry.is_empty():
			continue
		# The initial pass stands in for the ~100 fast-forwarded days, so the chance is
		# the accumulated one (capped well below 1 to keep vines a highlight, not a net).
		if seeded.randf() > clampf(float(entry.get("density", 0.3)) * 1.2, 0.0, 0.7):
			continue
		var partner: Node3D = _nearest_partner(host, hosts, _link_reach(entry))
		if partner == null or _already_linked(host, partner):
			continue
		_create_link(host, partner, 1 + (seeded.randi() % LINK_LEVEL_MAX))


## One tick of the growth clock (VegetationGrowth calls this at every growth event):
## wither orphaned links, level the survivors, keep them attached to (possibly rescaled)
## hosts, and roll new sprouts.
func on_growth_event() -> void:
	_validate_links()
	for link: Dictionary in _links:
		var node: VineLink = link.node as VineLink
		if node.level < LINK_LEVEL_MAX and _rng.randf() <= LEVEL_UP_CHANCE:
			node.set_level(node.level + 1)
		_stretch_link(link)
	if _links.size() >= MAX_LINKS:
		return
	var hosts: Array[Node3D] = _eligible_hosts()
	var created: int = 0
	for host: Node3D in hosts:
		if created >= MAX_NEW_LINKS_PER_EVENT or _links.size() >= MAX_LINKS:
			break
		var entry: Dictionary = _vine_entry_at(host.global_position)
		if entry.is_empty():
			continue
		var chance: float = SPROUT_CHANCE * float(entry.get("density", 0.3))
		if _host_units(host) >= SceneAssetRegistry.GROWTH_UNITS_MAX:
			chance *= FULL_GROWN_SPROUT_MULT
		if _rng.randf() > chance:
			continue
		var partner: Node3D = _nearest_partner(host, hosts, _link_reach(entry))
		if partner == null or _already_linked(host, partner):
			continue
		_create_link(host, partner, 1)
		created += 1


## Drops every link whose host was harvested, deleted or freed — vines die with what
## they grow on.
func _validate_links() -> void:
	var survivors: Array[Dictionary] = []
	for link: Dictionary in _links:
		var a: Node3D = link.a as Node3D
		var b: Node3D = link.b as Node3D
		var node: VineLink = link.node as VineLink
		if is_instance_valid(a) and a.is_inside_tree() \
				and is_instance_valid(b) and b.is_inside_tree() \
				and is_instance_valid(node):
			survivors.append(link)
		elif is_instance_valid(node):
			node.queue_free()
	_links = survivors


## Every scattered plant that can host a vine: vegetation layers 0–2 at HOST_MIN_UNITS+.
func _eligible_hosts() -> Array[Node3D]:
	var hosts: Array[Node3D] = []
	for child: Node in world_builder.get_children():
		if not (child is Node3D):
			continue
		var layer: int = int(child.get_meta(SceneAssetRegistry.VEG_LAYER_META, -1))
		if layer < ZoneProfiles.LAYER_TALL_TREES or layer > ZoneProfiles.LAYER_BUSHES:
			continue
		var node: Node3D = child as Node3D
		if _host_units(node) >= HOST_MIN_UNITS:
			hosts.append(node)
	return hosts


func _host_units(node: Node3D) -> int:
	return SceneAssetRegistry.growth_units_for(float(node.get_meta(SceneAssetRegistry.GROWTH_MULT_META, 0.0)))


## The vines-layer entry of the territory owning `pos` ({} when vines don't grow there).
func _vine_entry_at(pos: Vector3) -> Dictionary:
	var territory: int = ZoneData.territory_at(pos)
	if territory < 0:
		return {}
	var entries: Array = ZoneProfiles.layer_entries(territory, ZoneProfiles.LAYER_VINES)
	return entries[0] if not entries.is_empty() else {}


## How far this territory's vines reach for a partner (cluster 1.0 = short links).
func _link_reach(entry: Dictionary) -> float:
	return lerpf(LINK_RADIUS_FAR, LINK_RADIUS_NEAR, clampf(float(entry.get("cluster", 0.5)), 0.0, 1.0))


## The nearest other eligible plant within `radius` of `host`, or null.
func _nearest_partner(host: Node3D, hosts: Array[Node3D], radius: float) -> Node3D:
	var best: Node3D = null
	var best_dist_sq: float = radius * radius
	for other: Node3D in hosts:
		if other == host:
			continue
		var dist_sq: float = host.global_position.distance_squared_to(other.global_position)
		if dist_sq < best_dist_sq:
			best_dist_sq = dist_sq
			best = other
	return best


func _already_linked(a: Node3D, b: Node3D) -> bool:
	for link: Dictionary in _links:
		if (link.a == a and link.b == b) or (link.a == b and link.b == a):
			return true
	return false


func _create_link(a: Node3D, b: Node3D, level: int) -> void:
	var node: VineLink = VINE_LINK_SCENE.instantiate() as VineLink
	if node == null:
		return
	# The biome owning the link's midpoint decides which grape variety it bears.
	node.grape_item = BiomeData.grape_item(
		ZoneData.territory_at((a.global_position + b.global_position) * 0.5))
	add_child(node)
	node.set_level(level)
	WorldBuilder.apply_distance_culling(node, WorldBuilder.VEG_VISIBILITY_RANGE, WorldBuilder.VEG_VISIBILITY_MARGIN)
	node.add_to_group(ProfilerGroups.VEGETATION)
	var link: Dictionary = {"a": a, "b": b, "node": node}
	_links.append(link)
	_stretch_link(link)


## (Re)stretches a link between its hosts' anchor points — a little over half way up
## each host's visual bounds, so the vine hangs in the foliage rather than at the roots.
func _stretch_link(link: Dictionary) -> void:
	var node: VineLink = link.node as VineLink
	if not is_instance_valid(node):
		return
	node.set_endpoints(_anchor_point(link.a as Node3D), _anchor_point(link.b as Node3D))


func _anchor_point(host: Node3D) -> Vector3:
	var height: float = world_builder.visual_bounds(host).size.y * host.scale.y
	return host.global_position + Vector3(0.0, maxf(0.6, height * 0.55), 0.0)
