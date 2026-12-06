## Trial the exact compiled lane pavement against the real stitched terrain.
## No production code, terrain packs, track profiles or game settings change.
extends Node

const Data := preload("res://ff27/scripts/rochester/rochester_load_data.gd")
const Envelope := preload("res://ff27/scripts/rochester/rochester_pavement_envelope.gd")
const Detail := preload("res://ff27/scripts/rochester/rochester_terrain_detail.gd")
const STRUCTURE := "res://docs/games/festquest-overworld/rochester-i490-ny204-structure-review.json"
const MAX_STEP_M := 16.0
# A bounded ground-only trial between class-2 survey controls +80, +118
# and +160. The original retained grade and bridge fascia are not modeled
# by this pass and this is not a production embankment.
const GROUND_TRIAL := Vector4(96.,108.,132.,149.)
const UPSTREAM := Vector4(-91.,-84.,-58.,-41.)

func _ready()->void:
	call_deferred("_run")

func _run()->void:
	var args:=OS.get_cmdline_user_args()
	var report:Variant=JSON.parse_string(FileAccess.get_file_as_string(args[0])) if args.size() in [1,2] else null
	var structure:Variant=JSON.parse_string(FileAccess.get_file_as_string(STRUCTURE))
	if not report is Dictionary or report.get("schema")!="fq-i490-tiled-pavement-review-1" 			or report.get("default_authority")!=false or not structure is Dictionary:
		get_tree().quit(2)
		return
	var d:=Data.new().prepare(false,null,2,[])
	if not d.error.is_empty():
		push_error(d.error)
		get_tree().quit(2)
		return
	var protection:=Vector2(float(structure.protected_structure_relative_m[0]),float(structure.protected_structure_relative_m[1]))
	var test_fill:=args.has("--ground-seat-trial") or args.has("--two-ground-approaches")
	var two_approaches:=args.has("--two-ground-approaches")
	var by_tier:Array=[]
	var failures:=0
	for tier:int in 3:
		var before:RefCounted=d.grade.independent_sampler()
		before._terrain_detail=Detail.new()
		if not before.configure_detail(tier,d.base_sha256,d.genesee.submerged_terrain):
			# Lowest tier deliberately leaves detail disabled.
			if tier>0:
				failures+=1
		var baseline:=Envelope.new()
		var capped:=Envelope.new()
		if not baseline.load_tier(tier,d.base_sha256) or not capped.load_tier(tier,d.base_sha256):
			get_tree().quit(2)
			return
		before.pavement_envelope=baseline
		var uncapped:RefCounted=before.independent_sampler()
		uncapped.pavement_envelope=null
		var after:RefCounted=before.independent_sampler()
		after.pavement_envelope=capped
		var guard:=_lattice_guard(report,protection,after)
		if two_approaches:
			_keep_open_gore(report,after,guard)
		var trial_frames:=_trial_frames(report,GROUND_TRIAL) if test_fill else []
		if two_approaches:
			trial_frames.append_array(_trial_frames(report,UPSTREAM))
		var masks:Array=[]
		for tile:String in report.tiles:
			for item:Array in report.tiles[tile]:
				var k:int=item[1]
				# Corner cells are also protected. A cut on ground is not
				# allowed to lower a coarse seam on the track deck below.
				if _protected(report,k,protection):
					continue
				masks.append(item[2])
		var t:=Time.get_ticks_usec()
		for tri:Array in masks:
			capped.add_authored_face(_v(tri[0]),_v(tri[1]),_v(tri[2]),after.divisions_at)
		var suppressed:=0
		for v:Vector2i in guard:
			if capped._authored.erase(v):
				suppressed+=1
		var ms:=float(Time.get_ticks_usec()-t)*.001
		if test_fill:
			after._surface_finalizer=_raised_sample.bind(d.genesee.submerged_terrain,trial_frames,guard)
		var count:=0
		var pokes_old:=0
		var pokes_new:=0
		var deep_seats:=0
		var before_deep:=0
		var unbaked_deep:=0
		var max_bake_drop:=0.0
		var core_count:=0
		var core_deep_before:=0
		var core_deep_after:=0
		var outside_trial_delta:=0.0
		var upstream_core_deep_before:=0
		var upstream_core_deep_after:=0
		var gore_fill_max:=0.0
		var deep_bins:Dictionary={}
		var structure_delta:=0.0
		var protected_samples:=0
		var support_gap:=0.0
		var grounded_support_probe_delta:=0.0
		for tile:String in report.tiles:
			for item:Array in report.tiles[tile]:
				var k:int=item[1]
				var tri:Array=item[2]
				var keep:=_protected(report,k,protection)
				var a:=_v(tri[0]);var b:=_v(tri[1]);var c:=_v(tri[2])
				for u:int in range(4):
					for v:int in range(4-u):
						var p:=a+(b-a)*(float(u)/3.0)+(c-a)*(float(v)/3.0)
						var at:=Vector2(p.x,p.z)
						var old:float=before.triangle_height(at)
						var now:float=after.triangle_height(at)
						if keep:
							protected_samples+=1
							structure_delta=maxf(structure_delta,absf(now-old))
						else:
							count+=1
							pokes_old+=int(old-p.y>.005)
							pokes_new+=int(now-p.y>.005)
							deep_seats+=int(p.y-now>.65)
							before_deep+=int(p.y-old>.65)
							var base:float=uncapped.triangle_height(at)
							unbaked_deep+=int(p.y-base>.65)
							max_bake_drop=maxf(max_bake_drop,base-old)
							if p.y-now>.65:
								var bin:=floori(float(report.rows[k].s)/20.0)*20
								deep_bins[bin]=int(deep_bins.get(bin,0))+1
							support_gap=maxf(support_gap,p.y-now)
							grounded_support_probe_delta=maxf(grounded_support_probe_delta,now-old)
							var s:float=report.rows[k].s
							if s>GROUND_TRIAL.y+.625 and s<GROUND_TRIAL.z-.625:
								core_count+=1
								core_deep_before+=int(p.y-old>.65)
								core_deep_after+=int(p.y-now>.65)
							if s>UPSTREAM.y+.625 and s<UPSTREAM.z-.625:
								upstream_core_deep_before+=int(p.y-old>.65)
								upstream_core_deep_after+=int(p.y-now>.65)
							var close_to_downstream:=s>=GROUND_TRIAL.x-MAX_STEP_M and s<=GROUND_TRIAL.w+MAX_STEP_M
							var close_to_upstream:=two_approaches and s>=UPSTREAM.x-MAX_STEP_M and s<=UPSTREAM.w+MAX_STEP_M
							if not close_to_downstream and not close_to_upstream:
								outside_trial_delta=maxf(outside_trial_delta,maxf(0.0,now-old))
		for i:int in range(report.rows.size()-1):
			var row:Dictionary=report.rows[i]
			if row.bounds[6]-row.bounds[5]<.7:
				continue
			var frame:Array=report.xyz[i]
			var middle:=_xz(_v(frame[5]).lerp(_v(frame[6]),.50))
			gore_fill_max=maxf(gore_fill_max,float(after.triangle_height(middle))-float(before.triangle_height(middle)))
		var result:Dictionary={"tier":tier,"ground_samples":count,"ground_pokes_before":pokes_old,
			"ground_pokes_after":pokes_new,"deep_unsupported_samples":deep_seats,"max_ground_gap_m":support_gap,
			"deep_before_cut":before_deep,"deep_without_stock_envelope":unbaked_deep,
			"max_stock_envelope_drop_m":max_bake_drop,"deep_counts_by_20m_station":deep_bins,
			"max_fill_delta_m":grounded_support_probe_delta,"core_ground_samples":core_count,
			"core_deep_before":core_deep_before,"core_deep_after":core_deep_after,
			"far_raised_delta_m":outside_trial_delta,"open_gore_center_raise_m":gore_fill_max,
			"upstream_core_deep_before":upstream_core_deep_before,"upstream_core_deep_after":upstream_core_deep_after,"protected_samples":protected_samples,
			"max_protected_ground_change_m":structure_delta,"positive_lattice_cuts":capped._authored.size(),
			"guarded_cut_vertices_suppressed":suppressed,"trial_compile_ms":ms}
		by_tier.append(result)
		print("FQ_I490_SEAT_TIER ",JSON.stringify(result))
		failures+=int(count<10000 or protected_samples<5000 or structure_delta>.0001 or outside_trial_delta>.0001 or pokes_new>0)
		if test_fill:
			failures+=int(core_deep_before<1000 or core_deep_after>core_deep_before*.65)
			if two_approaches:
				failures+=int(upstream_core_deep_before<1000 or upstream_core_deep_after>upstream_core_deep_before*.85 or gore_fill_max>.0002)
		else:
			failures+=int(grounded_support_probe_delta>.0001)
	# This diagnostic does not certify an unsupported candidate as driveable.
	print("FQ_I490_PAVEMENT_SEAT ",JSON.stringify({"default_authority":false,"trial_ground_fill":test_fill,"two_approaches":two_approaches,"tiers":by_tier,"failures":failures}))
	get_tree().quit(0 if failures==0 else 1)

