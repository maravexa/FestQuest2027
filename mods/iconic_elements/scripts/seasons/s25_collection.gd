extends RefCounted
## This service owns one S25 document. It never spends or mutates Original state.
const ProfileJSON=preload("res://shared/util/profile_json.gd")
const Policy=preload("res://mods/iconic_elements/scripts/seasons/s25_policy.gd")
const FILE_NAME="iconic_elements_s25_collection.json"
const MAX_HISTORY=1000
const CURRENCY_ID="iconic_elements_s25:electrum"
const ENTRY_PREFIX="iconic_elements_s25:entry:"
const REWARD_PREFIX="iconic_elements_s25:reward:"
const MIGRATION_PREFIX="iconic_elements_s25:wallet-v1:"
const SESSION_FILE_NAME="iconic_elements_s25_session.json"
var catalog:RefCounted
var error:=""
var _scope:=""
var _state:Dictionary={}
var _disk_sha:=""
var _blocked:=false

func configure(source:RefCounted)->void:
 catalog=source
 CurrencyMgr.register_currency(CURRENCY_ID,{"name":"S25 Electrum","symbol_overlay":"e"})
 load_profile()
func _initial()->Dictionary:
 return {"version":2,"season":"s25","revision":0,"starter_selected":false,"owned":{},"decks":[],"active":"","currency_id":CURRENCY_ID,"wallet_migration":"","score":0,"wins":{},"history":[],"receipts":{},"admissions":{}}
func _current()->bool:return ProfileMgr.has_profile() and _scope==ProfileMgr.get_profile_dir() and not _state.is_empty() and not _blocked
static func count_cards(ids:Array)->Dictionary:
 var counts:Dictionary={}
 for id:Variant in ids:counts[str(id)]=int(counts.get(str(id),0))+1
 return counts
func _valid(value:Variant)->bool:
 if not value is Dictionary:return false
 if not Policy.whole(value.get("version"),1,2):return false
 var legacy:bool=int(value.version)==1
 var keys:Array=["version","season","revision","starter_selected","owned","decks","active","score","wins","history","receipts","admissions"]
 if legacy:keys.append("electrum")
 else:keys.append_array(["currency_id","wallet_migration"])
 if value.size()!=keys.size():return false
 for key:Variant in value:
  if key not in keys:return false
 if not Policy.whole(value.version,1,2) or not value.season is String or value.season!="s25" or not Policy.whole(value.revision,0,2147483647) or not value.starter_selected is bool:return false
 if not value.owned is Dictionary or not value.decks is Array or value.decks.size()>100 or not value.active is String or not Policy.whole(value.score,-1000000000,1000000000):return false
 if legacy:
  if not Policy.whole(value.electrum,0,1000000000):return false
 else:
  if not value.currency_id is String or value.currency_id!=CURRENCY_ID or not value.wallet_migration is String:return false
  if not value.wallet_migration.is_empty() and (not value.wallet_migration.begins_with(MIGRATION_PREFIX) or not _digest_valid(value.wallet_migration.trim_prefix(MIGRATION_PREFIX))):return false
 for id:Variant in value.owned:
  if not id is String or not catalog.cards.has(id) or not Policy.whole(value.owned[id],0,1000000):return false
 var seen:Dictionary={}
 for deck:Variant in value.decks:
  if not deck is Dictionary or deck.size()!=4 or not deck.get("id") is String or deck.id.is_empty() or deck.id.length()>128 or seen.has(deck.id) or not deck.get("name") is String or deck.name.is_empty() or deck.name.length()>128 or not Policy.whole(deck.get("mark"),0,12) or not deck.get("cards") is Array:return false
  if not catalog.validate_deck(deck.cards).is_empty():return false
  seen[deck.id]=true
 if not value.active.is_empty() and not seen.has(value.active):return false
 if not value.admissions is Dictionary or value.admissions.size()>20000:return false
 for id:Variant in value.admissions:
  var admission:Variant=value.admissions[id]
  if not id is String or id.is_empty() or id.length()>128 or not admission is Dictionary or admission.size()!=(2 if legacy else 4) or not Policy.whole(admission.get("tier"),0,5) or not Policy.whole(admission.get("cost"),0,1000) or int(admission.cost)!=Policy.entry_cost(int(admission.tier)):return false
  if not legacy:
   var currency_receipt:Variant=admission.get("currency_receipt")
   if not currency_receipt is String or not admission.get("legacy_settled") is bool or currency_receipt!=ENTRY_PREFIX+id and (value.wallet_migration.is_empty() or currency_receipt!=value.wallet_migration):return false
   if admission.legacy_settled and currency_receipt==ENTRY_PREFIX+id:return false
 if not value.wins is Dictionary or value.wins.size()>6 or not value.history is Array or value.history.size()>MAX_HISTORY or not value.receipts is Dictionary or value.receipts.size()>20000:return false
 for key:Variant in value.wins:
  if not key is String or key not in ["0","1","2","3","4","5"] or not Policy.whole(value.wins[key],0,1000000):return false
 for row:Variant in value.history:
  if not row is Dictionary or not row.get("match_id") is String or not _valid_receipt(row,str(row.match_id)) or not value.receipts.has(row.match_id) or value.receipts[row.match_id]!=row:return false
 if not legacy:
  for id:String in value.admissions:
   if value.admissions[id].legacy_settled and not value.receipts.has(id):return false
 for id:Variant in value.receipts:
  if not id is String or id.is_empty() or id.length()>128 or not value.receipts[id] is Dictionary or not value.admissions.has(id):return false
  var receipt:Dictionary=value.receipts[id]
  if not _valid_receipt(receipt,id) or int(receipt.tier)!=int(value.admissions[id].tier):return false
 return true
