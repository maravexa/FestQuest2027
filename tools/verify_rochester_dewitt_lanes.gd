## Exact live sections at NY-104/Dewitt; no full scene, vehicle or GPU run.
extends Node
const Loader=preload("res://ff27/scripts/rochester/rochester_load_data.gd")
const Lanes=preload("res://ff27/scripts/roads/rochester_highway_lanes.gd")
const IDS:=["437615372","442394285","437615359","442394299"]
const YZ_PORTS:=[
	[Vector2(7559.05,-6559.07),116.89,["437615372","442394285"]],
	[Vector2(7552.88,-6543.25),116.60,["437615726","442394299"]],
]
const FULL_WIDTH:=3.6576
var errors:Array[String]=[]

func _ready()->void:
	var d:=Loader.new().prepare(true,null,2,[])
	var next_rows:Array=[]
	var rows:Array=[]
	var joined:Array=[[],[]]
	var strips:=0
	var unpainted:=0
	var signed_m:=0.
	for key:String in ["29,-26","30,-26","31,-26"]:
		for row:Array in d.roads.get(key,[]):
			if row[7]!="S-104":continue
			var id:=str(row[9])
			if id in IDS and not Lanes.has(row):
				next_rows.append(row)
				continue
			if id not in IDS and id!="437615726":continue
			var frames:Array=d._sample_sections(row,{},false)
			for p:int in range(YZ_PORTS.size()):
				if id not in YZ_PORTS[p][2] or frames.size()<2:continue
				if Vector2(row[0],row[1]).distance_to(YZ_PORTS[p][0])<.005:joined[p].append(frames[0])
				if Vector2(row[2],row[3]).distance_to(YZ_PORTS[p][0])<.005:joined[p].append(frames[-1])
			if id not in IDS:continue
			rows.append(row)
			var previous_end:=0.
			for band:Array in row[10][Lanes.TABLE_FIELD]:
				_check(absf(float(band[0])-previous_end)<.000002 and int(band[2])==3
					and absf(float(band[3])-FULL_WIDTH)<.000002 and float(band[4])==0.
					and float(band[5])<=3.04801 and int(band[7]) in [34671,616],"complete verified source cross-section")
				previous_end=band[1]
			_check(absf(previous_end-1.0)<.000002,"no mid-row unsupported patch")
			signed_m+=Vector2(row[0],row[1]).distance_to(Vector2(row[2],row[3]))
			for i:int in range(1,frames.size()):
				var a:Dictionary=frames[i-1].lane_meta
				var b:Dictionary=frames[i].lane_meta
				var span:=2.*minf(float(a.paint_span),float(b.paint_span))/3.
				var code:=int(a.strip_code)
				if code==0:
					unpainted+=1
					continue
				strips+=1
				_check(code==-29 and span>=FULL_WIDTH-.055,"full-width directional lane paint, not a narrow three-lane taper")
	for i:int in range(YZ_PORTS.size()):
		var f:Array=joined[i]
		_check(f.size()==2,"both live source sections meet at lower underpass port")
		if f.size()==2:
			_check(Vector3(f[0].left).distance_to(f[1].left)<.07 and Vector3(f[0].right).distance_to(f[1].right)<.07,
				"painted and physical edges weld at the underpass port")
			_check(int(f[0].lane_meta.strip_code)==-29 and int(f[1].lane_meta.strip_code)==-29,"no paint gap on the bridge-underpass join")
		_check(absf(d._deck_height(YZ_PORTS[i][0],0.,"S-104")-float(YZ_PORTS[i][1]))<.04
			and d._deck_height(YZ_PORTS[i][0],1.,"Dewitt Road")-d._deck_height(YZ_PORTS[i][0],0.,"S-104")>6.50,
			"existing lower grade and independent upper deck unchanged")
	_check(rows.size()==10 and not next_rows.is_empty() and strips>35 and unpainted>2,
		"cast the ten verified paved rows only; stop paint at narrow legacy merger")
	print("DEWITT_LANES exact_rows=",rows.size()," directional_m=",signed_m," painted_strips=",strips,
		" unpainted_narrow_taper_strips=",unpainted," untouched_legacy_fragments=",next_rows.size()," errors=",errors)
	get_tree().quit(0 if errors.is_empty() else 1)

func _check(ok:bool,message:String)->void:
	if not ok:errors.append(message)
