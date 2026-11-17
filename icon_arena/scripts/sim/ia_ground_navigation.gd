## Bounded starter-map ground routing. Static clearance grid, no baking or per-frame rebuild.
extends RefCounted
const CELL := 2.0
const CLEARANCE := 0.9
var grid := AStarGrid2D.new()
var _paths: Dictionary = {}

func build(map: IAMapDef, apothem: float, extra: Array[Rect2]) -> void:
	var half := ceili(apothem/CELL)
	grid.region = Rect2i(-half,-half,half*2+1,half*2+1)
	grid.cell_size = Vector2.ONE*CELL
	grid.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES
	grid.default_compute_heuristic = AStarGrid2D.HEURISTIC_OCTILE
	grid.default_estimate_heuristic = AStarGrid2D.HEURISTIC_OCTILE
	grid.update()
	var blockers: Array[Rect2] = extra.duplicate()
	for obstacle: Dictionary in map.obstacles:
		var pos: Vector3 = obstacle.pos; var extent: Vector3 = obstacle.size
		blockers.append(Rect2(Vector2(pos.x,pos.z)-Vector2(extent.x,extent.z)*0.5,Vector2(extent.x,extent.z)))
	for x: int in range(-half,half+1):
		for y: int in range(-half,half+1):
			var point := Vector2(x,y)*CELL
			var blocked: bool = not preload("res://icon_arena/scripts/render/ia_coliseum.gd").inside(Vector3(point.x,0,point.y),apothem,CLEARANCE)
			for rect: Rect2 in blockers:
				if rect.grow(CLEARANCE).has_point(point): blocked = true; break
			grid.set_point_solid(Vector2i(x,y),blocked)

func nearest_open(position: Vector3) -> Vector2i:
	var cell := Vector2i(roundi(position.x/CELL),roundi(position.z/CELL))
	var best := Vector2i.ZERO
	var distance := INF
	for x: int in range(grid.region.position.x,grid.region.end.x):
		for y: int in range(grid.region.position.y,grid.region.end.y):
			var id := Vector2i(x,y)
			if grid.is_point_solid(id): continue
			var candidate := Vector2(id-cell).length_squared()
			if candidate < distance: distance = candidate; best = id
	return best

func route(from: Vector3, to: Vector3) -> PackedVector2Array:
	return grid.get_point_path(nearest_open(from),nearest_open(to),true)

func direction_for(pawn: IAPawn, target: Vector3, delta: float) -> Vector3:
	var record: Dictionary = _paths.get(pawn,{"ttl":0.0,"goal":Vector3.INF,"points":PackedVector2Array(),"index":0})
	record.ttl -= delta
	if record.ttl <= 0 or (record.goal as Vector3).distance_squared_to(target)>9.0:
		record.points = route(pawn.position,target)
		record.index = 0
		record.goal = target
		record.ttl = 0.45
	var points: PackedVector2Array = record.points
	var planar := Vector2(pawn.position.x,pawn.position.z)
	while record.index < points.size() and planar.distance_to(points[record.index])<0.4: record.index += 1
	_paths[pawn] = record
	if record.index >= points.size(): return Vector3.ZERO
	var direction := points[record.index]-planar
	return Vector3(direction.x,0,direction.y).normalized()

func forget(pawn: IAPawn) -> void:
	_paths.erase(pawn)
