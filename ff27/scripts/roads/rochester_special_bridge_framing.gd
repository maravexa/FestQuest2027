## Inventory-special families on survey-fitted pavement. Geometry is fitted
## scenery, not an as-built model. Emit only into the owning streamed tile.
extends RefCounted

const ARCH := "2211310"
const TRUSS := "2211300"
const PONY := "4443380"
const BARREL := "1095710"
const COURT := "2211250"
const CHILI := "4443340"
const AIRPORT := "3368180"
# Ends follow the class-17 return footprint / covered arch inventory, not
# the official point (often a surveyed reference near one end, not the centre).
const SPECS := {
	ARCH:[Vector2(-1263.66,-3167.20),Vector2(-1040.42,-3175.30),["Driving Park Avenue","Avenue E"],30],
	TRUSS:[Vector2(-635.,-1411.8),Vector2(-394.,-1551.8),["Smith Street"],30],
	PONY:[Vector2(-5128.,-1482.60),Vector2(-5092.,-1481.31),["S-31"],8],
	BARREL:[Vector2(6925.3,2840.95),Vector2(6934.65,2839.6),["S-441"],10],
	COURT:[Vector2(220.05,-43.07),Vector2(374.58,-72.13),["Court Street"],100],
	CHILI:[Vector2(-4376.78,1271.17),Vector2(-4333.92,1251.95),["S-33A"],8],
	AIRPORT:[Vector2(-4964.75,2319.69),Vector2(-4937.06,2278.82),["East Entrance Road"],14],
}
const CARRIERS:={"437624054":true,"437624057":true,"437624085":true,"441641434":true,"441641438":true,
	"437627813":true,"437627934":true,"437658734":true,"437658736":true,"437658742":true,"437658973":true,
	"442400519":true,"437628158":true,"437628163":true,"437628165":true,"437990157":true,
	"437638993":true,"442400593":true,
	"442396581":true,"437632068":true,"437632050":true,"437631999":true,
	"437636178":true,"437636163":true,"437990223":true,
	"437990331":true,"437990332":true,"437638595":true}