func _protected(report:Dictionary,k:int,p:Vector2)->bool:
	return float(report.rows[k].s)<=p.y and float(report.rows[k+1].s)>=p.x

## Include the true sampled terrain cell for every protected triangle, not
## just raster vertices directly inside the road. Conservatively guard an
## extra coarse stitch so interpolation cannot reshape the underpassing airspace.
func _lattice_guard(report:Dictionary,p:Vector2,grade:RefCounted)->Dictionary:
	var out:Dictionary={}
	for tile:String in report.tiles:
		for item:Array in report.tiles[tile]:
			if not _protected(report,int(item[1]),p):
				continue
			var a:=_v(item[2][0]);var b:=_v(item[2][1]);var c:=_v(item[2][2])
			var min_corner:=a.min(b).min(c)
			var max_corner:=a.max(b).max(c)
			var t:=Vector2i(int(tile.get_slice(",",0)),int(tile.get_slice(",",1)))
			var stride:=maxf(256.0/int(grade.divisions_at(t)),MAX_STEP_M)
			var lo:=Vector2i(floori((min_corner.x-stride)*.5),floori((min_corner.z-stride)*.5))
			var hi:=Vector2i(ceili((max_corner.x+stride)*.5),ceili((max_corner.z+stride)*.5))
			for z:int in range(lo.y,hi.y+1):
				for x:int in range(lo.x,hi.x+1):
					out[Vector2i(x,z)]=true
	return out

