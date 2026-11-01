extends Node
const Guard=preload("res://mods/iconic_elements/tests/test_profile_guard.gd")
const Catalog=preload("res://mods/iconic_elements/scripts/catalog.gd")
const Match=preload("res://mods/iconic_elements/scripts/match.gd")
const Battle=preload("res://mods/iconic_elements/scripts/battle_view.gd")
const Tile=preload("res://mods/iconic_elements/scripts/card_view.gd")
class Menu:
 extends "res://mods/iconic_elements/scripts/menu.gd"
 var launches:=0
 func _ready():
  if preload("res://mods/iconic_elements/scripts/semantic_av.gd").private_enabled():AudioMgr.require_original_sfx(self)
 func _start_level(_level:int,_foe:Dictionary={}):launches+=1
class Mini:
 extends "res://icons_mini/scripts/mini_main_controller.gd"
var failures:=0
var checks:=0
var audio_ids: Array[String] = []
func check(ok:bool,label:String):
 checks+=1
 if not ok:failures+=1;push_error(label)
func _ready():
 if not Guard.require_isolated("Elements UX29"):AudioMgr.request_quit(2);return
 run.call_deferred()
func frame(count:int=2):
 for i in count:await get_tree().process_frame
func shot(name:String):
 if DisplayServer.get_name()!="headless":
  await RenderingServer.frame_post_draw
  get_viewport().get_texture().get_image().save_png(OS.get_environment("PARITY_PCM_DIR").get_base_dir()+"/"+name+".png")
func settled(v):
 var until=Time.get_ticks_msec()+10000
 while v.is_presenting_actions() and Time.get_ticks_msec()<until:await get_tree().process_frame
 check(not v.is_presenting_actions(),"battle settles")
