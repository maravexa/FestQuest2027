## Export the *current* authoritative baseline (including surveyed and restored
## underpasses), not DEM elevations. No current inventory fit is applied here.
extends Node
const Base = preload("res://ff27/scripts/rochester/rochester_load_data.gd")
const PriorRepair = preload("res://ff27/data/rochester/rochester_deck_repair_records.gd")
const Bindings = preload("res://ff27/data/rochester/rochester_bridge_frame_records.gd")
func _ready()->void:
	call_deferred("_run")
func _run()->void:
	var data=Base.new().prepare(false,null,0,[])
	var ids:Dictionary={}
	for k:String in Bindings.ROWS:
		for e:Array in Bindings.ROWS[k]:
			var lo:=Vector2i(((Vector2(e[0],e[1]).min(Vector2(e[2],e[3]))-Vector2.ONE*225)/256).floor())
			var hi:=Vector2i(((Vector2(e[0],e[1]).max(Vector2(e[2],e[3]))+Vector2.ONE*225)/256).floor())
			for x in range(lo.x,hi.x+1):
				for z in range(lo.y,hi.y+1):
					ids["%d,%d"%[x,z]]=true
	# Some older "fitted" end heights were reconstructed from the bare DEM.
	# Where an adjacent BIN now surveys that end, its first approach row
	# may yield, but never an actual measured station or historic deck body.
	var floating_end:Dictionary={}
	for fit:Array in PriorRepair.PATHS:
		if not str(fit[0]).ends_with("_fitted"):continue
		var knots:Array=fit[3];var edges:Array=fit[4]
		for j in [0,-1]:
			if knots[j][4]!=null:continue
			var edge:Array=edges[j];var x:=Vector2(edge[0],edge[1]);var y:=Vector2(edge[2],edge[3])
			floating_end[[x,y,str(fit[1])]]=true;floating_end[[y,x,str(fit[1])]]=true
	var out:Array=[]
	var va=data.vertical_alignment
	va.inventory_decks=preload("res://ff27/scripts/rochester/rochester_inventory_profiles.gd").new() # export only pre-existing authority, not our bake
	va.ordinary.prepare(data.roads,data._imported_height,va.intersects_segment)
	for tile:String in ids:
		for row:Array in data.roads.get(tile,[]):
			if row.size()<10:continue
			var a:=Vector2(row[0],row[1]);var b:=Vector2(row[2],row[3]);var d:=a.distance_to(b)
			if d<.01:continue
			var ga:float=row[4];var gb:float=row[5];var route:String=row[7]
			var keep:bool=va.intersects_segment(a,b,route,ga,gb) or va.monroe_cut.matches_segment(a,b,route,ga,gb) or va.ordinary.matches_segment(a,b,route,ga,gb)
			var legacy_curve_used:=false
			var n:=maxi(1,ceili(d/2.0));var raw:=PackedInt32Array();var ground:=PackedInt32Array()
			for i in range(n+1):
				var t:=float(i)/n;var pt:=a.lerp(b,t);var level:=lerpf(ga,gb,t)
				legacy_curve_used=legacy_curve_used or va.covers(pt,route)
				var h:float=va.monroe_cut.height(pt,route,level,va._base_height(pt,route,data._imported_height(pt,level,route),level))
				raw.append(roundi(h*1000));ground.append(roundi(data._elevation(pt.x,pt.y)*1000))
			var ordinary_only:bool=va.ordinary.matches_segment(a,b,route,ga,gb) and not va.intersects_segment(a,b,route,ga,gb) and not va.monroe_cut.matches_segment(a,b,route,ga,gb)
			# The fast broad bounding-box test deliberately overselects
			# rows near legacy ramps. Those are not measured control
			# surfaces if no station uses the authored curve.
			var broad_only:bool=keep and not legacy_curve_used and not (va.corridor.matches_segment(a,b,route,ga,gb) or va.repairs.matches_segment(a,b,route,ga,gb) or va.monroe_cut.matches_segment(a,b,route,ga,gb) or va.ordinary.matches_segment(a,b,route,ga,gb))
			out.append([row.slice(0,10),keep,Array(raw),Array(ground),ordinary_only or floating_end.has([a,b,route]),broad_only])
	var path:=OS.get_environment("FQ_BRIDGE_BASE_PATH")
	if not (path.begins_with("/tmp/") or path.begins_with(OS.get_user_data_dir()+"/")):
		printerr("Set FQ_BRIDGE_BASE_PATH to fresh scratch output under /tmp or private Godot profile");get_tree().quit(1);return
	var f:=FileAccess.open(path,FileAccess.WRITE)
	if not f:printerr("Bridge export could not open destination");get_tree().quit(1);return
	var encoded:=JSON.stringify(out).to_utf8_buffer()
	var wrote:=f.store_buffer(encoded);f.flush();f.close()
	if not wrote or FileAccess.get_file_as_bytes(path).size()!=encoded.size():
		printerr("Bridge export truncated; check scratch quota");get_tree().quit(1);return
	print("FQ_BRIDGE_BASE ",out.size())
	get_tree().quit()
