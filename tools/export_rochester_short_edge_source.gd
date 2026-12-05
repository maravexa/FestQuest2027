## Offline compiler input. Read the whole-map *uncorrected* winding audit, expand each
## affected grade-connected chain, and retain untouched neighbors as boundary fixtures.
## No game files, data packs, or player profiles are edited by this tool.
extends SceneTree
const Civic := preload("res://ff27/scripts/roads/rochester_west_main_junction.gd")
const SOURCES := ["rochester.gis.gz", "rochester-waterfront.gis.gz", "rochester-municipal-roads.json.gz",
	"rochester-airport-public-roads.json.gz", "rochester-dewitt-public-roads.json.gz",
	"rochester-commodore-public-roads.json.gz", "rochester-regional-public-roads.json.gz"]

func _initialize() -> void:
	call_deferred("_run")

static func _key(id: Variant, a: Array, b: Array) -> String:
	return "%s:%.2f,%.2f:%.2f,%.2f" % [str(id),float(a[0]),float(a[1]),float(b[0]),float(b[1])]

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size()!=2:
		printerr("usage: --script tools/export_rochester_short_edge_source.gd -- uncorrected-audit.json samples.json")
		quit(2); return
	var audit: Variant=JSON.parse_string(FileAccess.get_file_as_string(args[0]))
	if not audit is Dictionary or not audit.get("inverted") is Array:
		printerr("missing native winding audit"); quit(2); return
	var wanted: Dictionary={}
	for item: Dictionary in audit.inverted:
		if item.get("site","")=="": wanted[_key(item.id,item.start,item.end)]=true
	# The project relies on autoloads; load it after scene initialization, not as a preload.
	var d: RefCounted=load("res://ff27/scripts/rochester/rochester_load_data.gd").new()
	d.prepare(false,null,2,[])
	if not d.error.is_empty(): printerr(d.error); quit(2); return
	if "ordinary_edge_fit" in d.topology: d.topology.set("ordinary_edge_fit",null)
	var frontier:Dictionary={}
	var protected:Dictionary={}
	var captured:Dictionary={}
	var short_runs:Dictionary={}
	for tile: String in d.roads:
		var cuts:Dictionary=d.west_main_patch.get("cuts",{}) if tile=="%d,%d"%[Civic.TILE.x,Civic.TILE.y] else {}
		for index: int in d.roads[tile].size():
			var row:Array=d.roads[tile][index]
			if cuts.has(index) or not d.horizontal_reference.row_spec(row).is_empty() or (row.size()>10 and row[10].has("motorway_fork")):
				protected[row]=true
			if wanted.has(_key(row[9],row.slice(0,2),row.slice(2,4))): frontier[row]=true
			var metres:=Vector2(row[0],row[1]).distance_to(Vector2(row[2],row[3]))
			if not protected.has(row) and metres>.06 and metres<=2.:
				short_runs.get_or_add(str(row[9]),[]).append(row)
	if frontier.size()!=wanted.size():
		printerr("native source rows do not match audit; regenerate from same checkout")
		quit(2); return
	# Some source staircases do not invert their pavement: collect every short dense
	# source anywhere in the imported region. The physical-neighborhood jitter test
	# distinguishes a real corridor from tile-boundary slivers miles apart.
	for id:String in short_runs:
		if short_runs[id].size()>=5:
			for row:Array in short_runs[id]: frontier[row]=true
	if frontier.is_empty():
		printerr("no ordinary repair candidates; no output needed")
		quit(0); return
	for depth: int in 16:
		var adjacent: Dictionary={}
		for row: Array in frontier:
			if captured.has(row): continue
			var ends:Array=[]; var points:Array=[]
			for station:Dictionary in d._sample_sections(row,{},false):
				points.append([station.left.x,station.left.z,station.mid.x,station.mid.z,station.right.x,station.right.z])
			for start: bool in [true,false]:
				var port:Dictionary=d.topology.port(row,start)
				var pt: Vector2=port.point
				var key:=str([pt.x,pt.y,port.grade])
				ends.append([key,port.kind,port.width,port.lateral.x,port.lateral.y,d.junctions.endpoints.get(row,{}).has(start)])
				var same_id_corner:bool=port.kind=="ambiguous" and port.legs.size()==2 and str(port.legs[0].id)==str(port.legs[1].id)
				if not protected.has(row) and (port.kind=="through" or same_id_corner):
					for leg:Dictionary in port.legs:
						if not captured.has(leg.row): adjacent[leg.row]=true
			captured[row]={"row":row.slice(0,10),"ends":ends,"pts":points,"dep":depth,"protected":protected.has(row)}
		frontier=adjacent
	var source_sha256:Dictionary={}
	for filename:String in SOURCES:
		var digest:=FileAccess.get_sha256("res://ff27/data/rochester/"+filename)
		if digest.length()!=64:printerr("missing source ",filename);quit(2);return
		source_sha256[filename]=digest
	var out:=FileAccess.open(args[1],FileAccess.WRITE)
	if out==null:printerr("cannot write capture");quit(2);return
	out.store_string(JSON.stringify({"schema":1,"source_sha256":source_sha256,"roads":captured.values()}));out.close()
	print("ORDINARY_NATIVE_CAPTURE seeds=",wanted.size()," rows=",captured.size())
	quit(0)
