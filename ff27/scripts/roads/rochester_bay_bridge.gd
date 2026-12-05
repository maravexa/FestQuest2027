## Irondequoit Bay Bridge (NY-104): one continuous under-deck structure,
## two independent paved courses. Stations are image-fitted art, not survey.
extends RefCounted

const Lanes=preload("res://ff27/scripts/roads/rochester_highway_lanes.gd")
const BIN:="1052239"
const WEST:=6255.0
const EAST:=6949.0
const BOUNDS:=Rect2(6246.,-6444.,716.,222.)
const TILE:=256.0
const MAIN_WEST:=6531.
const MAIN_EAST:=6672.
const PIERS:=[6285.,6352.,6415.,6474.,MAIN_WEST,MAIN_EAST,6741.,6804.,6869.,6931.]
const STEEL:=Color(.43,.51,.48)
const TIE:=Color(.35,.41,.39)
const CONCRETE:=Color(.63,.61,.55)
const DECK_EDGE:=Color(.57,.56,.52)
const COURSES:={"437616377":true,"437616319":true,"437616196":true,
	"448344616":true,"448344617":true,"448344619":true,"448344620":true,
	"437615704":true,"437615726":true}


static func source_needed(r:Array)->bool:
	return r.size()>=10 and str(r[7])=="S-104" and COURSES.has(str(r[9])) \
		and maxf(r[0],r[2])>=WEST and minf(r[0],r[2])<=EAST


static func owns(r:Array,p:Vector2)->bool:
	return source_needed(r) and p.x>=WEST-.001 and p.x<=EAST+.001


## West approach tags are topology, not whether the road has a deck.
## The first unequivocal 2018 class-17 return on the south carriageway
## is at x=6263.05. Keep the adjoining class-2 fill's normal shoulder.
static func replaces_shoulder_bank(r:Array,mid:Vector3,terrain:Callable)->bool:
	var p:=Vector2(mid.x,mid.z)
	if p.x<6263.05 or not owns(r,p) or str(r[9]) not in ["437616319","437616196"]:return false
	if not terrain.is_valid():return false
	var foot:=float(terrain.call(p))
	return is_finite(foot) and mid.y-foot>1.45


static func add(members:Array,bins:Dictionary,rails:Array,origin:Vector2,roads:Dictionary,
		frame:Callable,ground:Callable,foot_ok:Callable)->Dictionary:
	if not Rect2(origin,Vector2.ONE*TILE).intersects(BOUNDS,true):return {}
	var courses:Array=[[],[]]
	var upper:Dictionary={}
	for ix in range(floori(BOUNDS.position.x/TILE),floori(BOUNDS.end.x/TILE)+1):
		for iz in range(floori(BOUNDS.position.y/TILE),floori(BOUNDS.end.y/TILE)+1):
			for r:Array in roads.get("%d,%d"%[ix,iz],[]):
				if not source_needed(r):continue
				# The two source course directions are opposing. Do not
				# use road tiers here: the west deck has zero-grade tags.
				courses[0 if float(r[2])>float(r[0]) else 1].append(r)
				upper[str(r[9])]=true
	var stations:Array=[WEST,EAST]
	stations.append_array(PIERS)
	# Split the long chords into truss panels, preserving pier stations
	# and normal-width seams in the crossed tiles.
	for i:int in range(1,73):
		stations.append(lerpf(WEST,EAST,float(i)/73.))
	stations.sort()
	var frames:Array=[]
	for x:float in stations:
		var north:=_at(courses[0],x,frame)
		var south:=_at(courses[1],x,frame)
		if north.is_empty() or south.is_empty():return {}
		var nmid:=Vector3(north.mid)
		var smid:=Vector3(south.mid)
		if nmid.distance_to(smid)<10.5 or nmid.distance_to(smid)>17.5 \
				or absf(nmid.y-smid.y)>.60 or nmid.y<97. or nmid.y>105.:
			return {} # Fail closed on revised source or profile.
		var nleft:=Vector3(north.left)
		var nright:=Vector3(north.right)
		var sleft:=Vector3(south.left)
		var sright:=Vector3(south.right)
		var outer_n:Vector3=nleft if nleft.z<nright.z else nright
		var inner_n:Vector3=nright if nleft.z<nright.z else nleft
		var outer_s:Vector3=sleft if sleft.z>sright.z else sright
		var inner_s:Vector3=sright if sleft.z>sright.z else sleft
		var lateral:Vector3=(outer_s-outer_n)
		lateral.y=0.
		lateral=lateral.normalized()
		var base:Vector3=(outer_n+outer_s)*.5
		# Mechanical deck edge is below both crowned asphalt edges.
		base.y=minf(outer_n.y,outer_s.y)
		var top:=base-Vector3.UP*.66
		var bottom:=top-Vector3.UP*_depth(x)
		frames.append({"base":base,"n":outer_n,"s":outer_s,"mid":(inner_n+inner_s)*.5,
			"side":lateral,"top":top,"bottom":bottom,"row":north.row,"owner":north.owner,"x":x})
	var before:=members.size()
	var piers:=0
	var abutments:=0
	var rails_before:=rails.size()
	for i:int in range(frames.size()):
		var a:Dictionary=frames[i]
		if i+1<frames.size():
			var b:Dictionary=frames[i+1]
			if _tile_owner(origin,Vector2(a.owner).lerp(b.owner,.5)):
				_panel(members,rails,a,b,i)
		if not _tile_owner(origin,a.owner):continue
		if float(a.x) in PIERS:
			if _pier(members,a,ground,foot_ok,upper):piers+=1
		elif a.x in [WEST,EAST]:
			if _abutment(members,a,ground,foot_ok,upper):abutments+=1
	if members.size()==before and rails.size()==rails_before:return {}
	bins[BIN]=true
	return {"pier_lines":piers,"abutments":abutments,"barrier_segments":rails.size()-rails_before,
		"members":members.size()-before}


