## Read-only offline JPL DE441 topocentric ephemeris; observer metadata in docs.
## The frame is east/up/south (Rochester GIS). Interpolate the unit vectors
## rather than azimuth so wrap at true north never throws the Moon across the sky.
extends RefCounted

const DATA := "res://ff27/data/rochester/rochester-de441.bin.gz"
const START_UTC := 1817136000 # 2027-08-01 16:00 UTC = noon in Rochester (EDT)
const SECONDS_PER_DAY := 86400.0
const FIRST_LOCAL_DATE := "2027-08-01"
const MOON_RADIUS_KM := 1737.4
const MIN_HEADER_SIZE := 20
const ROW_SIZE := 14
const MAX_RAW_BYTES := 1_250_000

var _rows := PackedByteArray()
var _step := 0
var _count := 0
var _epoch := 0
var _last_offset_year := -1
var _dst_start := 0
var _dst_end := 0


func load_data() -> bool:
	if _count > 1:
		return true
	var packed := FileAccess.get_file_as_bytes(DATA)
	if packed.is_empty():
		return false
	_rows = packed.decompress_dynamic(MAX_RAW_BYTES, FileAccess.COMPRESSION_GZIP)
	if _rows.size() < MIN_HEADER_SIZE or _rows.decode_u32(0) != 0x32454352: # RCE2
		return false
	_step = _rows.decode_u32(4)
	_count = _rows.decode_u32(8)
	_epoch = _rows.decode_s64(12)
	if _step != 3600 or _count < 4 or _rows.size() != MIN_HEADER_SIZE + _count * ROW_SIZE:
		_rows.clear()
		_count = 0
		return false
	return true


func supports(utc: float) -> bool:
	return _count > 1 and _epoch <= utc and utc <= end_utc()


func end_utc() -> float:
	return float(_epoch + maxi(_count - 1, 0) * _step)


func sample(utc: float) -> Dictionary:
	if not supports(utc):
		return {}
	var fraction := (utc - float(_epoch)) / float(_step)
	var i := clampi(floori(fraction),0,_count - 2)
	var w := fraction - float(i)
	var b := MIN_HEADER_SIZE + i * ROW_SIZE
	var a := maxi(MIN_HEADER_SIZE,b - ROW_SIZE)
	var c := b + ROW_SIZE
	var d := mini(_rows.size() - ROW_SIZE,c + ROW_SIZE)
	# Godot cubic_interpolate() is called on the B sample going B→C.
	var solar := _direction(b).cubic_interpolate(_direction(c),_direction(a),_direction(d),w).normalized()
	var lunar := _direction(b + 4).cubic_interpolate(_direction(c + 4),_direction(a + 4),_direction(d + 4),w).normalized()
	return {"sun":solar,"moon":lunar,
		"lit": lerpf(_rows.decode_u16(b + 8),_rows.decode_u16(c + 8),w)*0.0001,
		"distance_km":300000.0 + 2.0 * lerpf(_rows.decode_u16(b + 10),_rows.decode_u16(c + 10),w),
		"magnitude":lerpf(_rows.decode_s16(b + 12),_rows.decode_s16(c + 12),w)*0.001}


func _direction(i: int) -> Vector3:
	var azi := deg_to_rad(float(_rows.decode_u16(i))*0.01)
	var alt := deg_to_rad(float(_rows.decode_s16(i + 2))*0.01)
	var plane := cos(alt)
	return Vector3(sin(azi)*plane,sin(alt),-cos(azi)*plane)


## US Eastern civil offset at the simulated instant. Transition times are UTC,
## and this never mutates UTC or advances a repeated/skipped local hour twice.
func utc_offset(utc: float) -> int:
	var year := int(Time.get_datetime_dict_from_unix_time(int(utc)).year)
	if year != _last_offset_year:
		_last_offset_year = year
		_dst_start = _sunday_utc(year,3,7,1)
		_dst_end = _sunday_utc(year,11,6,0)
	return -14400 if utc >= _dst_start and utc < _dst_end else -18000


static func _sunday_utc(year: int, month: int, utc_hour: int, skip_weeks: int) -> int:
	var first := Time.get_unix_time_from_datetime_dict({"year":year,"month":month,"day":1,"hour":utc_hour})
	var wd := int(Time.get_datetime_dict_from_unix_time(first).weekday)
	return first + (posmod(-wd,7) + 7 * skip_weeks) * int(SECONDS_PER_DAY)


func local_stamp(utc: float) -> Dictionary:
	var offset := utc_offset(utc)
	var stamp := Time.get_datetime_dict_from_unix_time(int(utc) + offset)
	stamp["zone"] = "EDT" if offset == -14400 else "EST"
	return stamp
