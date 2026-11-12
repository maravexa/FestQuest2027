extends Node
const Guard=preload("res://mods/iconic_elements/tests/test_profile_guard.gd")
const Classic=preload("res://mods/iconic_elements/scripts/catalog.gd")
const Common=preload("res://mods/iconic_elements/scripts/collection_service.gd")
const Season=preload("res://mods/iconic_elements/scripts/seasons/s25_catalog.gd")
const SeasonCollection=preload("res://mods/iconic_elements/scripts/seasons/s25_collection.gd")
const Mixed=preload("res://mods/iconic_elements/scripts/seasons/mixed_match.gd")
const Coordinator=preload("res://mods/iconic_elements/scripts/recovery_coordinator.gd")
const Store=preload("res://shared/util/profile_json.gd")
const Adapter=preload("res://mods/iconic_elements/scripts/card_adapter.gd")
class AimFixture extends RefCounted:
 var players:Array=[{"hp":50,"max_hp":100},{"hp":50,"max_hp":100}]
 var units:Dictionary={3:{"owner":0,"hp":5,"max_hp":10},4:{"owner":1,"hp":5,"max_hp":10}}
 func find_unit(side:int,uid:int)->Dictionary:return units.get(uid,{}) if units.get(uid,{}).get("owner",-1)==side else {}
var checks:=0
var failures:=0
var allow_save:=false
var sound_count:=0
func check(ok:bool,label:String)->void:
 checks+=1;print(("PASS " if ok else "FAIL ")+label)
 if not ok:failures+=1
func frames(n:int=8)->void:
 for i in n:await get_tree().process_frame
func _ready()->void:
 if not Guard.require_isolated("shared Elements inventory"):get_tree().quit(2);return
 run.call_deferred()
func save_fixture()->bool:
 await get_tree().create_timer(0.15).timeout
 return allow_save and Store.write(ProfileMgr.get_profile_path("durable-fixture.json"),{"complete":true})==OK
