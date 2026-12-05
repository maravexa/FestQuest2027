## TattooDesign — a versioned, resolution-INDEPENDENT body-paint design as a STROKE LIST.
##
## Phase 0 freezes the schema only. The canonical form of a tattoo is the ordered list of brush strokes in
## UV space — NOT a baked texture. Strokes are portable (they re-bake at any resolution, survive an atlas
## change, and can be edited non-destructively); baking the stroke list down to the body_v1 paint-grade UV
## texture is a LATER phase (see i_tattoo_painter.gd). Because strokes live in UV space, a design is tied to
## a specific body topology — hence `target_body_version`.
##
## A stroke is a plain Dictionary (so the whole design round-trips through .tres / JSON):
##   brush      : StringName        — brush id (Brush.* / a future brush registry).
##   uv_path    : PackedVector2Array — ordered UV points (0..1) the brush is stamped along.
##   size       : float             — brush radius in UV units.
##   color      : Color             — ink colour (alpha = opacity).
##   layer      : int               — paint order; higher draws on top.
##   blend_mode : int               — BlendMode value (how this stroke composites onto lower layers).
##
## Versioned like the card-data resources: bump `schema_version` + extend migrate() on a shape change.
class_name TattooDesign
extends Resource

const SCHEMA_VERSION: int = 1

## Built-in brush ids (additive-only). A later phase may promote these to a full brush registry.
const BRUSH_PEN: StringName = &"pen"
const BRUSH_MARKER: StringName = &"marker"
const BRUSH_SPRAY: StringName = &"spray"
const BRUSH_STAMP: StringName = &"stamp"

## Stroke composite modes (additive-only; never renumber).
enum BlendMode {
	NORMAL = 0,
	MULTIPLY = 1,
	ADD = 2,
	OVERLAY = 3,
	ERASE = 4,
}

@export var schema_version: int = SCHEMA_VERSION

@export_group("Compatibility")
## The body topology/UV version these UV-space strokes were authored against (see CharacterStandard).
@export var target_body_version: StringName = CharacterStandard.BODY_VERSION

@export_group("Design")
## The ordered stroke list — the canonical, resolution-independent form. See the class doc for the shape.
@export var strokes: Array[Dictionary] = []


## Appends a stroke (the canonical authoring op). Returns the new stroke's index. `blend_mode` is a
## BlendMode value. Inputs are stored verbatim; validation is via is_valid_stroke().
func add_stroke(brush: StringName, uv_path: PackedVector2Array, size: float, color: Color, layer: int = 0, blend_mode: int = BlendMode.NORMAL) -> int:
	strokes.append({
		"brush": brush,
		"uv_path": uv_path,
		"size": size,
		"color": color,
		"layer": layer,
		"blend_mode": blend_mode,
	})
	return strokes.size() - 1


## Strokes in composite order (ascending `layer`, stable for ties). The future baker walks this order.
func ordered_strokes() -> Array[Dictionary]:
	var copy: Array[Dictionary] = strokes.duplicate()
	copy.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return int(a.get("layer", 0)) < int(b.get("layer", 0)))
	return copy


func is_empty() -> bool:
	return strokes.is_empty()


## True when these strokes were authored for the build's current body topology (a precondition for a
## faithful bake — a mismatched UV would smear the design).
func fits_current_body() -> bool:
	return CharacterStandard.is_current_body_version(target_body_version)


## Shape check for a single stroke dict (used by validators / importers).
static func is_valid_stroke(s: Dictionary) -> bool:
	return (
		s.has("brush")
		and s.has("uv_path") and s["uv_path"] is PackedVector2Array
		and s.has("size")
		and s.has("color") and s["color"] is Color
	)


## Migration stub — returns the upgraded data Dictionary. Phase 0 is identity; later phases branch per
## version (e.g. a future brush-id rename would remap here, never in the stored data).
static func migrate(data: Dictionary, from_version: int) -> Dictionary:
	match from_version:
		SCHEMA_VERSION:
			return data.duplicate(true)
		_:
			push_warning("TattooDesign.migrate: unknown from_version %d; passing data through." % from_version)
			return data.duplicate(true)

## JSON-safe version of the design for player settings and portable mod characters.
func to_json() -> Dictionary:
	var encoded: Array[Dictionary] = []
	for stroke: Dictionary in strokes:
		if not is_valid_stroke(stroke):
			continue
		var path: Array = []
		for point: Vector2 in stroke.uv_path:
			path.append([point.x, point.y])
		encoded.append({"brush": String(stroke.brush), "uv_path": path, "size": stroke.size,
			"color": stroke.color.to_html(), "layer": stroke.get("layer", 0),
			"blend_mode": stroke.get("blend_mode", BlendMode.NORMAL)})
	return {"schema_version": schema_version, "target_body_version": String(target_body_version), "strokes": encoded}


static func from_json(raw: Variant) -> TattooDesign:
	if not raw is Dictionary or raw.get("schema_version") != SCHEMA_VERSION or not raw.get("strokes") is Array:
		return null
	var design := TattooDesign.new()
	design.target_body_version = StringName(str(raw.get("target_body_version", "")))
	if not design.fits_current_body():
		return null
	for stroke: Variant in raw.strokes:
		if not stroke is Dictionary or not stroke.get("uv_path") is Array:
			continue
		var brush := StringName(str(stroke.get("brush", "")))
		var color := str(stroke.get("color", ""))
		var size: Variant = stroke.get("size")
		if brush not in [BRUSH_PEN, BRUSH_MARKER, BRUSH_SPRAY, BRUSH_STAMP] or not Color.html_is_valid(color) or not (size is float or size is int):
			continue
		var path := PackedVector2Array()
		for point: Variant in stroke.uv_path:
			if point is Array and point.size() == 2 and (point[0] is float or point[0] is int) and (point[1] is float or point[1] is int):
				path.append(Vector2(float(point[0]), float(point[1])).clamp(Vector2.ZERO, Vector2.ONE))
		var layer: Variant = stroke.get("layer", 0)
		var blend: Variant = stroke.get("blend_mode", BlendMode.NORMAL)
		if not path.is_empty() and (layer is float or layer is int) and (blend is float or blend is int):
			design.add_stroke(brush, path, clampf(float(size), 0.001, 1.0), Color.html(color), int(layer),
				clampi(int(blend), BlendMode.NORMAL, BlendMode.ERASE))
	return design