## Protect the actual coarse triangle vertices below every width sample
## of the certified open wedge, including a neighbor's coarse seam endpoints.
func _keep_open_gore(report:Dictionary,grade:RefCounted,guard:Dictionary)->void:
	for i:int in range(report.rows.size()-1):
		var row:Dictionary=report.rows[i]
		if row.bounds[6]-row.bounds[5]<.70:
			continue
		var frame:Array=report.xyz[i]
		for u:float in [.25,.50,.75]:
			var at:=_xz(_v(frame[5]).lerp(_v(frame[6]),u))
			var t:=Vector2i((at/256.).floor())
			var step:=int(256/int(grade.divisions_at(t)))
			var point:=Vector2i((at/float(step)).floor())*step
			for c:Vector2i in [point,point+Vector2i(step,0),point+Vector2i(0,step),point+Vector2i.ONE*step]:
				var cell:=c/2
				guard[cell]=true
				# Include stitched coarse endpoints if this is a run of
				# intermediate samples along the edge of a higher LOD tile.
				for direction:Vector2i in [Vector2i.LEFT,Vector2i.RIGHT,Vector2i.UP,Vector2i.DOWN]:
					var axis:=0 if direction.x!=0 else 1
					if c[axis]!=t[axis]*256+(256 if direction[axis]>0 else 0):
						continue
					var coarse:=int(128/int(grade.divisions_at(t+direction)))
					if coarse<=step/2:
						continue
					var other:=1-axis
					var edge:=cell
					edge[other]-=posmod(edge[other],coarse)
					guard[edge]=true
					edge[other]+=coarse
					guard[edge]=true