func _valid_receipt(row:Dictionary,id:String)->bool:
 if row.size()!=13 or not row.get("match_id") is String or row.get("match_id")!=id or not Policy.whole(row.get("settled_at"),0,9007199254740991) or not row.get("won") is bool or not Policy.whole(row.get("tier"),0,5) or not Policy.whole(row.get("hp"),-32768,32767) or not Policy.whole(row.get("max_hp"),1,32767):return false
 var reward_keys:Array=["version","tier","label","won","hp","max_hp","base","hp_bonus","mastery","electrum","score_delta"]
 var reward:Dictionary={}
 for key:Variant in row:
  if key in ["match_id","settled_at"]:continue
  if key not in reward_keys:return false
  var value:Variant=row[key]
  if key=="label":
   if not value is String or value.length()>40:return false
  elif key in ["won","mastery"]:
   if not value is bool:return false
  elif not Policy.whole(value,-1000000000,1000000000):return false
  reward[str(key)]=value
 return reward==Policy.reward(int(row.tier),int(row.hp),int(row.max_hp),bool(row.won))
static func _digest_valid(value:Variant)->bool:
 if not value is String or value.length()!=64:return false
 for character:String in value:
  if character not in "0123456789abcdef":return false
 return true
func _account()->Dictionary:
 return CurrencyMgr.serialize().get("custom_currencies",{}).get(CURRENCY_ID,{}).duplicate(true)
func _account_consistent(value:Dictionary)->bool:
 if CurrencyMgr._prepare_mutation()!=OK:return false
 var transactions:Dictionary=_account().get("transactions",{})
 if not str(value.wallet_migration).is_empty() and not transactions.has(value.wallet_migration):return false
 for id:String in value.admissions:
  if not transactions.has(value.admissions[id].currency_receipt):return false
 for id:String in value.receipts:
  if not bool(value.admissions[id].legacy_settled) and not transactions.has(REWARD_PREFIX+id):return false
 return true
