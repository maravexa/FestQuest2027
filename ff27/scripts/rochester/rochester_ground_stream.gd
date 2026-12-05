## Bounded Rochester-specific adapter for the shared JobSystem STREAMING lane.
## Keeps only CPU payloads. Scene attachment, physics and visual readiness stay at the map.
extends RefCounted

const LOOKAHEAD_M := 220.0 # same predictive horizon as procedural ChunkManager
const MOTION_M_S := 0.5
const MAX_INFLIGHT := 8
const TILE_M := 256.0

var _wanted: Dictionary = {}
var _pending: Dictionary = {}
var _ready_chunks: Dictionary = {}
var _cooker: RefCounted
var _interest := Interest.new()


## Small owner-specific cancellation token. Avoid cancelling the global lane,
## which also carries resource and map jobs belonging to other subsystems.
class Interest:
	extends RefCounted
	var _lock := Mutex.new()
	var _tiles: Dictionary = {}

	func replace(tiles: Dictionary) -> void:
		var snapshot := tiles.duplicate()
		snapshot.make_read_only()
		_lock.lock()
		_tiles=snapshot
		_lock.unlock()

	func has(tile: Vector2i) -> bool:
		_lock.lock()
		var interested := _tiles.has(tile)
		_lock.unlock()
		return interested


func _init(cooker: RefCounted) -> void:
	_cooker=cooker


## Prioritize the center and the driving-safe ring before speculative work.
## Within an equal ring, heading wins, with stable ordering for exact ties.
static func sort_key(tile: Vector2i, center: Vector2i, point: Vector2, velocity: Vector2) -> float:
	if tile==center:
		return 0.0
	var focus := point
	if velocity.length_squared()>MOTION_M_S*MOTION_M_S:
		focus+=velocity.normalized()*LOOKAHEAD_M
	else:
		# At boot the old nearest-first 3x3 safety ring is unchanged.
		focus=(Vector2(center)+Vector2.ONE*0.5)*TILE_M
	var delta := (tile-center).abs()
	var safety := 1.0 if maxi(delta.x,delta.y)<=1 else 2.0
	return safety*10000000.0+((Vector2(tile)+Vector2.ONE*0.5)*TILE_M).distance_squared_to(focus)


func set_interest(tiles: Array[Vector2i]) -> void:
	_wanted.clear()
	for tile: Vector2i in tiles:
		_wanted[tile]=true
	_interest.replace(_wanted)
	for tile: Vector2i in _ready_chunks.keys():
		if not _wanted.has(tile):
			_ready_chunks.erase(tile)


func fill(tiles: Array[Vector2i], divisions_for: Callable, center: Vector2i, point: Vector2, velocity: Vector2) -> void:
	for tile: Vector2i in tiles:
		if _ready_chunks.size()+_pending.size()>=MAX_INFLIGHT:
			return
		request(tile,int(divisions_for.call(tile)),sort_key(tile,center,point,velocity))


func request(tile: Vector2i, divisions: int, priority: float, urgent := false) -> bool:
	if _ready_chunks.has(tile) or _pending.has(tile):
		return true
	if not _wanted.has(tile):
		return false
	if _ready_chunks.size()+_pending.size()>=MAX_INFLIGHT:
		if not urgent or _ready_chunks.is_empty():
			return false
		# Reversing or crossing an edge can change the highest priority while
		# all cache slots are full. Yield one speculative result to forward progress.
		_ready_chunks.erase(_ready_chunks.keys().back())
	# The closure keeps immutable inputs alive even if the map is replaced; the
	# weak done callable then belongs to the adapter instance that requested it.
	var source := _cooker
	var token := _interest
	var compute := func() -> Dictionary: return source.compute(tile,divisions,token.has.bind(tile))
	if not JobSystem.try_submit_streaming(compute,_receive.bind(tile),priority):
		return false
	_pending[tile]=true
	return true


func take(tile: Vector2i) -> Dictionary:
	var data: Dictionary = _ready_chunks.get(tile,{})
	_ready_chunks.erase(tile)
	_wanted.erase(tile)
	return data


func _receive(result: Variant, tile: Vector2i) -> void:
	_pending.erase(tile)
	if _wanted.has(tile) and result is Dictionary and not result.is_empty():
		_ready_chunks[tile]=result


func has_ready(tile: Vector2i) -> bool:
	return _ready_chunks.has(tile)


func outstanding() -> int:
	return _pending.size()+_ready_chunks.size()
