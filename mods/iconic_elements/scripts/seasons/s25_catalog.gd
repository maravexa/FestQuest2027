extends RefCounted
## Compiled S25 rules own the catalogue. Source resources may supply checked artwork only.
const BackendScript=preload("res://mods/iconic_elements/scripts/seasons/s25_backend.gd")
const Rules=preload("res://mods/iconic_elements/scripts/deck_rules.gd")
const LABELS=["Chroma","Bards College","Shadow Legion","Trashfighters","Imperial Legion","Gourmet Guild","Mages Guild"]
const RESOURCE_CODES=[1002,1100,1200,1300,1400,1500,1600,1700,1800,1900,2000,2100,2200]
const FACTION_MARKS=[0,9,11,5,4,3,12]
const SOURCE_FACTIONS={"bc":1,"sl":2,"tf":3,"il":4,"gg":5,"mg":6}
const LEVEL_NAMES=["Legend","Demi God","Younger God","Neo God","Elder God","Void Mother"]
const LEGACY_LEVELS=[0,1,2,3,4,6]
const IDENTITY_PATH="res://mods/iconic_elements/data/seasons/s25_identity.json"
static var _reward_templates:Array[Dictionary]=[]
var cards:Dictionary={}
var decks:Dictionary={}
var rules:Dictionary={}
var mode:="s25"
var error:=""
var read_only:=true
var _native_count:=0
var _backend:RefCounted
var _source_ids:Dictionary={}
var _deferred_starters:=false

static func plain(value:Variant)->Variant:
 if value is Dictionary:
  var result:Dictionary={}
  for key:Variant in value:result[str(key)]=plain(value[key])
  return result
 if value is Array:
  var result:Array=[]
  for item:Variant in value:result.append(plain(item))
  return result
 if value is float and is_finite(value) and value==floorf(value):return int(value)
 return value

static func for_rewards(original_cards:Dictionary)->RefCounted:
 var source:String=FileAccess.get_file_as_string("res://mods/iconic_elements/data/seasons/s25_rewards.json")
 var signature:String=source.sha256_text()
 for entry:Dictionary in _reward_templates:
  if signature==entry.signature and original_cards==entry.originals:
   return load("res://mods/iconic_elements/scripts/seasons/s25_catalog.gd").new({}, {}, original_cards, entry.template)
 var payload:Variant=JSON.parse_string(source)
 if not payload is Dictionary or payload.get("version")!=1:return null
 var snapshot:Dictionary={"ok":true,"cards":payload.cards.duplicate(true),"count":210,"base_only":true,"refinement_version":1}
 for code:int in RESOURCE_CODES:
  var resource:Dictionary=original_cards.get("etg_v_%d"%code,{})
  if resource.is_empty():return null
  snapshot.cards.append(resource.duplicate(true))
 var result:RefCounted=load("res://mods/iconic_elements/scripts/seasons/s25_catalog.gd").new({},snapshot,original_cards)
 if result.error.is_empty():
  _reward_templates.append({"signature":signature,"originals":original_cards.duplicate(true),"template":{"cards":result.cards.duplicate(true),"sources":result._source_ids.duplicate(),"rules":result.rules.duplicate(true)}})
  if _reward_templates.size()>4:_reward_templates.pop_front()
 return result