func run():
 AudioMgr.sfx_started.connect(func(id: StringName, _stream: AudioStream, _voice: AudioStreamPlayer): audio_ids.append(str(id)))
 var c=Catalog.new();c.rebuild(CardDatabase.get_all_cards())
 for round in 3:
  var m=Menu.new();add_child(m);m.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT);m.catalog=c;m.collection.configure(c)
  m._build_menu()
  var construction_deadline=Time.get_ticks_msec()+10000
  while not m.menu_content_ready() and Time.get_ticks_msec()<construction_deadline:await get_tree().process_frame
  check(m.menu_content_ready(),"campaign buttons finish construction")
  check(not m._menu_accepting_input,"destination initially gated")
  for i in 5:
   m.level_buttons[0].pressed.emit()
   var touch=InputEventScreenTouch.new();touch.pressed=true;touch.index=0;m._input(touch)
  check(audio_ids.is_empty(),"rejected invisible campaign input is silent")
  check(m.launches==0,"queued repeated presses cannot launch invisible campaign")
  if round==2:
   m.queue_free();await frame();continue
  var held_until=Time.get_ticks_msec()+220
  while Time.get_ticks_msec()<held_until:await get_tree().process_frame
  check(not m._menu_accepting_input,"held touch cannot arm the destination")
  var release=InputEventScreenTouch.new();release.index=0;release.pressed=false;m._input(release)
  var ready_until=Time.get_ticks_msec()+2000
  while not m._menu_accepting_input and Time.get_ticks_msec()<ready_until:await get_tree().process_frame
  check(m._menu_accepting_input,"painted quiet menu accepts fresh input")
  m.level_buttons[0].pressed.emit();m.level_buttons[0].pressed.emit()
  check(audio_ids.count("elements_private/15")==1,"accepted campaign button emits one original click")
  audio_ids.clear()
  check(m.launches==1,"transition starts exactly one match")
  m.queue_free();await frame()
 ProfileMgr.create_profile("UX29 disposable", "res://icons_tcg/data/test/test_player_deck.tres")
 var mini=Mini.new();add_child(mini);mini.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT);await frame(5)
 check(mini._profile_bar.exit_action.is_valid(),"top-bar exit route remains available")
 check(mini._leave_button==null,"desktop footer has no redundant exit/back")
 check(mini._mods_button.get_parent()==mini._play_button.get_parent() and mini._mods_button.get_index()<mini._play_button.get_index(),"Mods left, Play right on one row")
 await shot("mini-menu")
 var original_size=get_window().size
 get_window().size=Vector2i(960,540);await frame(5);await shot("mini-menu-small")
 get_window().size=original_size;await frame(3)
 mini.queue_free();await frame()
 for field in [false,true]:
  var tile=Tile.new();tile.battlefield_instance=field;tile.configure(c.cards.etg_v_1408);add_child(tile);tile.position=Vector2(150,160);tile.size=Vector2(220,220);await frame()
  check(tile._state_overlays.has("burrowed") if field else not tile._state_overlays.has("burrowed"),"burrow overlay is field-only")
  check("burrowed" in tile.data.flags,"display context does not strip authored burrow mechanics")
  await shot("burrow-field" if field else "burrow-preview")
  tile.queue_free();await frame()
 var deck=[];deck.resize(40);deck.fill("etg_v_1901")
 for side in [0,1]:
  var state=Match.new();state.start(c.cards,[deck,deck],[9,9],97,side)
  state.sandbox_edit({"operation":"quanta","side":side,"element":9,"value":75})
  for slot in 23:state.sandbox_edit({"operation":"spawn","side":side,"zone":"creature","slot":slot,"code":1907 if slot==0 else 1901})
  var before=state.state_hash;var revision=state.revision
  check(not state.players[side].hand_cards[0].can_play,"UI hand availability follows full-board admission")
  check(not state.play(side,0),"full-board creature play rejected")
  check(before==state.state_hash and revision==state.revision,"rejected play has no cost, card or RNG mutation")
  check(state.action_unavailable_reason(side,int(state.players[side].hand_uids[0])).contains("slot"),"full-board reason is explicit")
  check(not state.activate(side,int(state.players[side].creatures[0].uid)),"full-board summon activation rejected")
  check(before==state.state_hash and revision==state.revision,"summon rejection preserves costs, activation and RNG")
  state=Match.new();state.start(c.cards,[deck,deck],[9,9],97,side)
  state.sandbox_edit({"operation":"spawn","side":side,"zone":"creature","slot":0,"code":2201})
  state.sandbox_edit({"operation":"spawn","side":1-side,"zone":"creature","slot":0,"code":1408})
  var v=Battle.new();v.configure(c,state,side,true);add_child(v);await frame();await settled(v)
  var source=int(state.players[side].creatures[0].uid);var target=int(state.players[1-side].creatures[0].uid)
  var source_rect=v._unit_controls[source].get_global_rect();var target_pos=v._unit_controls[target].get_global_rect().get_center()
  var seen=[];v._ability_tracers.flash_arrow_added.connect(func(_a,_b,_d,_e,_t,tracer,impact,_s):seen.append([tracer,impact]))
  v._show_ability_tracer({"type":"attack_target","source_uid":source,"target_uid":target,"source_side":side,"target_side":1-side,"source_position":source_rect.get_center(),"target_position":target_pos,"element":12,"damage":1,"blocks_input":true})
  check(seen.back()==[&"common_lightning_bolt",&"common_hit_sparks"],"electric damage uses bolt and sparks")
  var arrow=v._ability_tracers._arrows.back()
  check(not source_rect.grow(-.5).has_point(v._ability_tracers.get_global_transform()*arrow.from_pos),"visible geometry leaves source footprint covered")
  check((v._ability_tracers.get_global_transform()*arrow.to_pos).is_equal_approx(target_pos),"visible tracer lands on target center")
  check(v._ability_tracers.z_index>v._unit_controls[target].z_index+20,"arrival layer is above target card")
  await get_tree().create_timer(.07).timeout;await shot("electric-impact-seat%d"%side)
  v.queue_free();await frame()
 print("ELEMENTS UX29: %d checks; %d failures"%[checks,failures]);AudioMgr.request_quit(0 if failures==0 else 1)
