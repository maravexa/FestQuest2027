## ShipHull — a pirate-ship ARCHETYPE: the base hull GLB plus the gameplay stats and the rigging
## SOCKET MAP that define one class of vessel (sloop / schooner / brigantine / frigate / galleon).
## This is the ship counterpart of a BlacksmithDatabase weapon TEMPLATE, but data-authored as a .tres
## (the 5 hulls differ in stats AND socket layout, so a per-archetype resource is cleaner than a
## hard-coded template dict).
##
## WHY SOCKETS ARE NORMALISED, NOT Transform3D: the 5 archetypes reuse only 3 source GLBs at different
## sizes, so there is no shared source coordinate frame to socket parts into (unlike the weapon split,
## which kept source coords). Instead each socket is a NORMALISED descriptor — along (bow..stern),
## across (port..starboard), up (keel..masthead), a yaw and a scale — and ShipAssembler maps it onto the
## hull's MEASURED AABB at assemble time. The same descriptor therefore lands correctly on any of the 3
## hulls at any fit size (the moored 5× island ships and the editor-preview 1× ships alike).
##
## Authored as .tres under res://shared/data/ships/hulls/ and served by ShipRegistry. Versioned like the
## other data resources.
class_name ShipHull
extends Resource

const SCHEMA_VERSION: int = 1

@export var schema_version: int = SCHEMA_VERSION

@export_group("Identity")
@export var id: StringName = &""
@export var display_name: String = ""
## sloop / schooner / brigantine / frigate / galleon. Display + ordering key; not used for resolution.
@export var archetype: StringName = &""

@export_group("Model")
## One of the three Empire Icon ship GLBs. ShipAssembler fits it to `hull_length` (largest extent), then
## applies `hull_scale` on top — exactly how Boat sizes its hull today.
@export var model_path: String = ""
## Number of masts this archetype carries (1 sloop → 3 frigate/galleon). A gameplay/flavour stat that
## also dictates how many `mast` sockets the hull declares below.
@export var mast_count: int = 1

@export_group("Stats")
## Base hull hit points — sloop lowest, galleon highest. Consumed by the (future) sailing/combat layer.
@export var base_hp: int = 80
## Cargo slots the ship can carry — sloop smallest, galleon largest.
@export var storage_capacity: int = 20
## Purchase price in Credits at the Shipyard (sloop cheapest → galleon most expensive). The economy gate.
@export var cost: int = 100

@export_group("Fit")
## Target world length (largest extent) the hull GLB is uniform-scaled to at 1× — the size driver that
## makes a sloop small and a galleon large. ShipAssembler / Boat multiply this by an extra scale for the
## 5× island ships.
@export var hull_length: float = 5.0
## Rider's feet height above the water line while aboard (Boat seats the rider here). At 1×.
@export var deck_height: float = 0.7
## How far the hull sits below the water line so it reads as floating. At 1×.
@export var draft: float = 0.25
## Extra uniform multiplier applied on top of the length fit (default 1 — most tuning lives in length).
@export var hull_scale: float = 1.0

@export_group("Rigging sockets")
## socket_id(String) -> descriptor Dictionary, each:
##   { "class": String,    # part_class that fills it (mast / flag / figurehead / cannon / wheel / lantern)
##     "along": float,     # -1 stern … +1 bow   (the hull's +Z is the modelled bow)
##     "across": float,    # -1 port … +1 starboard
##     "up": float,        # -1 keel … +1 masthead (0 = hull centre; deck ≈ 0.7)
##     "pitch_deg": float, # local X rotation of the placed part (optional, default 0)
##     "yaw_deg": float,   # local Y rotation of the placed part (optional, default 0)
##     "roll_deg": float,  # local Z rotation of the placed part (optional, default 0)
##     "scale": float }    # per-socket size multiplier for the part (optional, default 1)
## ShipBlueprint chooses which part (if any) fills each socket; ShipAssembler resolves the transform from
## the measured hull AABB. Authored per archetype (dial in live with the Ship Builder's Sockets tab).
@export var sockets: Dictionary = {}


## Socket ids in a stable order (sorted) so the editor's pickers and the assembler iterate the same way.
func ordered_socket_ids() -> Array[String]:
	var out: Array[String] = []
	for k: Variant in sockets:
		out.append(String(k))
	out.sort()
	return out


## The part_class that fills `socket_id` (e.g. "mast"), or "" when unknown.
func socket_class(socket_id: String) -> String:
	var d: Variant = sockets.get(socket_id, null)
	return String((d as Dictionary).get("class", "")) if d is Dictionary else ""


## Maps a socket's normalised descriptor onto a measured hull AABB, returning the part's local transform
## (translation from along/across/up against the AABB half-extents, plus the socket yaw). Shared by the
## assembler so preview and live ships place rigging identically.
func socket_transform(socket_id: String, hull_aabb: AABB) -> Transform3D:
	var d: Dictionary = sockets.get(socket_id, {})
	var c: Vector3 = hull_aabb.get_center()
	var h: Vector3 = hull_aabb.size * 0.5
	var pos := Vector3(
		c.x + float(d.get("across", 0.0)) * h.x,
		c.y + float(d.get("up", 0.0)) * h.y,
		c.z + float(d.get("along", 0.0)) * h.z)
	var basis := Basis.from_euler(Vector3(
		deg_to_rad(float(d.get("pitch_deg", 0.0))),
		deg_to_rad(float(d.get("yaw_deg", 0.0))),
		deg_to_rad(float(d.get("roll_deg", 0.0)))))
	return Transform3D(basis, pos)


## The full editable offset for `socket_id` as a flat dict, defaulting every field — what the Sockets
## nudge tab loads into its spinboxes. Preserves the socket's "class" so a round-trip set keeps it.
func get_socket_offset(socket_id: String) -> Dictionary:
	var d: Dictionary = sockets.get(socket_id, {})
	return {
		"class": String(d.get("class", "")),
		"along": float(d.get("along", 0.0)),
		"across": float(d.get("across", 0.0)),
		"up": float(d.get("up", 0.0)),
		"pitch_deg": float(d.get("pitch_deg", 0.0)),
		"yaw_deg": float(d.get("yaw_deg", 0.0)),
		"roll_deg": float(d.get("roll_deg", 0.0)),
		"scale": float(d.get("scale", 1.0)),
	}


## Writes the nudge tab's live values back into a socket descriptor (keeping its class), so the next
## assemble + a Save-to-Core picks them up. No-op for an unknown socket.
func set_socket_offset(socket_id: String, along: float, across: float, up: float, pitch_deg: float, yaw_deg: float, roll_deg: float, scale: float) -> void:
	if not sockets.has(socket_id):
		return
	var d: Dictionary = sockets[socket_id]
	d["along"] = along
	d["across"] = across
	d["up"] = up
	d["pitch_deg"] = pitch_deg
	d["yaw_deg"] = yaw_deg
	d["roll_deg"] = roll_deg
	d["scale"] = scale
	sockets[socket_id] = d


## Migration stub (mirrors the other data resources). No shape changes yet.
static func migrate(data: Dictionary, _from_version: int) -> Dictionary:
	var out: Dictionary = data.duplicate(true)
	out["schema_version"] = SCHEMA_VERSION
	return out