const STEEL:=Color(.44,.32,.25)
const LATTICE:=Color(.39,.46,.45)
const CANAL:=Color(.39,.49,.43)
const FOOT:=Color(.67,.65,.60)
const SKIN:=Color(.61,.61,.55)
const GUARD:=Color(.69,.70,.67)
const COURT_STONE:=Color(.71,.63,.53)
const COURT_TRIM:=Color(.55,.45,.36)
const WEATHERING_STEEL:=Color(.32,.235,.17)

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
		var lo:=Vector2i((a.min(b)/256).floor())-Vector2i.ONE;var last_tile:=Vector2i((a.max(b)/256).floor())+Vector2i.ONE
		for ix in range(lo.x,last_tile.x+1):
			for iz in range(lo.y,last_tile.y+1):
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
			var local_side:Vector3=side
			if id==AIRPORT:
				local_side=Vector3(f.left)-Vector3(f.right)
				local_side.y=0.
				local_side=local_side.normalized()
				if local_side.dot(side)<0.:local_side=-local_side
			frames.append([mid,Vector3(f.left).distance_to(f.right)*.5,selected,local_side])
		if frames.size()!=divisions+1:continue # fail closed on changed / edited geometry
		# If a future source rebuild drops the fitted deck, don't put a
		# historical bridge shell on a different and possibly flooded level.
		var crown:Vector3=frames[divisions/2][0]
		if id==COURT and absf(crown.y-157.28)>.75:continue
		if id==CHILI and absf(crown.y-164.26)>.35:continue
		if id==AIRPORT and absf(crown.y-172.36)>.35:continue
		var old_count:=plans.size()
		for k in range(divisions+1):
			var t:=float(k)/divisions;var x:Vector3=frames[k][0];var w:float=frames[k][1]
			var tn:=minf(1.,float(k+1)/divisions);var xn:Vector3=frames[mini(k+1,divisions)][0];var wn:float=frames[mini(k+1,divisions)][1]
			for sign_:float in [-1.,1.]:
				var arm:Vector3=Vector3(frames[k][3])*sign_
				var arm1:Vector3=Vector3(frames[mini(k+1,divisions)][3])*sign_
				var top:=x+arm*(w-.42)-Vector3.UP*.44;var top1:=xn+arm1*(wn-.42)-Vector3.UP*.44
				var lower:=top-Vector3.UP*_depth(id,t);var lower1:=top1-Vector3.UP*_depth(id,tn)
				if k<divisions and id not in [BARREL,COURT,AIRPORT]:
					_member(plans,origin,top,top1,.42,.62,STEEL if id==ARCH else LATTICE,false)
					# Concrete deck seal + parapet are continuous across the map row
					# boundary, including Driving Park where its route name changes.
					if sign_<0:_member(plans,origin,x-Vector3.UP*.23,xn-Vector3.UP*.23,w+wn-.05,.32,SKIN,false)
					var edge:=x+arm*(w+.18);var edge1:=xn+arm1*(wn+.18)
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
					COURT:
						# Ten masonry arches from the state inventory, public
						# outline and aerial. Keep side paths/unknown dam pieces
						# separate; the apertures span the actual Genesee.
						var rim:=x+arm*(maxf(w+1.5,9.8));var rim1:=xn+arm1*(maxf(wn+1.5,9.8))
						if k<divisions:
							_member(plans,origin,rim+Vector3.UP*.42,rim1+Vector3.UP*.42,.50,.80,COURT_TRIM,true)
							if sign_<0:
								var soffit:=.95+2.4*(1.-_court_arc(k));var next_soffit:=.95+2.4*(1.-_court_arc(k+1))
								_arch_panel(plans,origin,x,xn,arm,arm1,maxf(w+1.5,9.8),maxf(wn+1.5,9.8),soffit,next_soffit)
						if k%10==0 and sign_<0:
							_foundation(plans,origin,x-Vector3.UP*3.0,frames[k][2],upper,ground,foot_ok,1.62,19.6,true)
					CHILI:
						# Cross-braced overhead steel distinct from Lyell's
						# open-top pony truss. Leave the full lane open below.
						var hi:=x+arm*(w+1.08)+Vector3.UP*6.2
						var hi1:=xn+arm1*(wn+1.08)+Vector3.UP*6.2
						var low:=x+arm*(w+1.08)+Vector3.UP*.13
						var low1:=xn+arm1*(wn+1.08)+Vector3.UP*.13
						if k<divisions:
							_member(plans,origin,hi,hi1,.29,.38,CANAL,true)
							_member(plans,origin,low,low1,.28,.36,CANAL,true)
							_member(plans,origin,hi if k%2==0 else low,low1 if k%2==0 else hi1,.25,.28,CANAL,true)
							if sign_<0:
								_member(plans,origin,hi,hi1+arm1*(-2.*(wn+1.08)),.19,.23,CANAL,true)
						_member(plans,origin,low,hi,.26,.29,CANAL,true)
						if sign_<0:_member(plans,origin,hi,hi-arm*(2.*(w+1.08)),.24,.34,CANAL,true)
						if k in [0,divisions]:_foundation(plans,origin,top,frames[k][2],upper,ground,foot_ok,1.45)
					AIRPORT:
						# New curved top-tangent steel framing. The concrete
						# edge follows each exact centreline tangent now that
						# both halves exist. Bearings stay out of NY-204.
						if k<divisions:
							var rail:=x+arm*(w+.28);var rail1:=xn+arm1*(wn+.28)
							_member(plans,origin,rail+Vector3.UP*.45,rail1+Vector3.UP*.45,.44,.9,SKIN,true)
							_member(plans,origin,top-Vector3.UP*.71,top1-Vector3.UP*.71,.37,.94,WEATHERING_STEEL,true)
							_member(plans,origin,top-arm*w*.47-Vector3.UP*.71,top1-arm1*wn*.47-Vector3.UP*.71,.35,.94,WEATHERING_STEEL,true)
							if sign_<0:_member(plans,origin,x-Vector3.UP*.22,xn-Vector3.UP*.22,w+wn+.1,.34,SKIN,false)
						if k in [0,divisions]:_foundation(plans,origin,top,frames[k][2],upper,ground,foot_ok,1.8)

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

static func _court_arc(step:int)->float:
	var t:=float(step%10)*.1
	return sqrt(maxf(0.,1.-pow(2.*t-1.,2.)))

# A closed variable-height barrel section matches both road slope and
# each curved opening. Batched as plain triangles with the existing kit.
static func _arch_panel(out:Array,origin:Vector2,x:Vector3,y:Vector3,a:Vector3,b:Vector3,w:float,v:float,u:float,q:float)->void:
	var mid:=x.lerp(y,.5)
	if Vector2i((Vector2(mid.x,mid.z)/256.).floor())!=Vector2i((origin/256.).round()):return
	var top:=x-Vector3.UP*.08;var end:=y-Vector3.UP*.08
	var verts:=PackedVector3Array([top+a*w,top-a*w,top-a*w-Vector3.UP*u,top+a*w-Vector3.UP*u,
		end+b*v,end-b*v,end-b*v-Vector3.UP*q,end+b*v-Vector3.UP*q])
	out.append([verts,COURT_STONE,true])

static func _foundation(out:Array,origin:Vector2,top:Vector3,r:Array,upper:Dictionary,ground:Callable,ok:Callable,width:float,across:float=-1.,allow_wet:bool=false)->void:
	var p:=Vector2(top.x,top.z);var base:=float(ground.call(p))-.40
	if base>top.y-.10 or not ok.call(p,r,top.y,upper,width*.55,allow_wet):return
	if across>0.:
		# Across-deck pier orientation is derived from the source axis
		# (unlike a round pier, rotate the wide fascia into the flow).
		var axis:=Vector2(r[0],r[1]).direction_to(Vector2(r[2],r[3]))
		var normal:=Vector3(-axis.y,0.,axis.x)
		var a:=top-normal*across*.5;var b:=top+normal*across*.5
		a.y=(base+top.y)*.5;b.y=a.y
		_member(out,origin,a,b,width,top.y-base,COURT_TRIM,true)
	else:
		_member(out,origin,Vector3(p.x,base,p.y),top,width,width,FOOT,true)
