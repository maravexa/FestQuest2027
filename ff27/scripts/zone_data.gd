## ZoneData — static data for all 9 cells and 5 territories of the FF27 overworld.
## Pure static data with no scene dependencies; usable from anywhere in the project.
class_name ZoneData

enum Territory {
	PARKING_LOT,
	THE_CAPITOL,
	MURKWATER_MARSH,
	TRASHFIGHTER_HIGHLANDS,
	PINEFROST_MOUNTAIN
}

enum Guild {
	IMPERIAL_LEGION,
	MAGES_GUILD,
	TRASHFIGHTERS,
	GOURMET_GUILD,
	BARDS_COLLEGE,
	SHADOW_LEGION
}

## Cell definitions: cell_id -> { territory, elevation, grid_row, grid_col, guild_hq, display_name, color }
## Grid layout (Godot coords, +X east, -Z north):
##   Row 1 (south) = cells 1-3 → Z: -80 to -120
##   Row 2 (mid)   = cells 4-6 → Z: -40 to -80
##   Row 3 (north) = cells 7-9 → Z: 0 to -40
## grid_col 1=west, 2=center, 3=east (X: 0-40, 40-80, 80-120)
const CELLS: Dictionary = {
	1: {
		"territory": Territory.PINEFROST_MOUNTAIN,
		"elevation": 20.0,
		"grid_row": 1, "grid_col": 1,
		"guild_hq": Guild.MAGES_GUILD,
		"display_name": "Pinefrost Mountain",
		"color": Color(0.1, 0.2, 0.6)  # blue-ish
	},
	2: {
		"territory": Territory.THE_CAPITOL,
		"elevation": 14.0,
		"grid_row": 1, "grid_col": 2,
		"guild_hq": Guild.IMPERIAL_LEGION,
		"display_name": "The Capitol",
		"color": Color(0.6, 0.15, 0.15)  # red
	},
	3: {
		"territory": Territory.PARKING_LOT,
		"elevation": 8.0,
		"grid_row": 1, "grid_col": 3,
		"guild_hq": null,
		"display_name": "Parking Lot",
		"color": Color(0.35, 0.35, 0.32)  # gray
	},
	4: {
		"territory": Territory.TRASHFIGHTER_HIGHLANDS,
		"elevation": 16.0,
		"grid_row": 2, "grid_col": 1,
		"guild_hq": null,
		"display_name": "Trashfighter Highlands",
		"color": Color(0.15, 0.45, 0.1)  # green
	},
	5: {
		"territory": Territory.THE_CAPITOL,
		"elevation": 10.0,
		"grid_row": 2, "grid_col": 2,
		"guild_hq": Guild.GOURMET_GUILD,
		"display_name": "The Capitol",
		"color": Color(0.7, 0.3, 0.1)  # orange
	},
	6: {
		"territory": Territory.PARKING_LOT,
		"elevation": 8.0,
		"grid_row": 2, "grid_col": 3,
		"guild_hq": null,
		"display_name": "Parking Lot",
		"color": Color(0.35, 0.35, 0.32)  # gray
	},
	7: {
		"territory": Territory.TRASHFIGHTER_HIGHLANDS,
		"elevation": 12.0,
		"grid_row": 3, "grid_col": 1,
		"guild_hq": Guild.TRASHFIGHTERS,
		"display_name": "Trashfighter Highlands",
		"color": Color(0.15, 0.45, 0.1)  # green
	},
	8: {
		"territory": Territory.MURKWATER_MARSH,
		"elevation": 4.0,
		"grid_row": 3, "grid_col": 2,
		"guild_hq": Guild.BARDS_COLLEGE,
		"display_name": "Murkwater Marsh",
		"color": Color(0.3, 0.15, 0.5)  # purple
	},
	9: {
		"territory": Territory.MURKWATER_MARSH,
		"elevation": 0.0,
		"grid_row": 3, "grid_col": 3,
		"guild_hq": null,
		"display_name": "Murkwater Marsh",
		"color": Color(0.3, 0.15, 0.5)  # purple
	}
}

