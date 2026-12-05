## Inventory-special families on survey-fitted pavement. Geometry is fitted
## scenery, not an as-built model. Emit only into the owning streamed tile.
extends RefCounted

const ARCH := "2211310"
const TRUSS := "2211300"
const PONY := "4443380"
const BARREL := "1095710"
# Ends follow the class-17 return footprint / covered arch inventory, not
# the official point (often a surveyed reference near one end, not the centre).
const SPECS := {
	ARCH:[Vector2(-1263.66,-3167.20),Vector2(-1040.42,-3175.30),["Driving Park Avenue","Avenue E"],30],
	TRUSS:[Vector2(-635.,-1411.8),Vector2(-394.,-1551.8),["Smith Street"],30],
	PONY:[Vector2(-5128.,-1482.60),Vector2(-5092.,-1481.31),["S-31"],8],
	BARREL:[Vector2(6925.3,2840.95),Vector2(6934.65,2839.6),["S-441"],10],
}
const CARRIERS:={"437624054":true,"437624057":true,"437624085":true,"441641434":true,"441641438":true,
	"437627813":true,"437627934":true,"437658734":true,"437658736":true,"437658742":true,"437658973":true,
	"442400519":true,"437628158":true,"437628163":true,"437628165":true,"437990157":true,
	"437638993":true,"442400593":true}
const STEEL:=Color(.44,.32,.25)
const LATTICE:=Color(.39,.46,.45)
const CANAL:=Color(.39,.49,.43)
const FOOT:=Color(.67,.65,.60)
const SKIN:=Color(.61,.61,.55)
const GUARD:=Color(.69,.70,.67)

static func relevant(origin:Vector2,id:String)->bool:
	var spec:Array=SPECS[id];var a:Vector2=spec[0];var b:Vector2=spec[1]
	return Rect2(origin,Vector2(256,256)).intersects(Rect2(a.min(b),a.max(b)-a.min(b)).grow(18),true)

static func owns(row:Array,p:Vector2)->bool:
	if row.size()<10 or not CARRIERS.has(str(row[9])):return false
	for id:String in SPECS:
		var s:Array=SPECS[id];var a:Vector2=s[0];var b:Vector2=s[1]
		if row[7] in s[2] and p.x>=a.x and p.x<=b.x and p.distance_squared_to(Geometry2D.get_closest_point_to_segment(p,a,b))<100:
			return true
	return false

static func source_needed(row:Array)->bool:
	if row.size()<10 or not CARRIERS.has(str(row[9])):return false
	var a:=Vector2(row[0],row[1]);var b:=Vector2(row[2],row[3])
	for id:String in SPECS:
		var s:Array=SPECS[id];var left:Vector2=s[0];var right:Vector2=s[1]
		if row[7] in s[2] and minf(a.x,b.x)<=right.x and maxf(a.x,b.x)>=left.x and (Geometry2D.get_closest_point_to_segment(left.lerp(right,.5),a,b)).distance_to(left.lerp(right,.5))<left.distance_to(right)*.52+10: return true
	return false

