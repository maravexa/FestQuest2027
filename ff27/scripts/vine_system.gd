## VineSystem — grows wild vines ON the scattered vegetation rather than from the ground. A vine
## STRAND starts on an eligible host (any layer 0–2 plant — tall tree / fruit tree / bush — at
## growth level HOST_MIN_UNITS+) and CREEPS through a nearest-neighbour CHAIN of nearby hosts,
## drawn as many short drooping segments (VineBuilder shapes the path; VineLink renders it). Only
## a fraction of those connected segments bear grapes; the rest creep bare. A strand is never a
## lone segment — VineBuilder guarantees at least two.
##
## Why strands and not single links: the closer and taller the surrounding hosts, the more vine
## there should be. A start roll is scaled by the nearest partner's PROXIMITY and the host's
## growth HEIGHT (on top of the profile's vine density), and a successful start then walks a chain
## through the thicket — so a dense stand of tall trees grows long, lush strands while a lone pair
## grows a short two-segment one.
##
## Lifecycle:
##   • build_initial_links() — called by WorldBuilder after the succession scatter spawns —
##     fast-forwards the vines the way the plants were fast-forwarded: a deterministic seeded pass
##     over the eligible hosts grows established strands at varied levels, so the world starts with
##     vines in its oldest thickets.
##   • on_growth_event() — called by VegetationGrowth twice per day cycle — levels strands up
##     (coin flip, like plant growth), re-stretches them onto their (possibly regrown) hosts,
##     sprouts new strands on eligible unclaimed hosts, and WITHERS any strand that lost a host to
##     harvest or deletion (a vine cannot outlive what it grows on).
##
## Reach and density come from each territory's zone-profile vines layer (ZoneProfiles.LAYER_VINES:
## density scales the start chance, cluster shortens the reach). Strands live under THIS node —
## never under WorldBuilder, whose children carry positional build-order ids — and are never
## persisted: the initial pass regenerates deterministically, and runtime sprouts are ambience
## (same rule as plant offspring). Each strand is one VineLink: two MultiMesh draw calls when
## visible, distance-culled at VEG range, so a thicket full of creeping vine stays cheap.
##
## Spawned by WorldBuilder beside itself (a sibling under the map root, like VegetationGrowth) and
## resolved by the &"vine_system" group.
class_name VineSystem
extends Node3D

const VINE_LINK_SCENE: PackedScene = preload("res://ff27/scenes/props/vine_link.tscn")

## A plant can host a vine from this growth level (1–10).
const HOST_MIN_UNITS: int = 3
## A strand's level climbs 1→10 on the growth clock (more grapes, bigger harvest).
const LEVEL_UP_CHANCE: float = 0.5
const LINK_LEVEL_MAX: int = 10

## Strand-start chance = base · density · proximity-factor · height-factor. The proximity and
## height factors ramp from their floor (sparse / short hosts) up to 1.0 (touching / fully grown),
## so the closer and taller the hosts, the more vines. The initial pass uses INITIAL_BASE (it
## stands in for ~100 fast-forwarded days, hence well above 1 before the factors and the cap);
## runtime sprouts use the small SPROUT_BASE.
const INITIAL_BASE: float = 1.7
const INITIAL_CAP: float = 0.85
const SPROUT_BASE: float = 0.06
const PROX_FLOOR: float = 0.45
const HEIGHT_FLOOR: float = 0.45

## Chain reach between hosts, lerped by the vine entry's cluster value (1.0 = short, tight chains;
## 0.0 = long reaching ones).
const LINK_RADIUS_NEAR: float = 10.0
const LINK_RADIUS_FAR: float = 24.0

## Population caps, counted in STRANDS now (each is one VineLink rendering a whole creeping span,
## far cheaper than the old one-cylinder-per-link). Total live, initial fast-forward, per event.
const MAX_STRANDS: int = 130
const MAX_INITIAL_STRANDS: int = 90
const MAX_NEW_STRANDS_PER_EVENT: int = 4
## Seed for the deterministic initial pass (runtime sprouts are randomised).
const INITIAL_SEED: int = 4242

## The world whose plants host the vines. Set by WorldBuilder on spawn.
var world_builder: WorldBuilder = null

## Live strands: {hosts: Array[Node3D], seed: int, node: VineLink}. Level lives on the node; the
## seed reproduces the strand's exact creeping shape when it re-stretches.
var _strands: Array[Dictionary] = []
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()


func _ready() -> void:
	add_to_group("vine_system")
	_rng.randomize()


