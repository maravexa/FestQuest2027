extends RefCounted
## Profile-owned plain JSON. Imports never load scripts/resources or overwrite core cards.
const Catalog = preload("res://icon_brawl/data/ib_fighter_catalog.gd")
const MAX_BYTES := 262144
static var last_error := ""

static func new_id() -> String:
 return "fighter_" + Crypto.new().generate_random_bytes(8).hex_encode()

static func path() -> String:
 return ProfileMgr.get_profile_path("icon_brawl_fighters.json") if ProfileMgr.has_profile() else ""

static func definitions() -> Array[Dictionary]:
 last_error = ""
 var result: Array[Dictionary] = []
 if path().is_empty() or not FileAccess.file_exists(path()): return result
 var file := FileAccess.open(path(),FileAccess.READ)
 if file == null: last_error="Cannot read fighter library";return result
 if file.get_length() > MAX_BYTES: last_error="Fighter library too large";return result
 var parser:=JSON.new()
 if parser.parse(file.get_as_text()) != OK: last_error="Invalid fighter library JSON; original file preserved";return result
 var root: Variant = parser.data
 if not root is Dictionary or root.get("version") != 1 or not root.get("fighters") is Array or root.fighters.size() > 64:
  last_error="Invalid fighter library; original file preserved";return result
 var ids: Dictionary={}
 for row: Variant in root.fighters:
  if not Catalog.errors(row).is_empty() or ids.has(row.id):last_error="Invalid or duplicate saved fighter; original file preserved";return []
  ids[row.id]=true
  result.append(normalize(row))
 return result

static func normalize(data: Dictionary) -> Dictionary:
 var copy:=data.duplicate(true)
 copy.version=int(copy.version);copy.element=int(copy.element)
 return copy

static func get_definition(id: String) -> Dictionary:
 for data: Dictionary in definitions():
  if data.id == id: return data
 return {}

static func save(data: Dictionary) -> bool:
 var issues := Catalog.errors(data)
 if not issues.is_empty(): last_error = "; ".join(issues); return false
 var source: CardDefinition=CardDatabase.get_card(StringName(data.card_id))
 if source==null or source.card_class!=Constants.CardClass.ICON:last_error="Source Icon unavailable";return false
 var all := definitions()
 if not last_error.is_empty(): return false
 var found := false
 for i: int in all.size():
  if all[i].id == data.id: all[i] = data.duplicate(true); found = true; break
 if not found: all.append(data.duplicate(true))
 return _write(all)

static func erase(id: String) -> bool:
 var all := definitions()
 if not last_error.is_empty(): return false
 for i: int in range(all.size()-1,-1,-1):
  if all[i].id == id: all.remove_at(i)
 return _write(all)

static func _write(all: Array) -> bool:
 if path().is_empty(): last_error = "Choose a profile first"; return false
 if all.size() > 64: last_error = "Maximum 64 saved fighters"; return false
 var json := JSON.stringify({"version":1,"fighters":all},"	")
 if json.to_utf8_buffer().size() > MAX_BYTES: last_error = "Fighter library too large"; return false
 var file := FileAccess.open(path()+".tmp",FileAccess.WRITE)
 if file == null: last_error = "Cannot open fighter save"; return false
 file.store_string(json); file.flush()
 var err := file.get_error(); file.close()
 if err != OK: last_error = "Fighter write failed"; return false
 if FileAccess.file_exists(path()) and DirAccess.copy_absolute(path(),path()+".bak") != OK:
  last_error="Cannot preserve fighter backup";return false
 if DirAccess.rename_absolute(path()+".tmp",path()) != OK: last_error = "Cannot replace fighter save"; return false
 last_error = ""
 return true

static func import_json(text: String) -> Dictionary:
 if text.to_utf8_buffer().size() > MAX_BYTES: last_error = "Import too large"; return {}
 var parser:=JSON.new()
 if parser.parse(text)!=OK: last_error="Invalid fighter JSON";return {}
 var data: Variant=parser.data
 var issues := Catalog.errors(data)
 if not issues.is_empty(): last_error = "; ".join(issues); return {}
 var card: CardDefinition = CardDatabase.get_card(StringName(data.card_id))
 if card == null or card.card_class != Constants.CardClass.ICON: last_error = "Source Icon is unavailable"; return {}
 var base := str(data.id).left(50)
 var suffix := 1
 while not get_definition(data.id).is_empty(): data.id = base + "_" + str(suffix); suffix += 1
 return normalize(data)
