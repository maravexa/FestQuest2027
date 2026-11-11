extends RefCounted
## Reviewed parent integration owns season activation; manifests never register executable providers.
const Backend=preload("res://mods/iconic_elements/scripts/seasons/s25_backend.gd")
const Contract=preload("res://mods/iconic_elements/scripts/seasons/season_content_contract.gd")
# Source UI, transport and export integration are checked. Physical device acceptance is separate.
const PLAYER_INTEGRATION_READY=true
static func admission(original_progression:Dictionary)->Dictionary:
 if not PLAYER_INTEGRATION_READY:return {"ok":false,"error":"S25 player integration is not available in this build."}
 if not ModLoader.is_mod_enabled("iconic_elements") or not ModLoader.is_mod_enabled(Contract.S25_OWNER):return {"ok":false,"error":"Enable the S25 child in Iconic Elements Mods."}
 var quest:Variant=original_progression.get("quest",0)
 if not (quest is int or quest is float) or not is_finite(float(quest)) or float(quest)!=floorf(float(quest)) or quest<7:return {"ok":false,"error":"Unlock False Gods in Original to unlock Season 25."}
 var installed:Dictionary=Backend.installed_record()
 if installed.is_empty():return {"ok":false,"error":"The matching S25 rules engine is not installed for this platform."}
 return {"ok":true,"declaration":Backend.declaration(installed),"runtime_identity":runtime_identity(installed)}

static func runtime_identity(installed:Dictionary)->Dictionary:
 var identity:Dictionary={}
 for field:String in ["catalog_id","content_digest","source_digest","rules_revision","protocol_version"]:
  if not installed.has(field):return {}
  identity[field]=installed[field]
 var protocol:Variant=identity.protocol_version
 if not (protocol is int or protocol is float) or not is_finite(float(protocol)) or float(protocol)!=1.0:return {}
 identity.protocol_version=1
 return identity
static func runtime_matches(identity:Dictionary,admission:Dictionary)->bool:
 var expected:Variant=admission.get("runtime_identity")
 if not admission.get("ok",false) or not expected is Dictionary or expected.size()!=5:return false
 # Artifact origin may differ for portable replay, but a new game uses all current rules fields.
 return not runtime_identity(identity).is_empty() and runtime_identity(identity)==expected
