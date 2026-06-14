## EIResourceNode — a harvestable resource cluster (food bush, tree, stone, or ore) in the world.
##
## Bootstrap stand-in for the FF27 harvestable prop scenes: a tinted primitive that villagers
## chip away at. (Follow-up: swap in RockHarvestable / OreVeinHarvestable / Tree/BushHarvestable
## prop scenes — the gather seam here is just harvest()/has_amount().)
class_name EIResourceNode
extends Node3D

## EILibrary.ResourceKind int.
var resource_type: int = EILibrary.ResourceKind.WOOD
var amount: float = 0.0

var _model: MeshInstance3D = null


func setup(res: int, total: int) -> void:
	resource_type = res
	amount = float(total)
	_build_visual()


func _build_visual() -> void:
	var color: Color = EILibrary.RESOURCE_COLORS.get(resource_type, Color.GRAY)
	var mesh: Mesh
	match resource_type:
		EILibrary.ResourceKind.WOOD:
			var cyl := CylinderMesh.new()
			cyl.top_radius = 0.15
			cyl.bottom_radius = 0.35
			cyl.height = 2.4
			cyl.radial_segments = 8
			cyl.rings = 1
			mesh = cyl
		EILibrary.ResourceKind.FOOD:
			var sph := SphereMesh.new()
			sph.radius = 0.6
			sph.height = 1.0
			sph.radial_segments = 8
			sph.rings = 4
			mesh = sph
		_:  # STONE / METAL boulders
			var box := BoxMesh.new()
			box.size = Vector3(1.1, 0.9, 1.1)
			mesh = box
	_model = MeshInstance3D.new()
	_model.mesh = mesh
	var h: float = 1.2 if resource_type == EILibrary.ResourceKind.WOOD else 0.5
	_model.position = Vector3(0.0, h, 0.0)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.roughness = 1.0
	_model.material_override = mat
	add_child(_model)


func has_amount() -> bool:
	return amount > 0.0


## Harvest up to `want` units; returns how many were actually taken (depletes the node).
## Returns a float so per-frame fractional gather accumulates correctly on the villager.
func harvest(want: float) -> float:
	var taken: float = minf(want, amount)
	amount -= taken
	if amount <= 0.0:
		amount = 0.0
		_deplete()
	return taken


func _deplete() -> void:
	# Shrink the model to signal depletion, then remove.
	if _model != null:
		_model.scale = Vector3.ONE * 0.3
	queue_free()