## Clears every strand and re-runs the deterministic initial pass over the current scatter. Called
## by WorldBuilder after the world builds and after every scatter regeneration (the old strands
## pointed at freed plants).
func build_initial_links() -> void:
	for strand: Dictionary in _strands:
		var node: VineLink = strand.node as VineLink
		if is_instance_valid(node):
			node.queue_free()
	_strands.clear()
	if world_builder == null or not is_instance_valid(world_builder):
		return
	var seeded: RandomNumberGenerator = RandomNumberGenerator.new()
	seeded.seed = INITIAL_SEED
	var hosts: Array[Node3D] = _eligible_hosts()
	var used: Dictionary = {}
	for host: Node3D in hosts:
		if _strands.size() >= MAX_INITIAL_STRANDS:
			break
		if used.has(host):
			continue
		var entry: Dictionary = _vine_entry_at(host.global_position)
		if entry.is_empty():
			continue
		var reach: float = _link_reach(entry)
		if seeded.randf() > _start_chance(host, hosts, used, reach, entry, INITIAL_BASE, INITIAL_CAP):
			continue
		var chain: Array[Node3D] = _walk_chain(host, hosts, used, reach)
		if chain.size() < 2:
			continue
		for h: Node3D in chain:
			used[h] = true
		_create_strand(chain, int(seeded.randi()), 1 + (seeded.randi() % LINK_LEVEL_MAX))


## One tick of the growth clock (VegetationGrowth calls this at every growth event): wither
## strands that lost a host, level the survivors and re-stretch them onto their (possibly regrown)
## hosts, then roll new strands on eligible unclaimed hosts.
func on_growth_event() -> void:
	_validate_strands()
	for strand: Dictionary in _strands:
		var node: VineLink = strand.node as VineLink
		if node.level < LINK_LEVEL_MAX and _rng.randf() <= LEVEL_UP_CHANCE:
			node.set_level(node.level + 1)
		_restretch(strand)
	if _strands.size() >= MAX_STRANDS:
		return
	var hosts: Array[Node3D] = _eligible_hosts()
	var used: Dictionary = _claimed_hosts()
	var created: int = 0
	for host: Node3D in hosts:
		if created >= MAX_NEW_STRANDS_PER_EVENT or _strands.size() >= MAX_STRANDS:
			break
		if used.has(host):
			continue
		var entry: Dictionary = _vine_entry_at(host.global_position)
		if entry.is_empty():
			continue
		var reach: float = _link_reach(entry)
		if _rng.randf() > _start_chance(host, hosts, used, reach, entry, SPROUT_BASE, 1.0):
			continue
		var chain: Array[Node3D] = _walk_chain(host, hosts, used, reach)
		if chain.size() < 2:
			continue
		for h: Node3D in chain:
			used[h] = true
		_create_strand(chain, int(_rng.randi()), 1)
		created += 1


## Drops every strand that lost a host to harvest, deletion or freeing — vines die with what they
## grow on. (Withers the whole strand, the same all-or-nothing rule the single links used.)
func _validate_strands() -> void:
	var survivors: Array[Dictionary] = []
	for strand: Dictionary in _strands:
		var node: VineLink = strand.node as VineLink
		var ok: bool = is_instance_valid(node)
		if ok:
			var hosts_list: Array[Node3D] = strand.hosts
			for h: Node3D in hosts_list:
				if not (is_instance_valid(h) and h.is_inside_tree()):
					ok = false
					break
		if ok:
			survivors.append(strand)
		elif is_instance_valid(node):
			node.queue_free()
	_strands = survivors


## The set of hosts already woven into a strand, so a new sprout never reuses one.
func _claimed_hosts() -> Dictionary:
	var used: Dictionary = {}
	for strand: Dictionary in _strands:
		var hosts_list: Array[Node3D] = strand.hosts
		for h: Node3D in hosts_list:
			used[h] = true
	return used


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


## How far this territory's vines reach for the next host (cluster 1.0 = short links).
func _link_reach(entry: Dictionary) -> float:
	return lerpf(LINK_RADIUS_FAR, LINK_RADIUS_NEAR, clampf(float(entry.get("cluster", 0.5)), 0.0, 1.0))


