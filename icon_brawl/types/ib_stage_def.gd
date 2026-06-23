## IBStageDef — a single Icon Brawl platform-fighter stage.
##
## A stage is a small set of XY-aligned floating platforms (the action is constrained to the XY plane
## with a fixed side camera), a rectangular "blast" boundary (a fighter knocked past it is KO'd), and a
## dedicated TOP respawn platform a KO'd fighter drops in from. Authored either in code (the
## ib_stage_library default, so the bootstrap runs assetless) or in the IBStageEditor → saved to a
## .tres under icon_brawl/data/stages/<id>.tres.
##
## Geometry is deliberately minimal (bootstrap): each platform is one box. Pass-through platforms only
## block a fighter falling onto them from above (soft platforms), matching the Smash convention.
class_name IBStageDef
extends Resource

@export_group("Identity")
## Stable id used by the save manager (clear progress) + the stage dropdown.
@export var id: StringName = &"ib_skybridge"
@export var display_name: String = "Skybridge"

@export_group("Platforms")
## One Vector4 per platform: (center_x, center_y, half_width, half_height) in XY world units. The
## platform is a thin box on the XY plane (a fixed shallow Z depth); a fighter stands on its top edge.
@export var platforms: Array[Vector4] = []
## Parallel to `platforms`: true → a pass-through (soft) platform a fighter can jump up through and
## drop down from (only blocks a downward fall onto its top). false → a solid platform.
@export var pass_through: Array[bool] = []

@export_group("Blast bounds")
## Rectangular blast boundary on the XY plane: (min_x, min_y, max_x, max_y). A fighter whose body
## passes outside this rectangle is KO'd. Generously larger than the platform spread.
@export var blast_min: Vector2 = Vector2(-26.0, -16.0)
@export var blast_max: Vector2 = Vector2(26.0, 20.0)

@export_group("Respawn")
## Where a KO'd fighter re-enters: the center of the top respawn platform (a fighter is dropped a touch
## above it). XY plane.
@export var respawn_center: Vector2 = Vector2(0.0, 12.0)


## Number of platforms (the smaller of the two parallel arrays, so a mismatched author can't crash).
func platform_count() -> int:
	return mini(platforms.size(), pass_through.size())


## True when platform `i` is a pass-through (soft) platform. Out-of-range indices read as solid.
func is_pass_through(i: int) -> bool:
	if i < 0 or i >= pass_through.size():
		return false
	return pass_through[i]
