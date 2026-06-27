## ShipBlueprint — an assembled, customised pirate ship: a hull archetype plus the chosen ShipPart per
## rigging socket and the sail/hull colours. The Ship Builder's output (a saved dev variant or, later, a
## player-built ship) and the unit ShipAssembler turns into a 3D node tree — the ship counterpart of a
## WeaponBlueprint.
##
## Parts are stored as { socket_id(String) -> part_id(String) } so the assembler resolves each piece
## through ShipRegistry and seats it on the hull socket of the same id. Sockets left out of the map are
## simply unrigged. Stats (hp / storage / size) are read from the hull archetype — the blueprint layers
## only cosmetics this round (the gameplay hook for later).
##
## Authored as .tres under res://shared/data/ships/blueprints/ (core) and served by ShipRegistry;
## player-built blueprints register at runtime (deferred to the unlock phase). Versioned.
class_name ShipBlueprint
extends Resource

const SCHEMA_VERSION: int = 1

@export var schema_version: int = SCHEMA_VERSION

@export_group("Identity")
@export var id: StringName = &""
@export var display_name: String = ""
## The ShipHull archetype this ship is built on (keys into ShipRegistry).
@export var hull_id: StringName = &""

@export_group("Rigging")
## socket_id(String) -> part_id(String). Absent sockets stay unrigged.
@export var parts: Dictionary = {}

@export_group("Colours")
## When true, every hull surface is tinted to `hull_color` (else the GLB keeps its authored materials).
@export var tint_hull: bool = false
@export var hull_color: Color = Color(0.46, 0.33, 0.20)
## Canvas colour applied to procedural sails / pennants (the jolly-roger flag stays black regardless).
@export var sail_color: Color = Color(0.93, 0.90, 0.82)


## The part chosen for `socket_id`, or "" when that socket is unrigged.
func part_for(socket_id: String) -> String:
	return String(parts.get(socket_id, ""))


## Migration stub (mirrors the other data resources).
static func migrate(data: Dictionary, _from_version: int) -> Dictionary:
	var out: Dictionary = data.duplicate(true)
	out["schema_version"] = SCHEMA_VERSION
	return out