func _init(frozen:Dictionary={},snapshot:Dictionary={},reward_originals:Dictionary={},reward_template:Dictionary={})->void:
 if not reward_template.is_empty():
  cards=reward_template.cards.duplicate(true);_source_ids=reward_template.sources.duplicate();rules=reward_template.rules.duplicate(true)
  _native_count=210;_deferred_starters=true
  return
 var native:Dictionary=plain(snapshot)
 if snapshot.is_empty():
  _backend=BackendScript.new(frozen)
  if not _backend.is_available():error=_backend.error;return
  native=plain(_backend.request({"cmd":"catalog"}))
 if not native.get("ok",false) or native.get("count") not in [197,210,675] or native.get("base_only")!=true:error="The installed S25 catalogue is incomplete.";return
 _native_count=int(native.count)
 var originals:Dictionary=reward_originals
 if originals.is_empty():originals=preload("res://mods/iconic_elements/scripts/catalog.gd").new()._original_cards
 _deferred_starters=not reward_originals.is_empty()
 for raw:Dictionary in native.cards:
  var card:Dictionary=raw.duplicate(true)
  if int(card.code) < 2500 or int(card.code) >= 3000:
   if int(card.code) not in RESOURCE_CODES:
    var original_id:String="etg_v_%d"%int(card.code)
    var classic:Dictionary=originals.get(original_id,{}).duplicate(true)
    if classic.is_empty():error="The extension contains an unknown Classic card.";return
    classic.merge(card,true);classic.id=original_id
    classic.source_faction=0;classic.source_class="CLASSIC";classic.source_rarity=int(classic.rarity)
    cards[original_id]=classic;continue
  var resource:bool=int(card.code) in RESOURCE_CODES
  if resource:
   card.source_id="pillar_%d"%int(card.code);card.source_class="RESOURCE";card.source_rarity=0
  var id:="etg_v_%d"%int(card.code)
  if cards.has(id) or _source_ids.has(str(card.source_id)):error="The S25 catalogue has duplicate identities.";cards.clear();return
  card.id=id;card.season="s25";card.elements_adaptation=int(native.get("refinement_version",0))==1;card.rarity=0 if resource else int(card.source_rarity)+1
  if str(card.source_id).begins_with("mg_novice_") and not "psionic" in card.get("flags",[]):card.flags.append("psionic")
  card.block=0;card.skills_raw={};card.status_raw={};card.skill_text=str(card.get("description",card.get("text","")))
  var faction:int=0 if resource else 2 if card.source_id=="giant_skeleton" else int(SOURCE_FACTIONS.get(str(card.source_id).get_slice("_",0),-1))
  if faction<0:error="S25 source faction is unknown.";cards.clear();return
  card.source_faction=faction;card.faction=LABELS[faction]
  card.token=false;card.upgraded=false
  cards[id]=card;_source_ids[str(card.source_id)]=id
 # Read-only inventory presentation includes Classic even for an older frozen match.
 # Native start still checks its own exact retained card membership.
 for id:String in originals:
  if cards.has(id):continue
  var card:Dictionary=originals[id].duplicate(true)
  card.source_faction=0;card.source_class="CLASSIC";card.source_rarity=int(card.rarity)
  cards[id]=card
 rules={"mode":"s25","native_catalog":BackendScript.CATALOG,"version":1,"source_digest":str(_backend.artifact.source_digest) if _backend!=null else "","content_digest":str(_backend.artifact.content_digest) if _backend!=null else "","base_only":true}
 if not _deferred_starters:_build_starters()

func enrich_descriptions()->bool:return error.is_empty() and cards.size() in [197,210,675]
func original_definitions()->Dictionary:return cards.duplicate(true)
func original_supported_id(id:String)->bool:return cards.has(id)
func source_art_id(id:String)->String:return str(cards.get(id,{}).get("source_id",""))
func id_for_source(id:String)->String:return str(_source_ids.get(id,""))
func backend_identity()->Dictionary:return _backend.frozen_identity() if _backend!=null else {}
func metadata()->Dictionary:return _backend.request({"cmd":"metadata"}) if _backend!=null else {}
func validate_deck(ids:Array,require_size:=true)->String:
 for id:Variant in ids:
  if not id is String or not cards.has(id):return "This deck contains a card outside Season 25."
 return Rules.validate_cards(cards,ids,require_size)

func _pool(faction:int,kind:String)->Array:
 var result:Array=cards.values().filter(func(card:Dictionary)->bool:return int(card.get("source_faction",0))==faction and str(card.source_class)==kind)
 result.sort_custom(func(a:Dictionary,b:Dictionary)->bool:return int(a.source_rarity)<int(b.source_rarity) if a.source_rarity!=b.source_rarity else str(a.source_id)<str(b.source_id))
 return result
func _build_starters()->void:
 _deferred_starters=false
 for faction in range(1,7):
  var ids:Array=[]
  for rule:Array in [["MINION",2,6],["ICON",3,2],["GEAR",3,2],["SPECIAL",3,2]]:
   var pool:=_pool(faction,str(rule[0]))
   if pool.size()<int(rule[1]):error="S25 starter content is missing for "+LABELS[faction];return
   for index in int(rule[1]):
    for copy in int(rule[2]):ids.append(str(pool[index].id))
  if cards.has("etg_v_1002") and _native_count!=197:
   # Matching pillars cover every printed affinity; Quantum supplements the off-colors.
   var affinities:Array=[]
   for id:String in ids:
    var element:int=int(cards[id].element)
    if element not in affinities:affinities.append(element)
   for copy in 12:ids.append("etg_v_%d"%(1000+int(affinities[copy%affinities.size()])*100))
   for copy in 6:ids.append("etg_v_1002")
  var invalid:=validate_deck(ids)
  if not invalid.is_empty():error=invalid;return
  var id:="s25_starter_%d"%faction
  decks[id]={"id":id,"name":LABELS[faction]+" Starter","mark":FACTION_MARKS[faction],"cards":ids,"valid":true,"season":"s25","group":"starter"}