func _v(raw:Array)->Vector3:
	return Vector3(raw[0],raw[1],raw[2])

func _trial_frames(report:Dictionary,scope:Vector4)->Array:
	var out:Array=[]
	var shapes:Array=[]
	for i:int in report.rows.size():
		var s:float=report.rows[i].s
		if s<scope.x-2. or s>scope.w+2.:
			continue
		var f:Array=report.xyz[i]
		shapes.append([s,_v(f[0]),_v(f[3]),_v(f[9]),_v(f[5]),_v(f[6])])
	if not shapes.is_empty():
		out.append({"scope":scope,"frames":shapes})
	return out

func _raised_sample(p:Vector2,ground:float,water:Callable,profiles:Array,guard:Dictionary)->float:
	var base:=float(water.call(p,ground))
	if guard.has(Vector2i(roundi(p.x*.5),roundi(p.y*.5))):
		return base
	var result:=base
	for profile:Dictionary in profiles:
		result=maxf(result,_approach_floor(p,base,profile.scope,profile.frames))
	return result

func _approach_floor(p:Vector2,base:float,scope:Vector4,frames:Array)->float:
	if p.distance_squared_to(_xz(frames[frames.size()/2][2]))>49.0*49.0:
		return base
	var best:=INF
	var wanted:=base
	for i:int in range(1,frames.size()):
		var a:Array=frames[i-1];var b:Array=frames[i]
		var x:=_xz(a[2]);var d:=_xz(b[2])-x
		if d.length_squared()<.000001:
			continue
		var u:=clampf((p-x).dot(d)/d.length_squared(),0.,1.)
		var f:=x+d*u
		var dist:=f.distance_squared_to(p)
		if dist>=best:
			continue
		best=dist
		var s:=lerpf(a[0],b[0],u)
		var alpha:=smoothstep(scope.x,scope.y,s)*(1.-smoothstep(scope.z,scope.w,s))
		var left:Vector3=(a[1] as Vector3).lerp(b[1],u)
		var mid:Vector3=(a[2] as Vector3).lerp(b[2],u)
		var right:Vector3=(a[3] as Vector3).lerp(b[3],u)
		var main_end:Vector3=(a[4] as Vector3).lerp(b[4],u)
		var ramp_start:Vector3=(a[5] as Vector3).lerp(b[5],u)
		var axis:=_xz(right-left)
		var width:=axis.length()
		if width<.01:
			continue
		var direction:=axis/width
		var offset:float=(p-_xz(left)).dot(direction)
		var inner_left:=(_xz(main_end)-_xz(left)).dot(direction)
		var inner_right:=(_xz(ramp_start)-_xz(left)).dot(direction)
		if inner_right-inner_left>.02:
			# The open wedge is excluded from the fill target. Each arm keeps
			# its own slope; a separate shape must model the actual gore tip.
			if offset>inner_left and offset<inner_right:
				wanted=base
				continue
			if offset<=inner_left:
				right=main_end
			else:
				left=ramp_start
				mid=ramp_start.lerp(right,.5)
			width=maxf(_xz(right-left).dot(direction),.01)
			offset=(p-_xz(left)).dot(direction)
		var run_out:=maxf(0.,maxf(-offset,offset-width))
		# Under support only, never an overlapping visual pavement plane.
		# Feather the shoulder from the true edge instead of the GIS width.
		var t:=clampf(offset/width,0.,1.)
		var k:=clampf((_xz(mid)-_xz(left)).dot(direction)/width,.01,.99)
		var elevation:=lerpf(left.y,mid.y,t/k) if t<k else lerpf(mid.y,right.y,(t-k)/(1.-k))
		var up:=clampf(elevation-.22-base,0.,3.20)
		var spread:float=clampf(3.0*up,3.,8.)
		wanted=base+up*alpha*(1.-smoothstep(0.,spread,run_out))
	return wanted

func _xz(p:Vector3)->Vector2:
	return Vector2(p.x,p.z)