func run()->void:
 ProfileMgr.create_profile("Shared inventory","res://icons_tcg/data/test/test_player_deck.tres")
 var classic:=Classic.new();classic.rebuild(CardDatabase.get_all_cards());classic.enable_season_inventory()
 var common:=Common.new();common.configure(classic);check(common.choose_starter(6)==OK,"Classic starter")
 var expanded:Dictionary=common.state()
 for index in 105:
  var copy:Dictionary=expanded.decks[0].duplicate(true);copy.id="existing-classic-%d"%index;expanded.decks.append(copy)
 var repairable:Dictionary=expanded.decks[0].duplicate(true);repairable.id="legacy-repairable";repairable.cards=repairable.cards.slice(0,20);expanded.decks.append(repairable)
 check(common._write(expanded)==OK,"existing Classic inventory with over one hundred saved decks")
 var before:Dictionary=common.state();var source:=Season.new();source.attach_checked_artwork()
 check(source.error.is_empty() and source.cards.size()==675,"complete extension and pinned Classic catalogue")
 var oracle=preload("res://mods/iconic_elements/scripts/oracle_service.gd").new();oracle.configure(classic)
 check(not oracle.eligible_pets().is_empty() and oracle.eligible_pets().all(func(id:String)->bool:return not int(classic.cards[id].code) in range(2500,2697)),"shared catalogue preserves the Classic Oracle pet pool")
 var s:=SeasonCollection.new();s.configure(source)
 var starter:Dictionary=source.starter_definition(4);var legacy:Dictionary=s._initial();legacy.starter_selected=true
 legacy.owned=s.count_cards(starter.cards);legacy.decks=[{"id":before.active,"name":"Imported legion","mark":4,"cards":starter.cards}];legacy.active=before.active
 check(Store.write(ProfileMgr.get_profile_path(s.FILE_NAME),legacy)==OK,"legacy source fixture with colliding deck ID")
 var sha:String=FileAccess.get_sha256(ProfileMgr.get_profile_path(s.FILE_NAME))
 var common_sha:String=FileAccess.get_sha256(ProfileMgr.get_profile_path(common.FILE_NAME))
 var blocker:String=ProfileMgr.get_profile_path(common.FILE_NAME)+".tmp";DirAccess.make_dir_recursive_absolute(blocker)
 check(not common.load_profile() and FileAccess.get_sha256(ProfileMgr.get_profile_path(common.FILE_NAME))==common_sha and FileAccess.get_sha256(ProfileMgr.get_profile_path(s.FILE_NAME))==sha,"failed import preserves both source files")
 DirAccess.remove_absolute(blocker)
 check(common.load_profile(),"retry imports after storage recovery: "+common.error)
 var imported:Dictionary=common.state();var expected:Dictionary=before.owned.duplicate(true)
 for id:String in legacy.owned:expected[id]=int(expected.get(id,0))+int(legacy.owned[id])
 check(Season.plain(imported.owned)==Season.plain(expected) and imported.decks.size()==before.decks.size()+1 and imported.decks[0].id!=imported.decks[1].id,"sum ownership exactly and preserve colliding decks")
 check(common.load_profile() and Season.plain(common.state())==Season.plain(imported) and FileAccess.get_sha256(ProfileMgr.get_profile_path(s.FILE_NAME))==sha,"migration is once-only and retains legacy source bytes")
 var divergent:Dictionary=legacy.duplicate(true);var changed_id:String=str(divergent.owned.keys()[0]);divergent.owned[changed_id]=int(divergent.owned[changed_id])+1
 check(Store.write(ProfileMgr.get_profile_path(s.FILE_NAME),divergent)==OK,"external legacy-edit fixture")
 var canonical_sha:String=FileAccess.get_sha256(ProfileMgr.get_profile_path(common.FILE_NAME))
 check(not common.load_profile() and FileAccess.get_sha256(ProfileMgr.get_profile_path(common.FILE_NAME))==canonical_sha,"divergent legacy inventory fails closed without overwriting either store")
 check(Store.write(ProfileMgr.get_profile_path(s.FILE_NAME),legacy)==OK and common.load_profile(),"recover by restoring the retained legacy source")
 check(s.load_profile() and Season.plain(s.state().owned)==Season.plain(expected) and s.deck_entries().size()==before.decks.size()+1,"both season APIs share the canonical inventory")
 check(s.deck_entries().any(func(deck:Dictionary)->bool:return deck.id=="legacy-repairable" and not deck.valid),"repairable legacy lists are retained and cannot enter play")
 var classic_saved:Dictionary=before.decks[0]
 check(s.save_deck(classic_saved.id,classic_saved.name+" edited",int(classic_saved.mark),classic_saved.cards)==OK and common.load_profile() and common.state().decks[0].portrait_card_id==classic_saved.portrait_card_id and common.state().decks[0].group==classic_saved.group,"editing a shared Classic deck from S25 preserves portrait and deck metadata")
 var imported_deck:Dictionary=imported.decks[-1]
 check(s.select_deck(imported_deck.id)==OK and common.load_profile() and common.active_deck().id==imported_deck.id,"active deck selection shared both ways")
 var disabled:=Classic.new();disabled.rebuild(CardDatabase.get_all_cards());var reader:=Common.new();reader.configure(disabled)
 check(reader.error.is_empty() and Season.plain(reader.state().owned)==Season.plain(expected) and not reader.active_deck().valid,"disabled extension preserves owned cards and locks unsupported deck")
 var engine:=Mixed.new();var foe:Dictionary=classic.starter_definition(6)
 check(engine.start(source.cards,[starter.cards,foe.cards],[4,6],79,1),"owned S25 deck against a Classic deck with opponent first")
 var steps:=0
 while engine.turn==1 and steps<256:
  if not engine.ai_step(1):break
  steps+=1
 check(engine.turn==0 and steps>0 and engine.recovery_capability().ok,"Classic opponent completes its first turn with durable replay")
 var coordinator:=Coordinator.new()
 var context:Dictionary={"mode":"campaign","entry_cost":0,"level":0,"pet_id":"","opponent_ids":foe.cards,"opponent_name":foe.name,"engine_family":"extended"}
 check(coordinator.begin(engine,context),"same Classic campaign recovery owner checkpoints mixed engine: "+coordinator.error)
 var restored:=Mixed.new()
 check(await coordinator.restore_async(restored,classic) and restored.native_state()==engine.native_state(),"mixed native state restores through actual chunk store: "+coordinator.error)
 check(Adapter.ability_caption({"name":"Passive","abilities":[{"event":"Hit","names":["Passive"]}],"skills":{"Hit":"passive"}}).is_empty(),"passive-only field caption is blank")
 var caption:String=Adapter.ability_caption({"kind":"creature","cast_cost":3,"cast_element":6,"abilities":[{"event":"Cast","names":["Fire Bolt"]}]})
 check("[img=14x14]" in caption and ResourceLoader.exists(Adapter.pip_path(6)),"active caption contains the packaged quanta orb and cost")
 var aim:=AimFixture.new();var policy=preload("res://mods/iconic_elements/scripts/seasons/s25_ai.gd")
 check(policy._target(aim,0,{"legal_targets":[3,4],"cast_cost":1,"s25":{"damage_element":"FIRE"},"abilities":[{"event":"Cast","names":["Mend"]}]})==3,"AI uses a granted Mend on the wounded ally independently of attack element")
 check(policy._target(aim,0,{"legal_targets":[3,4],"cast_cost":3,"s25":{"damage_element":"HEAL"},"abilities":[{"event":"Cast","names":["Fire Bolt"]}]})==4,"AI uses a granted Fire Bolt on an enemy independently of healer identity")
 var screen:=PostGameController.new();screen.configure_reward_source({"finish":save_fixture,"continue_sound":func()->void:sound_count+=1});add_child(screen);await frames()
 screen._configure_actions();await frames(2)
 check(screen._saving and screen._action_btn.disabled and screen._action_btn.text=="SAVING…" and screen._save_spinner.visible,"saving UI visible while durable callback is pending")
 await get_tree().create_timer(0.2).timeout
 check(screen._save_failed and not screen._save_complete and screen._action_btn.text=="RETRY SAVE","failed save never exposes Continue")
 allow_save=true;screen._on_action_pressed();await get_tree().create_timer(0.2).timeout
 check(screen._save_complete and screen._action_btn.text=="CONTINUE" and Store.read(ProfileMgr.get_profile_path("durable-fixture.json")).data.get("complete",false),"Continue appears only after successful durable write")
 screen._on_action_pressed();check(sound_count==1,"Continue invokes its audible confirmation exactly once")
 screen.queue_free();await frames()
 var calls:=[0]
 var retired:=PostGameController.new();retired.configure_reward_source({"finish":func()->bool:calls[0]+=1;return true});add_child(retired);await frames(3)
 retired._configure_actions();retired._begin_reward_save();remove_child(retired)
 await frames(4)
 check(calls[0]==0,"retiring the results view during the painted save boundary cannot invoke a stale finisher")
 retired.queue_free();await frames()
 print("ELEMENTS SHARED INVENTORY: %d checks; %d failures"%[checks,failures]);AudioMgr.request_quit(1 if failures else 0)
