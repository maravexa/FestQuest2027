## RoadNetwork — the deterministic per-region road graph and dungeon portals of the
## infinite overworld.
##
## The world is divided into REGION_SIZE squares. Each region gets one hash-jittered
## waypoint; a region's waypoint connects to its east and south neighbours' waypoints
## with a hash probability, producing a sparse wandering road web that reaches every
## explored direction. Roughly a third of regions also carry a dungeon portal near
## their waypoint, targeting that region's own dungeon mini-map.
##
## Everything is a pure function of (seed, region coords) via an integer hash — no
## state, so any chunk can evaluate any region and chunk borders agree. path_mask_at
## mirrors the finite map's path mask semantics (0–1 with a smooth falloff): the chunk
## ground paint darkens it and the scatter (vegetation AND ores/gems) skips it —
## minerals spawn anywhere in a zone EXCEPT the paths.
class_name RoadNetwork

const REGION_SIZE: float = 512.0
## How far a waypoint strays from its region centre (fraction of REGION_SIZE).
const WAYPOINT_JITTER: float = 0.3
## Half-width of a road corridor (world units) and its smooth falloff edge.
const PATH_HALF_WIDTH: float = 14.0
## Chance a region connects to each of its east / south neighbours.
const LINK_CHANCE: float = 0.75
## Chance a region carries a dungeon portal, and the keep-out around the spawn.
const PORTAL_CHANCE: float = 0.35
const PORTAL_MIN_FROM_ORIGIN: float = 200.0
## How far the portal stands from its region's waypoint (off the road itself).
const PORTAL_OFFSET: float = 36.0

## Chance a region carries a biome structure, and the keep-out around the spawn. A structure sits
## AT the region's road waypoint, so the road web that links waypoints already runs between
## structures — the roads ARE the paths between the structures (ChunkManager reads this).
const STRUCTURE_CHANCE: float = 0.5
const STRUCTURE_MIN_FROM_ORIGIN: float = 140.0

const _SALT_WAYPOINT_X: int = 11
const _SALT_WAYPOINT_Z: int = 12
const _SALT_LINK_EAST: int = 13
const _SALT_LINK_SOUTH: int = 14
const _SALT_PORTAL: int = 15
const _SALT_PORTAL_ANGLE: int = 16
const _SALT_STRUCTURE: int = 17
const _SALT_STRUCTURE_PICK: int = 18
const _SALT_STRUCTURE_ANGLE: int = 19


## Deterministic 0–1 hash of (seed, region, salt) — the whole network derives from it.
static func _hash01(seed_value: int, rx: int, rz: int, salt: int) -> float:
	var h: int = seed_value
	h = (h * 73856093) ^ (rx * 19349663) ^ (rz * 83492791) ^ (salt * 65537)
	h = (h ^ (h >> 13)) * 1274126177
	h = h ^ (h >> 16)
	return float(posmod(h, 1000003)) / 1000003.0


## Region coordinates owning world position (x, z).
static func region_of(x: float, z: float) -> Vector2i:
	return Vector2i(int(floor(x / REGION_SIZE)), int(floor(z / REGION_SIZE)))


## The region's road waypoint in world XZ.
static func waypoint(seed_value: int, rx: int, rz: int) -> Vector2:
	var jx: float = (_hash01(seed_value, rx, rz, _SALT_WAYPOINT_X) * 2.0 - 1.0) * REGION_SIZE * WAYPOINT_JITTER
	var jz: float = (_hash01(seed_value, rx, rz, _SALT_WAYPOINT_Z) * 2.0 - 1.0) * REGION_SIZE * WAYPOINT_JITTER
	return Vector2((float(rx) + 0.5) * REGION_SIZE + jx, (float(rz) + 0.5) * REGION_SIZE + jz)


## The road segments a region OWNS (its east / south links), as [Vector2, Vector2]
## pairs. Each undirected link is owned by exactly one region, so gathering a 3×3
## region neighbourhood never double-counts.
static func segments_of(seed_value: int, rx: int, rz: int) -> Array:
	var segs: Array = []
	var from: Vector2 = waypoint(seed_value, rx, rz)
	if _hash01(seed_value, rx, rz, _SALT_LINK_EAST) < LINK_CHANCE:
		segs.append([from, waypoint(seed_value, rx + 1, rz)])
	if _hash01(seed_value, rx, rz, _SALT_LINK_SOUTH) < LINK_CHANCE:
		segs.append([from, waypoint(seed_value, rx, rz + 1)])
	return segs