func _migrate_wallet(legacy:Dictionary,path:String)->Dictionary:
 if CurrencyMgr._prepare_mutation()!=OK:error="The S25 account needs storage recovery. Existing files were preserved.";return {}
 var account:Dictionary=_account();var transactions:Dictionary=account.get("transactions",{})
 # The shared browser may have observed an empty account before the season was opened.
 if int(account.get("balance",0))!=0 or int(account.get("lifetime",0))!=0 or account.get("history",[]).any(func(row:Dictionary)->bool:return not bool(row.get("opening",false))) or transactions.keys().any(func(key:Variant)->bool:return str(key)!="currency-history-opening:v1"):
  error="The legacy S25 wallet conflicts with an existing account. Both were preserved.";return {}
 var migration_id:String=MIGRATION_PREFIX+FileAccess.get_sha256(path)
 var candidate:Dictionary=legacy.duplicate(true);candidate.version=2;candidate.erase("electrum");candidate["currency_id"]=CURRENCY_ID;candidate["wallet_migration"]=migration_id
 for id:String in candidate.admissions:
  candidate.admissions[id]["currency_receipt"]=migration_id;candidate.admissions[id]["legacy_settled"]=candidate.receipts.has(id)
 if not _valid(candidate):error="The S25 wallet migration contains unsupported data.";return {}
 var status:int=CurrencyMgr.apply_currency_transaction(CURRENCY_ID,migration_id,int(legacy.electrum),{FILE_NAME:candidate},str(ProfileMgr.get_profile_id()),false,"Opening S25 balance — validated legacy wallet migration","iconic_elements",true)
 if status!=OK:error="The S25 wallet migration could not complete. Existing files were preserved.";_blocked=true;return {}
 return candidate
func load_profile()->bool:
 error="";_scope=ProfileMgr.get_profile_dir();_state={};_blocked=false
 if not ProfileMgr.has_profile():error="Choose a profile to manage your S25 collection.";return false
 if ProfileJSON.recover(_scope)!=OK:error="A pending profile save needs recovery. Existing files were preserved.";_blocked=true;return false
 var path:=_scope.path_join(FILE_NAME)
 var source_file:=FileAccess.open(path,FileAccess.READ)
 if source_file!=null and source_file.get_length()>32*1024*1024:error="The S25 collection exceeds the supported size. Its file was preserved.";return false
 var read:Dictionary=ProfileJSON.read(path)
 if read.error!=OK:error="The S25 collection could not be read. Its file was preserved.";return false
 var value:Variant=catalog.plain(read.data) if FileAccess.file_exists(path) else _initial()
 if not _valid(value):error="The S25 collection uses invalid or unsupported data. Its file was preserved.";return false
 var did_migrate:=false
 if int(value.version)==1:
  did_migrate=true
  value=_migrate_wallet(value,path)
  if value.is_empty():return false
 if not _account_consistent(value):error="S25 account and collection receipts disagree or storage needs recovery. Existing files were preserved.";return false
 _state=value.duplicate(true);_disk_sha=FileAccess.get_sha256(path) if FileAccess.file_exists(path) else ""
 if did_migrate:CurrencyMgr.call_deferred("reload_from_disk")
 if bool(_state.starter_selected) and catalog.cards.has("etg_v_1002") and not _account().get("transactions",{}).has("iconic_elements_s25:starter-resources:v1"):
  var candidate:Dictionary=_state.duplicate(true)
  var active:Dictionary=active_deck()
  var faction:int=1
  if str(active.get("id","")).begins_with("s25_starter_"):faction=int(str(active.id).trim_prefix("s25_starter_"))
  var grant:Array=catalog.starter_deck(clampi(faction,1,6)).filter(func(id:String)->bool:return int(catalog.cards[id].code) in catalog.RESOURCE_CODES)
  var has_resources:bool=candidate.owned.keys().any(func(id:Variant)->bool:return int(catalog.cards[id].code) in catalog.RESOURCE_CODES and int(candidate.owned[id])>0)
  if has_resources:return true
  if not has_resources:
   for id:String in grant:candidate.owned[id]=int(candidate.owned.get(id,0))+1
   for deck:Dictionary in candidate.decks:
    if deck.id=="s25_starter_5" and deck.name=="Grill Guild Starter":deck.name="Gourmet Guild Starter"
    if str(deck.id).begins_with("s25_starter_") and deck.cards.size()<60:deck.cards.append_array(grant.slice(0,60-deck.cards.size()))
  if _commit(candidate,{}, {"identity":"iconic_elements_s25:starter-resources:v1","delta":0,"reason":"S25 starter resource allowance"})!=OK:return false
 return true
