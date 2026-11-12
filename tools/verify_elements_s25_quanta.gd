extends Node
const Guard=preload("res://mods/iconic_elements/tests/test_profile_guard.gd")
const Catalog=preload("res://mods/iconic_elements/scripts/seasons/s25_catalog.gd")
const Collection=preload("res://mods/iconic_elements/scripts/seasons/s25_collection.gd")
const Match=preload("res://mods/iconic_elements/scripts/seasons/s25_match.gd")
const Session=preload("res://mods/iconic_elements/scripts/seasons/s25_session.gd")
const Classic=preload("res://mods/iconic_elements/scripts/catalog.gd")
const Common=preload("res://mods/iconic_elements/scripts/collection_service.gd")
const Flow=preload("res://mods/iconic_elements/scripts/reward_flow.gd")
const Loot=preload("res://mods/iconic_elements/scripts/loot_policy.gd")
const Oracle=preload("res://mods/iconic_elements/scripts/oracle_service.gd")
const Store=preload("res://shared/util/profile_json.gd")
const Adapter=preload("res://mods/iconic_elements/scripts/card_adapter.gd")
var checks:=0
var failures:=0
func check(ok:bool,label:String)->void:
 checks+=1;print(("PASS " if ok else "FAIL ")+label)
 if not ok:failures+=1
func capture(label:String)->void:
 var directory:String=OS.get_environment("TCG_CONFORMANCE_CAPTURE_DIR")
 if DisplayServer.get_name()=="headless" or directory.is_empty():return
 DirAccess.make_dir_recursive_absolute(directory);await RenderingServer.frame_post_draw
 check(get_viewport().get_texture().get_image().save_png(directory.path_join(label+".png"))==OK,"whole-screen capture "+label)
func _ready()->void:
 if not Guard.require_isolated("S25 quanta and spoils"):AudioMgr.request_quit(2);return
 run.call_deferred()
func frames(n:=12)->void:
 for i in n:await get_tree().process_frame
func profile(label:String,classic:RefCounted)->void:
 ProfileMgr.create_profile(label,"res://icons_tcg/data/test/test_player_deck.tres")
 var common:=Common.new();common.configure(classic);check(common.choose_starter(6)==OK,"Classic profile starter")