static func _at(rows:Array,x:float,sample:Callable)->Dictionary:
	for r:Array in rows:
		var a:=Vector2(r[0],r[1])
		var b:=Vector2(r[2],r[3])
		if x<minf(a.x,b.x)-.00002 or x>maxf(a.x,b.x)+.00002 or not Lanes.has(r):continue
		var source:=a.lerp(b,clampf((x-a.x)/(b.x-a.x),0.,1.))
		var frame:Dictionary=sample.call(r,source)
		if not frame.is_empty():
			# Own at the exact north-carriageway source axis. The centre of
			# the combined bridge can sit in an adjacent scenery-only tile.
			frame["owner"]=source
			frame["row"]=r
			return frame
	return {}


static func _panel(members:Array,rails:Array,a:Dictionary,b:Dictionary,i:int)->void:
	var side:Vector3=a.side
	var side1:Vector3=b.side
	var width:=0.5*(Vector3(a.n).distance_to(a.s)+Vector3(b.n).distance_to(b.s))
	_member(members,Vector3(a.base)-Vector3.UP*.295,Vector3(b.base)-Vector3.UP*.295,
		width+.45,.55,DECK_EDGE,false)
	# Two outboard continuous painted trusses with one lattice bay per
	# panel and transverse floor ties. Keep all members below the deck.
	var offset:=clampf(width*.38,7.0,10.6)
	for sign_:float in [-1.,1.]:
		var upper0:=Vector3(a.top)+side*offset*sign_
		var upper1:=Vector3(b.top)+side1*offset*sign_
		var lower0:=Vector3(a.bottom)+side*offset*sign_
		var lower1:=Vector3(b.bottom)+side1*offset*sign_
		_member(members,upper0,upper1,.45,.65,STEEL,false,true)
		_member(members,lower0,lower1,.58,.75,STEEL,false,true)
		_member(members,upper0,lower0,.32,.37,TIE,false,true)
		_member(members,upper0 if i%2==0 else lower0,lower1 if i%2==0 else upper1,.32,.40,STEEL,false,true)
	_member(members,Vector3(a.top)-side*offset,Vector3(a.top)+side*offset,.38,.60,TIE,false,true)
	if i%2==0:
		_member(members,Vector3(a.bottom)-side*offset,Vector3(a.bottom)+side*offset,.31,.40,TIE,false,true)
		_member(members,Vector3(a.bottom)-side*offset,Vector3(b.bottom)+side1*offset,.29,.31,TIE,false,true)
	# Two outboard rails anchored to the real edges; a SINGLE concrete
	# median shields both opposing kerbs. It never follows an invented
	# middle lane or puts two rails in the narrow central deck joint.
	for band:Array in [["n",-.19,-1.],["s",.19,1.],["mid",0.,1.]]:
		var pa:=Vector3(a[band[0]])+side*float(band[1])
		var pb:=Vector3(b[band[0]])+side1*float(band[1])
		rails.append({"a":pa,"b":pb,"out_a":side*float(band[2]),"out_b":side1*float(band[2]),
			"wrapped_walk":false,"steel":false,"sta0":a.x-WEST,"sta1":b.x-WEST,"id":BIN,"row":a.row})


