## Sidewalk-specific curb frame for a tiny road chord between ordinary
## same-grade continuations. Its native pavement rails do not move.
## Both neighbor tiles resolve the same two endpoint axes from topology.
extends RefCounted

const Kit := preload("res://ff27/scripts/roads/rochester_surface_kit.gd")
const SHORT_M := .85
const FEATHER_M := 1.65


static func for_run(row:Array,sections:Array,topology:RefCounted,sample:Callable,
		cache:Dictionary,crossings:Dictionary)->Dictionary:
	var result:Dictionary={}
	if sections.size()<2 or not Kit.eligible_walk(row):
		return result
	if _length(row)<=SHORT_M:
		var shared:=_axes(row,sections,topology,sample,cache,crossings)
		if not shared.is_empty():
			result={"start":shared,"end":shared,"short":true}
		return result
	for start:bool in [true,false]:
		var other:=_peer(row,start,topology,crossings)
		if other.is_empty() or _length(other.row)>SHORT_M:
			continue
		var shared:=_axes(other.row,[],topology,sample,cache,crossings)
		if shared.is_empty():
			continue
		var frame:Dictionary=sections[0 if start else -1]
		var peer_sections:Array=cache[other.row].sections
		var mate:Dictionary=peer_sections[0 if other.start else -1]
		if not _weld(frame,mate,start==other.start):
			continue
		result["start" if start else "end"]={1:shared[-1],-1:shared[1]} if start==other.start else shared
	return result


static func _axes(row:Array,frames:Array,topology:RefCounted,sample:Callable,
		cache:Dictionary,crossings:Dictionary)->Dictionary:
	if cache.has(row):
		return cache[row].axes
	var cached:Dictionary={"axes":{},"sections":[]}
	cache[row]=cached
	var ends:Array=[]
	for start:bool in [true,false]:
		var peer:=_peer(row,start,topology,crossings)
		# Consecutive short spans are a single bend. Never special-case
		# one chord inside that bend or force one offset through both.
		if peer.is_empty() or _length(peer.row)<=SHORT_M:
			return {}
		ends.append(peer)
	var s:Array=frames if not frames.is_empty() else sample.call(row,{},false)
	if s.size()<2:
		return {}
	for i:int in 2:
		var leg:Dictionary=ends[i]
		var peer:Array=sample.call(leg.row,{},false)
		if peer.size()<2 or not _weld(s[0 if i==0 else -1],peer[0 if leg.start else -1],bool(leg.start)==(i==0)):
			return {}
	var first:Dictionary=s[0]
	var last:Dictionary=s[-1]
	var out:Dictionary={}
	var across:=(_xz(first.left-first.right)+_xz(last.left-last.right)).normalized()
	for side:int in [1,-1]:
		var edge:String="left" if side==1 else "right"
		var rim:=_xz(last[edge]-first[edge])
		if rim.length()<.035:
			return {}
		var normal:=Vector2(-rim.y,rim.x).normalized()
		if normal.dot(across)*side<0.0:
			normal=-normal
		if normal.dot(across)*side<.97:
			return {}
		out[side]=normal
	cached.sections=s
	cached.axes=out
	return out


static func _peer(row:Array,start:bool,topology:RefCounted,crossings:Dictionary)->Dictionary:
	var port:Dictionary=topology.port(row,start)
	if port.kind!="through" or port.legs.size()!=2 or crossings.get(row,{}).has(start):
		return {}
	for leg:Dictionary in port.legs:
		if leg.row!=row and str(leg.row[9])==str(row[9]) and Kit.eligible_walk(leg.row) 				and not crossings.get(leg.row,{}).has(leg.start):
			return leg
	return {}


static func _weld(a:Dictionary,b:Dictionary,opposed:bool)->bool:
	var left:Vector3=b.right if opposed else b.left
	var right:Vector3=b.left if opposed else b.right
	return a.left.distance_to(left)<.004 and a.right.distance_to(right)<.004


static func _length(row:Array)->float:
	return Vector2(row[0],row[1]).distance_to(Vector2(row[2],row[3]))


static func _xz(v:Vector3)->Vector2:
	return Vector2(v.x,v.z)
