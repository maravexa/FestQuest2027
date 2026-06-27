## ShipPart — one interchangeable piece of pirate rigging that snaps onto a hull socket: a mast, a flag,
## a figurehead, a cannon row, a ship's wheel or a stern lantern. The ship counterpart of a
## WeaponComponent.
##
## PROCEDURAL-FIRST: a part is normally built from a procedural recipe (a low-poly mast pole + sail, a
## pennant quad, a cannon row …) keyed by `procedural`, so the whole ship builder ships with ZERO new
## GLB art. A part can instead point `mesh_path` at a GLB (fitted like the hull) — a drop-in upgrade with
## no other code change, exactly like a WeaponComponent's mesh_path.
##
## A part fills any hull socket whose declared `class` equals this part's `part_class` (so the editor's
## per-socket picker offers every matching part). Variety/colour comes from `material_maps` (ClothingDyer
## dyes) and the blueprint's sail/hull colours — never from geometry — mirroring the weapon dye model.
##
## Authored as .tres under res://shared/data/ships/parts/ and served by ShipRegistry. Versioned.
class_name ShipPart
extends Resource

const SCHEMA_VERSION: int = 1

@export var schema_version: int = SCHEMA_VERSION

@export_group("Identity")
@export var id: StringName = &""
@export var display_name: String = ""
## mast / flag / figurehead / cannon / wheel / lantern — matched against a hull socket's "class".
@export var part_class: StringName = &""
## Install/upgrade price in Credits at the Shipyard (0 = free, e.g. the base rig included with a hull).
@export var cost: int = 0

@export_group("Assets")
## A procedural recipe name ShipAssembler knows how to build (mast / pennant / jolly_roger / figurehead /
## cannon_row / wheel / lantern). Empty when this part is a GLB instead.
@export var procedural: StringName = &""
## A GLB to instance + fit instead of building procedurally (empty = use `procedural`).
@export var mesh_path: String = ""
## Extra uniform size multiplier on top of the socket's own scale.
@export var fit_scale: float = 1.0
## ClothingDyer material_maps (a { "surfaces": { key: { albedo, … } } } block). Optional per-part recolour
## layered under the blueprint's sail/hull colours.
@export var material_maps: Dictionary = {}


## True when this part can fill a socket of `socket_class`.
func fits_socket(socket_class: String) -> bool:
	return String(part_class) == socket_class


## Migration stub (mirrors the other data resources).
static func migrate(data: Dictionary, _from_version: int) -> Dictionary:
	var out: Dictionary = data.duplicate(true)
	out["schema_version"] = SCHEMA_VERSION
	return out
