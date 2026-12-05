## Actual native baseline + shipping surface over each structure's physical
## longitude intervals, not a maximum measured across surrounding roads.
extends Node3D
const Loader=preload("res://ff27/scripts/rochester/rochester_load_data.gd")
const Bindings=preload("res://ff27/data/rochester/rochester_bridge_frame_records.gd")
func _ready()->void:
	var data=Loader.new().prepare(false,null,0,[])
	var va=data.vertical_alignment;var out:Dictionary={};var invalid:=0;var jumps:=0
	var tiers:Dictionary={}
	for tile:Array in data.roads.values():
		for row:Array in tile:
			for j in [0,1]:
				var xy:=Vector2(row[j*2],row[j*2+1]);var lev:float=row[4+j];var nm:String=row[7]
				if not tiers.has(xy):tiers[xy]={}
				tiers[xy][[lev,nm]]=true
	for id:String in Bindings.ROWS:
		for edge:Array in Bindings.ROWS[id]:
			var a:=Vector2(edge[0],edge[1]);var b:=Vector2(edge[2],edge[3]);var route:String=edge[6]
			for band:Array in edge[8]:
				var lo:float=band[0];var hi:float=band[1];var bin_:String=band[4]
				var samples:Dictionary=out.get_or_add(bin_,{"stations":[],"route":route,"range_m":0.0,"crossings":[]})
				var length:float=(hi-lo)*a.distance_to(b);var steps:=maxi(1,ceili(length/1.0))
				samples.range_m+=length
				for i in range(steps+1):
					var u:=float(i)/steps;var t:=lerpf(lo,hi,u);var p:=a.lerp(b,t);var lev:float=lerpf(edge[4],edge[5],t)
					var old:float=va.monroe_cut.height(p,route,lev,va._base_height(p,route,data._imported_height(p,lev,route),lev))
					var y:float=data._deck_height(p,lev,route)
					if not is_finite(y):invalid+=1
					samples.stations.append([lerpf(band[2],band[3],u),old,y,p.x,p.y])
				for j in [0,1]:
					if (j==0 and lo>.001) or (j==1 and hi<.999):continue
					var xy:=a if j==0 else b;var level:float=edge[4+j]
					for entry:Array in tiers.get(xy,{}):
						if entry[0]<level-.4:
							var old1:float=va.monroe_cut.height(xy,route,level,va._base_height(xy,route,data._imported_height(xy,level,route),level))
							var old2:float=va.monroe_cut.height(xy,entry[1],entry[0],va._base_height(xy,entry[1],data._imported_height(xy,entry[0],entry[1]),entry[0]))
							var gap:float=data._deck_height(xy,level,route)-data._deck_height(xy,entry[0],entry[1])
							samples.crossings.append([xy.x,xy.y,entry[1],old1-old2,gap])
							if gap+.25<minf(old1-old2,4.5):jumps+=1
	var maxerr:=0.0
	var sample_file:=FileAccess.get_file_as_bytes("res://tools/data/rochester-bridge-inventory-lidar.json.gz")
	var observed:Dictionary=JSON.parse_string(sample_file.decompress_dynamic(4*1024*1024,FileAccess.COMPRESSION_GZIP).get_string_from_utf8()).observations
	var native_seen:=0;var steep_before:=0;var steep_after:=0;var port_steps:=0;var peak_after:=0.
	for bin_:String in out:
		var rows:Array=out[bin_].stations;rows.sort_custom(func(a,b):return a[0]<b[0])
		var before:=0.;var after:=0.;var a1:=0.;var b1:=0.;var gaps:=0
		for j in range(1,rows.size()):
			var delta:float=rows[j][0]-rows[j-1][0]
			if delta<.001:
				if absf(rows[j][2]-rows[j-1][2])>.12:gaps+=1
				continue
			# One-metre fit with normalized grade (ignore centimetre slivers,
			# where GDScript float precision exaggerates station differences).
			if delta>.15:
				before=maxf(before,absf(rows[j][1]-rows[j-1][1])/delta)
				after=maxf(after,absf(rows[j][2]-rows[j-1][2])/delta)
		for j in rows.size():
			var k:=j+1
			while k<rows.size() and float(rows[k][0])-float(rows[j][0])<3.5:k+=1
			if k==rows.size():break
			var ds:float=rows[k][0]-rows[j][0]
			a1=maxf(a1,absf(rows[k][1]-rows[j][1])/ds)
			b1=maxf(b1,absf(rows[k][2]-rows[j][2])/ds)
		steep_before+=int(a1>.12);steep_after+=int(b1>.12);port_steps+=gaps;peak_after=maxf(peak_after,b1)
		var errors:Array=[]
		for obs:Array in observed.get(bin_,[]):
			var idx:=rows.bsearch_custom(obs,func(r,o):return r[0]<o[0])
			idx=clampi(idx,1,rows.size()-1)
			var r:Array=rows[idx-1];var q:Array=rows[idx]
			var t:=clampf((float(obs[0])-float(r[0]))/maxf(.00001,float(q[0])-float(r[0])),0,1)
			errors.append(absf(lerpf(r[2],q[2],t)-float(obs[4])))
		errors.sort()
		out[bin_].erase("stations");out[bin_]["before_pc"]=snappedf(before*100,.01);out[bin_]["after_pc"]=snappedf(after*100,.01)
		out[bin_]["before_4m_pc"]=snappedf(a1*100,.01);out[bin_]["after_4m_pc"]=snappedf(b1*100,.01)
		out[bin_]["deck_p50_error_m"]=snappedf(errors[errors.size()/2],.001) if not errors.is_empty() else null
		out[bin_]["status"]=va.inventory_decks.inventory.get(bin_,{}).get("status","missing");out[bin_]["active"]=va.inventory_decks.active.get(bin_,"existing");out[bin_]["port_steps"]=gaps
		if va.inventory_decks.active.get(bin_,"")=="class17":
			native_seen+=1
			if not errors.is_empty():maxerr=maxf(maxerr,float(errors[errors.size()/2]))
	var path:=OS.get_environment("FQ_BRIDGE_METRICS_PATH")
	if path.begins_with("/tmp/"):
		var f:=FileAccess.open(path,FileAccess.WRITE);f.store_string(JSON.stringify(out,"  "));f.close()
	print("INVENTORY_NATIVE structures=%d profiles=%d measured_absolute=%d max_measured_median_error=%.3f cross_clearance_regressions=%d invalid=%d"%[out.size(),va.inventory_decks.active.size(),native_seen,maxerr,jumps,invalid])
	print("INVENTORY_BODY over_12pc_before=%d after=%d worst_4m_pc=%.2f split_port_steps=%d"%[steep_before,steep_after,peak_after*100,port_steps])
	get_tree().quit(0 if steep_after==0 and port_steps==0 and out.size()>=150 and native_seen>40 and invalid==0 and jumps==0 and maxerr<.75 else 1)