func starter_definition(faction:int)->Dictionary:
 if _deferred_starters:_build_starters()
 return decks.get("s25_starter_%d"%faction,{}).duplicate(true)
func starter_deck(faction:int)->Array:return starter_definition(faction).get("cards",[]).duplicate()
func deck_definition(id:String)->Dictionary:
 if _deferred_starters:_build_starters()
 return decks.get(id,{}).duplicate(true)
func deck_definitions(group:String="")->Array[Dictionary]:
 if _deferred_starters:_build_starters()
 var result:Array[Dictionary]=[]
 for deck:Dictionary in decks.values():
  if group.is_empty() or deck.group==group:result.append(deck.duplicate(true))
 return result
func level_definitions()->Array[Dictionary]:
 var result:Array[Dictionary]=[]
 var hp:=[50,100,100,100,150,200]
 for index in 6:
  result.append({"id":index,"name":LEVEL_NAMES[index],"rarity":LEVEL_NAMES[index],"hp":hp[index],"mark_power":9 if index>=4 else 3,"draw_power":2 if index>=4 else 1,"deck_power":2 if index==5 else 1,"low_hand_draw":index==4,"available":true,"group":"s25","reward_level":LEGACY_LEVELS[index]})
 return result
func opponent_definition(level:int,faction:int,seed_value:int=-1)->Dictionary:
 if level<0 or level>5 or faction<1 or faction>6:return {}
 var result:=starter_definition(faction)
 if result.is_empty():return {}
 if level>=2:
  var pool:Array=cards.values().filter(func(card:Dictionary)->bool:return int(card.get("source_faction",0))==faction)
  var rng:=RandomNumberGenerator.new();rng.seed=seed_value if seed_value>=0 else 2027+level*17+faction
  for index in range(pool.size()-1,0,-1):
   var swap:=rng.randi_range(0,index);var value:Variant=pool[index];pool[index]=pool[swap];pool[swap]=value
  var ids:Array=[]
  for card:Dictionary in pool.slice(0,30):ids.append(str(card.id))
  if cards.has("etg_v_1002") and _native_count!=197:
   var resources:Array=starter_deck(faction).filter(func(id:String)->bool:return int(cards[id].code) in RESOURCE_CODES)
   ids.append_array(resources)
  result.cards=ids
 result.id="s25_challenge_%d_%d"%[level,faction];result.name=LEVEL_NAMES[level]+" · "+LABELS[faction];result.group="s25";result.valid=validate_deck(result.cards).is_empty()
 return result
func level_deck(level:int,faction:int)->Array:return opponent_definition(level,faction).get("cards",[]).duplicate()

func attach_checked_artwork()->void:
 preload("res://mods/iconic_elements/scripts/art_mapping.gd").assign(cards,[])
 # Cosmetics resolve through explicit source identities, independently of stripped .tres bytes.
 # No source resource stat, cost, ability or rule enters the sealed catalogue.
 for id:String in cards:
  if str(cards[id].get("source_class",""))=="RESOURCE":
   cards[id].bundled_art_path=preload("res://mods/iconic_elements/scripts/art_mapping.gd")._direct_art_path(cards[id])
   continue
  if str(cards[id].get("source_class",""))=="CLASSIC":continue
  var source_id:String=str(cards[id].source_id)
  var image_id:String="sl_giant_skeleton" if source_id=="giant_skeleton" else source_id
  var path:String="res://assets/card_art/s25/"+image_id+".png"
  if ResourceLoader.exists(path):cards[id].bundled_art_path=path
  var source:CardDefinition=CardDatabase.get_card(StringName(source_id))
  if source!=null and source.art_focus!=null:cards[id].art_focus={"focal_point":[source.art_focus.focal_point.x,source.art_focus.focal_point.y],"zoom":source.art_focus.zoom}

func accepts_loadout_digest(digest:String)->bool:
 if digest==str(rules.get("content_digest","")):return true
 var index:Variant=JSON.parse_string(FileAccess.get_file_as_string(BackendScript.INDEX_PATH))
 if not index is Dictionary:return false
 for row:Variant in index.get("retained",{}).values():
  if BackendScript.valid_record(row) and row.content_digest==digest and row.source_digest==rules.get("source_digest",""):return true
 return false
