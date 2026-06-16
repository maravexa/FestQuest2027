## TDPathTracer — traces a painted set of map cells into an ordered creep lane (entry → exit).
##
## The Map Editor paints the path as an unordered *set* of cells, but the engine needs an ordered
## chain (TDEnemy walks straight lines between consecutive path points). This is the pure graph
## algorithm that converts one to the other; it lives apart from the editor UI so it can be reasoned
## about — and unit-tested — on its own, and reused anywhere a cell-set needs ordering.
##
## Greedy walk: start from a degree-1 endpoint (the deterministic top-left one), then step to the
## first unvisited 4-neighbor each time. `warn` is set when the cells don't form a single simple
## lane (branches, disconnected pieces, or a closed loop with no clear ends) — the order is still
## returned best-effort so the editor can show it while flagging the problem.
class_name TDPathTracer

## Traces `cells` into an ordered lane. Returns { "ordered": Array[Vector2i], "warn": bool }.
static func trace(cells: Array[Vector2i]) -> Dictionary:
	if cells.size() <= 1:
		return {"ordered": cells.duplicate(), "warn": false}

	var in_set: Dictionary = {}
	for c: Vector2i in cells:
		in_set[c] = true

	# Degree of each cell within the path set (4-neighborhood); degree-1 cells are lane ends.
	var endpoints: Array[Vector2i] = []
	for c: Vector2i in cells:
		var deg: int = 0
		for n: Vector2i in _neighbors(c):
			if in_set.has(n):
				deg += 1
		if deg == 1:
			endpoints.append(c)

	var warn: bool = false
	var start: Vector2i
	if endpoints.is_empty():
		warn = true  # a loop (or tangle) — no clear ends
		start = _top_left(cells)
	else:
		start = _top_left(endpoints)

	# Greedy walk from the chosen start, always stepping to the first unvisited neighbor.
	var ordered: Array[Vector2i] = []
	var visited: Dictionary = {}
	var cur: Vector2i = start
	while true:
		ordered.append(cur)
		visited[cur] = true
		var next_found: bool = false
		var nxt: Vector2i = cur
		for n: Vector2i in _neighbors(cur):
			if in_set.has(n) and not visited.has(n):
				nxt = n
				next_found = true
				break
		if not next_found:
			break
		cur = nxt

	if ordered.size() != cells.size():
		warn = true  # branches / disconnected cells the walk couldn't reach
	return {"ordered": ordered, "warn": warn}


static func _neighbors(c: Vector2i) -> Array[Vector2i]:
	return [c + Vector2i(1, 0), c + Vector2i(-1, 0), c + Vector2i(0, 1), c + Vector2i(0, -1)]


## The top-left-most cell (smallest row, then column) — the deterministic lane entry.
static func _top_left(cells: Array[Vector2i]) -> Vector2i:
	var best: Vector2i = cells[0]
	for c: Vector2i in cells:
		if c.y < best.y or (c.y == best.y and c.x < best.x):
			best = c
	return best
