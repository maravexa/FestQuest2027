## Source-gated private-access median pavement, not a public road graph edge.
## Measured apron proportions are evidence-backed but not a field survey.
extends RefCounted

const GIS := "res://ff27/data/rochester/rochester.gis.gz"
const MUNICIPAL := "res://ff27/data/rochester/rochester-municipal-roads.json.gz"
const GIS_SHA := "e944778ee6580132cf23763d758cae1265e2b85d0d08d4661e493f68912fabfa"
const MUNICIPAL_SHA := "2c58e88b355e20cbdead45545165f31af5adcf73850ff3cc662edd1fe6bb5da1"
const CLASS := "restricted_median_service"
const EPS := .004
const AERIAL := "https://orthos.its.ny.gov/arcgis/rest/services/wms/2023/MapServer"
const REGISTRY := [
	{"id":"gates_i490_service_crossover","tile":"-19,-3","source_id":"437630463",
		"source":[-4772.44,-697.11,-4773.34,-655.89,0.0,0.0,4.2,"Connecting Road","","437630463"],
		"anchors":[Vector2(-4772.44,-697.11),Vector2(-4773.34,-655.89)],
		"arms":[["437630237","800071255"],["437630462","800071254"]],
		"directions":["TF","FT"],
		# Longitudinal X offsets and widths from the georegistered aerial,
		# separate from lane count and the GIS fallback "Connecting Road" width.
		"offsets":[-2.4,-1.4],"half_width":[11.4,14.1],"throat_half_m":4.9}
]


## Before lane, terrain, public GPS and cartography indexing. No inferred
## access restrictions or name-based discovery: every source and port must
## still match the reviewed evidence.
static func extract(roads:Dictionary,base_sha:String)->Array[Dictionary]:
	var result:Array[Dictionary]=[]
	if base_sha!=GIS_SHA or FileAccess.get_sha256(MUNICIPAL)!=MUNICIPAL_SHA:
		return result
	for recipe:Dictionary in REGISTRY:
		var rows:Array=roads.get(recipe.tile,[])
		var match_:=[]
		for row:Array in rows:
			if row.size()>10 and row.slice(0,10)==recipe.source 					and row[10].get("nys_fcc","")=="A73" and row[10].get("nys_jurisdiction","")=="12" 					and row[10].get("road_class","")=="service":
				match_.append(row)
		if match_.size()!=1:
			continue
		var bound:Array=[]
		for i:int in 2:
			bound.append(_port_arms(roads,recipe,i,match_[0]))
		if bound[0].size()!=2 or bound[1].size()!=2:
			continue
		result.append({"recipe":recipe,"bound":bound})
		rows.erase(match_[0])
	return result


static func _port_arms(roads:Dictionary,recipe:Dictionary,side:int,source:Array)->Array:
	var anchor:Vector2=recipe.anchors[side]
	var here:=Vector2i((anchor/256.0).floor())
	var accepted:Array=[]
	var names:Array=[]
	for z:int in range(here.y-1,here.y+2):
		for x:int in range(here.x-1,here.x+2):
			for row:Array in roads.get("%d,%d"%[x,z],[]):
				if row.size()<10 or row==source:
					continue
				for end:int in [0,2]:
					if Vector2(row[end],row[end+1]).distance_squared_to(anchor)>EPS*EPS 							or absf(float(row[4 if end==0 else 5]))>.001:
						continue
					var id:=str(row[9])
					if row[7]!="I-490" or row[8]!=recipe.directions[side] 							or id not in recipe.arms[side] or names.has(id):
						return []
					names.append(id)
					accepted.append(row)
	return accepted


## Publish the exact same restricted triangles to the ordinary surface
## renderer, collider and bake exporter. No approach pads or branch stripes
## are cut from the two intact carriageways, only the median gap is filled.
static func compile(extracted:Array[Dictionary],by_tile:Dictionary,sample:Callable)->int:
	var complete:=0
	for entry:Dictionary in extracted:
		var patch:=build_patch(entry,sample)
		if patch.is_empty():
			continue
		by_tile.get_or_add(entry.recipe.tile,[]).append(patch)
		complete+=1
	return complete


