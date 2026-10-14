## EIFogOfWar — classic RTS fog of war for an Empire Icon match.
##
## You only see the world around your own units and buildings; everywhere else is dark. Two layers:
##   1. A terrain-conforming overlay mesh whose shader reads a small CPU-updated "vision" texture and
##      darkens unexplored ground (near-opaque), dims explored-but-currently-unseen ground (a haze),
##      and fully clears ground inside a friendly unit/building's sight radius.
##   2. A query API (visibility_at / explored_at) the world uses to hide enemy units/buildings and
##      undiscovered resource nodes that fall outside the player's current vision.
##
## The vision texture is a tiny RGBA image: R = currently visible (recomputed each update), G = ever
## explored (sticky). It's stamped on the CPU at a low rate (≈5 Hz) and uploaded with ImageTexture.
## Self-contained: build it, call update_vision() periodically, and query it. No editor assets — the
## shader is authored inline so nothing needs importing.
class_name EIFogOfWar
extends Node3D

## Vision grid resolution (cells per axis). Soft edges come from the shader's bilinear filtering.
const GRID: int = 160
## Conforming overlay mesh grid resolution (drives how well the fog hugs hilly terrain).
const MESH_RES: int = 64
## Seconds between CPU vision recomputes.
const UPDATE_INTERVAL: float = 0.2
## A cell counts as "currently visible" for queries at/above this (the texture stores 0 or 1).
const VISIBLE_THRESHOLD: float = 0.5

var half_size: float = 60.0
var _height_func: Callable
var _img: Image = null
var _tex: ImageTexture = null
var _mesh_inst: MeshInstance3D = null
## R channel (current vision, 0/1) and G channel (explored, sticky 0/1), one byte per cell.
var _current: PackedByteArray = PackedByteArray()
var _explored: PackedByteArray = PackedByteArray()
var _texture_data: PackedByteArray = PackedByteArray()
var texture_upload_count: int = 0
var explored_generation: int = 0


## Build the fog texture + overlay mesh. height_func(x, z) -> float seats the mesh on the surface.
func configure(map_half_size: float, height_func: Callable) -> void:
	half_size = map_half_size
	_height_func = height_func
	_current.resize(GRID * GRID)
	_explored.resize(GRID * GRID)
	_texture_data.resize(GRID * GRID * 4)
	for i in range(GRID * GRID):
		_texture_data[i * 4 + 3] = 255
	_build_texture()
	_build_mesh()


# ---------------------------------------------------------------------------
# Texture
# ---------------------------------------------------------------------------

func _build_texture() -> void:
	_img = Image.create(GRID, GRID, false, Image.FORMAT_RGBA8)
	_img.fill(Color(0.0, 0.0, 0.0, 1.0))  # nothing seen yet → fully fogged
	_tex = ImageTexture.create_from_image(_img)


func _write_texture() -> void:
	if _img == null or _tex == null:
		return
	for i in range(GRID * GRID):
		var base: int = i * 4
		_texture_data[base + 0] = 255 if _current[i] == 1 else 0  # R: currently visible
		_texture_data[base + 1] = 255 if _explored[i] == 1 else 0  # G: ever explored
		_texture_data[base + 2] = 0
		_texture_data[base + 3] = 255
	_img.set_data(GRID, GRID, false, Image.FORMAT_RGBA8, _texture_data)
	_tex.update(_img)
	texture_upload_count += 1


# ---------------------------------------------------------------------------
# Overlay mesh
# ---------------------------------------------------------------------------

func _build_mesh() -> void:
	# Extend slightly past the play area so the open sea at the edges is fogged too.
	var extent: float = half_size * 1.1
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var stepw: float = (extent * 2.0) / float(MESH_RES)
	for iz in range(MESH_RES):
		for ix in range(MESH_RES):
			var x0: float = -extent + float(ix) * stepw
			var z0: float = -extent + float(iz) * stepw
			var x1: float = x0 + stepw
			var z1: float = z0 + stepw
			var v00 := Vector3(x0, _surface_y(x0, z0), z0)
			var v10 := Vector3(x1, _surface_y(x1, z0), z0)
			var v01 := Vector3(x0, _surface_y(x0, z1), z1)
			var v11 := Vector3(x1, _surface_y(x1, z1), z1)
			_emit_tri(st, v00, v01, v11)
			_emit_tri(st, v00, v11, v10)
	var mesh: ArrayMesh = st.commit()

	_mesh_inst = MeshInstance3D.new()
	_mesh_inst.name = "FogOverlay"
	_mesh_inst.mesh = mesh
	_mesh_inst.material_override = _make_material()
	# Cast nothing, never get culled by the camera frustum on its bounding edges.
	_mesh_inst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_mesh_inst)


func _surface_y(x: float, z: float) -> float:
	var y: float = 0.0
	if _height_func.is_valid():
		y = float(_height_func.call(x, z))
	return y + 0.2  # float just above the surface to avoid z-fighting


func _emit_tri(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3) -> void:
	for v: Vector3 in [a, b, c]:
		st.set_normal(Vector3.UP)
		st.add_vertex(v)