func _commit(candidate:Dictionary,extra_files:Dictionary={},exchange:Dictionary={})->Error:
 if not _current():error="The active profile changed or a save needs recovery.";return ERR_UNAUTHORIZED
 var path:=_scope.path_join(FILE_NAME)
 var actual:=FileAccess.get_sha256(path) if FileAccess.file_exists(path) else ""
 if actual!=_disk_sha:error="The S25 collection changed. Reload before saving this draft.";return ERR_BUSY
 if not _account_consistent(_state):error="S25 account and collection receipts disagree. Existing files were preserved.";_blocked=true;return ERR_INVALID_DATA
 candidate=candidate.duplicate(true);candidate.revision=int(_state.revision)+1
 if not _valid(candidate):error="The S25 update contains unsupported data.";return ERR_INVALID_DATA
 var files:Dictionary=extra_files.duplicate(true)
 if files.has(FILE_NAME):return ERR_INVALID_PARAMETER
 for filename:Variant in files:
  if filename!=SESSION_FILE_NAME or not files[filename] is Dictionary:return ERR_INVALID_PARAMETER
 files[FILE_NAME]=candidate
 var status:int
 if exchange.is_empty():status=ProfileJSON.commit(_scope,files)
 else:
  # Duplicate identities are handled with their exact participants before reaching this point.
  if _account().get("transactions",{}).has(str(exchange.identity)):error="S25 account and participant receipts disagree. Existing files were preserved.";return ERR_INVALID_DATA
  status=CurrencyMgr.apply_currency_transaction(CURRENCY_ID,str(exchange.identity),int(exchange.delta),files,str(ProfileMgr.get_profile_id()),false,str(exchange.reason),"iconic_elements",true)
 if status!=OK:error="The S25 save could not complete. Retry recovery before making another change.";_blocked=true;return status as Error
 _state=candidate;_disk_sha=FileAccess.get_sha256(path);error=""
 if not exchange.is_empty():CurrencyMgr.call_deferred("reload_from_disk")
 return OK
func card_definition(id:String)->CardDefinition:
 return preload("res://mods/iconic_elements/scripts/card_adapter.gd").make_definition(catalog.cards.get(id,{}))
func needs_starter()->bool:return _current() and not bool(_state.starter_selected)
func choose_starter(faction:int)->Error:
 if not needs_starter():return ERR_UNAUTHORIZED
 var starter:Dictionary=catalog.starter_definition(faction)
 if starter.is_empty():return ERR_INVALID_PARAMETER
 var candidate:=_state.duplicate(true);candidate.starter_selected=true;candidate.owned=count_cards(starter.cards)
 candidate.decks=[{"id":str(starter.id),"name":str(starter.name),"mark":int(starter.mark),"cards":starter.cards.duplicate()}];candidate.active=str(starter.id)
 if catalog.cards.has("etg_v_1002"):return _commit(candidate,{}, {"identity":"iconic_elements_s25:starter-resources:v1","delta":0,"reason":"S25 starter resource allowance"})
 return _commit(candidate)
func state()->Dictionary:return _state.duplicate(true) if _current() else {}
func owned_count(id:String)->int:return int(_state.get("owned",{}).get(id,0)) if _current() else 0
func balance()->int:return CurrencyMgr.get_currency(CURRENCY_ID) if _current() else 0
func score()->int:return int(_state.get("score",0)) if _current() else 0
func deck_entries()->Array:
 var result:Array=[]
 if not _current():return result
 for deck:Dictionary in _state.decks:
  var row:=deck.duplicate(true);row.valid=validate_owned_deck(row.cards).is_empty();row.playable=row.valid;row.season="s25";result.append(row)
 return result
func active_deck()->Dictionary:
 for deck:Dictionary in deck_entries():
  if deck.id==_state.active:return deck
 return {}
func validate_owned_deck(ids:Array)->String:
 if not _current():return "The active S25 profile is unavailable."
 var invalid:String=catalog.validate_deck(ids)
 if not invalid.is_empty():return invalid
 var counts:=count_cards(ids)
 for id:String in counts:
  if int(counts[id])>owned_count(id):return "You need %d copies of %s."%[int(counts[id]),str(catalog.cards[id].name)]
 return ""