static func build_patch(entry:Dictionary,sample:Callable)->Dictionary:
	var recipe:Dictionary=entry.recipe
	var anchor_a:Vector2=recipe.anchors[0]
	var anchor_b:Vector2=recipe.anchors[1]
	var along:=anchor_a.direction_to(anchor_b)
	var axis:=Vector2(along.y,-along.x)
	var centre:Vector2=(anchor_a+anchor_b)*.5
	var first:=_shoulder(entry.bound[0],sample,along,axis,centre,float(recipe.offsets[0]),float(recipe.half_width[0]))
	var second:=_shoulder(entry.bound[1],sample,-along,axis,centre,float(recipe.offsets[1]),float(recipe.half_width[1]))
	if first.size()<2 or second.size()<2:
		return {}
	var first_u:=_fractions(first,axis)
	var second_u:=_fractions(second,axis)
	var united:=first_u.duplicate()
	united.append_array(second_u)
	united.sort()
	var stations:= PackedFloat32Array()
	for q:float in united:
		if stations.is_empty() or q-stations[-1]>.000007:
			stations.append(q)
	var rows:Array[PackedVector3Array]=[]
	var fascia:=PackedVector3Array()
	var faces:=PackedVector3Array()
	var outer:=PackedVector2Array()
	const DEPTHS := [0.0,.08,.17,.28,.39,.50,.61,.72,.83,.92,1.0]
	var gap:=(_xz(_at(first,first_u,.5))-_xz(_at(second,second_u,.5))).length()
	if gap<4.5 or gap>38.0:
		return {}
	for depth:float in DEPTHS:
		var group:=PackedVector3Array()
		var shape:=smoothstep(0.0,.42,depth)*(1.0-smoothstep(.58,1.0,depth))
		var nominal:=lerpf(float(recipe.half_width[0]),float(recipe.half_width[1]),depth)
		for u:float in stations:
			var start:=_at(first,first_u,u)
			var end:=_at(second,second_u,u)
			var at:=start.lerp(end,depth)
			# End plates fully share the actual sampled asphalt shoulder.
			# The middle taper follows a single no-marking service ribbon.
			var contraction:float=(u*2.0-1.0)*(nominal-float(recipe.throat_half_m))*shape
			at-=Vector3(axis.x,0.0,axis.y)*contraction
			group.append(at)
		rows.append(group)
	# Preserve every actual shoulder knot in the projected polygon, not
	# just a chord across the outer corners of a curved carriageway.
	for p:Vector3 in rows[0]:
		outer.append(_xz(p))
	for i:int in range(1,rows.size()):
		outer.append(_xz(rows[i][-1]))
	for j:int in range(rows[-1].size()-2,-1,-1):
		outer.append(_xz(rows[-1][j]))
	for i:int in range(rows.size()-2,0,-1):
		outer.append(_xz(rows[i][0]))
	var bounds:=Rect2(outer[0],Vector2.ZERO)
	for q:Vector2 in outer:
		bounds=bounds.expand(q)
	for i:int in range(1,rows.size()):
		var prev:=rows[i-1]
		var next:=rows[i]
		fascia.append(next[0])
		fascia.append(prev[0])
		fascia.append(prev[-1])
		fascia.append(next[-1])
		for j:int in range(1,stations.size()):
			var a:=prev[j-1]
			var b:=prev[j]
			var c:=next[j-1]
			var d:=next[j]
			if not _top(faces,a,b,c) or not _top(faces,b,d,c):
				return {}
	return {"faces":faces,"fascia":fascia,"corners":[],"ports":0,
		"center":(_at(first,first_u,.5)+_at(second,second_u,.5))*.5,
		"road_class":CLASS,"source_id":recipe.source_id,"site":recipe.id,"polygon":outer,
		"bounds":bounds,"mouth_a":first,"mouth_b":second,"gap_m":gap}


static func _shoulder(bound:Array,sample:Callable,median:Vector2,axis:Vector2,center:Vector2,
		offset:float,half_m:float)->PackedVector3Array:
	var all:Array[Vector3]=[]
	for row:Array in bound:
		var frames:Array=sample.call(row,{},false)
		for frame:Dictionary in frames:
			var a:Vector3=frame.left
			var b:Vector3=frame.right
			var inner:=a if _xz(a-b).dot(median)>0.0 else b
			all.append(inner)
	all.sort_custom(func(a:Vector3,b:Vector3)->bool:return _xz(a).dot(axis)<_xz(b).dot(axis))
	var clean:=PackedVector3Array()
	for p:Vector3 in all:
		if clean.is_empty() or _xz(p-clean[-1]).dot(axis)>.001:
			clean.append(p)
		elif p.distance_to(clean[-1])>.018:
			return PackedVector3Array() # do not stitch unequal road ends
	if clean.size()<2:
		return PackedVector3Array()
	var station:=center.dot(axis)+offset
	var lo:=station-half_m
	var hi:=station+half_m
	if lo<_xz(clean[0]).dot(axis) or hi>_xz(clean[-1]).dot(axis):
		return PackedVector3Array()
	var out:=PackedVector3Array([_at_station(clean,axis,lo)])
	for p:Vector3 in clean:
		var at:=_xz(p).dot(axis)
		if at>lo+.002 and at<hi-.002:
			out.append(p)
	out.append(_at_station(clean,axis,hi))
	return out


static func _at_station(points:PackedVector3Array,axis:Vector2,x:float)->Vector3:
	for i:int in range(1,points.size()):
		var a:=_xz(points[i-1]).dot(axis)
		var b:=_xz(points[i]).dot(axis)
		if x<=b:
			return points[i-1].lerp(points[i],clampf((x-a)/maxf(.0001,b-a),0.0,1.0))
	return points[-1]


static func _fractions(points:PackedVector3Array,axis:Vector2)->PackedFloat32Array:
	var lo:=_xz(points[0]).dot(axis)
	var span:=_xz(points[-1]).dot(axis)-lo
	var out:=PackedFloat32Array()
	for p:Vector3 in points:
		out.append(clampf((_xz(p).dot(axis)-lo)/maxf(.0001,span),0.0,1.0))
	return out


static func _at(points:PackedVector3Array,stations:PackedFloat32Array,u:float)->Vector3:
	for i:int in range(1,stations.size()):
		if u<=stations[i]:
			return points[i-1].lerp(points[i],clampf((u-stations[i-1])/maxf(.00001,stations[i]-stations[i-1]),0.0,1.0))
	return points[-1]


static func _top(faces:PackedVector3Array,a:Vector3,b:Vector3,c:Vector3)->bool:
	var cross:Vector3=(b-a).cross(c-a)
	# All stations are ordered consistently in XZ; a folded cell is never
	# allowed to become a duplicate face or vertical curb.
	if cross.y>=-.00001 or Vector2(cross.x,cross.z).length()/absf(cross.y)>.12:
		return false
	faces.append(a)
	faces.append(b)
	faces.append(c)
	return true


static func _xz(v:Vector3)->Vector2:
	return Vector2(v.x,v.z)
