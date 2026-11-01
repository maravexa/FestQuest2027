extends Node
const Cache=preload("res://mods/iconic_elements/scripts/prepared_menu_text.gd")
const Adapter=preload("res://mods/iconic_elements/scripts/card_adapter.gd")
const FactionSettings=preload("res://mods/iconic_elements/scripts/faction_theme.gd")
var checks:=0
var failed:=0
func check(ok:bool,label:String)->void:
 checks+=1
 if not ok:failed+=1;push_error(label)
func _ready()->void:
 if not preload("res://mods/iconic_elements/tests/test_profile_guard.gd").require_isolated("Prepared menu text"):get_tree().quit(2);return
 run.call_deferred()
func run()->void:
 ProfileMgr.create_profile("UI54 A","res://shared/data/decks/s25_starter_decks/trashfighters.tres")
 var first:=ProfileMgr.get_profile_id()
 var cat=preload("res://mods/iconic_elements/scripts/catalog.gd").new();cat.rebuild(CardDatabase.get_all_cards())
 Cache.clear()
 for id in cat.cards:
  var card:Dictionary=cat.cards[id]
  for compact in [false,true]:
   var model=Adapter.presentation(card,false)
   var data=Cache.values(card,model.title,compact)
   check(data.rules==(Adapter.formatted_rules(card) if compact else Adapter.ability_caption(card)),"rules "+id)
   check(data.stats==(Adapter.stats_bbcode(card) if compact else ""),"stats "+id)
   check(data.badges==("  ".join(Adapter.status_lines_bbcode(card).filter(func(s:String)->bool:return not s.contains("Charges "))) if compact else ""),"badges "+id)
   var before:=Cache.hits
   check(Cache.values(card,model.title,compact)==data and Cache.hits==before+1,"hit "+id)
   data.rules="MUTATED RETURN"
   check(Cache.values(card,model.title,compact).rules!="MUTATED RETURN","detached return")
 var payload:Dictionary=cat.cards[cat.cards.keys()[0]].duplicate(true)
 payload.element=6;payload.cost=2;payload.cost_element=6;payload.name="TEST"
 var original=Cache.values(payload,"TEST",true)
 for field in ["name","attack","hp","cost","cost_element","upgraded","skill","status","unknown_future"]:
  var edited=payload.duplicate(true)
  if field=="name":edited[field]="CHANGED"
  elif field=="upgraded":edited[field]=not bool(edited.get(field,false))
  elif field in ["skill","status","unknown_future"]:edited[field]={"nested":["changed",3]}
  else:edited[field]=int(edited.get(field,0))+1
  var misses:=Cache.misses;Cache.values(edited,"TEST",true)
  check(Cache.misses==misses+1,"invalidation "+field)
 check(Cache.values(payload,"TEST",true)==original,"revert payload")
 var before_revision:=FactionSettings.revision();var theme:=FactionSettings.load_profile();theme.enabled=true;theme.elements["6"].enabled=true;theme.elements["6"].primary="00ff00"
 check(FactionSettings.save_profile(theme)==OK,"save theme")
 check(FactionSettings.revision()>before_revision,"theme revision")
 check(Cache.values(payload,"TEST",true).accent!=original.accent,"theme color invalidation")
 var revision:=FactionSettings.revision();check(FactionSettings.save_profile({},"wrong-scope")!=OK and FactionSettings.revision()==revision,"failed theme save")
 FactionSettings.load_profile(true);check(FactionSettings.revision()>revision,"forced reload invalidation")
 ProfileMgr.create_profile("UI54 B","res://shared/data/decks/s25_starter_decks/trashfighters.tres")
 check(Cache.values(payload,"TEST",true).accent==original.accent,"profile isolation")
 check(ProfileMgr.switch_profile(first),"switch back")
 check(Cache.values(payload,"TEST",true).accent!=original.accent,"profile restoration")
 for i in 300:
  Cache.values(payload,"UNIQUE "+str(i),true)
 check(Cache.statistics().entries<=Cache.MAX_ENTRIES and Cache.statistics().bytes<=Cache.MAX_BYTES,"bounded cache")
 var count:int=Cache.statistics().entries
 Cache.values({"unknown_large":"x".repeat(Cache.MAX_BYTES+1)},"oversized",true)
 check(Cache.statistics().entries==count and Cache.statistics().bytes<=Cache.MAX_BYTES,"oversized bypass")
 print("PREPARED MENU TEXT: ",checks," checks; ",failed," failures; ",Cache.statistics())
 get_tree().quit(0 if failed==0 else 1)
