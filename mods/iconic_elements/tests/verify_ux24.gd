extends Node
const Catalog=preload("res://mods/iconic_elements/scripts/catalog.gd")
const Match=preload("res://mods/iconic_elements/scripts/match.gd")
const Battle=preload("res://mods/iconic_elements/scripts/battle_view.gd")
const AV=preload("res://mods/iconic_elements/scripts/semantic_av.gd")
const Adapter=preload("res://mods/iconic_elements/scripts/card_adapter.gd")
const Timing=preload("res://mods/iconic_elements/scripts/presentation_timing.gd")
var failures:=0
var checks:=0
var heard:Array=[]
var records:Array=[]
func check(ok:bool,label:String):
 checks+=1
 if not ok:failures+=1;push_error(label)
func _ready():
 if not preload("res://mods/iconic_elements/tests/test_profile_guard.gd").require_isolated("UX24"):AudioMgr.request_quit(2);return
 run.call_deferred()
func settle(v):
 var start=Time.get_ticks_msec()
 while v.is_presenting_actions() and Time.get_ticks_msec()-start<15000:await get_tree().process_frame
 check(not v.is_presenting_actions(),"bounded presentation")
func run():
 ProfileMgr.create_profile("UX24", "res://icons_tcg/data/test/test_player_deck.tres")
 ModLoader.set_mod_enabled("iconic_elements",true)
 for identity in [&"core_tcg",&"iconic_elements",&"core_tcg"]:
  TCGRulesetHost.launch_identity=identity
  check(TCGRulesetHost.active_provider().ruleset_id()==identity,"explicit launch identity")
  check(ModLoader.is_mod_enabled("iconic_elements"),"launch does not mutate mod preference")
 TCGRulesetHost.launch_identity=&""
 for speed in [0,1,2]:
  MiniGameSettings.set_video(&"tcg",&"animation_speed",speed)
  check(Timing.flash_hold()+Timing.flash_fade()>=2.0*[3.0,2.1,1.05][speed]-0.001,"double preview duration")
  check(Timing.handoff_delay()>Timing.step_delay(),"separate handoff pause")
 MiniGameSettings.set_video(&"tcg",&"animation_speed",2)
 var c=Catalog.new();c.rebuild(CardDatabase.get_all_cards())
 var deck=[];deck.resize(40);deck.fill("etg_v_1600")
 AudioMgr.sfx_started.connect(func(id,stream,_v):heard.append({"id":str(id),"placement":stream.get_meta("original_placement",0)}))
 check(not AV.placement_for("2427","lobotomize").is_empty(),"Lobotomizer Parallel Universe placement")
 check(AV.placement_for("2427","lobotomize")==AV.placement_for("2427","parallel"),"exact parallel payload")
 for code in [2205,4205,1211,3211]:
  var card:Dictionary=c.cards["etg_v_%d"%code].duplicate(true)
  card.presentation_equipment=true;card.charges=1
  check(Adapter.stats_bbcode(card).contains("1x |") and Adapter.stats_bbcode(card).contains("∞"),"last duration/charge remains visible")
 for side in [0,1]:
  for test in [{"shield":1036,"attack":1},{"shield":1036,"attack":0},{"shield":1036,"attack":6},{"shield":2205,"attack":3},{"shield":1211,"attack":3}]:
   var m=Match.new();check(m.start(c.cards,[deck,deck],[6,6],97,side),"match")
   m.sandbox_edit({"operation":"spawn","side":side,"zone":"creature","slot":0,"code":1101})
   m.sandbox_edit({"operation":"edit_card","uid":int(m.players[side].creatures[0].uid),"attack":test.attack})
   m.sandbox_edit({"operation":"spawn","side":1-side,"zone":"shield","code":test.shield})
   var v=Battle.new();v.configure(c,m,side,true);add_child(v);await get_tree().process_frame;await settle(v)
   heard.clear();check(m.end_turn(side,0 if m.players[side].hand.size()>=8 else -1),"natural attack")
   v.refresh();await get_tree().process_frame;await settle(v);await get_tree().create_timer(0.2).timeout
   var block_cues=heard.filter(func(x):return x.id.contains("2492"))
   var expected=test.attack>0 and (test.shield!=1036 or test.attack<=int(c.cards.etg_v_1036.get("block",0)))
   check(block_cues.size()==int(expected),"full shield block cue once %s %s heard=%s"%[side,test,heard])
   records.append({"side":side,"case":test,"heard":heard.duplicate(true)})
   v.queue_free();await get_tree().process_frame
 # Natural duration and recast: actual native charge field, no mechanics edits.
 for side in [0,1]:
  var m=Match.new();m.start(c.cards,[deck,deck],[12,12],97,side)
  if m.players[side].hand.size()>=8:check(m.play(side,0),"make hand space before shield fixture")
  check(m.sandbox_edit({"operation":"spawn","side":side,"zone":"hand","code":2205}),"shield fixture enters hand")
  m.sandbox_edit({"operation":"quanta","side":side,"element":12,"value":75})
  check(m.play(side,m.players[side].hand.size()-1),"dimension shield play")
  check(m.players[side].shield.charges==3,"three actual duration charges")
  m.end_turn(side,0 if m.players[side].hand.size()>=8 else -1)
  check(m.players[side].shield.charges==2,"causal own-turn decrement")
  m.end_turn(1-side,0 if m.players[1-side].hand.size()>=8 else -1)
  if m.players[side].hand.size()>=8:check(m.play(side,0),"make hand space before shield fixture")
  check(m.sandbox_edit({"operation":"spawn","side":side,"zone":"hand","code":2205}),"shield fixture enters hand")
  check(m.play(side,m.players[side].hand.size()-1),"dimension recast")
  check(m.players[side].shield.charges==3,"nonadditive recast resets actual duration to three")
  for i in 5:
   m.end_turn(side,0 if m.players[side].hand.size()>=8 else -1)
   if i<4:m.end_turn(1-side,0 if m.players[1-side].hand.size()>=8 else -1)
  check(m.players[side].shield.is_empty(),"duration expires")
 FileAccess.open(OS.get_user_data_dir()+"/ux24.json",FileAccess.WRITE).store_string(JSON.stringify({"checks":checks,"failures":failures,"records":records}))
 print("UX24 ",checks," checks ",failures," failures")
 AudioMgr.request_quit(0 if failures==0 else 1)