## Adjacency: each cell's reachable neighbors (excluding the 5↔4 blocked shortcut).
## The shortcut is added dynamically by ZoneManager when cell 4 is first visited.
const CONNECTIONS: Dictionary = {
	1: [2, 4],
	2: [1, 3, 5],
	3: [2, 6],
	4: [1, 7],    # 4↔5 shortcut NOT listed here — added dynamically on unlock
	5: [2, 8],    # 4↔5 shortcut NOT listed here — added dynamically on unlock
	6: [3],       # Only exit is driveway to cell 3. NO path to 5 or 9.
	7: [4, 8],
	8: [5, 7, 9],
	9: [8]
}

## Blocked shortcuts unlocked by progression.
const BLOCKED_SHORTCUTS: Dictionary = {
	5: {"to": 4, "unlock_when_visited": 4},
	4: {"to": 5, "unlock_when_visited": 4}
}

## Canonical unlock order for reference (not enforced yet).
const UNLOCK_ORDER: Array = [6, 3, 2, 5, 8, 9, 8, 7, 4, 1, 2]

const SPAWN_CELL: int = 6

const TERRITORY_NAMES: Dictionary = {
	Territory.PARKING_LOT: "Parking Lot",
	Territory.THE_CAPITOL: "The Capitol",
	Territory.MURKWATER_MARSH: "Murkwater Marsh",
	Territory.TRASHFIGHTER_HIGHLANDS: "Trashfighter Highlands",
	Territory.PINEFROST_MOUNTAIN: "Pinefrost Mountain"
}

const GUILD_NAMES: Dictionary = {
	Guild.IMPERIAL_LEGION: "Imperial Legion",
	Guild.MAGES_GUILD: "Mages Guild",
	Guild.TRASHFIGHTERS: "Trashfighters",
	Guild.GOURMET_GUILD: "Gourmet Guild",
	Guild.BARDS_COLLEGE: "Bards College",
	Guild.SHADOW_LEGION: "Shadow Legion"
}

const GUILD_COLORS: Dictionary = {
	Guild.IMPERIAL_LEGION: Color.RED,
	Guild.MAGES_GUILD: Color(0.2, 0.4, 0.9),
	Guild.TRASHFIGHTERS: Color.GREEN,
	Guild.GOURMET_GUILD: Color(0.9, 0.5, 0.1),
	Guild.BARDS_COLLEGE: Color(0.6, 0.2, 0.8),
	Guild.SHADOW_LEGION: Color(0.15, 0.15, 0.15)
}

## Returns the world-space center position for a given cell.
## Row 1 (south) → Z near -100; Row 3 (north) → Z near -20.
## grid_col 1 → X=20, col 2 → X=60, col 3 → X=100.
static func get_cell_center(cell_id: int) -> Vector3:
	var cell: Dictionary = CELLS[cell_id]
	var x: float = (cell.grid_col - 1) * 40.0 + 20.0
	# Row 1 (south) is at Z=-100, row 3 (north) is at Z=-20.
	var z: float = -(3 - cell.grid_row) * 40.0 - 20.0
	return Vector3(x, cell.elevation, z)

## Returns the cell_id (1–9) for a given world position. Returns -1 if out of bounds.
## col is derived from X (0-40=col1, 40-80=col2, 80-120=col3).
## row is derived from Z (0 to -40=row3, -40 to -80=row2, -80 to -120=row1).
static func get_cell_from_position(pos: Vector3) -> int:
	if pos.x < 0.0 or pos.x > 120.0 or pos.z > 0.0 or pos.z < -120.0:
		return -1
	var col: int = clampi(int(pos.x / 40.0) + 1, 1, 3)
	# -pos.z goes from 0 (north) to 120 (south).
	# int(-pos.z / 40) gives 0 for north zone, 1 for mid, 2 for south.
	# row = 3 - that value (row 3 = north, row 1 = south).
	var row: int = clampi(3 - int(-pos.z / 40.0), 1, 3)
	return (row - 1) * 3 + col
