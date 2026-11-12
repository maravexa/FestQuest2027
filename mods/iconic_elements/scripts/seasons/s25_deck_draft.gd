extends RefCounted
## Incomplete editing state is separate from the owned active deck and cannot grant cards.
const ProfileJSON=preload("res://shared/util/profile_json.gd")
const DeckCode=preload("res://mods/iconic_elements/scripts/seasons/s25_deck_code.gd")
const Policy=preload("res://mods/iconic_elements/scripts/seasons/s25_policy.gd")
const Catalog=preload("res://mods/iconic_elements/scripts/seasons/s25_catalog.gd")
const FILE_NAME="iconic_elements_s25_deck_draft.json"
var error:=""
var _profile:=""
var _scope:=""
var _catalog:RefCounted
var _blocked:=false
var _disk_sha:=""
func configure(catalog:RefCounted)->Dictionary:
 _catalog=catalog;_profile=str(ProfileMgr.get_profile_id());_scope=ProfileMgr.get_profile_dir();_blocked=false;error=""
 var path:=_scope.path_join(FILE_NAME)
 _disk_sha=FileAccess.get_sha256(path) if FileAccess.file_exists(path) else ""
 var file:=FileAccess.open(path,FileAccess.READ)
 if file!=null and file.get_length()>128*1024:return _fail("The S25 draft exceeds the supported size. Its file was preserved.")
 var loaded:Dictionary=ProfileJSON.read(path)
 if loaded.error!=OK:return _fail("The S25 draft is unreadable. Its file was preserved.")
 if not FileAccess.file_exists(path):return {"ok":true,"pending":false}
 var value:Variant=Catalog.plain(loaded.data)
 if not _valid(value):return _fail("The S25 draft has unsupported data or content. Its file was preserved.")
 return {"ok":true,"pending":bool(value.pending),"deck":value.deck.duplicate(true)}
func _fail(message:String)->Dictionary:
 error=message;_blocked=true;return {"ok":false,"error":error,"pending":false}
func _current()->bool:return not _blocked and ProfileMgr.has_profile() and _scope==ProfileMgr.get_profile_dir() and _profile==str(ProfileMgr.get_profile_id())
func _valid(value:Variant)->bool:
 if not value is Dictionary or value.size()!=7:return false
 for key:Variant in value:
  if key not in ["version","season","profile_id","content_digest","pending","deck","checksum"]:return false
 if not Policy.whole(value.get("version"),1,1) or not value.get("season") is String or value.season!="s25" or not value.get("profile_id") is String or value.profile_id!=_profile or not value.get("content_digest") is String or not _catalog.accepts_loadout_digest(value.content_digest) or not value.get("pending") is bool or not value.get("checksum") is String:return false
 if not DeckCode.valid_deck(_catalog,value.get("deck"),false):return false
 return value.checksum==_checksum(value)
static func _checksum(value:Dictionary)->String:
 var copy:Dictionary=value.duplicate(true);copy.erase("checksum")
 return JSON.stringify(Catalog.plain(copy),"",true).sha256_text()
func write(deck:Dictionary,pending:bool=true)->bool:
 if not _current():error="The S25 draft belongs to a different profile or needs recovery.";return false
 if not DeckCode.valid_deck(_catalog,deck,false):error="This S25 draft contains invalid data.";return false
 var path:=_scope.path_join(FILE_NAME)
 var actual:String=FileAccess.get_sha256(path) if FileAccess.file_exists(path) else ""
 if actual!=_disk_sha:error="The S25 draft changed. Reload before replacing it.";return false
 var value:Dictionary={"version":1,"season":"s25","profile_id":_profile,"content_digest":_catalog.rules.content_digest,"pending":pending,"deck":Catalog.plain(deck)}
 value["checksum"]=_checksum(value)
 if ProfileJSON.write(path,value)!=OK:error="The S25 draft could not be saved. Existing data was preserved.";return false
 _disk_sha=FileAccess.get_sha256(path);error="";return true
