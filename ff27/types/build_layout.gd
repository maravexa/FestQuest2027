## BuildLayout — an authored set of build-mode placements for the FF27 overworld.
##
## Produced in the Godot editor by BuildModeController's "Save to Core" button
## (which writes res://ff27/data/build_layout.tres via ResourceSaver) and committed
## so the placements ship with the game and are restored on startup. In an exported
## build res:// is read-only, so the player's own runtime placements are persisted
## to user:// instead and layered on top of this authored baseline.
class_name BuildLayout
extends Resource

@export var placements: Array[BuildPlacement] = []

## Per-vertex terrain height offsets authored with the build-mode sculpt tool, plus
## the grid resolution they were captured at. Applied to TerrainGenerator on restore;
## empty when the terrain was never sculpted. Resolution guards against stale data
## if the terrain grid is ever re-sized.
@export var terrain_offsets: PackedFloat32Array = PackedFloat32Array()
@export var terrain_resolution: int = 0

## Per-vertex terrain colours authored with the build-mode ground-paint tool, plus the
## grid resolution they were captured at. Applied to TerrainGenerator on restore; empty
## when the terrain was never painted. Stored independently of the sculpt offsets so
## height and colour edits round-trip separately.
@export var terrain_paint_colors: PackedColorArray = PackedColorArray()
@export var terrain_paint_resolution: int = 0

## Build-order indices of WorldBuilder-spawned scenery the player removed with the
## Delete tool. WorldBuilder regenerates its world deterministically every launch, so
## these ids are replayed after it rebuilds to keep the removed objects gone.
@export var deleted_world_ids: PackedInt32Array = PackedInt32Array()

## Per-vertex vegetation mask authored with the build-mode Vegetation painter (0 = no
## vegetation, 1 = full coverage), plus the grid resolution it was captured at. Applied to
## TerrainGenerator on restore; WorldBuilder scatters trees/bushes/rocks only where this
## mask is set. Empty when the mask was never edited away from its zone-inherited default.
@export var vegetation_mask: PackedFloat32Array = PackedFloat32Array()
@export var vegetation_resolution: int = 0

## Per-vertex path mask authored with the build-mode Path painter (0 = no path, 1 = full
## coverage), plus the grid resolution it was captured at. Applied to TerrainGenerator on
## restore; WorldBuilder scatters "path table" NPCs only where this mask is set. Empty when the
## mask was never painted (paths start empty — wholly painter-driven).
@export var path_mask: PackedFloat32Array = PackedFloat32Array()
@export var path_resolution: int = 0

## Per-vertex territory overrides painted with the Dev Menu's Zone painter (a
## ZoneData.Territory id per vertex, -1 = inherit the cell grid), plus the grid
## resolution. Applied to TerrainGenerator on restore; fog and the vegetation scatter
## follow the painted borders. Empty when the borders were never repainted.
@export var territory_mask: PackedInt32Array = PackedInt32Array()
@export var territory_resolution: int = 0

## Zone profiles edited in the Dev Menu's Zone tab (territory int -> profile Dictionary;
## see ZoneProfiles for the shape: fog tint/density + the 8-layer vegetation tables).
## Empty when the profiles were never edited away from their defaults, so old layouts
## load unchanged.
@export var zone_profiles: Dictionary = {}