func save_deck(id:String,name:String,mark:int,ids:Array)->Error:
 if not _current():return ERR_UNAUTHORIZED
 if id.is_empty() or id.length()>128 or name.strip_edges().is_empty() or name.length()>128 or mark<0 or mark>12:return ERR_INVALID_PARAMETER
 error=validate_owned_deck(ids)
 if not error.is_empty():return ERR_INVALID_DATA
 var candidate:=_state.duplicate(true);var replaced:=false
 for index in candidate.decks.size():
  if candidate.decks[index].id==id:candidate.decks[index]={"id":id,"name":name.strip_edges(),"mark":mark,"cards":ids.duplicate()};replaced=true;break
 if not replaced:candidate.decks.append({"id":id,"name":name.strip_edges(),"mark":mark,"cards":ids.duplicate()})
 candidate.active=id;return _commit(candidate)
func select_deck(id:String)->Error:
 if not _current():return ERR_UNAUTHORIZED
 if not _state.decks.any(func(deck:Dictionary)->bool:return deck.id==id):return ERR_INVALID_PARAMETER
 var candidate:=_state.duplicate(true);candidate.active=id;return _commit(candidate)
func buy(id:String,count:int=1)->Error:
 if not _current() or not catalog.cards.has(id) or count<1 or count>6:return ERR_INVALID_PARAMETER
 var price:int=Policy.buy_price(catalog.cards[id])*count
 if price<=0 or balance()<price:return ERR_UNAVAILABLE
 var candidate:=_state.duplicate(true);candidate.owned[id]=int(candidate.owned.get(id,0))+count;return _commit(candidate,{}, {"identity":"iconic_elements_s25:purchase:"+Crypto.new().generate_random_bytes(16).hex_encode(),"delta":-price,"reason":"S25 purchase: %s ×%d"%[str(catalog.cards[id].name),count]})
func sell(id:String,count:int=1)->Error:
 if not _current() or not catalog.cards.has(id) or count<1 or count>owned_count(id):return ERR_INVALID_PARAMETER
 var price:int=Policy.sell_price(catalog.cards[id])*count
 if price<=0:return ERR_UNAVAILABLE
 var candidate:=_state.duplicate(true);candidate.owned[id]=int(candidate.owned.get(id,0))-count
 var playable:=false
 for deck:Dictionary in candidate.decks:
  var counts:=count_cards(deck.cards);var enough:=true
  for card_id:String in counts:
   if int(candidate.owned.get(card_id,0))<int(counts[card_id]):enough=false
  if enough:playable=true;break
 if not playable:error="Keep one playable S25 deck before selling these cards.";return ERR_UNAVAILABLE
 return _commit(candidate,{}, {"identity":"iconic_elements_s25:sale:"+Crypto.new().generate_random_bytes(16).hex_encode(),"delta":price,"reason":"S25 sale: %s ×%d"%[str(catalog.cards[id].name),count]})
