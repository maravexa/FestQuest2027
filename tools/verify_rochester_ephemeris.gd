extends SceneTree

const Ephemeris := preload("res://ff27/scripts/rochester/rochester_ephemeris.gd")
const Celestials := preload("res://ff27/scripts/rochester/rochester_celestials.gd")
var fails := 0


func _initialize() -> void:
	var e := Ephemeris.new()
	var c := Celestials.new()
	check("bounded official DE441 data present",e.load_data())
	check("new game's time is noon EDT",e.local_stamp(Ephemeris.START_UTC).hour==12 and e.local_stamp(Ephemeris.START_UTC).zone=="EDT")
	check("Jan uses EST",e.local_stamp(_utc("2028-01-01T17:00:00")).hour==12 and e.local_stamp(_utc("2028-01-01T17:00:00")).zone=="EST")
	check("spring transition 01:59→03:00",e.local_stamp(_utc("2028-03-12T06:59:00")).hour==1 and e.local_stamp(_utc("2028-03-12T07:00:00")).hour==3)
	check("fall transition does not repeat UTC",e.local_stamp(_utc("2027-11-07T05:59:00")).hour==1 and e.local_stamp(_utc("2027-11-07T06:00:00")).hour==1)
	check("invalid DST gap rejected",not c.set_local_datetime("2028-03-12T02:30"))
	check("ambiguous DST input rejected",not c.set_local_datetime("2027-11-07T01:30"))
	check("invalid and past horizon dates rejected", not c.set_local_datetime("2038-04-31T00:00") and not c.set_local_datetime("2027-07-30T23:55"))
	check("Rochester civil timestamp can round-trip",c.set_local_datetime("2027-08-08T16:17") and c.utc_seconds == _utc("2027-08-08T20:17:00"))
	var initial: Dictionary = e.sample(Ephemeris.START_UTC)
	var tomorrow: Dictionary = e.sample(Ephemeris.START_UTC+86400.0)
	check("after 24h moon moves independently from sun",rad_to_deg(initial.moon.angle_to(tomorrow.moon))>11.0 and rad_to_deg(initial.sun.angle_to(tomorrow.sun))<1.0)
	check("10 calendar years, not a repeating date",e.supports(_utc("2037-08-02T16:00:00")) and not e.supports(_utc("2037-08-06T16:00:00")))
	var raw := FileAccess.get_file_as_string("res://tools/fixtures/rochester_horizons_minute_samples.json")
	if raw.is_empty():
		check("independent minute-level references exist",false)
	else:
		for a: Array in JSON.parse_string(raw):
			var target: int = int(a[0])
			var actual := e.sample(target)
			var sed := rad_to_deg((actual.sun as Vector3).angle_to(direction(a[1],a[2])))
			var med := rad_to_deg((actual.moon as Vector3).angle_to(direction(a[3],a[4])))
			var phase_err := absf(actual.lit - a[5])
			var range_err := absf(actual.distance_km - a[6])
			var mag_err := absf(actual.magnitude - a[7])
			check("minute sample UTC %s solar %.4f° lunar %.4f° phase %.6f range %.1fkm mag %.3f" % [Time.get_datetime_string_from_unix_time(target),sed,med,phase_err,range_err,mag_err], sed<0.04 and med<0.04 and phase_err<0.0006 and range_err<50.0 and mag_err<0.045)
	quit(0 if fails == 0 else 1)


func direction(az: float, el: float) -> Vector3:
	var a := deg_to_rad(az)
	var b := deg_to_rad(el)
	return Vector3(sin(a)*cos(b),sin(b),-cos(a)*cos(b))


func _utc(date: String) -> int:
	return Time.get_unix_time_from_datetime_string(date)


func check(name: String, valid: bool) -> void:
	print("FQ_EPHEMERIS ", "PASS " if valid else "FAIL ", name)
	if not valid:
		fails += 1
