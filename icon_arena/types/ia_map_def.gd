## IAMapDef — an Icon Arena (third-person shooter) LAND-ONLY arena map.
##
## A flat ground plane of `ground_size` (world units, X by Z), a handful of box cover obstacles, a set
## of player/dummy spawn points, and data-only command-post / flag marker positions the game modes read
## (no mode logic in the bootstrap). Authored as a typed Resource so the Map Editor can write a
## icon_arena/data/maps/<id>.tres override that wins over the code default (mirrors TDMapDef).
##
## Generic maps use one plane and box obstacles. Proving Ground adds its local octagonal coliseum
## architecture; the Map Editor still owns these cover/site lists without a new resource schema.
class_name IAMapDef
extends Resource

@export_group("Identity")
## Stable map id (save / library / editor key).
@export var id: StringName = &""
@export var display_name: String = "Arena"

@export_group("Ground")
## Flat ground extent in world units (X by Z). The plane is centred on the origin.
@export var ground_size: Vector2 = Vector2(60.0, 60.0)
## Ground albedo (flat toon-ish fill).
@export var ground_color: Color = Color(0.30, 0.34, 0.28)

@export_group("Cover")
## Box-cover obstacles. Each: {"pos": Vector3, "size": Vector3} (size is the full box extent).
@export var obstacles: Array[Dictionary] = []

@export_group("Spawns / markers")
## Spawn sites (Vector3, on the ground). First is the initial player site; IAMapLibrary owns
## active opponent placement. Generic maps use every remaining site; the starter rotates safe respawns.
@export var spawns: Array[Vector3] = []
## Command-post marker positions (Vector3) — read by the Control mode (data only in the bootstrap).
@export var command_posts: Array[Vector3] = []
## Flag / capture marker positions (Vector3) — read by the CTF mode (data only in the bootstrap).
@export var flags: Array[Vector3] = []

## Optional starting attack orbs: a ranged Icon from the available opponent pool,
## falling back to the deployed operative. Does not grant collection ownership.
@export var weapon_pickups: Array[Vector3] = []

@export_group("Defaults")
## The mode id this map defaults to (matches IAModeRegistry mode ids).
@export var default_mode: StringName = &"deathmatch"


## The player's spawn (first entry), or the origin when none are authored.
func player_spawn() -> Vector3:
	if spawns.is_empty():
		return Vector3.ZERO
	return spawns[0]


## Spawn points for dummy units (every spawn after the player's).
func dummy_spawns() -> Array[Vector3]:
	var out: Array[Vector3] = []
	for i: int in range(1, spawns.size()):
		out.append(spawns[i])
	return out