## The session owner supplies one atomic settled-session file alongside the receipt.
func settle(match_id:String,reward:Dictionary,session_files:Dictionary={})->Error:
 if not _current() or match_id.is_empty() or match_id.length()>128:return ERR_UNAUTHORIZED
 if session_files.size()!=1 or not session_files.has(SESSION_FILE_NAME):return ERR_INVALID_PARAMETER
 if not Policy.whole(reward.get("version"),1,1) or not reward.get("won") is bool or not Policy.whole(reward.get("tier"),0,5) or not Policy.whole(reward.get("hp"),-32768,32767) or not Policy.whole(reward.get("max_hp"),1,32767):return ERR_INVALID_DATA
 if not _state.admissions.has(match_id) or int(_state.admissions[match_id].tier)!=int(reward.tier):return ERR_UNAUTHORIZED
 var expected:Dictionary=Policy.reward(int(reward.tier),int(reward.hp),int(reward.max_hp),bool(reward.won))
 if expected!=reward:return ERR_INVALID_DATA
 if _state.receipts.has(match_id):
  var existing:Dictionary=_state.receipts[match_id].duplicate(true);existing.erase("match_id");existing.erase("settled_at")
  return OK if existing==expected and _participant_matches(session_files) and _account_consistent(_state) else ERR_INVALID_DATA
 var candidate:=_state.duplicate(true);candidate.score=int(candidate.score)+int(expected.score_delta)
 var row:Dictionary=expected.duplicate(true);row.match_id=match_id;row.settled_at=int(Time.get_unix_time_from_system())
 candidate.receipts[match_id]=row;candidate.history.append(row)
 if candidate.history.size()>MAX_HISTORY:candidate.history=candidate.history.slice(candidate.history.size()-MAX_HISTORY)
 if bool(row.won):candidate.wins[str(row.tier)]=int(candidate.wins.get(str(row.tier),0))+1
 return _commit(candidate,session_files,{"identity":REWARD_PREFIX+match_id,"delta":int(expected.electrum),"reason":"S25 %s: %s"%[str(expected.label),"victory" if expected.won else "defeat"]})
func admit_entry(match_id:String,tier:int,session_files:Dictionary)->Error:
 if not _current() or match_id.is_empty() or match_id.length()>128 or Policy.entry_cost(tier)<0 or _state.receipts.has(match_id):return ERR_UNAUTHORIZED
 if session_files.size()!=1 or not session_files.has(SESSION_FILE_NAME):return ERR_INVALID_PARAMETER
 if _state.admissions.has(match_id):return OK if int(_state.admissions[match_id].tier)==tier and _participant_matches(session_files) and _account_consistent(_state) else ERR_INVALID_DATA
 var cost:int=Policy.entry_cost(tier)
 if balance()<cost:return ERR_UNAVAILABLE
 var candidate:=_state.duplicate(true);candidate.admissions[match_id]={"tier":tier,"cost":cost,"currency_receipt":ENTRY_PREFIX+match_id,"legacy_settled":false}
 return _commit(candidate,session_files,{"identity":ENTRY_PREFIX+match_id,"delta":-cost,"reason":"S25 entry: "+str(Policy.LEVEL_NAMES[tier])})

func _participant_matches(files:Dictionary)->bool:
 if files.size()!=1 or not files.get(SESSION_FILE_NAME) is Dictionary:return false
 var loaded:Dictionary=ProfileJSON.read(_scope.path_join(SESSION_FILE_NAME))
 return loaded.error==OK and FileAccess.file_exists(_scope.path_join(SESSION_FILE_NAME)) and catalog.plain(loaded.data)==catalog.plain(files[SESSION_FILE_NAME])

func deck_picker_entry(source:Dictionary,label:String="")->Dictionary:
 var display:=preload("res://mods/iconic_elements/scripts/seasons/s25_deck_display.gd").new();display.definitions=catalog.cards;display.deck_name=str(source.get("name","S25 Deck"));display.set_meta("use_local_portrait",true);display.set_meta("allow_any_portrait",true)
 for id:String in source.get("cards",[]):display.card_ids.append(StringName(id))
 var portrait:String=str(preload("res://mods/iconic_elements/scripts/card_adapter.gd").deck_portrait_id(catalog.cards,source.get("cards",[])))
 display.profile_card_id=StringName(portrait)
 var mark:int=int(source.get("mark",0));var adapter=preload("res://mods/iconic_elements/scripts/card_adapter.gd")
 var art:Texture2D=adapter.focused_card_art(catalog.cards.get(portrait,{}))
 if art==null:art=adapter.pip_texture(mark)
 preload("res://icons_tcg/ui/deck_profile_picture.gd").configure(display,art,mark)
 return {"key":str(source.get("id","")),"deck":display,"xl":false,"label":display.deck_name if label.is_empty() else label,"guild":mark,"group_key":mark,"group_label":adapter.Catalog.ELEMENTS[mark],"accent":adapter.element_text_color(mark),"wire_deck_ids":source.get("cards",[]).duplicate(),"wire_guild":mark,"playable":validate_owned_deck(source.get("cards",[])).is_empty()}
