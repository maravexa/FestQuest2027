## Game rules, not a statement of current NY traffic law. Specific edits win
## over verified posted values; classifications are deliberately conservative
## on legacy rows that lack the original functional-class field.
extends RefCounted

const PATH := "res://ff27/data/rochester/rochester-speed-overrides.json"
const DEFAULT_MPH := {"service":15, "local":25, "collector":30, "ramp":30,
	"arterial":35, "freeway":55, "unpaved":20}
const MAX_BYTES := 64*1024
var _overrides: Dictionary = {}


func load_for_pack(base_sha: String) -> void:
	_overrides.clear()
	var file:=FileAccess.open(PATH,FileAccess.READ)
	if file==null or file.get_length()>MAX_BYTES:
		return
	read_overrides(JSON.parse_string(file.get_as_text()),base_sha)


func read_overrides(value: Variant, base_sha: String) -> void:
	_overrides.clear()
	if not value is Dictionary or value.get("format")!=1 or base_sha.length()!=64 			or value.get("road_pack_sha256")!=base_sha:
		return
	var entries: Variant=value.get("mph_by_source_id")
	if not entries is Dictionary or entries.size()>1024:
		return
	for id: String in entries:
		var mph:=_valid_mph(entries[id])
		if id.is_valid_int() and mph>0:
			_overrides[id]=mph


static func road_class(row:Array)->String:
	if row.size()<10:
		return "local"
	var info: Dictionary=row[10] if row.size()>10 and row[10] is Dictionary else {}
	var kind:=str(info.get("road_class",info.get("kind","")))
	if DEFAULT_MPH.has(kind):
		return kind
	match kind:
		"highway":
			return "freeway"
		"alley","parking":
			return "service"
		"gravel","dirt":
			return "unpaved"
	var name:=str(row[7]).to_lower()
	# Imported rows retain A6/ramp width, signed route IDs and names. Do not
	# reinterpret a city street labeled NY 31 as limited-access freeway.
	if name.contains(" ramp") or name=="ramp" or name=="connecting road" 			or name.contains(" to interstate ") or name.begins_with("exit ") or is_equal_approx(float(row[6]),3.5):
		return "ramp"
	if name.begins_with("i-"):
		return "freeway"
	if name.begins_with("s-") or name.begins_with("us-") or name.begins_with("ny-"):
		return "arterial"
	if name.ends_with(" alley") or name.ends_with(" service road") or name.ends_with(" driveway") 			or name.begins_with("frontage road"):
		return "service"
	return "local"


func for_row(row:Array, posted_mph:int=0)->Dictionary:
	var cls:=road_class(row)
	var mph:=int(DEFAULT_MPH[cls])
	var src:="default"
	var id:=str(row[9]) if row.size()>9 else ""
	var file_override:=int(_overrides.get(id,0))
	var profile_override:=0
	if row.size()>10 and row[10] is Dictionary:
		profile_override=_valid_mph(row[10].get("speed_limit_mph"))
	if profile_override>0:
		mph=profile_override
		src="override"
	elif file_override>0:
		mph=file_override
		src="override"
	elif _valid_mph(posted_mph)>0:
		mph=posted_mph
		src="posted"
	return {"mph":mph,"source":src,"class":cls}


static func _valid_mph(value:Variant)->int:
	if value is int or value is float:
		var n:=float(value)
		if is_finite(n) and n==floorf(n) and n>=5.0 and n<=85.0:
			return int(n)
	return 0
