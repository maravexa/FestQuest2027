extends Node
const Fit = preload("res://ff27/scripts/roads/rochester_short_edge_fit.gd")

func _ready() -> void:
	var r := [0.0, 0.0, 2.0, 0.0, 0.0, 0.0, 1.0, "Test", "", "route"]
	var table := {"0,0": [r]}
	var frame := [0.0,1.0,0.0,0.0,0.0,-1.0]
	var fitting := [0.1,1.0,0.1,0.0,0.1,-1.0]
	var sample := func(_r: Array, _c: Dictionary, _s: bool) -> Array:
		return [{"left": Vector3(0.0,4.0,1.0), "mid": Vector3(0.0,5.0,0.0), "right": Vector3(0.0,6.0,-1.0)}, {}]
	var good := {"schema": 1, "rows": [[r,2,[[0,frame,fitting]]]]}
	good = JSON.parse_string(JSON.stringify(good))
	var allow := func(_r: Array, _t: String) -> bool: return false
	var reserve := func(_r: Array, _t: String) -> bool: return true
	var f := Fit.new()
	var failures := PackedStringArray()
	if not f.bind(good, table, sample, allow):
		failures.append("valid source did not bind: " + f.error)
	var s: Array = sample.call(r, {}, false)
	f.apply(r, s)
	if not s[0].mid.is_equal_approx(Vector3(0.1,5.0,0.0)) or not s[0].right.is_equal_approx(Vector3(0.1,6.0,-1.0)):
		failures.append("expected fitted XZ and original Y")
	var changed: Array = sample.call(r, {}, false)
	changed[0].mid += Vector3.RIGHT * 0.05
	f.apply(r, changed)
	if not changed[0].mid.is_equal_approx(Vector3(0.05,5.0,0.0)):
		failures.append("fit stomped changed fixture")
	if Fit.new().bind(good, table, sample, reserve):
		failures.append("fit admitted protected row")
	if Fit.new().bind(good, {}, sample, allow):
		failures.append("fit admitted missing source row")
	if Fit.new().bind(good, {"0,0":[r,r]}, sample, allow):
		failures.append("fit admitted ambiguous source row")
	var widened := {"schema": 1, "rows": [[r,2,[[0,frame,[0.1,1.2,0.1,0.0,0.1,-1.0]]]]]}
	if Fit.new().bind(widened, table, sample, allow):
		failures.append("fit admitted width change")
	var inflated := [0.0,1.4,0.0,0.0,0.0,-1.4]
	var inflated_sample := func(_r: Array, _c: Dictionary, _s: bool) -> Array:
		return [{"left": Vector3(0.0,4.0,1.4), "mid": Vector3(0.0,5.0,0.0), "right": Vector3(0.0,6.0,-1.4)}, {}]
	var de_miter := {"schema": 2, "rows": [[r,2,[[0,inflated,[1.5,1.0,1.5,0.0,1.5,-1.0]]]]]}
	if not Fit.new().bind(de_miter, table, inflated_sample, allow):
		failures.append("class-width restoration was refused")
	var over_shrink := {"schema": 2, "rows": [[r,2,[[0,inflated,[1.5,0.8,1.5,0.0,1.5,-1.0]]]]]}
	if Fit.new().bind(over_shrink, table, inflated_sample, allow):
		failures.append("sub-class-width new taper was admitted")
	var extra_wide := {"schema": 2, "rows": [[r,2,[[0,inflated,[1.5,1.6,1.5,0.0,1.5,-1.6]]]]]}
	if Fit.new().bind(extra_wide, table, inflated_sample, allow):
		failures.append("new width beyond native geometry was admitted")
	var overreach := {"schema": 2, "rows": [[r,2,[[0,inflated,[2.5,1.0,2.5,0.0,2.5,-1.0]]]]]}
	if Fit.new().bind(overreach, table, inflated_sample, allow):
		failures.append("centerline overreach was admitted")
	var mouth_sample := func(_r: Array, _c: Dictionary, _s: bool) -> Array:
		var frames: Array = sample.call(_r, _c, _s)
		frames[0].trimmed_a = true
		return frames
	if Fit.new().bind(good, table, mouth_sample, allow):
		failures.append("civic junction mouth adjustment was admitted")
	print("ORDINARY_RUNTIME_FIXTURES failures=", failures)
	get_tree().quit(0 if failures.is_empty() else 1)
