@tool
extends RefCounted
## Retained release artifacts are explicit export inputs, separate from Original recovery.
const Backend=preload("res://mods/iconic_elements/scripts/seasons/s25_backend.gd")
static func prepare(platform:String,arch:String)->Dictionary:
 if platform not in ["linux","windows","android"]:return {"ok":true,"available":false}
 if not FileAccess.file_exists(Backend.INDEX_PATH):return {"ok":true,"available":false}
 var source:Variant=JSON.parse_string(FileAccess.get_file_as_string(Backend.INDEX_PATH))
 if not source is Dictionary or source.get("version")!=1 or not source.get("current") is Dictionary or not source.get("retained") is Dictionary:return {"ok":false,"error":"Invalid S25 artifact index."}
 var key:String=platform+"."+arch;var current:Variant=source.current.get(key)
 if current==null:return {"ok":true,"available":false}
 var index:Dictionary={"version":1,"current":{key:current},"retained":{}};var rows:Array=[];var names:Dictionary={}
 for sha:Variant in source.retained:
  var record:Variant=source.retained[sha]
  if not record is Dictionary or record.get("platform")!=platform or record.get("arch")!=arch or record.get("profile")!="release":continue
  if not Backend.valid_record(record,key) or sha!=record.sha256:return {"ok":false,"error":"Invalid retained S25 release record."}
  if FileAccess.get_sha256(record.library)!=sha or FileAccess.get_sha256(record.descriptor)!=record.descriptor_sha256:return {"ok":false,"error":"Retained S25 export bytes differ from their record."}
  if platform=="android" and names.has(str(record.library).get_file()):return {"ok":false,"error":"Retained Android S25 libraries need distinct ABI names."}
  names[str(record.library).get_file()]=true;index.retained[sha]=record.duplicate(true);rows.append(record.duplicate(true))
 if not index.retained.has(current):return {"ok":false,"error":"The selected S25 runtime is not a retained release artifact."}
 return {"ok":true,"available":true,"index":index,"artifacts":rows}