## The chance this host starts a strand: the profile density scaled by how CLOSE its nearest free
## partner is and how TALL the host has grown, so closer + taller hosts host more vines. 0 when
## there is no partner in reach (nothing to creep to — a vine is never a lone segment).
func _start_chance(host: Node3D, hosts: Array[Node3D], used: Dictionary, reach: float, entry: Dictionary, base: float, cap: float) -> float:
	var partner: Node3D = _nearest_unused(host, hosts, used, reach)
	if partner == null:
		return 0.0
	var density: float = clampf(float(entry.get("density", 0.3)), 0.0, 1.0)
	var dist: float = host.global_position.distance_to(partner.global_position)
	var prox: float = clampf(1.0 - dist / reach, 0.0, 1.0)
	var height: float = clampf(float(_host_units(host)) / float(SceneAssetRegistry.GROWTH_UNITS_MAX), 0.0, 1.0)
	var chance: float = base * density \
		* (PROX_FLOOR + (1.0 - PROX_FLOOR) * prox) \
		* (HEIGHT_FLOOR + (1.0 - HEIGHT_FLOOR) * height)
	return clampf(chance, 0.0, cap)


## Walks a creeping chain of hosts from `start`: hop to the nearest not-yet-used host within
## `reach`, repeating until none remain or the chain hits VineBuilder.MAX_CHAIN_HOSTS. A denser,
## closer thicket naturally yields a longer chain (more segments). `used` is NOT mutated — the
## caller commits the chain's hosts only if it actually builds a strand.
func _walk_chain(start: Node3D, hosts: Array[Node3D], used: Dictionary, reach: float) -> Array[Node3D]:
	var chain: Array[Node3D] = [start]
	var local_used: Dictionary = used.duplicate()
	local_used[start] = true
	var current: Node3D = start
	while chain.size() < VineBuilder.MAX_CHAIN_HOSTS:
		var next: Node3D = _nearest_unused(current, hosts, local_used, reach)
		if next == null:
			break
		local_used[next] = true
		chain.append(next)
		current = next
	return chain


## The nearest host to `from` within `radius` that isn't in `used` (or null).
func _nearest_unused(from: Node3D, hosts: Array[Node3D], used: Dictionary, radius: float) -> Node3D:
	var best: Node3D = null
	var best_sq: float = radius * radius
	for other: Node3D in hosts:
		if other == from or used.has(other):
			continue
		var dist_sq: float = from.global_position.distance_squared_to(other.global_position)
		if dist_sq < best_sq:
			best_sq = dist_sq
			best = other
	return best


## Instantiates a VineLink for `chain`, shapes its creeping path from `strand_seed`, marks the
## grape-bearing segments and sets its level.
func _create_strand(chain: Array[Node3D], strand_seed: int, level: int) -> void:
	var node: VineLink = VINE_LINK_SCENE.instantiate() as VineLink
	if node == null:
		return
	# The biome owning the strand's midpoint decides which grape variety it bears.
	var mid_host: Node3D = chain[chain.size() / 2]
	node.grape_item = BiomeData.grape_item(ZoneData.territory_at(mid_host.global_position))
	add_child(node)
	var path: PackedVector3Array = _strand_path(chain, strand_seed)
	node.set_strand(path, VineBuilder.bearing_flags(path.size() - 1))
	node.set_level(level)
	WorldBuilder.apply_distance_culling(node, WorldBuilder.VEG_VISIBILITY_RANGE, WorldBuilder.VEG_VISIBILITY_MARGIN)
	node.add_to_group(ProfilerGroups.VEGETATION)
	_strands.append({"hosts": chain, "seed": strand_seed, "node": node})


## Re-shapes a strand onto its hosts' current anchor points (re-seated after the hosts rescale on
## growth), keeping its creeping shape (same seed) and its grapes on the same segments.
func _restretch(strand: Dictionary) -> void:
	var node: VineLink = strand.node as VineLink
	if not is_instance_valid(node):
		return
	var hosts_list: Array[Node3D] = strand.hosts
	var path: PackedVector3Array = _strand_path(hosts_list, int(strand.seed))
	node.set_strand(path, VineBuilder.bearing_flags(path.size() - 1))


## The creeping waypoint path through a host chain, seeded so it reproduces on re-stretch.
func _strand_path(chain: Array[Node3D], strand_seed: int) -> PackedVector3Array:
	var anchors: PackedVector3Array = PackedVector3Array()
	for host: Node3D in chain:
		anchors.push_back(_anchor_point(host))
	var seeded: RandomNumberGenerator = RandomNumberGenerator.new()
	seeded.seed = strand_seed
	return VineBuilder.build_path(anchors, seeded)


## A host's vine anchor — a little over half way up its visual bounds, so the vine hangs in the
## foliage rather than at the roots.
func _anchor_point(host: Node3D) -> Vector3:
	var height: float = world_builder.visual_bounds(host).size.y * host.scale.y
	return host.global_position + Vector3(0.0, maxf(0.6, height * 0.55), 0.0)
