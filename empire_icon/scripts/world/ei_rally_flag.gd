## EIRallyFlag — a small billboarded triangle marker dropped at a building's rally point.
##
## Producer buildings (command center, barracks, dock) let the player right-click the ground to
## set a rally point; freshly produced units move there on spawn. This node renders a downward-
## pointing triangle (team-tinted, unshaded, always camera-facing) so the player can see where the
## rally point sits. Cheap and Compatibility-renderer friendly (one tiny mesh, one draw call).
class_name EIRallyFlag
extends Node3D

const SIZE: float = 1.1
## How high above the ground point the triangle floats.
const HOVER: float = 1.6

var _mesh_inst: MeshInstance3D = null
var _mat: StandardMaterial3D = null


func _ready() -> void:
	_mesh_inst = MeshInstance3D.new()
	_mesh_inst.mesh = _build_triangle_mesh()
	_mesh_inst.position = Vector3(0.0, HOVER, 0.0)
	_mesh_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_mat = StandardMaterial3D.new()
	_mat.albedo_color = Color(0.3, 1.0, 0.4)
	_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_mat.albedo_color.a = 0.92
	_mesh_inst.material_override = _mat
	add_child(_mesh_inst)


func set_color(c: Color) -> void:
	if _mat != null:
		var a: float = _mat.albedo_color.a
		_mat.albedo_color = Color(c.r, c.g, c.b, a)


## A flat downward-pointing triangle in the XY plane (billboarded to face the camera).
func _build_triangle_mesh() -> ArrayMesh:
	var half: float = SIZE * 0.5
	var verts := PackedVector3Array([
		Vector3(-half, half, 0.0),
		Vector3(half, half, 0.0),
		Vector3(0.0, -half, 0.0),
	])
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh
