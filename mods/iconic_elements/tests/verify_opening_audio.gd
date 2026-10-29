extends Node
const AV=preload("res://mods/iconic_elements/scripts/semantic_av.gd")
const Catalog=preload("res://mods/iconic_elements/scripts/catalog.gd")
const Match=preload("res://mods/iconic_elements/scripts/match.gd")
const Battle=preload("res://mods/iconic_elements/scripts/battle_view.gd")
const Guard=preload("res://mods/iconic_elements/tests/test_profile_guard.gd")
var heard:Array=[]
func _ready():
 if not Guard.require_isolated("Opening coin"):AudioMgr.request_quit(2);return
 run.call_deferred()
func run():
 var catalog=Catalog.new();catalog.rebuild(CardDatabase.get_all_cards())
 var deck:Array=[];deck.resize(40);deck.fill("etg_v_1600")
 var model=Match.new();model.start(catalog.cards,[deck,deck],[6,6],97,0)
 for row:Dictionary in AV.Placements.ROWS:
  if str(row.scope)=="2750":AV.placement_stream(row)
 AudioMgr.sfx_started.connect(func(_id,stream,_voice):heard.append({"offset":int(stream.get_meta("original_placement",0)),"ms":Time.get_ticks_msec()}))
 var board=Battle.new();board.configure(catalog,model,0,true);add_child(board)
 await get_tree().create_timer(2.5).timeout
 var start:=int(heard[0].ms) if not heard.is_empty() else 0
 var expected:=[6449523,6449657,6449782]
 var coin:Array=heard.filter(func(c):return int(c.offset) in [6449523,6449657,6449782])
 var field:Array=heard.filter(func(c):return int(c.offset) in [6209653,6178594])
 var failed:=coin.size()!=3 or field.size()!=6
 start=int(coin[0].ms) if not coin.is_empty() else 0
 for cue:Dictionary in field:
  if abs(int(cue.ms)-start)>48:failed=true
 for i in mini(coin.size(),3):
  var expected_ms:=float([0,9,17][i])*1000.0/21.0
  if coin[i].offset!=expected[i] or abs(float(coin[i].ms-start)-expected_ms)>1000.0/21.0:failed=true
 print("OPENING_COIN|",heard,"|failed=",failed)
 board.queue_free();await get_tree().process_frame
 heard.clear()
 var second=Battle.new();second.configure(catalog,model,0,true);add_child(second)
 await get_tree().create_timer(0.2).timeout
 second.queue_free();await get_tree().process_frame
 var count_after_cancel:=heard.size()
 await get_tree().create_timer(1.0).timeout
 if heard.size()!=count_after_cancel:failed=true
 print("OPENING AUDIO: ",1 if failed else 0," failures")
 AudioMgr.request_quit(1 if failed else 0)