## Road coverage 0–1 at world (x, z): 1 on the road centreline, smooth-stepping to 0
## at PATH_HALF_WIDTH. Scans the 3×3 region neighbourhood (plus the north/west owners
## whose links reach in), which covers every segment that can pass nearby.
static func path_mask_at(seed_value: int, x: float, z: float) -> float:
	# The island map has no region road network — its only "roads" are placed structures. Returning 0
	# here keeps the chunk terrain un-leveled, un-tinted, and the scatter unrestricted by phantom roads.
	if BiomeMap.is_island_mode():
		return 0.0
	var region: Vector2i = region_of(x, z)
	var p: Vector2 = Vector2(x, z)
	var best_sq: float = PATH_HALF_WIDTH * PATH_HALF_WIDTH
	var found: bool = false
	for dz in range(-1, 2):
		for dx in range(-1, 2):
			for seg: Array in segments_of(seed_value, region.x + dx, region.y + dz):
				var d_sq: float = _dist_sq_to_segment(p, seg[0], seg[1])
				if d_sq < best_sq:
					best_sq = d_sq
					found = true
	if not found:
		return 0.0
	var t: float = clampf(1.0 - sqrt(best_sq) / PATH_HALF_WIDTH, 0.0, 1.0)
	return t * t * (3.0 - 2.0 * t)


static func _dist_sq_to_segment(p: Vector2, a: Vector2, b: Vector2) -> float:
	var ab: Vector2 = b - a
	var len_sq: float = ab.length_squared()
	if len_sq <= 0.0001:
		return p.distance_squared_to(a)
	var t: float = clampf((p - a).dot(ab) / len_sq, 0.0, 1.0)
	return p.distance_squared_to(a + ab * t)


## The region's dungeon portal position in world XZ, or Vector2.INF when the region
## carries none (failed the chance roll, or too close to the spawn at the origin).
static func portal_in_region(seed_value: int, rx: int, rz: int) -> Vector2:
	if _hash01(seed_value, rx, rz, _SALT_PORTAL) >= PORTAL_CHANCE:
		return Vector2.INF
	var angle: float = _hash01(seed_value, rx, rz, _SALT_PORTAL_ANGLE) * TAU
	var pos: Vector2 = waypoint(seed_value, rx, rz) + Vector2(cos(angle), sin(angle)) * PORTAL_OFFSET
	if pos.length() < PORTAL_MIN_FROM_ORIGIN:
		return Vector2.INF
	return pos


## The region's structure position in world XZ (its road waypoint, so it lands on the road web),
## or Vector2.INF when the region carries none (failed the chance roll, or too close to spawn).
static func structure_in_region(seed_value: int, rx: int, rz: int) -> Vector2:
	if _hash01(seed_value, rx, rz, _SALT_STRUCTURE) >= STRUCTURE_CHANCE:
		return Vector2.INF
	var pos: Vector2 = waypoint(seed_value, rx, rz)
	if pos.length() < STRUCTURE_MIN_FROM_ORIGIN:
		return Vector2.INF
	return pos


## A deterministic 0–1 value used to pick WHICH structure (from the biome's structure table) the
## region's structure is, weighted by the entries' weights.
static func structure_pick01(seed_value: int, rx: int, rz: int) -> float:
	return _hash01(seed_value, rx, rz, _SALT_STRUCTURE_PICK)


## A deterministic facing (radians) for the region's structure.
static func structure_angle(seed_value: int, rx: int, rz: int) -> float:
	return _hash01(seed_value, rx, rz, _SALT_STRUCTURE_ANGLE) * TAU


## A stable non-negative dungeon index for the region — the portal's dungeon id is
## idungeon_<seed>_<this>, so every region resolves its own unique mini-map.
static func portal_dungeon_index(rx: int, rz: int) -> int:
	# Cantor pairing of the zigzag-folded coordinates: unique and non-negative.
	# n(n+1) is always even, so the shift is an exact halving.
	var ux: int = rx * 2 if rx >= 0 else -rx * 2 - 1
	var uz: int = rz * 2 if rz >= 0 else -rz * 2 - 1
	return (((ux + uz) * (ux + uz + 1)) >> 1) + uz