static func add(plans:Array,bins:Dictionary,origin:Vector2,roads:Dictionary,sample_frame:Callable,ground:Callable,foot_ok:Callable)->void:
	for id:String in SPECS:
		if not relevant(origin,id):continue
		var s:Array=SPECS[id];var a:Vector2=s[0];var b:Vector2=s[1]
		var axis:=a.direction_to(b);var side:=Vector3(-axis.y,0,axis.x)
		var rows:Array=[];var upper:Dictionary={}
		var lo:=Vector2i((a.min(b)/256).floor())-Vector2i.ONE;var hi:=Vector2i((a.max(b)/256).floor())+Vector2i.ONE
		for ix in range(lo.x,hi.x+1):
			for iz in range(lo.y,hi.y+1):
				for r:Array in roads.get("%d,%d"%[ix,iz],[]):
					if r.size()>=10 and CARRIERS.has(str(r[9])) and r[7] in s[2] and maxf(r[0],r[2])>=a.x-.01 and minf(r[0],r[2])<=b.x+.01:
						rows.append(r);upper[str(r[9])]=true
		var frames:Array=[];var divisions:int=s[3]
		for k in range(divisions+1):
			var approx:=a.lerp(b,float(k)/divisions);var best:=INF;var selected:Array=[];var xy:=Vector2.ZERO
			for row:Array in rows:
				var aa:=Vector2(row[0],row[1]);var bb:=Vector2(row[2],row[3])
				if absf(bb.x-aa.x)<.01 or approx.x<minf(aa.x,bb.x)-.01 or approx.x>maxf(aa.x,bb.x)+.01:continue
				var center:=aa.lerp(bb,clampf((approx.x-aa.x)/(bb.x-aa.x),0,1))
				if center.distance_squared_to(approx)<best:best=center.distance_squared_to(approx);selected=row;xy=center
			if best>8*8:break
			var f:Dictionary=sample_frame.call(selected,xy)
			if f.is_empty():break
			var mid:Vector3=f.mid
			frames.append([mid,Vector3(f.left).distance_to(f.right)*.5,selected])
		if frames.size()!=divisions+1:continue # fail closed on changed / edited geometry
		var old_count:=plans.size()
		for k in range(divisions+1):
			var t:=float(k)/divisions;var x:Vector3=frames[k][0];var w:float=frames[k][1]
			var tn:=minf(1.,float(k+1)/divisions);var xn:Vector3=frames[mini(k+1,divisions)][0];var wn:float=frames[mini(k+1,divisions)][1]
			for sign_:float in [-1.,1.]:
				var arm:=side*sign_
				var top:=x+arm*(w-.42)-Vector3.UP*.44;var top1:=xn+arm*(wn-.42)-Vector3.UP*.44
				var lower:=top-Vector3.UP*_depth(id,t);var lower1:=top1-Vector3.UP*_depth(id,tn)
				if k<divisions and id!=BARREL:
					_member(plans,origin,top,top1,.42,.62,STEEL if id==ARCH else LATTICE,false)
					# Concrete deck seal + parapet are continuous across the map row
					# boundary, including Driving Park where its route name changes.
					if sign_<0:_member(plans,origin,x-Vector3.UP*.23,xn-Vector3.UP*.23,w+wn-.05,.32,SKIN,false)
					var edge:=x+arm*(w+.18);var edge1:=xn+arm*(wn+.18)
					var rail_y:=0.73 if id!=PONY else .92
					_member(plans,origin,edge+Vector3.UP*rail_y,edge1+Vector3.UP*rail_y,.22,.23,GUARD,true)
					_member(plans,origin,edge+Vector3.UP*.03,edge+Vector3.UP*rail_y,.22,.22,GUARD,true)
				match id:
					ARCH:
						# Three parallel ribs under the road; the 1988 structure has
						# one main steel deck arch, not a chain of four identical arches.
						if k>=5 and k<=25:
							if k<25:
								_member(plans,origin,lower,lower1,.86,1.25,STEEL,true)
								if sign_<0:_member(plans,origin,x-Vector3.UP*(.44+_depth(id,t)),xn-Vector3.UP*(.44+_depth(id,tn)),.86,1.25,STEEL,true)
							if k%2==1:
								_member(plans,origin,lower,top,.53,.58,STEEL,true)
								if sign_<0:_member(plans,origin,lower,lower+side*(w-.42)*2,.43,.48,STEEL,false)
						if k in [0,5,25,30]:_foundation(plans,origin,lower if k in [5,25] else top,frames[k][2],upper,ground,foot_ok,2.8)
					TRUSS:
						if k<divisions:
							_member(plans,origin,lower,lower1,.52,.58,LATTICE,true)
							_member(plans,origin,top if k%2==0 else lower,lower1 if k%2==0 else top1,.35,.38,LATTICE,true)
						if k%2==0:
							_member(plans,origin,lower,top,.34,.38,LATTICE,true)
							if sign_<0:_member(plans,origin,lower,lower+side*(w-.42)*2,.33,.36,LATTICE,false)
						if k in [0,5,24,30]:_foundation(plans,origin,lower,frames[k][2],upper,ground,foot_ok,2.6)
					PONY:
						var high:=x+arm*(w+.32)+Vector3.UP*_pony(t);var high1:=xn+arm*(wn+.32)+Vector3.UP*_pony(tn)
						var chord:=x+arm*(w+.32)+Vector3.UP*.13;var chord1:=xn+arm*(wn+.32)+Vector3.UP*.13
						if k<divisions:
							_member(plans,origin,high,high1,.24,.28,CANAL,true)
							_member(plans,origin,chord if k%2==0 else high,high1 if k%2==0 else chord1,.18,.20,CANAL,true)
						_member(plans,origin,chord,high,.16,.19,CANAL,true)
						if k in [0,8]:_foundation(plans,origin,top,frames[k][2],upper,ground,foot_ok,1.4)
					BARREL:
						# Concrete arch barrel and headwalls (10 slices). No piers
						# or arbitrary block in the creek opening; no terrain carving.
						var depth:=_depth(id,t);var yy:=x.y-depth
						var mouth:=Vector3(x.x,yy,x.z)+arm*(w+1.6)
						var mouth1:=Vector3(xn.x,xn.y-_depth(id,tn),xn.z)+arm*(wn+1.6)
						if k<divisions:
							_member(plans,origin,mouth,mouth1,.75,.48,FOOT,true)
							if sign_<0:_member(plans,origin,x-Vector3.UP*depth,xn-Vector3.UP*_depth(id,tn),w+wn+3.0,.32,FOOT,true)
						if k in [0,10]:_foundation(plans,origin,mouth,frames[k][2],upper,ground,foot_ok,1.1)
		if plans.size()>old_count:bins[id]=true

static func _depth(id:String,t:float)->float:
	if id==ARCH:return 2.45+23.*pow((t-.5)/(10./30.),2.0)
	if id==BARREL:return .88+2.35*(1.-sqrt(maxf(0.,1.-pow(2.*t-1.,2.0))))
	return 2.8+5.9*maxf(exp(-pow((t-.17)/.13,2.)),exp(-pow((t-.80)/.13,2.)))

static func _pony(t:float)->float:
	return .75+2.1*clampf(minf(t,1.-t)/.225,0.,1.)

static func _member(out:Array,origin:Vector2,a:Vector3,b:Vector3,width:float,height:float,tint:Color,solid:bool)->void:
	if a.distance_squared_to(b)<.0001:return
	var center:Vector3=a.lerp(b,.5);var tile:=Vector2i((Vector2(center.x,center.z)/256.).floor())
	if tile!=Vector2i((origin/256.).round()):return
	out.append([a,b,width,height,tint,solid])

static func _foundation(out:Array,origin:Vector2,top:Vector3,r:Array,upper:Dictionary,ground:Callable,ok:Callable,width:float)->void:
	var p:=Vector2(top.x,top.z);var base:=float(ground.call(p))-.40
	if base>top.y-.10 or not ok.call(p,r,top.y,upper,width*.55):return
	_member(out,origin,Vector3(p.x,base,p.y),top,width,width,FOOT,true)