static func _depth(x:float)->float:
	# Flat outer trusses, arch rising toward mid-channel, and half-arches
	# through its two flanking spans. The road's gentle grade is untouched.
	if x>=MAIN_WEST and x<=MAIN_EAST:
		var u:=inverse_lerp(MAIN_WEST,MAIN_EAST,x)
		return 3.1+7.6*pow(absf(2.*u-1.),1.72)
	if x>=6474. and x<MAIN_WEST:return 3.1+7.6*smoothstep(6474.,MAIN_WEST,x)
	if x>MAIN_EAST and x<=6741.:return 3.1+7.6*(1.-smoothstep(MAIN_EAST,6741.,x))
	return 3.1


static func _pier(out:Array,f:Dictionary,ground:Callable,foot_ok:Callable,upper:Dictionary)->bool:
	var top:=Vector3(f.bottom)-Vector3.UP*.50
	var side:Vector3=f.side
	var center:=Vector2(top.x,top.z)
	if not foot_ok.call(center,f.row,top.y,upper,11.5,true):return false
	var bases:Array=[]
	for side_sign:float in [-1.,1.]:
		var shaft:=top+side*side_sign*5.0
		var g:=float(ground.call(Vector2(shaft.x,shaft.z)))
		if not is_finite(g) or top.y-g<.65:return false
		bases.append([shaft,g-.45])
	# Shaft feet meet the existing world surface. No claimed bathymetry or
	# water depth; the visible concrete continues below the water reveal.
	for site:Array in bases:
		var p:Vector3=site[0]
		var foundation_y:float=site[1]
		_member(out,Vector3(p.x,foundation_y,p.z),p,4.35,4.9,CONCRETE,true)
		_member(out,Vector3(p.x,foundation_y,p.z),Vector3(p.x,minf(p.y-.35,foundation_y+1.45),p.z),
			6.35,7.1,CONCRETE,true)
	_member(out,top-side*10.7,top+side*10.7,3.6,1.14,CONCRETE,true)
	return true


static func _abutment(out:Array,f:Dictionary,ground:Callable,foot_ok:Callable,upper:Dictionary)->bool:
	var top:=Vector3(f.base)-Vector3.UP*.52
	var side:Vector3=f.side
	var center:=Vector2(top.x,top.z)
	if not foot_ok.call(center,f.row,top.y,upper,13.0,true):return false
	var g:=float(ground.call(center))-.55
	if not is_finite(g) or top.y<g+.12:return false
	var middle:=Vector3(top.x,0.5*(top.y+g),top.z)
	var wing:=Vector3(f.n).distance_to(f.s)*.48
	_member(out,middle-side*wing,middle+side*wing,3.8,top.y-g,CONCRETE,true)
	return true


static func _tile_owner(origin:Vector2,p:Vector2)->bool:
	return Rect2(origin,Vector2.ONE*TILE).has_point(p)


static func _member(out:Array,a:Vector3,b:Vector3,w:float,d:float,col:Color,solid:bool,steel:bool=false)->void:
	if a.distance_squared_to(b)>.001:
		out.append([a,b,w,d,col,solid,steel])