func run()->void:
 ModLoader.set_mod_enabled("iconic_elements",true);ModLoader.set_mod_enabled("iconic_elements_s25",true)
 var classic:=Classic.new();classic.rebuild(CardDatabase.get_all_cards())
 var catalog:=Catalog.new();catalog.attach_checked_artwork()
 check(catalog.error.is_empty(),"current native catalogue")
 var evidence:Dictionary=JSON.parse_string(FileAccess.get_file_as_string("res://mods/iconic_elements/data/seasons/s25_balance.json"))
 check(evidence.cards.size()==197,"every card has recorded Classic cost evidence")
 for row:Dictionary in evidence.cards:
  var card:Dictionary=catalog.cards[catalog.id_for_source(row.source_id)]
  check(card.cost==int(row.cost) and card.cost>int(row.old_cost),"increased native printed cost "+str(row.source_id))
  if row.activation is Dictionary:
   check(card.cast_cost==int(row.activation.cost) and card.cast_cost>0 and card.cast_element==int(row.activation.element),"positive activation price "+str(row.source_id))
  if card.get("body_profile") is Dictionary:check(not str(card.description).to_lower().contains("brace") and card.body_profile.defense_ability==null,"no removed defense text/profile "+str(row.source_id))
 for faction in range(1,7):
  profile("Starter mark %d"%faction,classic)
  var service:=Collection.new();service.configure(catalog);check(service.choose_starter(faction)==OK,"playable elemental starter %d"%faction)
  var standard:Dictionary=service.active_deck();var marked:int=Catalog.FACTION_MARKS[faction]
  var broken:Dictionary=service.state()
  for row:Dictionary in broken.decks:
   if row.id==standard.id:row.mark=0
  var common_image:Dictionary=Store.read(ProfileMgr.get_profile_path(Common.FILE_NAME)).data
  common_image.decks=broken.decks.duplicate(true)
  common_image.s25_inventory_import.legacy_inventory_digest=Common.inventory_digest(broken)
  check(Store.write(ProfileMgr.get_profile_path(Common.FILE_NAME),common_image)==OK,"consistent captured shared zero-mark inventory")
  check(Store.write(ProfileMgr.get_profile_path(Collection.FILE_NAME),broken)==OK,"captured untouched zero-mark starter")
  check(service.load_profile() and int(service.active_deck().mark)==marked,"legacy starter repairs to its real faction mark")
  check(service.state().owned==broken.owned and service.active_deck().cards==standard.cards,"mark repair preserves ownership and card order")
  var sha:String=FileAccess.get_sha256(ProfileMgr.get_profile_path(Collection.FILE_NAME))
  check(service.load_profile() and FileAccess.get_sha256(ProfileMgr.get_profile_path(Collection.FILE_NAME))==sha,"mark repair is once-only")
  var deck:Dictionary=service.active_deck();var engine:=Match.new()
  check(engine.start(catalog.cards,[deck.cards,catalog.starter_deck(2)],[int(deck.mark),11],79,0),"elemental native match")
  check(int(engine.players[0].mark)==marked and Adapter.mark_art(marked)!=null,"native mark and real artwork agree")
  check(engine.end_turn(0) and int(engine.players[0].quanta.get(marked,engine.players[0].quanta.get(str(marked),0)))==1,"first turn produces exactly matching mark quanta")
  if DisplayServer.get_name()!="headless":
   var battle=preload("res://mods/iconic_elements/scripts/seasons/s25_battle_view.gd").new();battle.configure(catalog,engine,0);add_child(battle);await frames(12)
   check(battle._widgets["markpip:0"].texture!=null,"actual starter Mark square has its elemental artwork")
   await capture("starter-mark-%d"%faction);battle.queue_free();await frames(4)
  check(service.save_deck(deck.id,deck.name,0,deck.cards)==OK and service.load_profile() and int(service.active_deck().mark)==0,"explicit custom Chroma choice remains saved")
 # Reels use the common machine/policy with the exact frozen defeated loadout.
 profile("S25 shared reels",classic)
 var service:=Collection.new();service.configure(catalog);check(service.choose_starter(4)==OK,"reel starter")
 var original_sha:String=FileAccess.get_sha256(ProfileMgr.get_profile_path(Common.FILE_NAME))
 var deck:Dictionary=service.active_deck();var engine:=Match.new()
 check(engine.start(catalog.cards,[deck.cards,catalog.starter_deck(2)],[4,11],79,0),"reel native match")
 engine.configure_level(catalog.level_definitions()[1])
 for seed_value in 1000:
  var token:String=("%032x"%(seed_value+1000));var rng:=RandomNumberGenerator.new();rng.seed=("elements-reels-v1:%s:0"%token).hash()
  var rolled:Dictionary=Loot.roll(catalog.cards,catalog.starter_deck(2),func(count:int)->int:return rng.randi_range(0,count-1))
  if not str(rolled.card_id).is_empty():engine.match_id=token;break
 var session:=Session.new();check(session.configure(catalog,service) and session.begin(engine,1),"reel admission")
 check(engine.disconnect_side(1) and session.settle(engine),"native victory settles once before reels")
 var paid:int=service.balance();var before:Dictionary=service.state().owned.duplicate(true)
 var flow:=Flow.new();flow.configure_season(engine,session,service)
 var settlement:Dictionary=flow.settle();check(settlement.fresh and settlement.spins==1,"same Classic spin count for the season tier")
 var eligible:Array=Loot.pool(catalog.cards,engine._s25_setup.card_ids[1])
 check(not eligible.is_empty() and eligible.all(func(id:String)->bool:return id in engine._s25_setup.card_ids[1] and not Loot.is_pillar(catalog.cards[id])),"only non-resource defeated-deck cards enter the reel pool")
 var screen:Control=flow.present(self);await frames()
 check(screen!=null and screen._slot_machine.custom_spin_provider.is_valid(),"actual common reel component mounted")
 var scope:String=ProfileMgr.get_profile_dir()
 var order:Array=[Flow.RECEIPT_FILE,Collection.FILE_NAME,CurrencyMgr.CURRENCY_FILE]
 var before_files:Dictionary={}
 for name:String in order:before_files[name]=Store.read(scope.path_join(name)).data if FileAccess.file_exists(scope.path_join(name)) else null
 var prizes:Array[CardDefinition]=[]
 screen._slot_machine.card_won.connect(func(card:CardDefinition)->void:prizes.append(card))
 screen._on_action_pressed()
 check(screen._slot_machine.is_spinning() and service.balance()==paid and service.state().owned==before,"actual reel machine starts with rewards staged")
 await screen._slot_machine.finished
 var save_deadline:int=Time.get_ticks_msec()+8000
 while not screen._save_complete and not screen._save_failed and Time.get_ticks_msec()<save_deadline:await get_tree().process_frame
 check(screen._save_complete,"reel completion waits for the actual durable result")
 if not screen._save_complete:screen.queue_free();AudioMgr.request_quit(1);return
 var saved:Dictionary=Store.read(scope.path_join(Flow.RECEIPT_FILE)).data.matches[engine.match_id]
 var roll:Dictionary=saved.spin_results[0];var prize_id:String=str(roll.card_id)
 check(prizes.size()==1 and str(prizes[0].id)==prize_id and prize_id in eligible,"real reel triple awards its defeated S25 card")
 check(roll.faces.size()==3 and roll.faces.all(func(id:String)->bool:return id in eligible),"every actual reel face belongs to the defeated deck")
 check(not screen._slot_machine.has_spins_remaining() and flow.flush() and service.balance()==paid+5 and service.owned_count(prize_id)==int(before.get(prize_id,0))+1,"shared ownership, pair credit and receipt commit together")
 check(flow.flush() and service.balance()==paid+5,"repeated flush cannot repay")
 await capture("shared-s25-reels")
 var after_files:Dictionary={}
 for name:String in order:after_files[name]=Store.read(scope.path_join(name)).data
 for boundary in 4:
  for name:String in order:
   if before_files[name]==null:DirAccess.remove_absolute(scope.path_join(name))
   else:check(Store.write(scope.path_join(name),before_files[name])==OK,"restore reel before-image")
  for index in boundary:check(Store.write(scope.path_join(order[index]),after_files[order[index]])==OK,"stage reel replacement")
  check(Store.write(scope.path_join(Store.JOURNAL),{"version":1,"files":after_files,"order":order,"checksum":Store._checksum(after_files),"before_files":before_files,"before_checksum":Store._checksum(before_files)})==OK,"stage interrupted reel transaction")
  check(service.load_profile() and service.balance()==paid+5 and service.owned_count(prize_id)==int(before.get(prize_id,0))+1,"every interrupted reel replacement recovers once")
  var sha:String=FileAccess.get_sha256(scope.path_join(Collection.FILE_NAME))
  check(service.load_profile() and FileAccess.get_sha256(scope.path_join(Collection.FILE_NAME))==sha and service.balance()==paid+5,"reel recovery is byte stable and cannot repay")
 var again:=Flow.new();again.configure_season(engine,session,service)
 check(not again.settle().fresh and again.roll_spin().faces.is_empty(),"another results presenter cannot replay spins")
 flow.level=6;check(not flow.reward_cards().is_empty(),"base-only S25 Void Mother has a valid defeated-deck pool")
 screen.queue_free();await frames()
 var original_pool:Array=Loot.pool(classic.cards,classic.starter_deck(6))
 check(original_pool.all(func(id:String)->bool:return not catalog.cards.has(id) or int(classic.cards[id].code)<2500),"Original defeated-deck rewards cannot introduce S25 identities")
 var oracle:=Oracle.new();oracle.configure(classic)
 var oracle_pool:Array=[]
 for element in range(1,13):oracle_pool.append_array(oracle.eligible_cards(element,false))
 check(catalog.cards.values().filter(func(card:Dictionary)->bool:return int(card.code) in range(2500,2697)).all(func(card:Dictionary)->bool:return str(card.id) in oracle_pool),"one existing Oracle pool includes all 197 enabled S25 cards")
 check(FileAccess.get_sha256(ProfileMgr.get_profile_path(Common.FILE_NAME))!=original_sha,"shared progression receives the authoritative win")
 print("ELEMENTS S25 QUANTA: %d checks; %d failures"%[checks,failures]);AudioMgr.request_quit(1 if failures else 0)
