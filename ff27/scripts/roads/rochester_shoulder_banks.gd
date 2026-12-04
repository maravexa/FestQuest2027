## At-grade shoulders end below the actual same-diagonal terrain triangles.
## Never fills underneath elevated decks; no per-section bodies or draw calls.
## These upward-wound triangles are shared by rendering and driving collision.
extends RefCounted
const TILE := 256.0

static func ground_tint(height: float, p: Vector2) -> Color:
	var variation := sin(p.x/93.0)*cos(p.y/109.0)*0.09 + sin((p.x+p.y)/26.0)*0.028
	var land := clampf((height-82.0)/132.0+variation,0.0,1.0)
	return Color(0.57,0.65,0.60).lerp(Color(0.95,0.96,0.83),land)

var _tile: Vector2i
var _div: int
var _vertices: PackedVector3Array
var _grade: RefCounted
var _outside: Dictionary = {}

func initialize(tile: Vector2i, divisions: int, vertices: PackedVector3Array, grade: RefCounted) -> void:
	_tile=tile
	_div=divisions
	_vertices=vertices
	_grade=grade

func sample(p: Vector2) -> float:
	var tile := Vector2i(floori(p.x/TILE),floori(p.y/TILE))
	var div := _div if tile==_tile else (32 if _grade.is_fine(tile) else 16)
	var g := (p-Vector2(tile)*TILE)/(TILE/div)
	var ix := clampi(floori(g.x),0,div-1)
	var iz := clampi(floori(g.y),0,div-1)
	var dx:=clampf(g.x-ix,0.0,1.0)
	var dz:=clampf(g.y-iz,0.0,1.0)
	var b:=vertex(tile,ix+1,iz,div)
	var c:=vertex(tile,ix,iz+1,div)
	if dx+dz<=1.0:
		return vertex(tile,ix,iz,div)*(1.0-dx-dz)+b*dx+c*dz
	return vertex(tile,ix+1,iz+1,div)*(dx+dz-1.0)+b*(1.0-dz)+c*(1.0-dx)

func vertex(tile:Vector2i,x:int,z:int,div:int)->float:
	if tile==_tile:
		return _vertices[z*(div+1)+x].y
	var key:=Vector4i(tile.x,tile.y,x,z)
	if not _outside.has(key):
		_outside[key]=_grade.sample_vertex(tile,x,z,div)
	return _outside[key]

func edge_section(edge:Vector3,center:Vector3)->PackedVector3Array:
	return apron(edge,Vector2(edge.x-center.x,edge.z-center.z))

func apron(edge:Vector3,out:Vector2)->PackedVector3Array:
	var p:=Vector2(edge.x,edge.z)
	return fitted_edge(edge,out,sample)


# The ground behind the back of the walk can be higher OR lower.
# Let the join cross the terrain slightly to keep both render and wheels sealed.
# Keep the outer edge narrow on gentle ground; widen where a real grade needs it.
static func fitted_edge(edge: Vector3, out: Vector2, terrain_at: Callable, width_scale: float = 1.0) -> PackedVector3Array:
	var p := Vector2(edge.x,edge.z)
	var gap := edge.y-float(terrain_at.call(p))
	var spread := clampf(0.50+absf(gap)*2.8,0.50,5.5)*width_scale
	var foot := p+out.normalized()*spread
	return PackedVector3Array([edge,Vector3(foot.x,float(terrain_at.call(foot))-0.035,foot.y)])

func emit(tool:SurfaceTool,a:PackedVector3Array,b:PackedVector3Array,shift:Vector3)->void:
	var n:=(b[0]-a[0]).cross(a[1]-a[0]).normalized()
	if n.y<0.0:n=-n
	var order:=[a[0],b[0],a[1],a[1],b[0],b[1]] if (b[0]-a[0]).cross(a[1]-a[0]).y<0 else [a[0],a[1],b[0],a[1],b[1],b[0]]
	# Use the terrain's diffuse color and normal at the shared interface.
	for v:Vector3 in order:
		tool.set_normal((n+Vector3.UP*2.0).normalized())
		tool.set_color(ground_tint(v.y,Vector2(v.x,v.z)))
		tool.add_vertex(v-shift)

