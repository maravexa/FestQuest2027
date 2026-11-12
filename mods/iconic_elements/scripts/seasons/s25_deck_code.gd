extends RefCounted
## A season-tagged loadout, never imported ownership or an executable rule definition.
const Catalog=preload("res://mods/iconic_elements/scripts/seasons/s25_catalog.gd")
const Policy=preload("res://mods/iconic_elements/scripts/seasons/s25_policy.gd")
const PREFIX="S25:1:"
static func encode(catalog:RefCounted,deck:Dictionary)->String:
 if not valid_deck(catalog,deck,true):return ""
 var data:Dictionary={"version":1,"season":"s25","content_digest":catalog.rules.content_digest,"name":str(deck.name),"mark":int(deck.mark),"cards":deck.cards.duplicate()}
 return PREFIX+Marshalls.utf8_to_base64(JSON.stringify(data,"",true))
static func valid_deck(catalog:RefCounted,value:Variant,complete:bool)->bool:
 if not value is Dictionary or value.size()!=4:return false
 for key:Variant in value:
  if key not in ["id","name","mark","cards"]:return false
 if not value.get("id") is String or value.id.length()>128 or not value.get("name") is String or complete and value.name.strip_edges().is_empty() or value.name.length()>128 or not Policy.whole(value.get("mark"),0,12) or not value.get("cards") is Array or value.cards.size()>60:return false
 return catalog.validate_deck(value.cards,complete).is_empty()
static func decode(catalog:RefCounted,code:String)->Dictionary:
 if not code.begins_with(PREFIX) or code.length()>16384:return {"ok":false,"error":"Use a Season 25 deck code."}
 var body:String=code.trim_prefix(PREFIX)
 if body.is_empty() or body.length()%4!=0:return {"ok":false,"error":"Invalid S25 deck code encoding."}
 var padding:=false;var padding_count:=0
 for ch:String in body:
  if ch=="=":padding=true;padding_count+=1
  elif padding or ch not in "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/":return {"ok":false,"error":"Invalid S25 deck code encoding."}
 if padding_count>2:return {"ok":false,"error":"Invalid S25 deck code encoding."}
 var bytes:PackedByteArray=Marshalls.base64_to_raw(body)
 if Marshalls.raw_to_base64(bytes)!=body or not _valid_utf8(bytes):return {"ok":false,"error":"Invalid S25 deck code text."}
 var raw:Variant=JSON.parse_string(bytes.get_string_from_utf8())
 if not raw is Dictionary or raw.size()!=6:return {"ok":false,"error":"Invalid S25 deck code."}
 for key:Variant in raw:
  if key not in ["version","season","content_digest","name","mark","cards"]:return {"ok":false,"error":"Unsupported S25 deck code field."}
 if not Policy.whole(raw.get("version"),1,1) or not raw.get("season") is String or raw.season!="s25" or not raw.get("content_digest") is String or not catalog.accepts_loadout_digest(raw.content_digest):return {"ok":false,"error":"This code belongs to different season content. Its cards were not imported."}
 var deck:Dictionary={"id":"","name":raw.get("name"),"mark":raw.get("mark"),"cards":raw.get("cards")}
 if not valid_deck(catalog,deck,true):return {"ok":false,"error":"The S25 deck code has invalid cards or copy counts."}
 return {"ok":true,"deck":Catalog.plain(deck)}

static func _valid_utf8(bytes:PackedByteArray)->bool:
 var index:=0
 while index<bytes.size():
  var lead:int=bytes[index];index+=1
  if lead<128:continue
  var count:int=1 if lead>=194 and lead<=223 else 2 if lead>=224 and lead<=239 else 3 if lead>=240 and lead<=244 else -1
  if count<0 or index+count>bytes.size():return false
  for offset in count:
   var next:int=bytes[index+offset]
   if next<128 or next>191:return false
   if offset==0 and (lead==224 and next<160 or lead==237 and next>159 or lead==240 and next<144 or lead==244 and next>143):return false
  index+=count
 return true