func _make_material() -> ShaderMaterial:
	var shader := Shader.new()
	shader.code = _SHADER_CODE
	var mat := ShaderMaterial.new()
	mat.shader = shader
	mat.set_shader_parameter("vision_tex", _tex)
	mat.set_shader_parameter("world_min", Vector2(-half_size, -half_size))
	mat.set_shader_parameter("world_inv_size", Vector2(1.0 / (2.0 * half_size), 1.0 / (2.0 * half_size)))
	# Unexplored ground is OPAQUE BLACK (you see nothing until you explore); explored-but-unseen ground
	# is a translucent DARK GREY haze (the last-seen snapshot shows through, heavily greyed out); ground
	# in current sight is fully clear.
	mat.set_shader_parameter("unexplored_color", Color(0.0, 0.0, 0.0))
	mat.set_shader_parameter("explored_color", Color(0.11, 0.12, 0.14))
	mat.set_shader_parameter("explored_alpha", 0.62)
	mat.set_shader_parameter("unexplored_alpha", 1.0)
	return mat


const _SHADER_CODE := """shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;

uniform sampler2D vision_tex : filter_linear;
uniform vec2 world_min;
uniform vec2 world_inv_size;
uniform vec3 unexplored_color : source_color = vec3(0.0, 0.0, 0.0);
uniform vec3 explored_color : source_color = vec3(0.11, 0.12, 0.14);
uniform float explored_alpha = 0.62;
uniform float unexplored_alpha = 1.0;

varying vec3 v_world;

void vertex() {
	v_world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 uv = clamp((v_world.xz - world_min) * world_inv_size, vec2(0.0), vec2(1.0));
	vec4 s = texture(vision_tex, uv);
	float cur = s.r;   // currently visible
	float seen = s.g;  // ever explored
	// Unexplored → opaque black; explored-but-unseen → translucent grey snapshot; in sight → clear.
	float a = mix(unexplored_alpha, explored_alpha, seen);
	a = mix(a, 0.0, cur);
	vec3 col = mix(unexplored_color, explored_color, seen);
	ALBEDO = col;
	ALPHA = clamp(a, 0.0, 1.0);
}
"""


# ---------------------------------------------------------------------------
# Vision update + queries
# ---------------------------------------------------------------------------

## Recompute current vision from the friendly sight sources. `sources` is an Array of
## {pos: Vector3, radius: float}. Explored cells stay lit (memory); current vision is rebuilt.
func update_vision(sources: Array) -> void:
	if _current.is_empty():
		return
	var previous: PackedByteArray = _current.duplicate()
	var newly_explored: bool = false
	_current.fill(0)
	var span: float = 2.0 * half_size
	for src in sources:
		var pos: Vector3 = src.get("pos", Vector3.ZERO)
		var radius: float = float(src.get("radius", 16.0))
		var ccx: float = (pos.x + half_size) / span * float(GRID)
		var ccz: float = (pos.z + half_size) / span * float(GRID)
		var rcells: float = radius / span * float(GRID)
		var r_sq: float = rcells * rcells
		var c0: int = maxi(int(floor(ccx - rcells)), 0)
		var c1: int = mini(int(ceil(ccx + rcells)), GRID - 1)
		var z0: int = maxi(int(floor(ccz - rcells)), 0)
		var z1: int = mini(int(ceil(ccz + rcells)), GRID - 1)
		for cz in range(z0, z1 + 1):
			var dz: float = float(cz) + 0.5 - ccz
			var dz_sq: float = dz * dz
			var remaining: float = r_sq - dz_sq
			if remaining < 0.0: continue
			var half_width: float = sqrt(remaining)
			# Widen by rounding outward, then use the original predicate at the two edges.
			# This preserves inclusive boundary cells despite sqrt/rounding precision.
			var left: int = maxi(c0, int(floor(ccx - half_width - 0.5)))
			var right: int = mini(c1, int(ceil(ccx + half_width - 0.5)))
			while left <= right and not _inside_sight(left, ccx, dz_sq, r_sq): left += 1
			while right >= left and not _inside_sight(right, ccx, dz_sq, r_sq): right -= 1
			var row: int = cz * GRID
			for cx in range(left, right + 1):
				var idx: int = row + cx
				if _current[idx] == 1: continue
				_current[idx] = 1
				if _explored[idx] == 0: newly_explored = true
				_explored[idx] = 1

	if newly_explored: explored_generation += 1
	if previous != _current: _write_texture()


## 1.0 if the point is inside current vision, else 0.0.
func visibility_at(pos: Vector3) -> float:
	if _current.is_empty():
		return 0.0
	return 1.0 if _current[_cell_index(pos)] == 1 else 0.0


func is_visible_now(pos: Vector3) -> bool:
	return visibility_at(pos) >= VISIBLE_THRESHOLD


## True if the point has ever been seen (sticky map memory).
func explored_at(pos: Vector3) -> bool:
	if _explored.is_empty():
		return false
	return _explored[_cell_index(pos)] == 1


func _cell_index(pos: Vector3) -> int:
	var span: float = 2.0 * half_size
	var cx: int = clampi(int((pos.x + half_size) / span * float(GRID)), 0, GRID - 1)
	var cz: int = clampi(int((pos.z + half_size) / span * float(GRID)), 0, GRID - 1)
	return cz * GRID + cx


static func _inside_sight(cx: int, ccx: float, dz_sq: float, r_sq: float) -> bool:
	var dx: float = float(cx) + 0.5 - ccx
	return dx * dx + dz_sq <= r_sq
