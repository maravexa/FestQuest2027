extends SceneTree

const Topology = preload("res://ff27/scripts/roads/rochester_road_topology.gd")

var failed := 0


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var topology := Topology.new()
	var a := [0, 0, 256, 0, 0, 0, 4.2, "West Main", "", "a"]
	var b := [256, 0, 271, 7, 0, 0, 5.1, "West Main", "FT", "b"]
	var upper := [256, 0, 271, -7, 1, 1, 5.1, "Upper ramp", "FT", "u"]
	topology.build({"0,0":[a], "1,0":[b,upper]})
	var pa := topology.port(a, false)
	var pb := topology.port(b, true)
	_check("same network grade, different tiles: matching miter and mouth width",
		pa.kind == "through" and pa.tile_seam and pb.tile_seam and pa.width == pb.width
		and pa.lateral.is_equal_approx(pb.lateral) and pa.lateral.length() <= Topology.MITER_LIMIT)
	_check("coincident upper ramp cannot join a lower seam",
		topology.port(upper, true).kind == "end" and pa.degree == 2)
	var b_reversed := [271,7,256,0,0,0,5.1,"West Main","TF","b"]
	topology.build({"0,0":[a], "1,0":[b_reversed,upper]})
	_check("flipping source direction flips oriented frame without moving mouths",
		topology.port(a, false).lateral.is_equal_approx(-topology.port(b_reversed, false).lateral))
	var north := [256,0,256,-20,0,0,4.2,"Fitzhugh","","c"]
	var slip := [256,0,272,7.3,0,0,3.5,"Merge","FT","d"]
	topology.build({"0,0":[a], "1,0":[b,north,upper]})
	_check("real three-arm candidate ignores another grade", topology.port(a,false).kind == "junction"
		and topology.port(a,false).degree == 3)
	topology.build({"0,0":[a], "1,0":[b,north,slip,upper]})
	_check("near-collinear slip lanes require separate authoring", topology.port(a,false).kind == "ambiguous")
	topology.build({"0,0":[a], "1,0":[b,b,upper]})
	_check("duplicate source fragments don't manufacture junctions", topology.port(a,false).degree == 2)
	var edited := [0, 0, 256, 0, 0, 0, 3.4, "West Main", "", "a",
		{"legacy_half_m":4.2,"from_center":true,"source_length_m":256.0}]
	topology.build({"0,0":[edited], "1,0":[b]})
	_check("a narrowed Core road still meets its original imported width at the seam",
		is_equal_approx(topology.port(edited,true).width,3.4)
		and is_equal_approx(topology.port(edited,false).width,4.2)
		and is_equal_approx(topology.port(b,true).width,4.2))
	var pack := FileAccess.get_file_as_bytes("res://ff27/data/rochester/rochester.gis.gz")
	var parsed: Variant = JSON.parse_string(pack.decompress_dynamic(15*1024*1024,FileAccess.COMPRESSION_GZIP).get_string_from_utf8())
	_check("production offline pack opens", parsed is Dictionary and parsed.has("roads"))
	if parsed is Dictionary and parsed.has("roads"):
		var before := Time.get_ticks_usec()
		topology.build(parsed.roads)
		var elapsed_us := Time.get_ticks_usec()-before
		var ports := 0
		var continuous := 0
		var seams := 0
		for tile in parsed.roads:
			for row: Array in parsed.roads[tile]:
				for start in [true,false]:
					var p := topology.port(row,start)
					ports += 1
					continuous += int(p.kind == "through")
					seams += int(p.tile_seam)
		_check("real GIS exposes broad continuity and cross-tile ports (%d endpoints, build %.1f ms; no timing assertion)" %
			[topology.endpoint_count(),elapsed_us / 1000.0], ports == 37614 and continuous > 20000 and seams > 3500)
	quit(0 if failed == 0 else 1)


func _check(message: String, ok: bool) -> void:
	print("FQ_ROAD_TOPOLOGY ", "PASS " if ok else "FAIL ", message)
	if not ok:
		failed += 1
