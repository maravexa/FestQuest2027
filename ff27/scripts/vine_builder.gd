## VineBuilder — the shared topology for the creeping vine strands the two overworld maps
## grow (the finite map's live VineSystem and the infinite map's ChunkManager). It turns an
## ordered list of host anchor points into a CHAIN of short, drooping SEGMENTS — the
## "creeping" look — and decides which of those segments bear grapes (only a fraction do).
## The callers own host SELECTION (which plants chain together); VineLink owns the GEOMETRY
## (it draws the path); this owns the strand SHAPE, in one place so both maps agree.
##
## Two rules live here so neither map can break them:
##   • A strand is never a single lonely segment — build_path() always yields ≥ 2 segments
##     (a lone short hop is split at its sagging midpoint).
##   • Only GRAPE_SEGMENT_FRACTION of the connected segments bear grapes — bearing_flags()
##     marks them, spread evenly so clusters don't clump at one end.
class_name VineBuilder
extends RefCounted

## A creeping segment targets roughly this length; a hop longer than it is subdivided into
## several drooping pieces so a long span reads as creeping vine, not one taut pole.
const SEGMENT_TARGET_LEN: float = 6.0
## Cap on the segments produced from one host-to-host hop (bounds a long reach).
const MAX_HOP_SEGMENTS: int = 3
## A nearest-neighbour chain visits at most this many hosts — the callers walk the chain,
## but the cap lives here so a strand's segment budget is bounded the same way on both maps.
const MAX_CHAIN_HOSTS: int = 4
## A strand always creeps as at least this many segments (the "vines are never alone" rule).
const MIN_STRAND_SEGMENTS: int = 2
## Only this fraction of a strand's connected segments actually bear grapes; the rest creep
## bare. Always rounds up to ≥ 1 so every strand is still a harvestable grape vine.
const GRAPE_SEGMENT_FRACTION: float = 0.34
## How far an interior waypoint droops below the straight chord (the vine sag), and a little
## organic sideways wander, both in world units.
const SAG: float = 1.4
const WANDER: float = 0.6


## The creeping waypoint path through `anchors` (≥ 2 world-space host points, in chain order).
## Each hop is split into 1..MAX_HOP_SEGMENTS pieces by its HORIZONTAL length — horizontal so a
## host growing TALLER re-droops the vine without changing its segment count — and the interior
## waypoints sag below the chord and wander a touch sideways for an organic hang. `rng` is
## seeded by the caller per strand, so re-running this on the same strand (when its hosts
## rescale) reproduces the same wander. Always returns ≥ MIN_STRAND_SEGMENTS segments
## (path.size() ≥ MIN_STRAND_SEGMENTS + 1), or an empty path for fewer than two anchors.
static func build_path(anchors: PackedVector3Array, rng: RandomNumberGenerator) -> PackedVector3Array:
	var path: PackedVector3Array = PackedVector3Array()
	if anchors.size() < 2:
		return path
	path.push_back(anchors[0])
	for h: int in range(anchors.size() - 1):
		var a: Vector3 = anchors[h]
		var b: Vector3 = anchors[h + 1]
		var horiz: float = Vector2(b.x - a.x, b.z - a.z).length()
		var segs: int = clampi(int(ceil(horiz / SEGMENT_TARGET_LEN)), 1, MAX_HOP_SEGMENTS)
		# Horizontal perpendicular to the hop, for the sideways wander.
		var side: Vector3 = Vector3(b.z - a.z, 0.0, a.x - b.x)
		if side.length() > 0.001:
			side = side.normalized()
		else:
			side = Vector3.ZERO
		for s: int in range(1, segs + 1):
			var t: float = float(s) / float(segs)
			var p: Vector3 = a.lerp(b, t)
			if s < segs:
				# Interior waypoint only: droop below the chord and wander a little sideways.
				p += Vector3.DOWN * (SAG * sin(PI * t)) + side * (rng.randf_range(-1.0, 1.0) * WANDER)
			path.push_back(p)
	# A lone, un-subdivided hop would be a single segment — split it at its sagging midpoint so
	# a vine is never alone (MIN_STRAND_SEGMENTS).
	if path.size() == 2:
		var a0: Vector3 = path[0]
		var b0: Vector3 = path[1]
		path = PackedVector3Array([a0, a0.lerp(b0, 0.5) + Vector3.DOWN * SAG, b0])
	return path


## Which of a strand's `seg_count` connected segments bear grapes: about GRAPE_SEGMENT_FRACTION
## of them (always ≥ 1, so every strand is a harvestable grape vine), spread evenly along the
## strand rather than clumped at one end. Deterministic in `seg_count` alone, so a strand keeps
## its grapes on the same segments when it re-stretches onto regrown hosts. Returned as a flag
## per segment (1 = bears grapes, 0 = bare creeping vine).
static func bearing_flags(seg_count: int) -> PackedInt32Array:
	var flags: PackedInt32Array = PackedInt32Array()
	if seg_count <= 0:
		return flags
	flags.resize(seg_count)
	var bearers: int = mini(maxi(1, int(round(float(seg_count) * GRAPE_SEGMENT_FRACTION))), seg_count)
	# Even spacing: drop a bearer near the centre of each of `bearers` equal slots, walking to
	# the next free index on a rounding collision (there is always a free one, bearers ≤ count).
	var step: float = float(seg_count) / float(bearers)
	for k: int in range(bearers):
		var idx: int = clampi(int(floor(step * (float(k) + 0.5))), 0, seg_count - 1)
		while flags[idx] == 1:
			idx = (idx + 1) % seg_count
		flags[idx] = 1
	return flags
