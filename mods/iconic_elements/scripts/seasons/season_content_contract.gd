extends RefCounted
## Pure admission and frozen-content checks. This does not install/activate S25 content.
const VERSION:=1
const S25_OWNER:="iconic_elements_s25"
const S25_CATALOG:="iconic_s25_v1"
const S25_LEVELS:=["Legend","Demi God","Younger God","Neo God","Elder God","Void Mother"]
const KEYS:=["version","id","owner_mod","native_catalog","source_digest","content_digest","source_count","unlock"]
static func _digest(value:Variant)->bool:
 if not value is String or value.length()!=64:return false
 for character:String in value:
  if character not in "0123456789abcdef":return false
 return true
static func valid_declaration(value:Variant)->bool:
 if not value is Dictionary or value.size()!=KEYS.size():return false
 for key:Variant in value:
  if key not in KEYS:return false
 var version:Variant=value.get("version")
 if not (version is int or version is float) or not is_finite(float(version)) or float(version)!=VERSION:return false
 for key:String in ["id","owner_mod","native_catalog","unlock"]:
  if not value.get(key) is String:return false
 if value.get("id")!="s25" or value.get("owner_mod")!=S25_OWNER or value.get("native_catalog")!=S25_CATALOG or value.get("unlock")!="original_false_gods":return false
 var count:Variant=value.get("source_count")
 if not (count is int or count is float) or not is_finite(float(count)) or float(count)!=floorf(float(count)) or count!=197:return false
 return _digest(value.get("source_digest")) and _digest(value.get("content_digest"))
static func installed_support(declaration:Dictionary,native_metadata:Dictionary)->bool:
 if not valid_declaration(declaration):return false
 var catalogue:Variant=native_metadata.get("native_catalogs",{}).get(S25_CATALOG,{}) if native_metadata.get("native_catalogs",{}) is Dictionary else {}
 if not catalogue is Dictionary:return false
 var count:Variant=catalogue.get("source_count")
 if not (count is int or count is float) or not is_finite(float(count)) or float(count)!=197.0:return false
 for key:String in ["source_digest","content_digest"]:
  if not _digest(catalogue.get(key)) or catalogue.get(key)!=declaration.get(key):return false
 var revision:Variant=catalogue.get("version")
 if not (revision is int or revision is float) or not is_finite(float(revision)) or float(revision)!=VERSION:return false
 return catalogue.get("family") is String and catalogue.family=="original" and catalogue.get("ready_for_play") is bool and catalogue.ready_for_play
static func resolve(declarations:Array,native_metadata:Dictionary,enabled_mods:Array,original_progression:Dictionary,parent_available:bool)->Dictionary:
 var result:Dictionary={"seasons":[],"blocked":[]}
 if not parent_available:
  result.blocked.append("Parent Iconic Elements provider is unavailable.");return result
 result.seasons.append({"id":"original","label":"Original","owner_mod":"iconic_elements"})
 if declarations.is_empty():return result
 # Two claims for this sealed season are an error; never choose by iteration order.
 if declarations.size()!=1:
  result.blocked.append("Duplicate or unsupported season declarations.");return result
 var declaration:Variant=declarations[0]
 if not valid_declaration(declaration):result.blocked.append("Unsupported season declaration.");return result
 if S25_OWNER not in enabled_mods:result.blocked.append("S25 child mod is disabled.");return result
 if not installed_support(declaration,native_metadata):result.blocked.append("Matching native S25 content is not installed.");return result
 var quest:Variant=original_progression.get("quest",0)
 if not (quest is int or quest is float) or not is_finite(float(quest)) or float(quest)!=floorf(float(quest)) or int(quest)<7:
  result.blocked.append("Unlock False Gods in Original to unlock S25.");return result
 result.seasons.append({"id":"s25","label":"Iconic Elements Season 25","owner_mod":S25_OWNER,"catalogue":declaration.duplicate(true),"level_names":S25_LEVELS.duplicate()})
 return result
## Recovery is bound to frozen content, independent of later mod toggles or another profile's gate.
static func can_restore(frozen_declaration:Dictionary,native_metadata:Dictionary)->bool:
 return installed_support(frozen_declaration,native_metadata)
