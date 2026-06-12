## BuildPlacement — one hand-placed object inside a BuildLayout: which asset it is
## and where it sits in the FF27 overworld. Authored in-editor by the build mode
## "Save to Core" button; edited by hand in the inspector if desired.
class_name BuildPlacement
extends Resource

@export_group("Identity")
## Matches a BuildModeController.ASSETS entry id (e.g. &"barrel", &"tree_oak").
@export var asset_id: StringName = &""

@export_group("Transform")
## World-space position the object is anchored to.
@export var position: Vector3 = Vector3.ZERO
## Euler rotation in radians.
@export var rotation: Vector3 = Vector3.ZERO
## Uniform scale multiplier applied on top of the asset's catalogue base scale, so the
## same prop can be placed in bigger or smaller variations. 1.0 = the catalogue size.
@export var scale_mult: float = 1.0

@export_group("Configuration")
## Per-placement config for functional assets (CATEGORY_FUNCTIONAL): a portal's
## {"target_map_id", "target_spawn"}, a spawn marker's {"spawn_name"}. Empty for plain
## decor placements.
@export var extra: Dictionary = {}
